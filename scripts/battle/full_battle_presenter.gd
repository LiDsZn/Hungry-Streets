extends Control
## Replay-only presenter for ServiceSimulator timeline. Never chooses a dish, changes stock,
## awards votes, mutates MatchState, or derives a different battle result.
signal battle_event(event: Dictionary)
signal tick_changed(tick: int)
signal playback_finished(result: Dictionary)
signal playback_failed(reason: String)

const SPECIES := {
	"moon_rabbit":{"atlas":"rabbit","height":96.0,"preference":"甜品吸引力+1"},
	"spring_spirit":{"atlas":"spring_spirit","height":92.0,"preference":"酸味菜吸引力+1"},
	"ember_finch":{"atlas":"ember_finch","height":89.0,"preference":"不吃【酸味】菜品"},
	"stone_ape":{"atlas":"stone_ape","height":119.0,"preference":"不吃【甜品】"},
	"moss_spirit":{"atlas":"moss_spirit","height":95.0,"preference":"除甜品外，菜品吸引力+1"},
	"sand_otter":{"atlas":"sand_otter","height":100.0,"preference":"没有【酸味】的菜品吸引力+1"}
}
## Projection of the 23 service path steps onto the original free-standing S street.
## All 8 columns share exactly the same path anchors; front 0-7, rear 8-15.
const ROAD_SCREEN: Array[Vector2] = [
	Vector2(105,482),Vector2(140,479),Vector2(325,584),Vector2(363,597),
	Vector2(402,606),Vector2(440,607),Vector2(512,594),Vector2(584,571),
	Vector2(639,543),Vector2(695,502),Vector2(750,462),Vector2(813,417),
	Vector2(876,370),Vector2(925,346),Vector2(973,327),Vector2(1022,314),
	Vector2(1106,302),Vector2(1190,305),Vector2(1231,315),Vector2(1273,328),
	Vector2(1314,345),Vector2(1472,442),Vector2(1567,455)
]
# Shared station design coordinates: MatchRoom uses these exact arrays for
# placement, visual art, hit regions and the live service presenter. Only the
# projection spacing differs; all logical slot indices/board rules remain fixed.
const DEFAULT_A: Array[Vector2] = [
	Vector2(350,432),Vector2(470,456),Vector2(584,390),Vector2(750,286),
	Vector2(855,222),Vector2(1060,164),Vector2(1200,163),Vector2(1370,208),
	Vector2(350,324),Vector2(470,348),Vector2(584,282),Vector2(750,178),
	Vector2(855,119),Vector2(1060,56),Vector2(1200,56),Vector2(1370,105)
]
const DEFAULT_B: Array[Vector2] = [
	Vector2(325,750),Vector2(440,765),Vector2(584,753),Vector2(750,679),
	Vector2(876,601),Vector2(1038,505),Vector2(1190,482),Vector2(1314,534),
	Vector2(325,867),Vector2(440,857),Vector2(584,834),Vector2(750,775),
	Vector2(876,707),Vector2(1038,612),Vector2(1190,589),Vector2(1314,635)
]
const LOWER_CHEF_AREA := Rect2(1134,645,138,153)
const UPPER_CHEF_AREA := Rect2(285,82,132,152)

# Original stone edges, digitized in the board's 1672x941 design space.
# Ground drop acceptance follows terrain independently of the station centers.
const LOWER_BANK_EDGE:Array[Vector2]=[
	Vector2(0,533),Vector2(105,545),Vector2(200,620),Vector2(325,687),
	Vector2(440,698),Vector2(584,669),Vector2(750,590),Vector2(876,492),
	Vector2(1022,416),Vector2(1190,398),Vector2(1314,434),Vector2(1472,515),
	Vector2(1567,540),Vector2(1671,537)
]
static func lower_bank_edge_y(x:float)->float:
	for i:int in range(1,LOWER_BANK_EDGE.size()):
		var a:Vector2=LOWER_BANK_EDGE[i-1]
		var b:Vector2=LOWER_BANK_EDGE[i]
		if x<=b.x:return lerpf(a.y,b.y,clampf((x-a.x)/(b.x-a.x),0.0,1.0))
	return LOWER_BANK_EDGE.back().y

# Display scale only; simulator positions, station selection and tick data
# intentionally never use this value.
const GUEST_DISPLAY_SCALE := 1.12
const TICK_SECONDS := 0.5
const EAT_SECONDS := 0.50
const WALK_FPS := 9.0
const EAT_FPS := 8.0
const EXIT_SECONDS := 0.55
const BoardRules = preload("res://scripts/gameplay/board_rules.gd")
const BROWSE = preload("res://scripts/gameplay/service_simulator.gd").BROWSE
const SpiritVisuals = preload("res://scripts/battle/spirit_visuals.gd")
const GuestAppearance = preload("res://scripts/battle/guest_appearance.gd")
const EXPRESSION_FRAMES := {"smell":0,"surprise":1,"happy":2,"satisfied":3}

## Test-only playback acceleration. Logical ticks and simulator event payloads are untouched.
var time_scale: float = 1.0
var chef_source_resolver:Callable
var hud_obstacles_resolver:Callable
var _frames_by_species: Dictionary = {}
var _guests: Dictionary = {} # active hit target + sprite state by guest instance id
var _guest_appearance_by_id:Dictionary={} # deterministic visual-only choices from timeline enters
var _guest_material_cache:Dictionary={}
var _retiring: Array[AnimatedSprite2D] = []
var _tweens: Array[Tween] = []
var _events_by_tick: Dictionary = {}
var _result: Dictionary = {}
var _positions: Array = [DEFAULT_A,DEFAULT_B]
var _rotate_view:bool=false
var _playing := false
var _reconstructing := false
var _generation := 0
var _current_tick := -1
var _end_tick := 0
var _last_retire_tick := -100
var _preview_art:Dictionary={}
var _compare_nodes:Array[Control]=[]
var _spirit_flights:Array[Dictionary]=[]
var _dish_locations:Dictionary={}
var _expression_missing:Dictionary={}
var _skill_pulses:Array[Dictionary]=[]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS

func _add_animation(frames: SpriteFrames, name: StringName, path: String, fps: float, loop: bool) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var tex: Texture2D = load(path) as Texture2D
	if tex == null or tex.get_width() < 4:
		return false
	frames.add_animation(name)
	frames.set_animation_loop(name,loop)
	frames.set_animation_speed(name,fps)
	for i in range(4):
		var x0 := roundi(float(tex.get_width())*i/4.0)
		var x1 := roundi(float(tex.get_width())*(i+1)/4.0)
		var frame := AtlasTexture.new()
		frame.atlas = tex
		frame.region = Rect2(x0,0,x1-x0,tex.get_height())
		frame.filter_clip = true
		frames.add_frame(name,frame)
	return true

func ready_for_service(species: String = "") -> bool:
	if species.is_empty():
		for id in SPECIES.keys():
			if not ready_for_service(String(id)):
				return false
		return true
	if not SPECIES.has(species):
		return false
	if _frames_by_species.has(species):
		return true
	var base := "res://assets/animations/"+String(SPECIES[species]["atlas"])
	if not ResourceLoader.exists(base+"_walk.png") or not ResourceLoader.exists(base+"_eat.png"):
		var fallback:String={"moss_spirit":"spring_spirit","sand_otter":"stone_ape"}.get(species,"")
		if fallback.is_empty():return false
		base="res://assets/animations/"+fallback
		_preview_art[species]=true # Explicit existing-art temporary silhouette only until new atlas is imported.
		push_warning("Guest atlas placeholder for "+species)
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	if not _add_animation(frames,&"walk",base+"_walk.png",WALK_FPS,true):
		return false
	if not _add_animation(frames,&"eat",base+"_eat.png",EAT_FPS,false):
		return false
	var expression_path:String="res://assets/spirits/guest_"+String(SPECIES[species]["atlas"])+"_expression_atlas.png"
	if not _add_animation(frames,&"expression",expression_path,8.0,false):_expression_missing[species]=true
	_frames_by_species[species]=frames
	return true

func is_playing() -> bool:
	return _playing

func is_reconstructing() -> bool:
	return _reconstructing

