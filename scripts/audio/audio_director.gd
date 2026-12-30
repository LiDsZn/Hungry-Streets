extends Node
## Single application-owned audio layer. Native/Web share the same imported streams.
## Requested stage is set by scenes; audio starts on the first real Web input only.
signal effect_started(event_name: String)
signal music_started(track: String)
signal stage_changed(stage: String)
signal audio_settings_changed(music_enabled:bool,sfx_enabled:bool)

const Sfx=preload("res://scripts/audio/sfx_manager.gd")
const TRACKS: Dictionary={
	"lobby":"res://assets/audio/bgm/lobby.wav",
	"preparation":"res://assets/audio/bgm/preparation.wav",
	"service":"res://assets/audio/bgm/service.wav"
}
const STAGES: Dictionary={
	"lobby":"lobby","selection":"lobby","loading":"lobby",
	"preparation":"preparation","service":"service",
	"settlement":"service","match_end":"lobby"
}
const STAGE_GAIN: Dictionary={
	"lobby":1.0,"selection":0.88,"loading":0.76,"preparation":1.0,
	"service":0.92,"settlement":0.52,"match_end":0.58
}
const CROSSFADING_SECONDS:=0.48
const MUSIC_DEFAULT:=0.27
const SETTINGS_FILENAME:="audio_settings.cfg"
const NATIVE_MIX_DRAIN_MS:=100
const ROUND_DUCK_GAIN:=0.36
const ROUND_DUCK_ATTACK:=0.12
const ROUND_DUCK_RELEASE:=0.40
var _sfx
var _players:Array[AudioStreamPlayer]=[]
var _slots:Array[Dictionary]=[]
var _stage: String=""
var _selected_track: String=""
var _music_linear:float=MUSIC_DEFAULT
var _muted:bool=false
var _music_enabled:bool=true
var _sfx_enabled:bool=true
var _beginner_guidance_enabled:bool=true
var _unlocked:bool=false
var _autoplay_blocked:bool=false
var _warned:Dictionary={}
var _has_played_audio:bool=false
var _round_duck:float=1.0

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	# Web Audio's AudioContext is unlocked by browsers only in a user gesture.
	_autoplay_blocked=OS.has_feature("web")
	_unlocked=not _autoplay_blocked
	_load_audio_settings()
	_sfx=Sfx.new()
	_sfx.name="Effects"
	add_child(_sfx)
	_sfx.set_muted(_muted or not _sfx_enabled)
	_sfx.effect_started.connect(func(event_name:String):
		_has_played_audio=true
		effect_started.emit(event_name))
	for i in range(2):
		var p:=AudioStreamPlayer.new()
		p.name="Music"+str(i)
		p.volume_db=-80.0
		add_child(p)
		_players.append(p)
		_slots.append({"track":"","gain":0.0,"target":0.0})
	set_process(false)

func _input(event:InputEvent) -> void:
	if not _autoplay_blocked:return
	if (event is InputEventMouseButton and event.pressed) or (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventScreenTouch and event.pressed) or (event is InputEventJoypadButton and event.pressed):
		unlock_audio()

## Explicit UI hook may call this on real pressed events if a Control consumes _input.
## Never call from a scene's _ready or the battle simulator.
func unlock_audio() -> void:
	if not is_node_ready():return
	_unlocked=true
	_apply_stage()

func set_stage(stage:String) -> bool:
	if not STAGES.has(stage):return false
	var changed:=stage!=_stage
	if changed and stage=="lobby" and is_instance_valid(_sfx):
		# Returning from match resets outstanding one-shot effects, not system volume.
		_sfx.stop_all()
		_round_duck=1.0
	_stage=stage
	_selected_track=str(STAGES[stage])
	_apply_stage()
	if changed:stage_changed.emit(stage)
	return true

func _load_music(track:String) -> AudioStreamWAV:
	var path:String=str(TRACKS.get(track,""))
	if path.is_empty() or not ResourceLoader.exists(path):
		if not _warned.has(track):
			_warned[track]=true
			push_warning("Missing BGM stream: "+path)
		return null
	var source:=load(path) as AudioStreamWAV
	if source==null:return null
	# Dispose this copy when fading out; the imported resource remains unchanged.
	var stream:=source.duplicate() as AudioStreamWAV
	if stream==null:return null
	stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin=0
	# AudioStreamWAV.loop_end is an exclusive PCM frame index, not byte count.
	stream.loop_end=roundi(stream.get_length()*float(stream.mix_rate))
	return stream

