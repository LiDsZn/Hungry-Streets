extends "res://tests/qa/test_production_v048_independent_ui.gd"
## v0410 isolated desktop: natural entry and ordinary buy, then explicit opponent
## hand/market/loadout fixture; all inspection and menu interactions real viewport.
func tip_matches(seat:int)->bool:
	var actual:Dictionary=Cat.CHEF_RULES[model.players[seat].chef_id]
	var data:Dictionary=main.get_tooltip_info().get("data",{})
	return str(data.get("effect",""))==str(actual.effect) or str(data.get("description",""))==str(actual.description)
func displayed_text(node:Node)->String:
	var acc:String=""
	for item in node.find_children("*","Label",true,false):
		if item.is_visible_in_tree():acc+="\n"+item.text
	for item in node.find_children("*","RichTextLabel",true,false):
		if item.is_visible_in_tree():acc+="\n"+item.get_parsed_text()
	return acc
func hover(id:String)->void:
	mouse_motion(rect(id).get_center(),false);await frames(5)
func menu_open()->bool:return rect("match_menu_continue").has_area()
func double_click_pos(pos:Vector2)->void:
	await click_pos(pos)
	var ev:=InputEventMouseButton.new();ev.position=pos;ev.global_position=pos;ev.button_index=MOUSE_BUTTON_LEFT;ev.pressed=true;ev.double_click=true;ev.button_mask=MOUSE_BUTTON_MASK_LEFT
	root.push_input(ev,true);await frames(1);mouse_button(pos,false);await frames(3)
