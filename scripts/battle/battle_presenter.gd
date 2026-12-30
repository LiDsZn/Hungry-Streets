extends Control
## Presentation-only guest playback. All serving/stock/vote mutations belong to SliceState.
signal playback_finished
signal playback_failed(reason: String)

const SPECIES := {
	"moon_rabbit": {"atlas": "rabbit", "node": "WalkingMoonRabbit", "height": 112.0},
	"spring_spirit": {"atlas": "spring_spirit", "node": "WalkingSpringSpirit", "height": 108.0},
	"ember_finch": {"atlas": "ember_finch", "node": "WalkingEmberFinch", "height": 104.0},
	"stone_ape": {"atlas": "stone_ape", "node": "WalkingStoneApe", "height": 142.0}
}
const WALK_COLUMNS := 4
const EAT_COLUMNS := 4

# Screen anchors traced along the approved V8 centreline; each pairs with one logical V3 road cell.
const ROAD_SCREEN := [
	Vector2(-45, 451), Vector2(35, 451), Vector2(110, 462), Vector2(185, 505),
	Vector2(262, 551), Vector2(340, 592), Vector2(420, 610), Vector2(495, 599),
	Vector2(570, 578), Vector2(645, 540), Vector2(721, 483), Vector2(798, 428),
	Vector2(875, 371), Vector2(950, 333), Vector2(1028, 312), Vector2(1102, 302),
	Vector2(1177, 302), Vector2(1250, 319), Vector2(1325, 349), Vector2(1400, 400),
	Vector2(1475, 444), Vector2(1550, 456), Vector2(1630, 458)
]
const ROAD_GRID := [
	Vector2i(0, 4), Vector2i(1, 4), Vector2i(1, 5), Vector2i(2, 5),
	Vector2i(2, 6), Vector2i(3, 6), Vector2i(4, 6), Vector2i(4, 5),
	Vector2i(5, 5), Vector2i(6, 5), Vector2i(6, 4), Vector2i(7, 4),
	Vector2i(8, 4), Vector2i(8, 3), Vector2i(9, 3), Vector2i(10, 3),
	Vector2i(10, 2), Vector2i(11, 2), Vector2i(12, 2), Vector2i(12, 3),
	Vector2i(13, 3), Vector2i(13, 4), Vector2i(14, 4)
]
const BROWSE_INDICES := [5, 8, 11, 14, 17]
const RIGHT_EXIT := Vector2(1735, 458)
const LEFT_EXIT := Vector2(-120, 451)

## Test-only speed scaling. Default timing is 0.5 s per logical step.
var time_scale: float = 1.0
var guest_height: float = 112.0
var _frames: SpriteFrames
var _species_frames: Dictionary = {}
var _guest: AnimatedSprite2D
var _state
var _playing := false
var _warned_missing: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _add_atlas(frames: SpriteFrames, animation: StringName, path: String, count: int, fps: float, loop: bool) -> bool:
	if not ResourceLoader.exists(path):
		if not _warned_missing.has(path):
			push_warning("Battle animated art missing: " + path)
			_warned_missing[path] = true
		return false
	var texture: Texture2D = load(path) as Texture2D
	if texture == null or texture.get_width() < count or texture.get_height() < 2:
		return false
	frames.add_animation(animation)
	frames.set_animation_speed(animation, fps)
	frames.set_animation_loop(animation, loop)
	for i in range(count):
		var x0 := roundi(float(texture.get_width()) * i / count)
		var x1 := roundi(float(texture.get_width()) * (i + 1) / count)
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(x0, 0, x1 - x0, texture.get_height())
		atlas.filter_clip = true
		frames.add_frame(animation, atlas)
	return true

func ready_for_service(guest_id: String = "") -> bool:
	# Never substitute a static image for a missing animation.
	if guest_id.is_empty():
		for id in SPECIES.keys():
			if not ready_for_service(String(id)):
				return false
		return true
	if not SPECIES.has(guest_id):
		return false
	if _species_frames.has(guest_id):
		return true
	var base := "res://assets/animations/" + String(SPECIES[guest_id]["atlas"])
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	if not _add_atlas(frames, &"walk", base + "_walk.png", WALK_COLUMNS, 9.0, true):
		return false
	if not _add_atlas(frames, &"eat", base + "_eat.png", EAT_COLUMNS, 4.0, false):
		return false
	_species_frames[guest_id] = frames
	return true

func is_playing() -> bool:
	return _playing

## Hit box in the same 1672x941 board coordinates as the presenter.
## Deliberately excludes much of the horizontal transparent frame padding.
func get_guest_rect() -> Rect2:
	if not is_instance_valid(_guest) or _state == null:
		return Rect2()
	var half_width := guest_height * (0.43 if _state.guest_id == "stone_ape" else 0.34)
	return Rect2(_guest.position - Vector2(half_width, guest_height * 0.94), Vector2(half_width * 2.0, guest_height * 0.96))

## UI owns hit/pin routing (including market overlay); presenter exports no competing input handler.
func get_guest_info() -> Dictionary:
	if not is_instance_valid(_guest) or _state == null:
		return {}
	return {
		"id": String(_state.guest_id),
		"name": String(_state.guest_name),
		"preference": String(_state.guest_preference),
		"max_consumptions": int(_state.guest_max_consumptions),
		"consumption_count": int(_state.guest_consumption_count),
		"remaining_consumptions": maxi(0, int(_state.guest_max_consumptions) - int(_state.guest_consumption_count)),
		"buffs": _state.guest_buffs.duplicate(true)
	}

