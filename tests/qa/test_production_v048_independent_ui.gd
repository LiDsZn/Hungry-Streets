extends "res://tests/qa/test_production_v041_ui.gd"
## Independent v048 real viewport input. Natural lobby/purchases first, then clearly
## labeled high-tier market fixture. No OS input. Model clock is accelerated only
## for the deliberate timeout test; actual candidate selection is real UI.
const Cat=preload("res://scripts/gameplay/production_catalog.gd")
const Board=preload("res://scripts/gameplay/board_rules.gd")
const ServicePresenter=preload("res://scripts/battle/full_battle_presenter.gd")
func logical(p:Vector2)->Vector2:
	return main.get_global_transform_with_canvas()*p
func slot_point(i:int)->Vector2:
	return logical(main._world_point(ServicePresenter.DEFAULT_B[i]))
func pool_snapshot()->Dictionary:
	var d:Dictionary={}
	for id in Cat.CARDS:
		if Cat.CARDS[id].kind=="dish":d[id]=model.remaining_copies(id)
	return d
func inject_spice()->int:
	model.players[0].hand.append(model._new_card("yinzaotanfen"))
	model.changed.emit();await frames(5)
	return model.players[0].hand.size()-1
func send_escape()->void:
	var e:=InputEventKey.new()
	e.pressed=true;e.keycode=KEY_ESCAPE;e.physical_keycode=KEY_ESCAPE
	root.push_input(e,true);await frames(2)
	e=InputEventKey.new();e.pressed=false;e.keycode=KEY_ESCAPE;e.physical_keycode=KEY_ESCAPE
	root.push_input(e,true);await frames(2)
func natural()->bool:
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	check(main.find_children("*","Label",true,false).any(func(l):return l.text=="v0.4.8"),"actual lobby version")
	await click("match_size_4");await click("start");await frames(10);main=current_scene;model=main.state
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"actual player lobby, chef, preparation"):return false
	await capture("01_natural_prep")
	await click("market")
	var i:int=-1
	for j in range(model.market.size()):
		if model.market[j].kind=="dish":i=j;break
	if i<0:
		await click("refresh")
		for j in range(model.market.size()):
			if model.market[j].kind=="dish":i=j;break
	if not check(i>=0,"natural market offers dish"):return false
	await click("market_%s"%i);await click("close_market")
	var uid:int=int(model.hand[0].uid)
	await drag("hand_0",slot_point(0).lerp(slot_point(1),0.55))
	check(model.slots.any(func(c):return int(c.get("uid",-1))==uid),"natural purchased food places on closest own tile")
	await capture("02_natural_purchase_deploy")
	return true