func get_current_tick() -> int:
	return _current_tick

func _seconds(value: float) -> float:
	return maxf(0.005,value*maxf(time_scale,0.01))

func _wait(seconds: float) -> void:
	await get_tree().create_timer(_seconds(seconds),true).timeout

func _new_tween() -> Tween:
	var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tweens.append(tween)
	return tween

func _side_index(side: String) -> int:
	return 0 if side == "A" else 1

func _display_direction(direction:String) -> String:
	return ("R" if direction=="L" else "L") if _rotate_view else direction

func _road_screen_point(world_index:int) -> Vector2:
	var index:int=clampi(world_index,0,ROAD_SCREEN.size()-1)
	return ROAD_SCREEN[ROAD_SCREEN.size()-1-index if _rotate_view else index]

func _road_point(index: int, guest: Dictionary) -> Vector2:
	# Tiny visual lane spacing for crossing sprites only. Logical event cells remain unchanged.
	var lane := -10.0 if _display_direction(guest["direction"])=="R" else 10.0
	return _road_screen_point(index)+Vector2(0,lane)

func _serving_point(side: String, slot: int) -> Vector2:
	var table: Vector2 = _positions[_side_index(side)][clampi(slot,0,BoardRules.SLOT_COUNT-1)]
	var road: Vector2 = _road_screen_point(BROWSE[posmod(slot,BoardRules.COLUMNS)])
	return table+Vector2(-35.0,30.0 if table.y<road.y else -30.0)

func _pose(g: Dictionary, name: StringName, restart: bool = false) -> void:
	var sprite: AnimatedSprite2D = g["sprite"]
	if not is_instance_valid(sprite):
		return
	if name==&"walk" and float(g.get("reaction_remaining",0.0))>0.0:return
	if name==&"eat":
		g["reaction_remaining"]=0.0
		g["reaction"]=""
	if restart or sprite.animation!=name or not sprite.is_playing():
		var frame: Texture2D = sprite.sprite_frames.get_frame_texture(name,0)
		var size_px := frame.get_size()
		sprite.scale=Vector2.ONE*(float(g["height"])/size_px.y)
		sprite.offset=Vector2(0,-size_px.y*0.439)
		sprite.play(name,1.0/maxf(time_scale,0.01))
		if restart:
			sprite.set_frame_and_progress(0,0.0)

func _face_motion(g: Dictionary, point: Vector2) -> void:
	var sprite: AnimatedSprite2D = g["sprite"]
	var dx:=point.x-sprite.position.x
	if absf(dx)>1.0:
		sprite.flip_h=dx<0.0

func _spawn(e: Dictionary, instant: bool) -> void:
	var id:=int(e["guest_id"])
	if _guests.has(id):return
	var species:=String(e["species"])
	var sprite:=AnimatedSprite2D.new()
	sprite.name="Guest_%s_%d"%[species,id]
	sprite.sprite_frames=_frames_by_species[species]
	var appearance:int=int(_guest_appearance_by_id.get(id,posmod(id,GuestAppearance.VARIANT_COUNT)))
	var material_key:String=species+":"+str(appearance)
	if not _guest_material_cache.has(material_key):
		_guest_material_cache[material_key]=GuestAppearance.material_for(species,appearance)
	sprite.material=_guest_material_cache[material_key]
	sprite.set_meta("appearance_variant",appearance)
	sprite.set_meta("appearance_name",GuestAppearance.palette_name(species,appearance))
	var g:Dictionary={
		"guest_id":id,"species":species,"name":String(e.get("name",species)),
		"preference":String(SPECIES[species]["preference"]),
		"preferred":String(e.get("preferred","")),"forbidden":String(e.get("forbidden","")),
		"max_consumptions":int(e.get("max_consumptions",1)),
		"consumption_count":int(e.get("consumption_count",0)),"buffs":e.get("buffs",{}).duplicate(true),
		"direction":String(e.get("direction","L")),"road_index":int(e["road_index"]),
		"height":float(SPECIES[species]["height"])*GUEST_DISPLAY_SCALE,"sprite":sprite,
		"requirement":int(e.get("requirement",e.get("initial_requirement",1))),
		"initial_requirement":int(e.get("initial_requirement",1)),"compare_scores":{},"compare_forbidden":{},"desire_progress":0.0,"lock_tick":-1,
		"stage":"browsing","target_side":"","target_slot":-1,"ate_this_tick":false,
		"fallback_art":bool(_preview_art.get(species,false)),
		"visual_buffs":{},"recommendations":{},"scoped_bonuses":{},"last_compare_column":-1 if String(e.get("direction","L"))=="L" else BoardRules.COLUMNS,"reaction":"","reaction_remaining":0.0,"reaction_total":0.0,"reaction_tick":-1, "entry_joy_pending":not instant
	}
	_guests[id]=g
	add_child(sprite)
	g["badge"]=_make_desire_badge()
	g["orbit"]=SpiritVisuals.mount_guest(sprite,float(g.height),id)
	g["visual_buffs"]=g["buffs"].duplicate(true)
	g.orbit.set_states(g.visual_buffs)
	_add_preference(g)
	sprite.position=_road_point(int(g["road_index"]),g)
	sprite.flip_h=_display_direction(g["direction"])=="R"
	_pose(g,&"walk",true)
	_update_badge(g)
	if instant:
		sprite.set_frame_and_progress(0,0.0)

func _retire(id: int, instant: bool) -> void:
	if not _guests.has(id):return
	var g:Dictionary=_guests[id]
	var sprite: AnimatedSprite2D=g["sprite"]
	_guests.erase(id) # no hover hit target once logical guest has left
	if is_instance_valid(g.get("orbit")):g.orbit.clear_spirits()
	_cancel_guest_flights(id)
	if is_instance_valid(g.get("badge")):g.badge.queue_free()
	_clear_lock_feedback(g)
	if not is_instance_valid(sprite):return
	if instant:
		sprite.queue_free()
		return
	_retiring.append(sprite)
	_last_retire_tick=_current_tick
	var tween:=_new_tween()
	if bool(g.get("ate_this_tick",false)):
		# Allow full take/bite/satisfied sequence to finish without holding other guests.
		tween.tween_interval(_seconds(0.16))
		tween.tween_property(sprite,"modulate:a",0.0,_seconds(0.18))
	else:
		var nearest_left:=sprite.position.x<836.0
		var exit_point:=Vector2(-100,sprite.position.y) if nearest_left else Vector2(1772,sprite.position.y)
		_pose(g,&"walk")
		_face_motion(g,exit_point)
		tween.set_parallel(true)
		tween.tween_property(sprite,"position",exit_point,_seconds(EXIT_SECONDS))
		tween.tween_property(sprite,"modulate:a",0.0,_seconds(EXIT_SECONDS))
		tween.set_parallel(false)
	tween.tween_callback(func():
		_retiring.erase(sprite)
		if is_instance_valid(sprite):sprite.queue_free())

func _guest_payload(g: Dictionary) -> Dictionary:
	return {
		"id":int(g["guest_id"]),"guest_id":int(g["guest_id"]),"species":String(g["species"]),
		"name":String(g["name"]),"preference":String(g["preference"]),
		"preferred":String(g["preferred"]),"forbidden":String(g["forbidden"]),
		"max_consumptions":int(g["max_consumptions"]),"consumption_count":int(g["consumption_count"]),
		"remaining_consumptions":maxi(0,int(g["max_consumptions"])-int(g["consumption_count"])),
		"buffs":g["buffs"].duplicate(true),"recommendations":_visible_guest_effects(g,"recommendations"),"scoped_bonuses":_visible_guest_effects(g,"scoped_bonuses"),"direction":String(g["direction"]),"display_direction":_display_direction(g["direction"]),
		"requirement":int(g.get("requirement",1)),"initial_requirement":int(g.get("initial_requirement",1)),
		"compare_scores":g.get("compare_scores",{}).duplicate(true),"fallback_art":bool(g.get("fallback_art",false)),
		"road_index":int(g["road_index"]),"stage":String(g["stage"]),
		"target_side":String(g["target_side"]),"target_slot":int(g["target_slot"])
	}