func _can_play() -> bool:
	return is_inside_tree() and _unlocked and not _muted and _music_enabled and _music_linear>0.0

func _clear_slot(i:int) -> void:
	_players[i].stop()
	_players[i].stream=null
	_players[i].volume_db=-80.0
	_slots[i]={"track":"","gain":0.0,"target":0.0}

func _apply_stage() -> void:
	if not _can_play() or _selected_track.is_empty():return
	var found:=-1
	for i in range(_players.size()):
		if str(_slots[i]["track"])==_selected_track and _players[i].playing:
			found=i
			break
	if found<0:
		# Load before evicting an existing cue; no more than two simultaneous tracks.
		var stream:=_load_music(_selected_track)
		if stream==null:return
		var idx:=-1
		for i in range(_players.size()):
			if not _players[i].playing:
				idx=i
				break
		if idx<0:
			idx=0
			for i in range(1,_players.size()):
				if float(_slots[i]["gain"])<float(_slots[idx]["gain"]):idx=i
		_clear_slot(idx)
		_players[idx].stream=stream
		_players[idx].play()
		_has_played_audio=true
		found=idx
		_slots[found]["track"]=_selected_track
		music_started.emit(_selected_track)
	var stage_gain:float=float(STAGE_GAIN.get(_stage,1.0))
	for i in range(_slots.size()):
		_slots[i]["target"]=stage_gain if i==found else 0.0
	set_process(true)

func _process(delta:float) -> void:
	# Duck only our own BGM voices. Actual result sound lifetime controls the
	# attack/hold/release independently of visual round transitions.
	var holding:bool=is_instance_valid(_sfx) and _sfx.has_active_round_stinger()
	var duck_target:float=ROUND_DUCK_GAIN if holding else 1.0
	var duck_time:float=ROUND_DUCK_ATTACK if holding else ROUND_DUCK_RELEASE
	_round_duck=move_toward(_round_duck,duck_target,delta*(1.0-ROUND_DUCK_GAIN)/duck_time)
	var changing:bool=holding or not is_equal_approx(_round_duck,duck_target)
	for i in range(_slots.size()):
		var gain:float=float(_slots[i]["gain"])
		var target:float=float(_slots[i]["target"])
		if not _players[i].playing:
			if not str(_slots[i]["track"]).is_empty():_clear_slot(i)
			continue
		gain=move_toward(gain,target,delta/CROSSFADING_SECONDS)
		_slots[i]["gain"]=gain
		_players[i].volume_db=linear_to_db(maxf(gain*_music_linear*_round_duck,0.0001))
		if target<=0.0 and gain<=0.001:_clear_slot(i)
		elif not is_equal_approx(gain,target):changing=true
	set_process(changing)

func _stop_music() -> void:
	for i in range(_players.size()):_clear_slot(i)
	set_process(false)
	_round_duck=1.0

func set_music_volume_linear(value:float) -> void:
	_music_linear=clampf(value,0.0,1.0)
	if _music_linear<=0.0:
		_stop_music()
		return
	for i in range(_players.size()):
		if _players[i].playing:_players[i].volume_db=linear_to_db(maxf(float(_slots[i]["gain"])*_music_linear*_round_duck,0.0001))
	_apply_stage()

## Native persistence belongs to the project-local userdata directory, even
## when launched directly instead of through Play.cmd. Web uses Godot's user://
## browser storage (persisted by the browser when supported).
func audio_settings_path()->String:
	if OS.has_feature("web"):return "user://"+SETTINGS_FILENAME
	var test_path:String=OS.get_environment("HS_QA_AUDIO_SETTINGS_PATH")
	if not test_path.is_empty():return test_path
	return ProjectSettings.globalize_path("res://userdata/settings/"+SETTINGS_FILENAME)

func _load_audio_settings()->void:
	var config:=ConfigFile.new()
	var err:=config.load(audio_settings_path())
	if err!=OK:
		if err!=ERR_FILE_NOT_FOUND:push_warning("Audio settings could not be read; using defaults.")
		return
	var music:Variant=config.get_value("audio","music_enabled",true)
	var effects:Variant=config.get_value("audio","sfx_enabled",true)
	_music_enabled=music if music is bool else true
	_sfx_enabled=effects if effects is bool else true
	var guidance:Variant=config.get_value("gameplay","beginner_guidance",true)
	_beginner_guidance_enabled=guidance if guidance is bool else true