func recruit_fixture()->void:
	print("FIXTURE_BEGIN high-tier recruitment UI (not natural shop RNG)")
	# Keep all ordinary controller APIs, inject only a legal high-tier store
	# and a known spell for repeatable proof. Remove old allocations to avoid
	# a banned-cuisine inconsistency from fixture-specific ban change.
	model.banned_cuisine="镜湖"
	for p:Dictionary in model.players:
		p.hand=[];p.market=[{},{},{},{},{}];p.slots=Board.empty_slots()
	for seat in range(1,model.players.size()):
		if not model.players[seat].confirmed:model.confirm_ready(seat)
	var p:Dictionary=model.players[0]
	p.chef_level=3;model._refresh_level(0);p.gold=30
	p.market[0]=model._new_card("yinzaotanfen")
	model.changed.emit();await frames(4)
	await click("market")
	check(model.market[0].id=="yinzaotanfen","actual market contains fixture spice")
	var detail:Dictionary=main._get_card("market_0")
	check(detail.get("target_mode","")=="direct","actual market data exposes direct spice")
	await capture("03_recruit_market_card")
	var gold:int=p.gold
	await click("market_0");await click("close_market")
	check(p.gold==gold-int(Cat.CARDS.yinzaotanfen.price) and p.hand.size()==1,"fixture market purchase actual price and new hand card")
	var market_pos:Vector2=rect("market").get_center()
	var ready_pos:Vector2=rect("ready").get_center()
	var before:Dictionary=pool_snapshot()
	await drag("hand_0",slot_point(2))
	if not check(main._choice_mode=="recruit" and model.recruit_offer.size()==3,"actual dragging direct spice opens three-choice modal"):return
	var offer:Array=model.recruit_offer.duplicate(true)
	var uids:Array=[]
	var seen:Dictionary={}
	for i in range(offer.size()):
		var c:Dictionary=offer[i]
		ck_ui_candidate(i,c)
		uids.append(c.uid);seen[c.id]=true
	check(seen.size()==3,"three different red dishes")
	for k in seen:check(model.remaining_copies(k)==int(before[k])-1,"candidate visibly reserves one real pool copy "+k)
	check(p.hand.is_empty() and not main._market_open and not rect("market").has_area() and not rect("ready").has_area(),"no normal shopping or commit button while choice pending")
	await capture("04_three_recruit_candidates")
	# Modal does not disappear on normal click in previously legal market/ready
	# positions or Escape; countdown still runs.
	var secs:float=model.preparation_seconds_left
	await click_pos(market_pos);await click_pos(ready_pos);await send_escape()
	check(model.recruit_offer==offer and main._choice_mode=="recruit" and not main._market_open,"outside clicks and escape cannot bypass mandatory choice")
	await create_timer(1.2).timeout
	check(model.preparation_seconds_left<secs-0.5,"real countdown continues with modal open")
	var c_rect:Rect2=rect("recruit_choice_1")
	mouse_motion(c_rect.get_center(),false);await frames(5)
	var data:Dictionary=main.get_tooltip_info().get("data",{})
	check(data.get("id","")==offer[1].id and not str(data.get("effect","")).is_empty(),"actual hover shows selected candidate details")
	await capture("05_candidate_hover")
	await click("recruit_choice_1")
	check(model.recruit_offer.is_empty() and main._choice_mode!="recruit" and p.hand.size()==1 and p.hand[0].uid==offer[1].uid,"actual UI selection moves exact candidate entity to hand")
	for j in [0,1,2]:
		check(model.remaining_copies(offer[j].id)==int(before[offer[j].id])-(1 if j==1 else 0),"unselected cards release real pool, selected retained "+offer[j].id)
	await click_pos(c_rect.get_center())
	check(p.hand.size()==1,"double click stale choice cannot duplicate entity")
	check(rect("market").has_area() and not main._market_open,"market unlocked, no unexpected reopening")
	await capture("06_selected_hand")
	await click("market")
	check(main._market_open,"real market opens again after selection")
	await capture("07_market_reopened")
	await click("close_market")
	# Force exactly two eligible candidate species and use a second direct card.
	# No forged choice state, real shortage by allocating all other physical copies.
	var ids:Array=[]
	for id in Cat.CARDS:
		var d:Dictionary=Cat.CARDS[id]
		if d.kind=="dish" and d.cuisine=="赤炉" and d.tier<=3 and model.remaining_copies(id)>0:ids.append(id)
	for j in range(2,ids.size()):
		var id:String=ids[j]
		for k in range(model.remaining_copies(id)):model.players[1].hand.append(model._new_card(id))
	# Restore lack-of-time fixture only after ensuring real hand and offer state.
	var idx:int=await inject_spice()
	await drag("hand_%s"%idx,slot_point(3))
	if not check(model.recruit_offer.size()==2 and main._choice_mode=="recruit","limited stock shows only 2 valid real options"):return
	check(rect("recruit_choice_0").has_area() and rect("recruit_choice_1").has_area() and not rect("recruit_choice_2").has_area(),"no fabricated third candidate")
	await capture("08_two_remaining_candidates")
	var timeout_uids:Array=model.recruit_offer.map(func(c):return c.uid)
	main.battle.time_scale=0.10
	model.advance_lobby_time(model.preparation_seconds_left+1.0)
	if check(await wait_until(func():return model.phase=="service",15),"clock expiry auto-selects and actual service starts"):
		check(model.recruit_offer.is_empty() and main._choice_mode!="recruit" and not rect("recruit_choice_0").has_area(),"timeout removes stale modal")
		check(p.hand.any(func(c):return c.uid in timeout_uids),"auto choice from real reserved candidates remains in hand")
		await capture("09_timeout_actual_service")
		if await wait_until(func():return model.phase=="result",35):
			await capture("10_real_settlement")
	print("FIXTURE_END")
func ck_ui_candidate(i:int,c:Dictionary)->void:
	var id:String="recruit_choice_%s"%i
	check(rect(id).has_area(),"candidate card actual hit rectangle "+id)
	check(c.cuisine=="赤炉" and int(c.tier)<=model.chef_level,"real candidate faction and tier")
	check(main._get_card(id).id==c.id,"candidate display uses authoritative model card")
	var node:Control=main._hit_nodes[id]
	check(not node.find_children("MarketPrice*","Control",true,false).size(),"candidate has no purchase price")
func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	if not await natural():quit(1);return
	await recruit_fixture()
	print("V048_INDEPENDENT_UI failures=",failures)
	change_scene_to_file("res://scenes/main.tscn");await frames(8);model=null
	quit(0 if failures.is_empty() else 1)