func _guest_body_rect(id:int)->Rect2:
	if not _guests.has(id):return Rect2()
	var g:Dictionary=_guests[id]
	var sprite:AnimatedSprite2D=g.sprite
	if not is_instance_valid(sprite):return Rect2()
	var height:float=float(g.height)
	var half_width:float=height*(0.43 if g.species=="stone_ape" else 0.34)
	return Rect2(sprite.position-Vector2(half_width,height*0.94),Vector2(half_width*2.0,height*0.96))

func _guest_badge_rect(id:int)->Rect2:
	if not _guests.has(id):return Rect2()
	var badge:Control=_guests[id].get("badge") as Control
	if not is_instance_valid(badge) or not badge.visible:return Rect2()
	return badge.get_meta("layout_rect",Rect2(badge.position,badge.size*badge.scale))

func get_guest_rect(id:int)->Rect2:
	var body:=_guest_body_rect(id)
	var badge:=_guest_badge_rect(id)
	return body.merge(badge) if badge.has_area() else body

func get_guest_info(id: int) -> Dictionary:
	return _guest_payload(_guests[id]) if _guests.has(id) else {}

func get_guest_targets() -> Array[Dictionary]:
	var targets:Array[Dictionary]=[]
	for id in _guests:
		var rect:=get_guest_rect(int(id))
		if rect.has_area():
			targets.append({"guest_id":int(id),"id":int(id),"rect":rect,"body_rect":_guest_body_rect(int(id)),"badge_rect":_guest_badge_rect(int(id)),"info":get_guest_info(int(id))})
	targets.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return a["rect"].end.y<b["rect"].end.y)
	return targets

func _sort_sprites() -> void:
	var live:Array[AnimatedSprite2D]=[]
	for g in _guests.values():
		if is_instance_valid(g["sprite"]):live.append(g["sprite"])
	for sprite in _retiring:
		if is_instance_valid(sprite):live.append(sprite)
	live.sort_custom(func(a:AnimatedSprite2D,b:AnimatedSprite2D)->bool:
		return a.position.y<b.position.y)
	for sprite in live:
		move_child(sprite,get_child_count()-1)

func _event(e: Dictionary, instant: bool) -> void:
	var kind:=String(e["type"])
	var id:=int(e.get("guest_id",-1))
	_update_dish_location(e)
	if not instant and kind in ["active","passive"]:_skill_pulse(e)
	if kind=="enter":
		_spawn(e,instant)
	elif _guests.has(id):
		var g:Dictionary=_guests[id]
		var sprite:AnimatedSprite2D=g["sprite"]
		match kind:
			"move":
				_clear_lock_feedback(g)
				g["road_index"]=int(e["road_index"])
				g["stage"]="browsing"
				g["desire_progress"]=0.0
				g["compare_forbidden"]={}
				g["target_side"]=""
				g["target_slot"]=-1
				if instant:sprite.position=_road_point(int(g["road_index"]),g)
				_pose(g,&"walk")
			"buff":
				var key:String=str(e.get("buff",""))
				var previous:int=int(g.buffs.get(key,0))
				g["buffs"]=e.get("buffs",g["buffs"]).duplicate(true)
				var current:int=int(g.buffs.get(key,0))
				if key in ["dessert","acid","plain"] and current>previous:
					if instant or not _launch_buff_flight(e,g,key):
						g.visual_buffs[key]=current
						g.orbit.set_states(g.visual_buffs)
					if not instant and g.stage!="locked":_react(g,"surprise",0.42)
			"recommend":
				_record_guest_effect(g,e,"recommendations",int(e.get("value",0)))
				if not instant:_launch_recommend(e,g)
			"scoped_bonus":
				_record_guest_effect(g,e,"scoped_bonuses",int(e.get("scoped_bonus",e.get("amount",0))))
				if not instant:_skill_pulse(e)
			"browse":
				g.compare_forbidden[str(e.get("side",""))]=bool(e.get("forbidden",e.get("restricted",false)))
				if e.has("requirement"):g["requirement"]=int(e.requirement)
				if not instant and bool(e.get("visible",false)) and bool(e.get("candidate",false)) and float(g.get("reaction_remaining",0.0))<=0.0:
					_react(g,"smell",0.18)
			"compare":
				g["last_compare_column"]=int(e.get("column",e.get("slot",g.last_compare_column)))
				g["requirement"]=int(e.get("requirement",g.requirement))
				g["compare_scores"]=e.get("scores",{}).duplicate(true)
				var score:int=maxi(int(g.compare_scores.get("A",-1)),int(g.compare_scores.get("B",-1)))
				g["desire_progress"]=clampf(float(score)/maxf(1.0,float(g.requirement)),0.0,1.0)
				if not instant:_show_compare(e,g)
			"reserve":
				g["target_side"]=String(e["side"])
				g["target_slot"]=int(e["slot"])
				g["stage"]="locked"
				g["desire_progress"]=1.0
				g["lock_tick"]=_current_tick
				g["requirement"]=int(e.get("requirement",g.requirement))
				if instant:sprite.position=_serving_point(String(e["side"]),int(e["slot"]))
				else:_lock_feedback(g)
			"consume":
				g["consumption_count"]=int(e["consumption_count"])
				g["stage"]="eating"
				g["ate_this_tick"]=true
				_clear_lock_feedback(g)
				sprite.position=_serving_point(String(e["side"]),int(e["slot"]))
				if not instant:_react(g,"satisfied",0.32)
			"leave":
				_retire(id,instant)
		if _guests.has(id):_update_badge(g)
	# UI only uses model payloads, emitted unmodified in exact simulator ordering.
	battle_event.emit(e.duplicate(true))

func _process_tick(tick: int, instant: bool) -> void:
	_current_tick=tick
	for g in _guests.values():
		g["ate_this_tick"]=false
	for e in _events_by_tick.get(tick,[]):
		_event(e,instant)
	_sort_sprites()
	_layout_guest_hud()
	tick_changed.emit(tick)

## Plan motion to next tick's exact logical destinations. The final return step visually
## reaches the table approach position, so the consume event doesn't invent a teleport.
func _next_destinations(next_tick: int) -> Dictionary:
	var dests:Dictionary={}
	for e in _events_by_tick.get(next_tick,[]):
		var id:=int(e.get("guest_id",-1))
		if not _guests.has(id):continue
		var g:Dictionary=_guests[id]
		if e["type"]=="move":dests[id]=_road_point(int(e["road_index"]),g)
	return dests

func _animate_interval(next_tick: int, _generation_value: int) -> float:
	var dests:=_next_destinations(next_tick)
	for id in _guests:
		var g:Dictionary=_guests[id]
		var sprite:AnimatedSprite2D=g.sprite
		if g.stage=="locked":
			var point:Vector2=_serving_point(String(g.target_side),int(g.target_slot))
			if _current_tick==int(g.lock_tick):
				# The reservation interval already belongs to this move. Hold the feet
				# for a visible reaction, then walk linearly to the real reserved dish.
				# The next logical tick (and the following bite tick) stay unchanged.
				var pause:float=0.18
				_face_motion(g,point)
				var approach:=_new_tween()
				approach.tween_method(_lock_pose_progress.bind(g),0.0,1.0,_seconds(pause))
				approach.tween_callback(_resume_locked_walk.bind(g))
				approach.tween_property(sprite,"position",point,_seconds(TICK_SECONDS-pause)).set_trans(Tween.TRANS_LINEAR)
			else:
				sprite.position=point
				# Pre-consumption bite visual: keep the real reservation cue until
				# the consume event, not simply until arrival at the table.
				_pose(g,&"eat",true) # real bite sequence finishes when consume emits next tick
		elif dests.has(id):
			var point:Vector2=dests[id]
			_pose(g,&"walk")
			_face_motion(g,point)
			var tween:=_new_tween().set_trans(Tween.TRANS_LINEAR)
			tween.tween_property(sprite,"position",point,_seconds(TICK_SECONDS))
	return TICK_SECONDS

