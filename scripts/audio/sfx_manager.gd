extends Node
## Independent original short SFX layer. All volume/voice limits stay local.
signal effect_started(event_name: String)
const ROOT := "res://assets/audio/sfx/"
const EVENTS: Array[String] = ["click","buy","refresh","level_up","serve","eat","vote","damage","victory","rank","merge","enhance","spice_equip","guest_lock","sold_out","spirit_hit","countdown","round_win","round_loss"]
const MAX_VOICES := 7
const ROUND_STINGERS:Array[String] = ["round_win","round_loss"]
const COOLDOWN_MS := {"click":45,"buy":70,"refresh":85,"level_up":120,"serve":800,"eat":70,"vote":65,"damage":110,"victory":700,"rank":350,"merge":100,"enhance":180,"spice_equip":100,"guest_lock":125,"sold_out":130,"spirit_hit":160,"countdown":450,"round_win":800,"round_loss":800}
const IMPORTANT: Array[String] = ["serve","enhance","countdown","round_win","round_loss","victory"]

var _streams: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
var _last_ms: Dictionary = {}
var _warned_missing: Dictionary = {}
var _muted := false
var _volume_linear := 0.65

func preload_all() -> bool:
	var complete:=true
	for event in EVENTS:
		if _load(event)==null:complete=false
	return complete

func _load(event_name: String) -> AudioStream:
	if _streams.has(event_name):return _streams[event_name]
	var path:=ROOT+event_name+".wav"
	if not ResourceLoader.exists(path):
		if not _warned_missing.has(event_name):
			push_warning("Missing independent SFX asset "+path)
			_warned_missing[event_name]=true
		return null
	var stream:=load(path) as AudioStream
	if stream==null:return null
	_streams[event_name]=stream
	return stream

func active_voice_count() -> int:return _voices.size()
func has_active_round_stinger() -> bool:
	for voice in _voices:
		if is_instance_valid(voice) and voice.playing and ROUND_STINGERS.has(str(voice.get_meta("sfx_id",""))):return true
	return false
func available_events() -> Array[String]:return EVENTS.duplicate()
func is_muted() -> bool:return _muted
func get_volume_linear() -> float:return _volume_linear

func set_muted(value: bool) -> void:
	_muted=value
	if _muted:stop_all()

func set_volume_linear(value: float) -> void:
	_volume_linear=clampf(value,0.0,1.0)
	if _volume_linear<=0.0:
		stop_all()
		return
	_rebalance_voices()

func _rebalance_voices() -> void:
	# Limit mix accumulation without touching Master bus or system volume.
	var db:=linear_to_db(maxf(_volume_linear/sqrt(maxf(1.0,float(_voices.size()))),0.001))
	for voice in _voices:
		if is_instance_valid(voice):voice.volume_db=db

func _finish_voice(voice: AudioStreamPlayer) -> void:
	_voices.erase(voice)
	if is_instance_valid(voice):
		voice.stop()
		voice.stream=null
		voice.queue_free()
	_rebalance_voices()

func stop_all() -> void:
	for voice in _voices.duplicate():
		_finish_voice(voice)
	_voices.clear()
	_last_ms.clear()

## Play only on successful UI/business events. Cosmetic rate/voice limiting never affects gameplay.
## A timer/serve/result cue may displace an older nonessential voice, never exceed the cap.
func play_event(event_name: String) -> bool:
	if not is_inside_tree() or _muted or _volume_linear <= 0.0 or not EVENTS.has(event_name):return false
	var now:=Time.get_ticks_msec()
	if _last_ms.has(event_name) and now-int(_last_ms[event_name])<int(COOLDOWN_MS.get(event_name,50)):return false
	var stream:=_load(event_name)
	if stream==null:return false
	# At high watch/test speeds a later real settlement may arrive before the
	# old five-second score ends. Do not layer opposing musical result cues.
	if ROUND_STINGERS.has(event_name):
		for old_voice in _voices.duplicate():
			if is_instance_valid(old_voice) and ROUND_STINGERS.has(str(old_voice.get_meta("sfx_id",""))):_finish_voice(old_voice)
	if _voices.size()>=MAX_VOICES:
		if not IMPORTANT.has(event_name):return false
		var victim:AudioStreamPlayer=null
		for v in _voices:
			if is_instance_valid(v) and not IMPORTANT.has(str(v.get_meta("sfx_id",""))):
				victim=v
				break
		if victim==null:return false
		_finish_voice(victim)
	var voice:=AudioStreamPlayer.new()
	voice.name="Sfx_"+event_name
	voice.set_meta("sfx_id",event_name)
	voice.stream=stream
	voice.volume_db=linear_to_db(maxf(_volume_linear,0.001))
	add_child(voice)
	_voices.append(voice)
	_rebalance_voices()
	_last_ms[event_name]=now
	voice.finished.connect(func():_finish_voice(voice))
	voice.play()
	effect_started.emit(event_name)
	return true

func _exit_tree() -> void:stop_all()