func _pose(animation: StringName) -> void:
	if _guest.animation != animation or not _guest.is_playing():
		var tex := _frames.get_frame_texture(animation, 0)
		var frame_size := tex.get_size()
		var factor := guest_height / frame_size.y
		_guest.scale = Vector2.ONE * factor
		# Align frame bottom to street ground position, with conservative transparent margin.
		_guest.offset = Vector2(0.0, -frame_size.y * 0.439)
		_guest.play(animation, 1.0 / maxf(time_scale, 0.01))

func _move_guest(point: Vector2, seconds: float) -> void:
	var dx := point.x - _guest.position.x
	if absf(dx) > 1.0:
		_guest.flip_h = dx < 0.0
	_pose(&"walk")
	var tween := create_tween().set_trans(Tween.TRANS_LINEAR)
	tween.tween_property(_guest, "position", point, maxf(0.01, seconds * time_scale))
	await tween.finished

func _pause(seconds: float) -> void:
	await get_tree().create_timer(maxf(0.01, seconds * time_scale)).timeout

func _browse_at(state, road_index: int) -> void:
	if state.has_method("apply_timed_active"):
		state.apply_timed_active(road_index, ROAD_GRID[road_index], "B")
	var slot_index := BROWSE_INDICES.find(road_index)
	if slot_index >= 0:
		state.browse_slot(slot_index)

func _cleanup() -> void:
	if is_instance_valid(_guest):
		_guest.queue_free()
	_guest = null
	_state = null
	_playing = false

func _follow_road(from_index: int, to_index: int, seconds: float) -> void:
	if from_index == to_index:
		return
	var step := 1 if to_index > from_index else -1
	for road_index in range(from_index + step, to_index + step, step):
		await _move_guest(ROAD_SCREEN[road_index], seconds)

func _approach_and_eat(state, target: int, target_road: int, slot_positions) -> bool:
	var table: Vector2 = slot_positions[target]
	var approach := table + Vector2(-54.0, -36.0)
	var duration := maxf(0.3, ROAD_SCREEN[target_road].distance_to(approach) / 150.0)
	await _move_guest(approach, duration)
	_guest.flip_h = false # face the dish on the right
	_pose(&"eat")
	# Second frame takes the plate. Vote and stock update only when the state accepts consumption.
	await _pause(0.4)
	var consumed: bool = state.consume_target(target)
	await _pause(0.7)
	await _move_guest(ROAD_SCREEN[target_road], duration)
	return consumed

## Slot positions are five table centres, in the same 1672x941 board coordinates.
## UI should call state.start_service() before play. The presenter owns remaining phase progression.
func play(state, slot_positions) -> bool:
	if _playing or state.phase != "service":
		return false
	var guest_id := String(state.guest_id)
	if slot_positions.size() != 5 or not ready_for_service(guest_id):
		var reason := "Missing or invalid animated guest assets/slot positions: " + guest_id
		playback_failed.emit(reason)
		push_error(reason)
		return false
	_playing = true
	_state = state
	_frames = _species_frames[guest_id]
	guest_height = float(SPECIES[guest_id]["height"])
	_guest = AnimatedSprite2D.new()
	_guest.name = String(SPECIES[guest_id]["node"])
	_guest.sprite_frames = _frames
	_guest.position = ROAD_SCREEN[0]
	_guest.z_index = 1
	add_child(_guest)
	_pose(&"walk")
	_browse_at(state, 0)
	for road_index in range(1, ROAD_SCREEN.size()):
		await _move_guest(ROAD_SCREEN[road_index], 0.5)
		_browse_at(state, road_index)
	var current_road := ROAD_SCREEN.size() - 1
	var target: int = state.choose_target()
	while target >= 0 and target < BROWSE_INDICES.size():
		# Single guest returns along the actual street. A two-serving species may repeat this
		# from its current node, selecting only from already browsed valid dishes via state.
		var target_road: int = BROWSE_INDICES[target]
		await _follow_road(current_road, target_road, 0.5)
		current_road = target_road
		var consumed: bool = await _approach_and_eat(state, target, target_road, slot_positions)
		if not consumed:
			_cleanup()
			playback_failed.emit("SliceState rejected selected serving target.")
			return false
		if int(state.guest_consumption_count) >= int(state.guest_max_consumptions):
			break
		target = state.choose_target()
	# After all feasible actual purchases, leave via the nearer entrance. If no target
	# ever qualified, current_road is already the right endpoint.
	if current_road <= ROAD_SCREEN.size() / 2:
		await _follow_road(current_road, 0, 0.35)
		await _move_guest(LEFT_EXIT, 0.35)
	else:
		await _follow_road(current_road, ROAD_SCREEN.size() - 1, 0.35)
		await _move_guest(RIGHT_EXIT, 0.35)
	_cleanup()
	if not state.end_service():
		playback_failed.emit("SliceState could not resolve service")
		return false
	await _pause(1.15)
	if not state.next_round():
		playback_failed.emit("SliceState could not advance to next round")
		return false
	playback_finished.emit()
	return true