func _run(start_tick: int, generation: int) -> void:
	# Seek prefix re-emits truth events for view-state reconstruction, not model mutation.
	_reconstructing = start_tick > 0
	for tick in range(start_tick):
		if generation!=_generation:return
		_process_tick(tick,true)
	if generation!=_generation:return
	_reconstructing = false
	for tick in range(start_tick,_end_tick+1):
		if generation!=_generation:return
		_process_tick(tick,false)
		if generation!=_generation:return
		if tick<_end_tick:
			var interval:=_animate_interval(tick+1,generation)
			await _wait(interval)
	# Last customer's eating/fade tail must finish before signaling the round is visually ready.
	# Waiting does not add simulator ticks or change result.
	if not _retiring.is_empty():
		await _wait(0.36)
	if generation!=_generation:return
	_playing=false
	playback_finished.emit(_result.duplicate(true))

## Rebuild an observed pair from tick 0 through start_tick, then animate remaining truth.
## A shared finish_at_tick keeps shorter observed pairs from ending the whole match early.
func start_timeline(result: Dictionary, positions_a = DEFAULT_A, positions_b = DEFAULT_B, start_tick: int=0, finish_at_tick: int=-1, rotate_view:bool=false) -> bool:
	stop()
	_rotate_view=rotate_view
	if not result.get("ok",true) or not result.has("events") or positions_a.size()!=BoardRules.SLOT_COUNT or positions_b.size()!=BoardRules.SLOT_COUNT:
		playback_failed.emit("Invalid service timeline or 16-slot coordinates")
		return false
	var by_tick:Dictionary={}
	var last_tick:=-1
	for e in result["events"]:
		var tick:=int(e.get("tick",-1))
		if tick<0 or tick<last_tick or not e.has("type"):
			playback_failed.emit("Invalid service event order")
			return false
		last_tick=tick
		if e["type"]=="enter" and not ready_for_service(String(e["species"])):
			playback_failed.emit("Missing animated atlas for "+String(e["species"]))
			return false
		if not by_tick.has(tick):by_tick[tick]=[]
		by_tick[tick].append(e.duplicate(true))
	_result=result.duplicate(true)
	_guest_appearance_by_id=GuestAppearance.allocate(result["events"])
	_dish_locations.clear()
	for side in ["A","B"]:
		var line:Array=result.get("initial_slots_"+str(side).to_lower(),[])
		for slot in range(line.size()):
			if not line[slot].is_empty():
				var k:int=int(line[slot].get("dish_key",_side_index(side)*BoardRules.SLOT_COUNT+slot))
				_dish_locations[k]={"side":side,"slot":slot,"available":true}
	_events_by_tick=by_tick
	_positions=[positions_a.duplicate(),positions_b.duplicate()]
	_end_tick=maxi(maxi(0,last_tick),maxi(int(result.get("duration_ticks",last_tick)),finish_at_tick))
	_playing=true
	_run(clampi(start_tick,0,_end_tick),_generation)
	return true

func stop() -> void:
	_generation+=1
	_playing=false
	_reconstructing=false
	for tween in _tweens:
		if tween.is_valid():tween.kill()
	_tweens.clear()
	for g in _guests.values():
		if is_instance_valid(g["sprite"]):g["sprite"].queue_free()
		if is_instance_valid(g.get("badge")):g.badge.queue_free()
		_clear_lock_feedback(g)
	_guests.clear()
	_guest_appearance_by_id.clear()
	for n:Control in _compare_nodes:
		if is_instance_valid(n):n.queue_free()
	_compare_nodes.clear()
	for sprite in _retiring:
		if is_instance_valid(sprite):sprite.queue_free()
	_retiring.clear()
	_clear_spirit_flights()
	for item in _skill_pulses:
		if is_instance_valid(item.get("node")):item.node.queue_free()
	_skill_pulses.clear()
	_dish_locations.clear()
	_events_by_tick.clear()
	_result.clear()
	_current_tick=-1
	_last_retire_tick=-100

func reset() -> void:
	stop()


func _small_label(parent:Control,caption:String,area:Rect2,px:int,tint:Color)->Label:
	var l:=Label.new()
	l.name="Value"
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	l.text=caption
	l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	# The native project can rely on its system fallback, but Web contains
	# an OTF Chinese font rather than font.ttf and has no system CJK fonts.
	for path:String in ["res://assets/ui/font.ttf","res://assets/ui/font.otf"]:
		if not ResourceLoader.exists(path):continue
		var bundled:FontFile=load(path) as FontFile
		if bundled==null:continue
		if ResourceLoader.exists("res://assets/ui/font_symbols.ttf"):
			var symbols:Font=load("res://assets/ui/font_symbols.ttf") as Font
			if symbols!=null and not bundled.fallbacks.has(symbols):
				var fallbacks:Array[Font]=bundled.fallbacks
				fallbacks.append(symbols)
				bundled.fallbacks=fallbacks
		if OS.has_feature("web"):bundled.allow_system_fallback=false
		l.add_theme_font_override("font",bundled)
		break
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",tint)
	l.add_theme_color_override("font_outline_color",Color(0.08,0.045,0.13,0.95))
	l.add_theme_constant_override("outline_size",5)
	parent.add_child(l)
	l.position=area.position
	l.size=area.size
	return l

func _make_desire_badge()->Control:
	var badge:=Control.new()
	badge.name="DesireBadge"
	badge.scale=Vector2.ONE*0.84
	badge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	badge.z_index=3
	badge.size=Vector2(44,42)
	add_child(badge,true)
	if ResourceLoader.exists("res://assets/vfx/desire_ring.png"):
		var ring:=TextureRect.new()
		ring.name="HeartRing"
		ring.texture=load("res://assets/vfx/desire_ring.png")
		ring.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		ring.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ring.mouse_filter=Control.MOUSE_FILTER_IGNORE
		badge.add_child(ring)
		ring.size=badge.size
		ring.modulate=Color(0.70,0.72,0.84,0.90)
		var clip:=Control.new()
		clip.name="ProgressClip"
		clip.clip_contents=true
		clip.mouse_filter=Control.MOUSE_FILTER_IGNORE
		badge.add_child(clip)
		var fill:=TextureRect.new()
		fill.name="ProgressRing"
		fill.texture=ring.texture
		fill.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		fill.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fill.mouse_filter=Control.MOUSE_FILTER_IGNORE
		fill.modulate=Color("#ffd16b")
		clip.add_child(fill)
		fill.size=badge.size
	else:
		_small_label(badge,"♥",Rect2(0,-2,44,43),34,Color("#e7a0b5")).name="HeartRing"
	if ResourceLoader.exists("res://assets/vfx/guest_locked.png"):
		var lock:=TextureRect.new()
		lock.name="HeartLocked"
		lock.texture=load("res://assets/vfx/guest_locked.png")
		lock.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		lock.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		lock.mouse_filter=Control.MOUSE_FILTER_IGNORE
		badge.add_child(lock)
		lock.size=badge.size
		lock.visible=false
	_small_label(badge,"1",Rect2(0,-1,44,43),19,Color.WHITE).name="Requirement"
	return badge

func _update_badge(g:Dictionary)->void:
	var badge:Control=g.get("badge") as Control
	var sprite:AnimatedSprite2D=g.get("sprite") as AnimatedSprite2D
	if not is_instance_valid(badge) or not is_instance_valid(sprite):return
	var desired:Vector2=sprite.position-Vector2(18,float(g.height)+34.0)
	badge.set_meta("preferred_position",desired)
	var label:Label=badge.get_node_or_null("Requirement") as Label
	var locked:bool=g.stage=="locked"
	if label!=null:
		label.text=str(g.get("requirement",1))
		label.position.x=25.0 if locked and badge.has_node("HeartLocked") else 0.0
	var ring:CanvasItem=badge.get_node_or_null("HeartRing") as CanvasItem
	var lock:CanvasItem=badge.get_node_or_null("HeartLocked") as CanvasItem
	if lock!=null:
		lock.visible=locked
		if ring!=null:ring.visible=not locked
	var clip:Control=badge.get_node_or_null("ProgressClip") as Control
	if clip!=null:
		clip.visible=not (locked and lock!=null)
		var ratio:float=clampf(float(g.get("desire_progress",0.0)),0.0,1.0)
		clip.position=Vector2(0,badge.size.y*(1.0-ratio))
		clip.size=Vector2(badge.size.x,badge.size.y*ratio)
		var fill:TextureRect=clip.get_node_or_null("ProgressRing") as TextureRect
		if fill!=null:fill.position=Vector2(0,-clip.position.y)
	badge.modulate=Color("#ffd87b") if locked else Color.WHITE
	var pref:TextureRect=badge.get_node_or_null("InitialPreference") as TextureRect
	if pref!=null:
		pref.position.x=68.0 if locked and lock!=null else 43.0
		pref.position.y=8.0
		pref.size=Vector2(30,30)
	var full_width:float=68.0 if locked and lock!=null else 44.0
	if pref!=null:full_width=maxf(full_width,pref.position.x+pref.size.x)
	var extent:=Vector2(full_width,44)*badge.scale
	badge.set_meta("layout_size",extent)
	badge.set_meta("guest_id",int(g.guest_id))
	# Initialize on the first event; subsequent per-frame layout handles the
	# actual nearby food, guests, badges and fixed HUD avoiding overlap.
	if not badge.has_meta("layout_rect"):
		badge.position=desired
		badge.set_meta("layout_rect",Rect2(desired,extent))
	badge.visible=g.stage!="eating"

