extends SceneTree
## Independent player journey. No gameplay mutation, only viewport GUI events.
var main: Control
var failures: Array[String] = []
var screenshots: bool = false
var capture_folder: String = "vertical_slice"
var observed_poses: Dictionary = {}
var move_positions: Dictionary = {}
var prior_mouse: Vector2 = Vector2.ZERO
var peak_votes: int = 0
var consume_visible: bool = false
var observed_soldout: bool = false
var observed_full_browse: bool = false

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> bool:
	if ok:
		print("PASS: ", msg)
	else:
		failures.append(msg)
		push_error("FAIL: " + msg)
	return ok

func frames(n: int = 3) -> void:
	for _i in range(n):
		await process_frame

func rect(id: String) -> Rect2:
	return main.call("get_click_rect", id)

func mouse_motion(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = p
	ev.global_position = p
	ev.relative = p - prior_mouse
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(ev, true)
	prior_mouse = p

func mouse_button(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.position = p
	ev.global_position = p
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(ev, true)

func click(id: String, required: bool = true) -> bool:
	var r := rect(id)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		if required:
			check(false, "clickable rectangle: " + id)
		return false
	var p := r.get_center()
	mouse_motion(p, false)
	await frames(2)
	mouse_button(p, true)
	await frames(2)
	mouse_button(p, false)
	await frames()
	return true

func drag(start_id: String, dest: Vector2) -> bool:
	var r := rect(start_id)
	if not check(r.size.x > 0.0 and r.size.y > 0.0, "drag source: " + start_id):
		return false
	var start := r.get_center()
	if not check(start.distance_to(dest) >= 15.0, "drag path travels across interface"):
		return false
	mouse_motion(start, false)
	await frames(2)
	mouse_button(start, true)
	await frames(2)
	for i in range(1, 13):
		mouse_motion(start.lerp(dest, float(i) / 12.0), true)
		await frames(2)
	mouse_button(dest, false)
	await frames(5)
	return true

func capture(stage: String) -> void:
	if not screenshots:
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		check(false, "rendered screenshot unavailable: " + stage)
		return
	var target := ProjectSettings.globalize_path("res://userdata/qa/" + capture_folder)
	DirAccess.make_dir_recursive_absolute(target)
	var err := img.save_png(target.path_join(stage + ".png"))
	check(err == OK, "rendered screenshot " + stage)

func observe(state: Variant) -> void:
	peak_votes = maxi(peak_votes, int(state.votes))
	if state.phase == "service" and int(state.votes) > 0:
		consume_visible = true
		if int(state.slots[3].get("stock", 1)) == 0:
			observed_soldout = true
	if state.phase == "service" and state.visited_slots.size() == 5 and state.chosen_slot == 3:
		observed_full_browse = true
	for node in main.find_children("*", "AnimatedSprite2D", true, false):
		var sp := node as AnimatedSprite2D
		if not sp.is_visible_in_tree() or not sp.is_playing():
			continue
		var anim := String(sp.animation)
		var pose_key := String(sp.get_path()) + ":" + anim
		if not observed_poses.has(pose_key):
			observed_poses[pose_key] = {}
			move_positions[pose_key] = {}
		var texture := sp.sprite_frames.get_frame_texture(sp.animation, sp.frame)
		# Resource identity + current frame sampled while playing; validate actual source PNGs separately.
		var tex := str(texture.get_instance_id()) if texture != null else "null"
		observed_poses[pose_key][str(sp.frame) + ":" + tex] = true
		move_positions[pose_key][str(Vector2i(sp.global_position))] = true

func _run() -> void:
	screenshots = "--capture-rendered" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):
			capture_folder = arg.get_slice("=", 1)
	var packed := load("res://scenes/main.tscn") as PackedScene
	if not check(packed != null, "load production main scene"):
		quit(1)
		return
	main = packed.instantiate() as Control
	root.add_child(main)
	current_scene = main
	await frames(5)
	if not check(main.has_method("get_click_rect"), "UI hit rectangles provided by production screen"):
		quit(1)
		return
	await capture("01_main_menu")
	if not await click("start"):
		quit(1)
		return
	var state: Variant = main.get("state")
	if not check(state != null, "start leads to active game state"):
		quit(1)
		return
	if not check(state.phase == "prep" and state.round_number == 1, "start enters breakfast preparation"):
		quit(1)
		return
	check(state.gold == 8 and state.chef_level == 1, "initial economy 8 gold / level 1")
	await capture("02_prep")
	if not await click("market"):
		quit(1)
		return
	await capture("03_market")
	var dish_index: int = -1
	var count_dishes: int = 0
	var count_seasonings: int = 0
	for i in range(state.market.size()):
		var card: Dictionary = state.market[i]
		if card.get("kind", "") == "dish":
			count_dishes += 1
			if dish_index == -1:
				dish_index = i
		elif card.get("kind", "") == "seasoning":
			count_seasonings += 1
	check(count_dishes == 4 and count_seasonings == 1, "market visible model has 4 dish + 1 seasoning")
	if not check(dish_index >= 0, "at least one purchasable dish"):
		quit(1)
		return
	var previous_gold: int = state.gold
	var previous_hand: int = state.hand.size()
	var card_id: String = state.market[dish_index]["id"]
	if not await click("market_" + str(dish_index)):
		quit(1)
		return
	if not check(state.gold == previous_gold - 3 and state.hand.size() == previous_hand + 1, "mouse purchase pays 3 and places card in hand"):
		quit(1)
		return
	check(state.hand[previous_hand].get("id") == card_id, "bought card is the selected dish")
	check(state.market[dish_index].is_empty(), "purchased market card removed")
	await capture("04_bought")
	var b: int = state.gold
	var n: int = state.hand.size()
	if await click("market_" + str(dish_index), false):
		check(state.gold == b and state.hand.size() == n, "sold card cannot be purchased again")
	await click("close_market", false)
	await frames(5)
	var old_uid: Variant = state.hand[previous_hand]["uid"]
	var outside := Vector2(float(root.get_visible_rect().size.x) * 0.5, 10.0)
	await drag("hand_" + str(previous_hand), outside)
	check(state.hand.size() == n and state.gold == b and state.hand[previous_hand].get("uid") == old_uid, "canceled/invalid drag retains card and gold")
	var into := rect("slot_1")
	if not check(into.size.x > 0.0 and into.size.y > 0.0, "target stall 2 visible"):
		quit(1)
		return
	await drag("hand_" + str(previous_hand), into.get_center())
	if not check(state.hand.size() == previous_hand and state.slots[1].get("uid") == old_uid, "hand drag deploys purchased dish in exact slot"):
		quit(1)
		return
	check(state.gold == b, "placement does not buy again")
	await capture("05_deployed")
	var into2 := rect("slot_3")
	if not check(into2.size.x > 0.0 and into2.size.y > 0.0, "target stall 4 visible"):
		quit(1)
		return
	await drag("slot_1", into2.get_center())
	if not check(state.slots[1].is_empty() and state.slots[3].get("uid") == old_uid, "mouse reposition transfers original dish and frees old stall"):
		quit(1)
		return
	check(state.gold == b, "reposition retains gold")
	await capture("06_moved")
	if not await click("ready"):
		quit(1)
		return
	if not check(state.phase == "service", "ready begins service, without extra confirmation"):
		quit(1)
		return
	var in_service_gold: int = state.gold
	await click("market", false)
	check(state.phase == "service" and state.gold == in_service_gold and state.slots[3].get("uid") == old_uid, "market action cannot mutate serving state")
	var t0 := Time.get_ticks_msec()
	var next_sample := t0
	var sampled_walk := false
	var sampled_walk2 := false
	var first_walk_frame: int = -1
	var first_walk_pos: float = 0.0
	var sampled_eat := false
	var sampled_soldout := false
	while Time.get_ticks_msec() - t0 < 45000 and state.round_number == 1:
		observe(state)
		if screenshots:
			if observed_soldout and not sampled_soldout:
				await capture("08b_soldout")
				sampled_soldout = true
			for key in observed_poses.keys():
				if (not sampled_walk or not sampled_walk2) and String(key).to_lower().contains("walk"):
					for node in main.find_children("*", "AnimatedSprite2D", true, false):
						var sp := node as AnimatedSprite2D
						if sp.animation != &"walk" or not sp.is_playing() or sp.global_position.x < 360.0 or sp.global_position.x > 1200.0:
							continue
						if not sampled_walk:
							first_walk_frame = sp.frame
							first_walk_pos = sp.global_position.x
							await capture("07_animated_walk")
							sampled_walk = true
						elif not sampled_walk2 and sp.frame != first_walk_frame and absf(sp.global_position.x - first_walk_pos) > 120.0:
							await capture("07b_animated_walk_alt")
							sampled_walk2 = true
				if not sampled_eat and String(key).to_lower().contains("eat") and observed_poses[key].size() > 1:
					await capture("08_animated_consume")
					sampled_eat = true
		await create_timer(0.04).timeout
	observe(state)
	for key in observed_poses:
		print("ANIMATION: ", key, ", distinct frame identities=", observed_poses[key].size(), ", sampled positions=", move_positions[key].size())
	var actual_walk := false
	var actual_eat := false
	for key in observed_poses:
		if String(key).to_lower().contains("walk") and observed_poses[key].size() >= 3 and move_positions[key].size() >= 5:
			actual_walk = true
		if String(key).to_lower().contains("eat") and observed_poses[key].size() >= 2:
			actual_eat = true
	check(actual_walk, "runtime sprite walks with >=3 distinct frames and moves across screen")
	check(actual_eat, "runtime sprite consumes with >=2 distinct frames")
	check(peak_votes == 1, "single diner produces exactly one vote")
	check(consume_visible, "consumption counted in service before the next round")
	check(observed_full_browse, "guest browsed all five nodes then selected the placed dish")
	check(observed_soldout, "consumption depleted serving stock during round")
	check(state.phase == "prep" and state.round_number == 2, "automatic next meal (lunch) without extra clicks")
	check(state.last_votes == 1, "previous meal result retains one vote")
	check(state.slots[3].get("uid") == old_uid, "permanent dish is retained for next meal")
	check(state.slots[1].is_empty(), "old stall still empty in next meal")
	check(state.gold == b + 9, "round income preserves unspent gold")
	await capture("09_next_meal")
	if "--stress-hand" in OS.get_cmdline_user_args():
		if await click("market"):
			var expected_cards: int = 8
			while state.hand.size() < expected_cards:
				if not await click("market_4"):
					break
				if state.hand.size() < expected_cards and not await click("refresh"):
					break
			check(state.hand.size() == expected_cards, "8-card hand bought through real market click and refresh")
			check(state.gold == 0, "8-card stress consumes exactly 14 gold")
			await capture("10_market_full_hand")
			var stress_hand: int = state.hand.size()
			var stress_gold: int = state.gold
			await click("market_0")
			check(state.hand.size() == stress_hand and state.gold == stress_gold and not state.market[0].is_empty(), "insufficient gold prevents purchase without losing card")
			await capture("10b_insufficient_gold")
			await click("refresh")
			check(state.hand.size() == stress_hand and state.gold == stress_gold and state.free_refreshes == 0, "insufficient gold prevents paid refresh")
			await click("close_market")
			await capture("11_full_hand")
			for i in range(state.hand.size()):
				var r := rect("hand_" + str(i))
				check(r.size.x > 0.0 and r.end.x <= root.get_visible_rect().end.x + 1.0 and r.end.y <= root.get_visible_rect().end.y + 1.0, "hand card inside viewport: " + str(i))

	print("QA_RESULT failures=", failures.size(), " ", failures)
	quit(0 if failures.is_empty() else 1)