func _save_audio_settings()->void:
	var path:String=audio_settings_path()
	var parent:String=ProjectSettings.globalize_path(path.get_base_dir())
	if not DirAccess.dir_exists_absolute(parent):
		var folder_error:=DirAccess.make_dir_recursive_absolute(parent)
		if folder_error!=OK:
			push_warning("Audio settings folder could not be created.")
			return
	var config:=ConfigFile.new()
	config.set_value("audio","music_enabled",_music_enabled)
	config.set_value("audio","sfx_enabled",_sfx_enabled)
	config.set_value("gameplay","beginner_guidance",_beginner_guidance_enabled)
	if config.save(path)!=OK:push_warning("Audio settings could not be saved.")

func is_beginner_guidance_enabled()->bool:return _beginner_guidance_enabled

func set_beginner_guidance_enabled(enabled:bool)->void:
	if enabled==_beginner_guidance_enabled:return
	_beginner_guidance_enabled=enabled
	_save_audio_settings()

func is_music_enabled()->bool:return _music_enabled
func is_sfx_enabled()->bool:return _sfx_enabled

func set_music_enabled(enabled:bool)->void:
	if enabled==_music_enabled:return
	_music_enabled=enabled
	if enabled:_apply_stage()
	else:_stop_music()
	_save_audio_settings()
	audio_settings_changed.emit(_music_enabled,_sfx_enabled)

func set_sfx_enabled(enabled:bool)->void:
	if enabled==_sfx_enabled:return
	_sfx_enabled=enabled
	if is_instance_valid(_sfx):_sfx.set_muted(_muted or not enabled)
	# Stopping a result stinger releases music ducking without interrupting
	# the current music voice. No muted effects can be queued or replayed.
	if not enabled and active_music_count()>0:set_process(true)
	_save_audio_settings()
	audio_settings_changed.emit(_music_enabled,_sfx_enabled)

func get_music_volume_linear() -> float:return _music_linear
func current_stage() -> String:return _stage
func current_track() -> String:return _selected_track
func is_audio_unlocked() -> bool:return _unlocked

func active_music_count() -> int:
	var n:=0
	for p in _players:
		if p.playing:n+=1
	return n

func playback_position() -> float:
	for i in range(_players.size()):
		if _players[i].playing and str(_slots[i]["track"])==_selected_track:return _players[i].get_playback_position()
	return 0.0

func get_sfx_manager():return _sfx
func preload_all() -> bool:return is_instance_valid(_sfx) and _sfx.preload_all()
func available_events() -> Array[String]:return Sfx.EVENTS.duplicate()
func active_voice_count() -> int:return _sfx.active_voice_count() if is_instance_valid(_sfx) else 0
func is_muted() -> bool:return _muted
func get_volume_linear() -> float:return _sfx.get_volume_linear() if is_instance_valid(_sfx) else 0.0
func set_volume_linear(value:float) -> void:
	if is_instance_valid(_sfx):_sfx.set_volume_linear(value)
func set_muted(value:bool) -> void:
	# Legacy transient all-audio mute; must not overwrite the two saved switches.
	_muted=value
	if is_instance_valid(_sfx):_sfx.set_muted(value or not _sfx_enabled)
	if _muted:_stop_music()
	else:_apply_stage()

func play_event(event_name:String) -> bool:
	if not _unlocked or _muted or not _sfx_enabled or not is_instance_valid(_sfx):return false
	var accepted:bool=_sfx.play_event(event_name)
	if accepted and Sfx.ROUND_STINGERS.has(event_name):set_process(true)
	return accepted

## Explicit application shutdown; resetting stage prevents a stale unlock/retry re-start.
func stop_all() -> void:
	_stop_music()
	if is_instance_valid(_sfx):_sfx.stop_all()
	_stage=""
	_selected_track=""

func _notification(what:int) -> void:
	if what==NOTIFICATION_WM_CLOSE_REQUEST:stop_all()

func _exit_tree() -> void:
	stop_all()
	if _has_played_audio and not OS.has_feature("web"):
		# The mixer runs on a native worker. Even a forced SceneTree.quit or
		# WM_CLOSE_REQUEST must let it consume pending stop / release requests.
		# Without this bounded drain Godot can report AudioStreamPlaybackWAV
		# references at exit when a loop was playing; Web has no such wait.
		OS.delay_msec(NATIVE_MIX_DRAIN_MS)