func _process(delta:float)->void:
	for g in _guests.values():
		# A guest arriving from the left begins off-board. Save the real entry
		# reaction until the sprite is visible, without pausing any movement/ticks.
		if bool(g.get("entry_joy_pending",false)):
			var actor:AnimatedSprite2D=g.sprite
			if g.stage!="browsing" or float(g.get("reaction_remaining",0.0))>0.0:
				g.entry_joy_pending=false
			elif actor.position.x>=65.0 and actor.position.x<=1607.0:
				g.entry_joy_pending=false
				_react(g,"happy",0.22)
		_update_badge(g)
		_update_reaction(g,delta)
		_update_lock_feedback(g)
	_layout_guest_hud()
	_update_flights(delta)
	_update_skill_pulses(delta)

# Place compact badges and comparison hints without covering actual serving
# bars, HUD or other guests' faces/labels. All rects are world/design-space.
# Stable ordering plus a bounded set of candidates keeps this cheap on Web.
func _place_hud(preferred:Vector2,extent:Vector2,occupied:Array[Rect2])->Rect2:
	var dx:float=maxf(38.0,extent.x*0.76+6.0)
	var dy:float=extent.y+5.0
	var offsets:Array[Vector2]=[Vector2.ZERO,Vector2(-dx,0),Vector2(dx,0),Vector2(0,-dy),Vector2(-dx,-dy),Vector2(dx,-dy),Vector2(0,dy),Vector2(-dx,dy),Vector2(dx,dy),Vector2(0,-2*dy),Vector2(-dx,-2*dy),Vector2(dx,-2*dy),Vector2(-2*dx,0),Vector2(2*dx,0),Vector2(-2*dx,-dy),Vector2(2*dx,-dy),Vector2(-2*dx,dy),Vector2(2*dx,dy),Vector2(0,2*dy),Vector2(-dx,2*dy),Vector2(dx,2*dy),Vector2(0,-3*dy),Vector2(-2*dx,-2*dy),Vector2(2*dx,-2*dy)]
	var best:=Rect2(preferred,extent)
	var penalty:float=INF
	for offset:Vector2 in offsets:
		var point:=preferred+offset
		point.x=clampf(point.x,5.0,1667.0-extent.x)
		point.y=clampf(point.y,25.0,797.0-extent.y)
		var candidate:=Rect2(point,extent)
		var overlap:float=0.0
		for obstacle:Rect2 in occupied:
			if candidate.intersects(obstacle):overlap+=candidate.intersection(obstacle).get_area()
		if overlap<=0.001:return candidate
		if overlap<penalty:
			penalty=overlap
			best=candidate
	return best

# Refresh synchronously when the fixed HUD changes visibility (e.g. closing market).
func refresh_hud_layout()->void:
	_layout_guest_hud()

# Comparison panels belong to this guest, even when its other badge has
# shifted. In dense traffic an unavailable local position hides the hint
# rather than showing it above a different guest or off-screen.
func _place_guest_compare(body:Rect2,extent:Vector2,occupied:Array[Rect2])->Rect2:
	var bounds:=Rect2(5,40,1662,757)
	var world:=get_parent() as Control
	if is_instance_valid(world):
		var inverse:=world.get_transform().affine_inverse()
		var first:=inverse*Vector2(5,40)
		var last:=inverse*Vector2(1667,797)
		bounds=Rect2(first,last-first)
	var middle:=body.get_center()
	var first_y:float=middle.y-extent.y*0.5
	var first_x:float=middle.x-extent.x*0.5
	var candidates:Array[Vector2]=[]
	for offset:float in [0.0,-18.0,18.0,-36.0,36.0]:
		candidates.append(Vector2(body.end.x+5.0,first_y+offset))
		candidates.append(Vector2(body.position.x-extent.x-5.0,first_y+offset))
	for offset:float in [0.0,-26.0,26.0,-48.0,48.0]:
		candidates.append(Vector2(first_x+offset,body.position.y-extent.y-5.0))
		candidates.append(Vector2(first_x+offset,body.end.y+5.0))
	for point:Vector2 in candidates:
		var candidate:=Rect2(point,extent)
		if not bounds.encloses(candidate):continue
		var clear:bool=true
		for obstacle:Rect2 in occupied:
			if candidate.intersects(obstacle):
				clear=false
				break
		if clear:return candidate
	return Rect2()

func _layout_guest_hud()->void:
	if _guests.is_empty():return
	var occupied:Array[Rect2]=[]
	if hud_obstacles_resolver.is_valid():
		var actual:Variant=hud_obstacles_resolver.call()
		if actual is Array:
			for a:Rect2 in actual:occupied.append(a)
	else:occupied.append(Rect2(0,0,300,375))
	var ids:Array=_guests.keys()
	ids.sort()
	for id:int in ids:
		var body:=_guest_body_rect(id)
		if body.has_area():occupied.append(body.grow(1.0))
	# Reserve the small guest reaction icon before placing the larger desire
	# and comparison labels. This keeps the cue next to the actual character
	# rather than pushing it far away into a different customer's territory.
	# Both the cue and the later labels still avoid real dish/score geometry.
	# MatchRoom supplies the real BoardDishArt, level/portion and score
	# rectangles, including adjusted scale and camera transform. Only the
	# isolated presenter fixture falls back to its default board geometry.
	if not hud_obstacles_resolver.is_valid():
		for entry:Dictionary in _dish_locations.values():
			if not bool(entry.get("available",false)):continue
			var slot:int=int(entry.get("slot",-1))
			if slot<0 or slot>=BoardRules.SLOT_COUNT:continue
			var center:Vector2=_positions[_side_index(str(entry.side))][slot]
			occupied.append(Rect2(center-Vector2(55,34),Vector2(110,68)))
	for id:int in ids:
		var g:Dictionary=_guests[id]
		var icon:Label=g.get("lock_icon") as Label
		if not is_instance_valid(icon) or icon.is_queued_for_deletion() or g.stage!="locked":continue
		var preferred:Vector2=icon.get_meta("preferred_position",icon.position)
		var r:=_place_hud(preferred,icon.size,occupied)
		var mirror:Vector2=Vector2(2.0*g.sprite.position.x-preferred.x-icon.size.x,preferred.y)
		var other:=_place_hud(mirror,icon.size,occupied)
		# The closest collision-free result wins; the sign itself is the
		# association cue, not its position on a specific side of the head.
		var r_area:float=0.0
		var other_area:float=0.0
		for obstacle:Rect2 in occupied:
			r_area+=r.intersection(obstacle).get_area()
			other_area+=other.intersection(obstacle).get_area()
		if other_area<r_area or (is_equal_approx(other_area,r_area) and r.position.distance_to(preferred)>other.position.distance_to(mirror)+3.0):r=other
		icon.position=r.position
		icon.set_meta("layout_rect",r)
		occupied.append(r.grow(2.0))
	for id:int in ids:
		var g:Dictionary=_guests[id]
		var badge:Control=g.get("badge") as Control
		if not is_instance_valid(badge) or not badge.visible:continue
		var extent:Vector2=badge.get_meta("layout_size",badge.size*badge.scale)
		var desired:Vector2=badge.get_meta("preferred_position",badge.position)
		var r:=_place_hud(desired,extent,occupied)
		badge.position=r.position
		badge.set_meta("layout_rect",r)
		occupied.append(r.grow(3.0))
	for group:Control in _compare_nodes:
		if not is_instance_valid(group) or group.is_queued_for_deletion():continue
		var gid:int=int(group.get_meta("guest_id",-1))
		if not _guests.has(gid):
			group.hide()
			continue
		var r:=_place_guest_compare(_guest_body_rect(gid),group.size,occupied)
		group.visible=r.has_area()
		if not r.has_area():continue
		group.position=r.position
		group.set_meta("layout_rect",r)
		occupied.append(r.grow(3.0))
		for item:Control in group.get_children():
			if item.name.begins_with("ComparisonScore_"):item.set_meta("layout_rect",Rect2(r.position+item.position,item.size))

