extends "res://tests/qa/test_player_journey.gd"
## Developer GUI regression through the real scene/input path; only accelerated timers
## shorten the complete match. No fabricated ranks or fake pool data.
var model
func wait_until(predicate:Callable,seconds:float=15.0)->bool:
	var deadline:=Time.get_ticks_msec()+int(seconds*1000)
	while not bool(predicate.call()) and Time.get_ticks_msec()<deadline:
		await process_frame
	return bool(predicate.call())
func click_pos(pos:Vector2)->void:
	mouse_motion(pos,false)
	await frames(1)
	mouse_button(pos,true)
	await frames(1)
	mouse_button(pos,false)
	await frames(2)
func check_seats(n:int,kind:String)->void:
	var prefix:String="Rank_" if kind=="rank" else "Seat_"
	var nodes:Array=main.lifecycle.find_children(prefix+"*","Control",true,false)
	check(nodes.size()==n and main.lifecycle.visible,"%s exactly %s real seat widgets"%[kind,n])
	for node in nodes:
		check(Rect2(Vector2.ZERO,Vector2(1672,941)).encloses(Rect2(node.position,node.size)),"%s widget in display bounds: %s"%[kind,node.name])
	for i in range(nodes.size()):
		for j in range(i+1,nodes.size()):
			check(not Rect2(nodes[i].position,nodes[i].size).intersects(Rect2(nodes[j].position,nodes[j].size)),"%s separate widgets %s,%s"%[kind,i,j])
func enter(n:int)->bool:
	change_scene_to_file("res://scenes/main.tscn")
	await frames(12)
	main=current_scene
	for size in [2,4,6,8]:check(rect("match_size_%s"%size).has_area(),"lobby offers %s players"%size)
	if n==2:check(main._selected_match_size()==4,"default lobby size 4")
	await click("match_size_%s"%n)
	check(main._selected_match_size()==n,"lobby clicked %s"%n)
	await capture("P%s_01_lobby"%n)
	await click("start")
	await frames(12)
	main=current_scene
	if not check(main.scene_file_path.ends_with("match_room.tscn"),"actual match room"):
		return false
	model=main.state
	check(model.players.size()==n and model.player_count==n,"configured model size")
	check_seats(n,"selection")
	await click("chef_fox")
	await capture("P%s_02_selection"%n)
	await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return main._loading),"actual loading reached"):
		return false
	check_seats(n,"loading")
	await capture("P%s_03_loading"%n)
	if not check(await wait_until(func():return not main._loading and model.phase=="prep"),"actual prep reached"):
		return false
	check(model.preparation_duration_seconds()==45.0,"first day timer 45s")
	for seat in range(1,n):
		check(rect("player_%s"%seat).has_area(),"public HUD player_%s"%seat)
	check(not rect("player_%s"%n).has_area(),"no ghost opponent HUD")
	await capture("P%s_04_hud"%n)
	await click("player_%s"%(n-1))
	check(main._inspect_seat==n-1,"last seat inspectable")
	await capture("P%s_05_inspect"%n)
	await click("close_inspect")
	await click("market")
	await click("pool_stock_button")
	check(main.pool_panel.visible,"real market pool button opens ")
	await capture("P%s_06_market_pool"%n)
	var close:=main.pool_panel.find_child("PoolClose",true,false) as Control
	if check(close!=null,"pool close control exists"):
		await click_pos(close.get_global_transform_with_canvas()*(close.size*0.5))
		check(not main.pool_panel.visible,"actual close button closes panel")
	await click("close_market")
	check(not main.pool_panel.visible and not main._market_open,"closed market no stale pool")
	# Actual player input buys and deploys one dish. A safe low-pressure match
	# lets the CPU contest rank through normal rules while we speed animations.
	await click("market")
	if rect("market_0").has_area():
		await drag("market_0",rect("slot_0").get_center())
	if rect("close_market").has_area():await click("close_market")
	return true
func play_to_rank(n:int)->bool:
	main._test_fast=true
	main.battle.time_scale=0.035
	var last_round:int=0
	var seen_day2:bool=false
	var seen_day3:bool=false
	var deadline:=Time.get_ticks_msec()+90000
	while Time.get_ticks_msec()<deadline:
		if model.phase=="finished" and not main._result_animating and main.lifecycle.visible:
			check(model.rankings.size()==n,"real ranking completeness")
			check_seats(n,"rank")
			await capture("P%s_09_ranking"%n)
			await click("rank_back")
			await frames(8)
			check(current_scene.scene_file_path.ends_with("main.tscn"),"rank returns main")
			check(seen_day2,"D2 observed in full match")
			print("V041_UI %s players genuine result after %s meals; D2=%s D3=%s"%[n,last_round,seen_day2,seen_day3])
			return true
		if model.phase=="prep" and model.round_number>last_round and not main._loading:
			last_round=model.round_number
			var expected:float=45.0+float(model.day-1)*10.0
			check(is_equal_approx(model.preparation_duration_seconds(),expected) and model.preparation_seconds_left<=expected,"real day %s meal %s: duration %s"%[model.day,model.meal_name,expected])
			if model.day==2 and not seen_day2:
				seen_day2=true
				await capture("P%s_07_day2"%n)
			if model.day==3 and not seen_day3:
				seen_day3=true
				await capture("P%s_08_day3"%n)
			if not model.players[0].alive and rect("pool_stock_button").has_area():
				await click("pool_stock_button")
				check(main.pool_panel.visible,"eliminated spectator can read actual public pool")
				await click("pool_stock_button")
			if rect("ready").has_area():await click("ready")
			# The ordinary timer API runs the real AI, readiness, and expiration.
			if model.phase=="prep":model.advance_lobby_time(expected+1.0)
		await process_frame
	check(false,"full real competition timed out: %s %s"%[model.phase,model.round_number])
	return false
func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	var sizes:Array=[2,4,8]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
		if arg.begins_with("--expect-guest="):
			var n:int=int(arg.get_slice("=",1))
			if n in [2,4,6,8]:sizes=[n]
	for n:int in sizes:
		if not await enter(n):break
		if not await play_to_rank(n):break
	print("V041_UI final failures: ",failures)
	quit(0 if failures.is_empty() else 1)