func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	await click("match_size_4");await click("start");await frames(10);main=current_scene;model=main.state
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"actual lobby, chef, preparation"):quit(1);return
	await capture("01_natural_prep")
	await click("market")
	var idx:int=-1
	for i in range(model.market.size()):
		if int(model.market[i].get("price",999))<=model.gold:idx=i;break
	if not check(idx>=0,"own natural market purchase available"):quit(1);return
	var old_hand:int=model.hand.size()
	await click("market_%s"%idx)
	check(model.hand.size()==old_hand+1,"own market works from real entry")
	await capture("02_own_market")
	await click("pool_stock_button")
	check(main.pool_panel.visible,"own stock panel still opens")
	await send_escape()
	if not menu_open():
		check(not main.pool_panel.visible,"ESC closes stock panel without click-through")
		await send_escape()
	check(menu_open(),"ESC opens actual match menu above overlay")
	await capture("03_menu_over_market")
	await click("match_menu_continue")
	check(not menu_open() and main._market_open,"continue restores underlying own market")
	if main.pool_panel.visible:await click("pool_stock_button")
	model.players[0].gold=50;model.changed.emit();await frames(3)
	var blocked_market_pos:Vector2=rect("market_0").get_center()
	var pre_count:int=model.hand.size();var pre_gold:int=model.gold
	await send_escape();await click_pos(blocked_market_pos)
	check(menu_open() and model.hand.size()==pre_count and model.gold==pre_gold,"menu blocks underlying market purchase")
	var continue_pos:Vector2=rect("match_menu_continue").get_center()
	await double_click_pos(continue_pos)
	check(not menu_open() and main._market_open and model.hand.size()==pre_count and model.gold==pre_gold,"double-click continue cannot buy underlying market card")
	await click("close_market")
	# Freeze CPUs only to make fixture counts deterministic. Their actual hand
	# and market contents are nonempty; the view must never expose either.
	print("FIXTURE_BEGIN opponent unique chefs, hands, market, board and installed spice")
	var ids:Array=Cat.CHEFS.keys()
	ids.erase("fox")
	for seat in range(1,4):
		if not model.players[seat].confirmed:model.confirm_ready(seat)
		var p:Dictionary=model.players[seat]
		p.chef_id=ids[seat-1];p.chef_name=Cat.CHEFS[p.chef_id]
		p.hand=[];p.market=[{},{},{},{},{}];p.slots=Board.empty_slots()
		for i in range(seat+1):p.hand.append(model._new_card("shiweixiang"))
		p.market[0]=model._new_card("shiweixiang")
		var food_id:String=""
		for candidate in Cat.CARDS:
			if Cat.CARDS[candidate].kind=="dish" and Cat.CARDS[candidate].cuisine!=model.banned_cuisine and int(Cat.CARDS[candidate].tier)==1:
				food_id=candidate;break
		p.slots[5]=model._new_card(food_id);p.slots[5].equipment=Cat.EQUIPMENT[0]
		p.slots[5].level=3
	model.changed.emit();await frames(5)
	await hover("own_profile")
	check(tip_matches(0),"own chef hover actual current runtime passive")
	await capture("04_own_passive_hover")
	await click("own_profile")
	check(main._inspect_seat==0 or tip_matches(0),"own chef click reveals real passive or own inspect")
	check(tip_matches(0) or displayed_text(main).contains(Cat.CHEF_RULES.fox.effect),"own clicked current passive visible")
	await capture("05_own_passive_click")
	if rect("close_inspect").has_area():await click("close_inspect")
	else:await click_pos(Vector2(900,600))
	for seat in range(1,4):
		var id:String="player_%s"%seat
		await hover(id)
		check(tip_matches(seat),"opponent hover actual current runtime passive "+str(seat))
		await click(id)
		check(main._inspect_seat==seat,"opponent click opens inspection "+str(seat))
		var p:Dictionary=model.players[seat]
		check(tip_matches(seat) or displayed_text(main).contains(Cat.CHEF_RULES[p.chef_id].effect),"opponent clicked actual current passive "+str(seat))
		check(not rect("inspect_hand_0").has_area() and not rect("inspect_market_0").has_area(),"opponent hidden hand and market never hit-testable")
		check(rect("inspect_board_0").has_area() and main._get_card("inspect_board_0").uid==p.slots[5].uid,"actual deployed dish inspectable")
		check(main._get_card("inspect_board_0").equipment==p.slots[5].equipment and main._get_card("inspect_board_0").level==3,"public installed spice and dish level")
		var count_label:Label=main._inspect_layer.find_child("InspectHandCount",true,false);check(count_label!=null and count_label.text=="手牌 %s 张"%p.hand.size(),"visible exact hand count "+str(p.hand.size()))
		await capture("06_opponent_%s"%seat)
		await click("close_inspect")
	var secs:float=model.preparation_seconds_left
	await send_escape()
	check(menu_open(),"ESC screen opens in prep")
	await create_timer(1.2).timeout
	check(model.preparation_seconds_left<secs-0.5,"prep countdown continues behind menu")
	await click("match_menu_exit")
	check(rect("match_menu_confirm_exit").has_area(),"exit requires confirm")
	await capture("07_exit_confirm")
	await click("match_menu_cancel")
	check(menu_open() and model.phase=="prep","cancel exit returns to menu in same match")
	await send_escape()
	check(not menu_open() and model.phase=="prep","ESC continues same match")
	# True recruitment operation with explicit legal high-tier hand fixture.
	model.banned_cuisine=Cat.CUISINES[3] if Cat.CARDS.yinzaotanfen.cuisine!=Cat.CUISINES[3] else Cat.CUISINES[2]
	model.players[0].chef_level=3;model._refresh_level(0)
	var si:int=await inject_spice()
	await drag("hand_%s"%si,slot_point(3))
	if check(main._choice_mode=="recruit" and not model.recruit_offer.is_empty(),"actual forced recruit from fixture"):
		var offer:Array=model.recruit_offer.duplicate(true)
		await send_escape()
		check(menu_open() and model.recruit_offer==offer,"ESC menu does not bypass forced recruit")
		await capture("08_menu_over_required_choice")
		var before:int=model.hand.size()
		await double_click_pos(rect("match_menu_continue").get_center())
		check(main._choice_mode=="recruit" and model.recruit_offer==offer and not main._market_open and model.hand.size()==before,"double-click continue preserves mandatory recruit, no accidental choice")
		await click("recruit_choice_0")
		check(model.recruit_offer.is_empty() and model.hand.size()==before+1,"real choice after menu acquires exactly one card")
	await click("ready")
	if model.phase=="prep":model.advance_lobby_time(model.preparation_seconds_left+1)
	if check(await wait_until(func():return model.phase=="service",15),"actual service begins"):
		main.battle.time_scale=1.0
		var tick:int=main.battle.get_current_tick()
		await send_escape()
		check(menu_open(),"ESC menu during active battle")
		await create_timer(1.2).timeout
		check(main.battle.get_current_tick()>tick or model.phase!="service","battle progression continues behind menu")
		await capture("09_battle_menu")
		await click("match_menu_continue")
		check(not menu_open(),"continue closes battle menu")
		if model.phase=="service":
			await click("market");check(main._market_open,"own market works in service");await click("close_market")
	# Exit commit is real navigation through the menu, not process close.
	await send_escape()
	if not menu_open():await send_escape()
	if menu_open():
		await click("match_menu_exit");await click("match_menu_confirm_exit");await frames(12)
		check(current_scene.scene_file_path.ends_with("main.tscn"),"confirmed exit really returns lobby")
	else:check(false,"match menu available for confirmed exit")
	print("V0410_UI failures=",failures)
	quit(0 if failures.is_empty() else 1)