func _show_compare(event:Dictionary,g:Dictionary)->void:
	var col:int=int(event.get("slot",-1))
	if col<0 or col>=BoardRules.COLUMNS:return
	var scores:Dictionary=event.get("scores",{})
	var chosen:String=str(event.get("chosen_side",""))
	var need:int=int(event.get("requirement",g.requirement))
	var gid:int=int(g.guest_id)
	# Keep exactly one short-lived comparison per guest, beside that guest,
	# instead of two large boxes positioned over both opposing dishes.
	for old:Control in _compare_nodes.duplicate():
		if is_instance_valid(old) and int(old.get_meta("guest_id",-1))==gid:
			_compare_nodes.erase(old)
			old.hide()
			old.queue_free()
	var group:=Control.new()
	group.name="CompareHint"
	group.z_index=4
	group.mouse_filter=Control.MOUSE_FILTER_IGNORE
	group.set_meta("guest_id",gid)
	group.size=Vector2(0,38)
	add_child(group,true)
	_compare_nodes.append(group)
	var own_side:String="A" if _rotate_view else "B"
	var other_side:String="B" if _rotate_view else "A"
	var cursor_x:float=0.0
	var separator_x:float=0.0
	for side:String in [own_side,other_side]:
		var own:bool=side==own_side
		var loc_x:float=cursor_x
		var score:int=int(scores.get(side,-1))
		if score<0:
			if bool(g.get("compare_forbidden",{}).get(side,false)):
				var forbidden:String=str(g.get("forbidden",""))
				var img:String={"dessert":"guest_no_dessert","acid":"guest_no_acid"}.get(forbidden,"")
				if not img.is_empty() and ResourceLoader.exists("res://assets/vfx/"+img+".png"):
					var token:=TextureRect.new()
					token.name="ForbiddenComparison"
					token.texture=load("res://assets/vfx/"+img+".png")
					token.mouse_filter=Control.MOUSE_FILTER_IGNORE
					token.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
					token.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					group.add_child(token)
					token.size=Vector2(28,28)
					token.position=Vector2(loc_x+18,3)
					_small_label(group,"己" if own else "敌",Rect2(loc_x,0,18,32),12,Color("#b7f3c6") if own else Color("#ffaaa5"))
					cursor_x+=54.0
			continue
		var gap:int=maxi(0,need-score)
		var color:Color=Color("#b7f3c6") if own else Color("#ffaaa5")
		var token:=Control.new()
		token.name="ComparisonScore_"+side
		token.mouse_filter=Control.MOUSE_FILTER_IGNORE
		group.add_child(token)
		token.position=Vector2(loc_x,0)
		var score_text:String="%s/%s"%[score,need]
		var token_width:float=maxf(68.0,24.0+float(score_text.length())*9.5)
		token.size=Vector2(token_width,38 if gap>0 else 28)
		if cursor_x==0.0:separator_x=token_width
		cursor_x+=token_width+6.0
		token.set_meta("effective",score)
		token.set_meta("requirement",need)
		token.set_meta("gap",gap)
		var back:=Panel.new()
		back.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var style:=StyleBoxFlat.new()
		style.bg_color=Color(0.09,0.065,0.15,0.84)
		style.border_color=Color("#ffdf90") if side==chosen else Color(0.75,0.72,0.84,0.30)
		style.set_corner_radius_all(6)
		style.set_border_width_all(1)
		back.add_theme_stylebox_override("panel",style)
		token.add_child(back)
		back.size=token.size
		_small_label(token,"己" if own else "敌",Rect2(2,0,18,25),12,color).name="SideLabel"
		_small_label(token,score_text,Rect2(20,0,token_width-22.0,25),16,color).name="EffectiveAndRequirement"
		if gap>0:_small_label(token,"差%s"%gap,Rect2(0,21,token_width,17),13,Color("#c9c2d1")).name="Shortfall"
	group.size.x=maxf(0.0,cursor_x-6.0)
	if str(event.get("decision",""))=="tie":
		_small_label(group,"=",Rect2(separator_x-3,1,12,24),14,Color("#ffdb71"))
	if group.get_child_count()==0:
		_compare_nodes.erase(group)
		group.queue_free()
		return
	_layout_guest_hud()
	var tween:=_new_tween()
	tween.tween_interval(_seconds(0.34))
	tween.tween_property(group,"modulate:a",0.0,_seconds(0.19))
	tween.tween_callback(func():
		_compare_nodes.erase(group)
		if is_instance_valid(group):group.queue_free())

# Three species-dependent acting beats, in addition to each species' own
# professional expression and walk atlases. Never move the model or its clock.
func _lock_style(species:String)->String:
	if species in ["moon_rabbit","ember_finch"]:return "hop"
	if species in ["stone_ape","sand_otter"]:return "sniff"
	return "float"

func _lock_feedback(g:Dictionary)->void:
	# Reservation is simulator truth, never a predicted winner.
	_clear_lock_feedback(g)
	g["entry_joy_pending"]=false
	g["reaction_remaining"]=0.0
	g["reaction"]=""
	g["lock_style"]=_lock_style(str(g.species))
	var actor:AnimatedSprite2D=g.sprite
	_face_motion(g,_serving_point(str(g.target_side),int(g.target_slot)))
	_lock_pose_progress(0.0,g)
	var line:=Line2D.new()
	line.name="AttractionTrail"
	line.width=2.6
	line.antialiased=true
	line.z_index=1
	line.begin_cap_mode=Line2D.LINE_CAP_ROUND
	line.end_cap_mode=Line2D.LINE_CAP_ROUND
	var gradient:=Gradient.new()
	gradient.colors=PackedColorArray([Color(1,0.90,0.65,0.20),Color(1,0.89,0.60,0.65),Color(1,0.91,0.68,0.24)])
	gradient.offsets=PackedFloat32Array([0.0,0.55,1.0])
	line.gradient=gradient
	add_child(line)
	g["lock_line"]=line
	var icon:=Label.new()
	icon.name="AttractionExclamation"
	icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
	icon.text="!"
	icon.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size",33)
	icon.add_theme_color_override("font_color",Color("#ffe3a0"))
	icon.add_theme_color_override("font_outline_color",Color("#4b3228"))
	icon.add_theme_constant_override("outline_size",5)
	icon.size=Vector2(27,38)
	icon.z_index=5
	add_child(icon)
	g["lock_icon"]=icon
	_update_lock_feedback(g)

func _lock_pose_progress(t:float,g:Dictionary)->void:
	var sprite:AnimatedSprite2D=g.sprite
	if not is_instance_valid(sprite) or sprite.is_queued_for_deletion() or g.stage!="locked":return
	if not sprite.sprite_frames.has_animation(&"expression"):return
	var tex:Texture2D=sprite.sprite_frames.get_frame_texture(&"expression",0)
	var body:float=float(g.height)/float(tex.get_height())
	var base_offset:float=-float(tex.get_height())*0.432
	var direction:float=-1.0 if sprite.flip_h else 1.0
	var arc:float=sin(PI*t)
	match str(g.get("lock_style","hop")):
		"hop":
			# Rabbit and bird: a quick perk, then a tiny joyful bounce.
			_reaction_frame(g,1 if t<0.32 else 2)
			sprite.rotation=0.0
			sprite.scale=Vector2(body*(1.0-0.06*arc),body*(1.0+0.09*arc))
			sprite.offset=Vector2(0,base_offset-13.0*arc/body)
		"sniff":
			# Heavy-footed guests plant their feet and lean toward the aroma.
			_reaction_frame(g,0 if t<0.58 else 1)
			sprite.rotation=direction*0.11*arc
			sprite.scale=Vector2(body*(1.0+0.08*arc),body*(1.0-0.04*arc))
			sprite.offset=Vector2(3.0*direction*arc/body,base_offset)
		_:
			# Magic guests float back, tilt, then glide forward from the same cell.
			_reaction_frame(g,1 if t<0.48 else 0)
			sprite.rotation=-direction*0.13*sin(TAU*t)
			sprite.scale=Vector2.ONE*body
			sprite.offset=Vector2(-8.0*direction*arc/body,base_offset-7.0*arc/body)

func _resume_locked_walk(g:Dictionary)->void:
	var sprite:AnimatedSprite2D=g.sprite
	if not is_instance_valid(sprite) or sprite.is_queued_for_deletion() or g.stage!="locked":return
	sprite.rotation=0.0
	_pose(g,&"walk",true)

func _update_lock_feedback(g:Dictionary)->void:
	var line:Line2D=g.get("lock_line") as Line2D
	var icon:Label=g.get("lock_icon") as Label
	if not is_instance_valid(line) or line.is_queued_for_deletion():return
	var actor:AnimatedSprite2D=g.sprite
	var table:Vector2=_positions[_side_index(str(g.target_side))][int(g.target_slot)]
	var origin:Vector2=actor.position+Vector2(0,-float(g.height)*0.54)
	# The target is always the reserved dish, including when the guest has
	# arrived but the simulator has not yet recorded the sale. Arc farther
	# outside the guest silhouette as the distance closes, so the short
	# tether does not disappear behind the face or cut through it.
	var tangent:Vector2=(table-origin).normalized()
	if tangent.is_zero_approx():tangent=Vector2.UP
	var arc_size:float=lerpf(32.0,18.0,clampf(origin.distance_to(table)/105.0,0.0,1.0))
	var bend:Vector2=Vector2(-tangent.y,tangent.x)*arc_size
	var midpoint:Vector2=origin.lerp(table,0.52)+bend
	line.points=PackedVector2Array([origin+tangent*16.0+bend*0.55,midpoint,table-tangent*10.0])
	var arrived:bool=_current_tick>int(g.lock_tick)
	line.modulate.a=0.78 if arrived else 1.0
	if is_instance_valid(icon):
		var side:float=-1.0 if actor.flip_h else 1.0
		var preferred:Vector2=actor.position+Vector2(side*(float(g.height)*0.50+8.0)-13.0,-float(g.height)*0.82-10.0)
		icon.set_meta("preferred_position",preferred)
		icon.position=preferred
		icon.modulate.a=0.90 if arrived else 1.0

func _clear_lock_feedback(g:Dictionary)->void:
	for key:String in ["lock_line","lock_icon","lock_marker"]:
		var node:CanvasItem=g.get(key) as CanvasItem
		if is_instance_valid(node):
			node.hide()
			node.queue_free()
		g.erase(key)
	var actor:AnimatedSprite2D=g.get("sprite") as AnimatedSprite2D
	if is_instance_valid(actor):actor.rotation=0.0

func _add_preference(g:Dictionary)->void:
	var key:String=str(g.get("preferred",""))
	var forbidden:String=str(g.get("forbidden",""))
	var img:String={"dessert":"guest_dessert","acid":"guest_acid","savory":"guest_savory","plain":"guest_plain"}.get(key,"")
	if forbidden!="":img={"dessert":"guest_no_dessert","acid":"guest_no_acid"}.get(forbidden,"")
	var path:String="res://assets/vfx/"+img+".png"
	if img.is_empty() or not ResourceLoader.exists(path):return
	var p:=TextureRect.new()
	p.name="InitialPreference"
	p.texture=load(path)
	p.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	p.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p.mouse_filter=Control.MOUSE_FILTER_IGNORE
	g.badge.add_child(p)
	p.position=Vector2(45,8)
	p.size=Vector2(34,34)

func _reaction_frame(g:Dictionary,frame:int)->void:
	var sprite:AnimatedSprite2D=g.sprite
	if not is_instance_valid(sprite) or not sprite.sprite_frames.has_animation(&"expression"):return
	if sprite.animation!=&"expression":
		var tex:Texture2D=sprite.sprite_frames.get_frame_texture(&"expression",0)
		sprite.scale=Vector2.ONE*(float(g.height)/float(tex.get_height()))
		sprite.offset=Vector2(0,-float(tex.get_height())*0.432)
		sprite.play(&"expression")
	sprite.pause()
	sprite.set_frame_and_progress(frame,0.0)

func _react(g:Dictionary,kind:String,seconds:float)->void:
	var sprite:AnimatedSprite2D=g.sprite
	if not is_instance_valid(sprite) or not sprite.sprite_frames.has_animation(&"expression"):return
	# A real browse cannot interrupt stronger actual received/consumed expressions.
	if kind=="smell" and float(g.get("reaction_remaining",0.0))>0.0:return
	g["reaction"]=kind
	g["reaction_tick"]=_current_tick
	g["reaction_total"]=_seconds(seconds)
	g["reaction_remaining"]=g.reaction_total
	_reaction_frame(g,int(EXPRESSION_FRAMES.get(kind,0)))

func _update_reaction(g:Dictionary,delta:float)->void:
	var remaining:float=float(g.get("reaction_remaining",0.0))
	if remaining<=0.0:return
	remaining=maxf(0.0,remaining-delta)
	g["reaction_remaining"]=remaining
	var kind:String=str(g.get("reaction",""))
	if kind in ["surprise","happy"] and remaining<float(g.reaction_total)*0.52:
		g["reaction"]="happy"
		_reaction_frame(g,2)
	if remaining<=0.0:
		g["reaction"]=""
		# Consumed guest can be leaving; never play a new bite that wasn't scheduled.
		if g.stage!="eating":_pose(g,&"walk",true)

func _visible_guest_effects(g:Dictionary,field:String)->Dictionary:
	var records:Dictionary=g.get(field,{}).duplicate(true)
	for key in records:
		var entry:Dictionary=records[key]
		var loc:Dictionary=_dish_locations.get(int(key),{"side":entry.side,"slot":entry.slot,"available":true})
		var slot:int=int(loc.slot)
		var col:int=posmod(slot,BoardRules.COLUMNS)
		var last_col:int=int(g.get("last_compare_column",-1))
		var future:bool=col>last_col if str(g.direction)=="L" else col<last_col
		entry["active"]=bool(loc.available) and future
		entry["side"]=loc.side
		entry["slot"]=slot
	return records

func _record_guest_effect(g:Dictionary,e:Dictionary,field:String,value:int)->void:
	var key:int=int(e.get("dish_key",-1))
	if key<0 or value<=0:return
	g[field][key]={"dish_key":key,"card_id":str(e.get("card_id","")),"side":str(e.get("side","")),"slot":int(e.get("slot",-1)),"value":value}

func _update_dish_location(e:Dictionary)->void:
	var kind:String=str(e.get("type",""))
	if kind not in ["promote","restore","sold_out"]:return
	var key:int=int(e.get("dish_key",-1))
	if key<0:return
	var side:String=str(e.get("side",""))
	var slot:int=int(e.get("slot_index",e.get("slot",-1)))
	_dish_locations[key]={"side":side,"slot":slot,"available":kind!="sold_out"}
	for g in _guests.values():
		for field in ["recommendations","scoped_bonuses"]:
			if g[field].has(key):
				g[field][key]["slot"]=slot
				g[field][key]["side"]=side

func _source_point(e:Dictionary,allow_legacy:bool)->Variant:
	var side:String=str(e.get("source_side",e.get("side","") if allow_legacy else ""))
	var slot:int=int(e.get("source_slot",e.get("slot",-1) if allow_legacy else -1))
	var kind:String=str(e.get("display_source_kind","dish"))
	if side not in ["A","B"]:return null
	if kind=="chef":
		if chef_source_resolver.is_valid():
			var point:Variant=chef_source_resolver.call(side)
			if point is Vector2:return point
		var positions:Array=_positions[_side_index(side)]
		var area:Rect2=LOWER_CHEF_AREA if positions[0].y>_road_screen_point(BROWSE[0]).y else UPPER_CHEF_AREA
		return area.position+area.size*Vector2(0.5,0.70)
	if slot<0 or slot>=BoardRules.SLOT_COUNT:return null
	return _positions[_side_index(side)][slot]+Vector2(0,-25)

func _launch_buff_flight(e:Dictionary,g:Dictionary,key:String)->bool:
	var origin:Variant=_source_point(e,true)
	if origin==null:return false
	var node:=SpiritVisuals.make_spirit(key)
	if node==null:return false
	var id:int=int(g.guest_id)
	node.name="SpiritFlight_"+key+"_"+str(id)
	add_child(node)
	node.position=origin
	node.z_index=1
	node.scale=Vector2.ONE*(38.0*SpiritVisuals.SPIRIT_DISPLAY_SCALE/float(node.texture.get_height()))
	var meta:Dictionary={"kind":key,"guest_id":id,"source_side":str(e.get("source_side",e.get("side",""))),"source_slot":int(e.get("source_slot",e.get("slot",-1))),"source_dish_key":int(e.get("source_dish_key",e.get("dish_key",-1))),"target_side":"","target_slot":-1,"target_dish_key":-1,"value":int(e.get("value",1)),"tick":int(e.get("tick",_current_tick))}
	for k in meta:node.set_meta(k,meta[k])
	_spirit_flights.append({"node":node,"mode":"buff","kind":key,"guest_id":id,"origin":origin,"elapsed":0.0,"duration":_seconds(0.34),"payload":meta})
	return true

func _launch_recommend(e:Dictionary,g:Dictionary)->void:
	var side:String=str(e.get("side",""))
	var slot:int=int(e.get("slot",-1))
	if side not in ["A","B"] or slot<0 or slot>=BoardRules.SLOT_COUNT:return
	var node:=SpiritVisuals.make_spirit("recommend")
	if node==null:return
	var id:int=int(g.guest_id)
	var guest_pos:Vector2=g.sprite.position-Vector2(0,float(g.height)*0.35)
	var source:Variant=_source_point(e,false)
	var origin:Vector2=guest_pos if source==null else source
	node.name="SpiritRecommend_"+str(id)
	add_child(node)
	node.position=origin
	node.z_index=1
	node.scale=Vector2.ONE*(34.0*SpiritVisuals.SPIRIT_DISPLAY_SCALE/float(node.texture.get_height()))
	var meta:Dictionary={"kind":"recommend","guest_id":id,"source_side":str(e.get("source_side","")),"source_slot":int(e.get("source_slot",-1)),"source_dish_key":int(e.get("source_dish_key",-1)),"target_side":side,"target_slot":slot,"target_dish_key":int(e.get("dish_key",-1)),"value":int(e.get("value",0)),"tick":int(e.get("tick",_current_tick))}
	for k in meta:node.set_meta(k,meta[k])
	_spirit_flights.append({"node":node,"mode":"recommend","kind":"recommend","guest_id":id,"origin":origin,"has_source":source!=null,"elapsed":0.0,"duration":_seconds(0.46),"payload":meta})

func _update_flights(delta:float)->void:
	for i in range(_spirit_flights.size()-1,-1,-1):
		var f:Dictionary=_spirit_flights[i]
		var node:Sprite2D=f.node
		var id:int=f.guest_id
		if not is_instance_valid(node) or not _guests.has(id):
			if is_instance_valid(node):node.queue_free()
			_spirit_flights.remove_at(i)
			continue
		var g:Dictionary=_guests[id]
		f.elapsed=float(f.elapsed)+delta
		var t:float=clampf(float(f.elapsed)/maxf(0.005,float(f.duration)),0.0,1.0)
		var dest:Vector2=g.sprite.position-Vector2(0,float(g.height)*0.35)
		var origin:Vector2=f.origin
		if f.mode=="recommend":
			var info:Dictionary=f.payload
			var loc:Dictionary=_dish_locations.get(int(info.target_dish_key),{"side":info.target_side,"slot":info.target_slot,"available":true})
			if not bool(loc.available):
				node.queue_free()
				_spirit_flights.remove_at(i)
				continue
			var target:Vector2=_positions[_side_index(str(loc.side))][int(loc.slot)]+Vector2(0,-25)
			if bool(f.has_source) and t<0.38:
				node.position=origin.lerp(dest,t/0.38)+Vector2(0,-14.0*sin(PI*t/0.38))
			else:
				var progress:float=(t-0.38)/0.62 if bool(f.has_source) else t
				node.position=dest.lerp(target,progress)+Vector2(0,-25.0*sin(PI*progress))
		else:
			node.position=origin.lerp(dest,t)+Vector2(0,-30.0*sin(PI*t))
		SpiritVisuals.set_atlas_frame(node,Time.get_ticks_msec()*0.001,t)
		node.modulate.a=1.0 if t<0.82 else lerpf(1.0,0.55,(t-0.82)/0.18)
		if t>=1.0:
			if f.mode=="buff":
				var key:String=f.kind
				# Actual state is already present in the model. Only its visual arrival is delayed.
				if g.buffs.has(key) and int(g.buffs[key])>0:
					g.visual_buffs[key]=int(g.buffs[key])
					g.orbit.set_states(g.visual_buffs)
			node.queue_free()
			_spirit_flights.remove_at(i)

func _cancel_guest_flights(id:int)->void:
	for i in range(_spirit_flights.size()-1,-1,-1):
		if int(_spirit_flights[i].guest_id)!=id:continue
		var node:Sprite2D=_spirit_flights[i].node
		if is_instance_valid(node):node.queue_free()
		_spirit_flights.remove_at(i)

func _clear_spirit_flights()->void:
	for f in _spirit_flights:
		if is_instance_valid(f.get("node")):f.node.queue_free()
	_spirit_flights.clear()

func _skill_pulse(e:Dictionary)->void:
	var side:String=str(e.get("side",""))
	var slot:int=int(e.get("slot_index",e.get("slot",-1)))
	if side not in ["A","B"] or slot<0 or slot>=BoardRules.SLOT_COUNT:return
	var active:bool=str(e.get("type",""))=="active"
	var path:String="res://assets/vfx/skill_active.png" if active else "res://assets/vfx/skill_passive.png"
	var tex:=SpiritVisuals.texture_path(path)
	if tex==null:return
	var node:=Sprite2D.new()
	node.name="SkillSourcePulse" if active else "SkillTargetPulse"
	node.texture=tex
	node.region_enabled=true
	node.region_filter_clip_enabled=true
	node.region_rect=Rect2(0,0,tex.get_height(),tex.get_height())
	node.position=_positions[_side_index(side)][slot]+Vector2(0,-10 if active else -36)
	node.scale=Vector2(174.0,86.0)/float(tex.get_height()) if active else Vector2.ONE*(90.0/float(tex.get_height()))
	node.modulate.a=0.42 if active and int(e.get("targets",0))==0 else 0.86
	var alpha:float=node.modulate.a
	add_child(node)
	_skill_pulses.append({"node":node,"elapsed":0.0,"duration":_seconds(0.45 if active else 0.33),"alpha":alpha})

func _update_skill_pulses(delta:float)->void:
	for i in range(_skill_pulses.size()-1,-1,-1):
		var item:Dictionary=_skill_pulses[i]
		var n:Sprite2D=item.node
		if not is_instance_valid(n):
			_skill_pulses.remove_at(i)
			continue
		item.elapsed=float(item.elapsed)+delta
		var t:float=clampf(float(item.elapsed)/float(item.duration),0.0,1.0)
		var h:float=n.texture.get_height()
		n.region_rect=Rect2(mini(3,floori(t*4.0))*h,0,h,h)
		n.modulate.a=float(item.alpha)*(1.0-t*0.35)
		if t>=1.0:
			n.queue_free()
			_skill_pulses.remove_at(i)
