extends "res://tests/qa/test_production_v0410_independent_ui.gd"
# Independent interaction regression using actual viewport mouse events.
# Deterministic legal inventory is injected only after ordinary player entry.
var growth:Array=[]
var seen_flights:Array=[]
var service_events:Array=[]
var link_flights:Dictionary={}
var actual_link_events:int=0
var link_pending:bool=false
var link_captured:bool=false
var guest_detail_checked:bool=false
var badge_checks:int=0
var compare_checks:int=0
func fresh_market(p:Dictionary,index:int,id:String)->int:
	p.market[index]=model._new_card(id)
	model.changed.emit()
	return int(p.market[index].uid)
func active_market()->bool:
	return main._market_open and rect("market_0").has_area()
func open_market()->void:
	if not main._market_open:await click("market")
func close_market()->void:
	if main._market_open and rect("close_market").has_area():await click("close_market")
func hand_index(uid:int)->int:
	return model.hand.find_custom(func(c):return int(c.get("uid",-1))==uid)
func panel_text()->String:
	var s:String=""
	for n:Node in main._tip_layer.find_children("*","Label",true,false):
		if not n.is_queued_for_deletion() and n.is_visible_in_tree():s+="\n"+n.text
	for n:Node in main._tip_layer.find_children("*","RichTextLabel",true,false):
		if not n.is_queued_for_deletion() and n.is_visible_in_tree():s+="\n"+n.get_parsed_text()
	return s
func visible_nodes(pattern:String,scope:Node=null)->Array:
	return (main if scope==null else scope).find_children(pattern,"Node",true,false).filter(func(n):return not n.is_queued_for_deletion() and (not n is CanvasItem or n.is_visible_in_tree()))
func click_market_drag(index:int,slot:int)->void:
	if not main._market_open:await click("market")
	await drag("market_%s"%index,slot_point(slot))
func data_snapshot(p:Dictionary)->Dictionary:
	return {"gold":p.gold,"hand":p.hand.duplicate(true),"market":p.market.duplicate(true),"slots":p.slots.duplicate(true)}
func own_inventory_unchanged(p:Dictionary,before:Dictionary)->bool:
	return p.gold==before.gold and p.hand==before.hand and p.market==before.market and p.slots==before.slots
func prep_expire()->void:
	model.advance_lobby_time(maxf(1.0,model.preparation_seconds_left+1.0))
	await wait_until(func():return model.phase=="service",8)
	await frames(2)
func box(n:Control)->Rect2:
	var x:Transform2D=n.get_global_transform_with_canvas()
	var a:Vector2=x*Vector2.ZERO
	var b:Vector2=x*n.size
	return Rect2(a,b-a).abs()
func current_growth_nodes()->Array:
	return visible_nodes("DishGrowthFlight*")
func audit_precise_growth(source:int,target:int,before:int,after:int,start:int,rendered:bool)->void:
	var matches:Array=growth.slice(start).filter(func(e):return int(e.get("source_uid",-1))==source and int(e.get("target_uid",-1))==target and e.get("effect_kind","")=="level")
	check(matches.size()==1,"real cross-dish growth event, exactly once")
	if not matches.is_empty():
		var e:Dictionary=matches[0]
		check(int(e.amount)==1 and int(e.after_level)==int(e.before_level)+1 and int(e.before_level)>=before and int(e.after_level)<=after,"cross-dish event true values")
		var visuals:Array=current_growth_nodes()
		if rendered:
			check(visuals.any(func(n):return int(n.get_meta("source_uid",-1))==source and int(n.get_meta("target_uid",-1))==target),"actual visible growth flight has source/target UID")
func audit_service_event(e:Dictionary)->void:
	service_events.append(e.duplicate(true))
	if e.type!="passive" or e.get("display_source_kind","")!="dish" or int(e.get("amount",0))<=0:return
	var suid:int=int(e.get("source_uid",-1))
	var tuid:int=int(e.get("target_uid",-1))
	if suid<0 or tuid<0 or suid==tuid:return
	actual_link_events+=1
	var candidates:Array=visible_nodes("DishLinkFlight*")
	var new_nodes:Array=candidates.filter(func(n):return int(n.get_meta("source_uid",-1))==suid and int(n.get_meta("target_uid",-1))==tuid and not link_flights.has(n.get_instance_id()))
	check(new_nodes.size()==1,"actual cross-dish passive produces exactly one link flight")
	for n:Node in new_nodes:link_flights[n.get_instance_id()]=true
	if not new_nodes.is_empty():link_pending=true
func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg:String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	await click("match_size_2");await click("start");await frames(10);main=current_scene;model=main.state
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"actual lobby, choose chef, load, prep"):quit(1);return
	await open_market()
	var ni:int=-1
	for k in range(model.market.size()):
		if model.market[k].kind=="dish":ni=k;break
	if ni<0:
		await click("refresh")
		for k in range(model.market.size()):
			if model.market[k].kind=="dish":ni=k;break
	if not check(ni>=0,"actual natural dish available"):quit(1);return
	var natural_uid:int=model.market[ni].uid
	await drag("market_%s"%ni,slot_point(0))
	check(model.slots[0].get("uid",-1)==natural_uid,"real natural market purchase/drag")
	check(active_market(),"naturally successful direct deploy automatically restores market")
	await capture("01_natural_market_reopened")
	await close_market()
	print("FIXTURE_BEGIN legal seeded market and opposing stock, actual controller actions")
	model.banned_cuisine="镜湖"
	for row:Dictionary in model.players:
		row.hand=[];row.slots=Board.empty_slots();row.market=[{},{},{},{},{}]
		row.reserved_next=[];row.reserved_market=[];row.recruit_offer=[];row.talent_offer=[];row.talents=[];row.talent_pending=0;row.gold=100
		row.confirmed=false
	var p:Dictionary=model.players[0]
	var q:Dictionary=model.players[1]
	p.chef_level=3;model._refresh_level(0)
	q.confirmed=true
	q.slots[6]=model._new_card("guihuabing")
	q.slots[6].copies=3;q.slots[6].merge_progress=2;model._add_level(q.slots[6],2)
	q.hand.append(model._new_card("guihuabing"))
	q.market[0]=model._new_card("guihuabing")
	p.market[0]=model._new_card("zhimaibao")
	p.market[1]=model._new_card("hongtaodunyang")
	p.market[2]=model._new_card("zhimaibao")
	p.market[3]=model._new_card("xiaohuojinghua")
	p.market[4]=model._new_card("yinzaotanfen")
	model.dish_growth_applied.connect(func(e):growth.append(e.duplicate(true)))
	model.changed.emit();await frames(3)
	# Two independent clicks at the same market position purchase current
	# replacement identity each time, never a duplicate or stale card.
	await open_market()
	fresh_market(p,4,"guihuabing");await frames(3)
	var first:int=p.market[4].uid
	var gold0:int=p.gold
	var cost:int=model.market_price(4)
	await click("market_4")
	check(active_market() and p.gold==gold0-cost and hand_index(first)>=0 and p.market[4].uid!=first,"first real click purchases current card exactly once")
	var second:int=p.market[4].uid
	gold0=p.gold;cost=model.market_price(4)
	await click("market_4")
	check(active_market() and p.gold==gold0-cost and hand_index(second)>=0 and p.market[4].uid!=second,"next independent click purchases newly refilled UID exactly once")
	fresh_market(p,4,"yinzaotanfen");await frames(3)
	# Actual Escape cancels a held drag, restores requested market, leaves UID.
	var ep:Vector2=rect("market_0").get_center()
	var ed:Vector2=slot_point(0)
	var cancel_snapshot:Dictionary=data_snapshot(p)
	mouse_motion(ep,false);await frames(2);mouse_button(ep,true);await frames(2);mouse_motion(ep.lerp(ed,0.55),true);await frames(4)
	check(main._dragging,"real market drag active for Escape")
	await send_escape()
	mouse_button(ed,false);await frames(4)
	check(main._match_menu_open and main._market_requested and not main._dragging,"Escape cancels held drag while opening actual menu")
	await send_escape()
	check(active_market() and not main._dragging and own_inventory_unchanged(p,cancel_snapshot),"Escape cancels drag without transaction then restores original market")
	var lamb_uid:int=p.market[1].uid
	await click_market_drag(1,4)
	check(active_market() and p.slots[4].get("uid",-1)==lamb_uid,"actual paid source deploy restores open market")
	var dish_uid:int=p.market[0].uid
	await click_market_drag(0,0)
	check(active_market() and p.slots[0].get("uid",-1)==dish_uid,"actual recipient deploy restores market")
	var level:int=p.slots[0].level
	var start:int=growth.size()
	var gold_before:int=p.gold
	await click_market_drag(2,3)
	check(active_market() and p.slots[0].uid==dish_uid and p.slots[0].level==level+2 and p.gold==gold_before-3,"actual off-target merge auto-reopens and retains UID")
	audit_precise_growth(lamb_uid,dish_uid,level,int(p.slots[0].level),start,false)
	await capture("02_merge_and_real_link")
	# Invalid drag from old shop slot must be atomic, no ghost signal.
	var before:Dictionary=data_snapshot(p)
	start=growth.size()
	await drag("market_3",logical(Vector2(800,195)))
	check(active_market() and own_inventory_unchanged(p,before) and growth.size()==start,"illegal drag restores current market, no mutation or fake growth")
	var season_uid:int=p.market[3].uid
	level=int(p.slots[0].level)
	start=growth.size()
	await click_market_drag(3,0)
	check(active_market() and p.slots[0].level==level+1 and p.market[3].get("uid",-1)!=season_uid,"targeted real seasoning restores market with actual gain")
	check(growth.slice(start).any(func(e):return e.get("source_kind","")=="seasoning" and e.get("source_id","")=="xiaohuojinghua" and int(e.get("source_uid",-2))==-1 and int(e.get("target_uid",-2))==dish_uid and int(e.get("amount",0))==1),"real seasoning source and target growth event")
	await capture("03_after_targeted_seasoning")
	# A normal direct spell is not the forced choice exception; it returns to market.
	fresh_market(p,3,"shiweixiang");await frames(3)
	var refreshes:int=p.free_refreshes
	await click_market_drag(3,0)
	check(active_market() and p.free_refreshes==refreshes+2,"ordinary direct seasoning restores market and resolves true two free refreshes")
	# Popup close cannot click through to shop/card under it.
	var popup_snapshot:Dictionary=data_snapshot(p)
	await click("pool_stock_button")
	check(main.pool_panel.visible,"real stock overlay opens")
	var popup_close:Control=main.pool_panel.find_child("PoolClose",true,false)
	if check(is_instance_valid(popup_close),"actual stock overlay close button"):
		await click_pos(popup_close.get_global_transform_with_canvas()*(popup_close.size*0.5))
		check(not main.pool_panel.visible and active_market() and own_inventory_unchanged(p,popup_snapshot),"stock overlay closes without transaction or losing market")
	# Throw direct three-choice seasoning; forced selection intentionally closes market.
	await click_market_drag(4,0)
	check(not main._market_open and not main._market_requested and model.recruit_offer.size()==3 and rect("recruit_choice_0").has_area(),"forced recruit closes market and blocks ordinary actions")
	var offered:int=model.recruit_offer[0].uid
	await click("recruit_choice_0")
	check(model.recruit_offer.is_empty() and p.hand.any(func(c):return int(c.uid)==offered) and not main._market_open,"real forced recruit selection leaves market closed by rule")
	await capture("04_recruit_choice_complete")
	# Explicit closed market remains closed for play from ordinary hand.
	p.hand.append(model._new_card("guihuabing"))
	var ordinary_uid:int=p.hand.back().uid
	model.changed.emit();await frames(3)
	await drag("hand_%s"%hand_index(ordinary_uid),slot_point(2))
	check(not main._market_open and not main._market_requested and p.slots[2].uid==ordinary_uid,"card played from hand with explicit closed market stays closed")
	# Open market and upgrade -> forced talent, then actual selection.
	await open_market()
	check(rect("upgrade").has_area(),"actual upgrade reachable while market visible")
	var old_chef:int=p.chef_level
	await click("upgrade")
	check(p.chef_level==old_chef+1 and not main._market_open and not main._market_requested and rect("talent_choice_0").has_area(),"actual upgrade opens forced talent and closes market")
	await click("talent_choice_0")
	check(p.talent_offer.is_empty() and not main._market_open,"real talent choice completes independent of market persistence")
	await capture("05_forced_talent_complete")
	# Compact hover shows current normal effects only; pin retains both.
	await hover("slot_0")
	var hover_text:String=panel_text()
	var hover_area:float=main._tip_bounds.get_area()
	check(not bool(main.get_tooltip_info().get("pinned",true)) and not hover_text.contains("觉醒后") and hover_text.contains("卡牌效果") and not visible_nodes("CompactHoverInspector").is_empty(),"normal hover compact with current effect only")
	await capture("06_compact_normal_hover")
	await click("slot_0")
	var full_text:String=panel_text()
	check(bool(main.get_tooltip_info().get("pinned",false)) and full_text.contains("觉醒后") and main._tip_bounds.get_area()>hover_area and not visible_nodes("PinnedInspector").is_empty(),"click expands complete awakening comparison")
	await capture("07_expanded_awake_comparison")
	mouse_motion(logical(Vector2(800,155)),false);await frames(3)
	check(main.get_tooltip_info().get("pinned",false),"clicked fixed panel survives pointer exiting card")
	await click_pos(logical(Vector2(800,105)))
	# With market explicitly closed, a real third physical hand merge shows
	# a visible board-to-board link. No duplicate from repeated redraw.
	p.hand.append(model._new_card("zhimaibao"))
	var third_uid:int=p.hand.back().uid
	model.changed.emit();await frames(3)
	level=int(p.slots[0].level);start=growth.size()
	await drag("hand_%s"%hand_index(third_uid),slot_point(0))
	check(not main._market_open and p.slots[0].copies==3 and p.slots[0].level==level+2,"real third hand merge with visible source and target")
	audit_precise_growth(lamb_uid,dish_uid,level,int(p.slots[0].level),start,true)
	await capture("07a_real_prep_link")
	var prior_ids:Array=current_growth_nodes().map(func(n):return n.get_instance_id())
	var growth_before:int=growth.size()
	model.changed.emit();model.changed.emit();await frames(2)
	check(growth.size()==growth_before and current_growth_nodes().all(func(n):return n.get_instance_id() in prior_ids),"rerender emits no new growth event or duplicate flight")
	# Fourth physical same-name purchase awakens original bread.
	await open_market()
	for n in [3]:
		fresh_market(p,n,"zhimaibao");await frames(2);await click_market_drag(n,0)
		check(active_market(),"same-name cumulative awakening drop auto restores market")
	var awidx:int=hand_index(dish_uid)
	check(awidx>=0 and p.hand[awidx].awakened,"actual fourth physical purchase returns gold bread to hand")
	await close_market()
	if awidx>=0:
		await hover("hand_%s"%awidx)
		check(panel_text().contains("已觉醒") and not panel_text().contains("觉醒前") and not main.get_tooltip_info().get("pinned",true),"awakened hand hover shows current effect, not previous")
		await capture("07b_compact_awakened_hand")
		await click("hand_%s"%awidx)
		check(main.get_tooltip_info().get("pinned",false) and panel_text().contains("觉醒前"),"click gold hand card expands complete ordinary comparison")
		await capture("07c_pinned_awakened_hand")
		await click_pos(logical(Vector2(800,105)))
		await drag("hand_%s"%hand_index(dish_uid),slot_point(0))
		check(not main._market_open and p.slots[0].uid==dish_uid and p.slots[0].awakened,"gold re-deployment unchanged, closed market stays closed")
	# Opponent roster and detail cannot disclose hidden hand/market/progress.
	await click("player_1")
	check(not rect("inspect_hand_0").has_area() and not rect("inspect_market_0").has_area(),"opponent hand and shop hidden")
	var enemy:Dictionary=main._get_card("inspect_board_0")
	check(not enemy.has("merge_progress") and not enemy.has("copies"),"opponent incomplete awakening private")
	await hover("inspect_board_0")
	check(not panel_text().contains("觉醒进度"),"opponent compact hover hides merge progress")
	await click("inspect_board_0")
	check(not panel_text().contains("觉醒进度") and not main.get_tooltip_info().get("data",{}).has("merge_progress"),"opponent pinned expanded detail still hides progress")
	await capture("08_opponent_privacy")
	await click("close_inspect")
	q.confirmed=false
	check(model.confirm_ready(1),"R1 actual enemy board locked")
	# Actual market click held through preparation deadline: release is stale.
	await open_market()
	# The explicit ready control is reachable from an open market; cancellation
	# restores actual shopping while retaining original intent.
	check(rect("ready").has_area(),"ready accessible inside open market")
	await click("ready")
	check(model.ready_seconds_left>0.0 and not main._market_open and main._market_requested and rect("cancel_ready").has_area(),"market temporarily hidden during actual readiness lock")
	await click("cancel_ready")
	check(model.phase=="prep" and active_market() and main._market_requested,"cancel readiness restores original open market")
	var anchor:Vector2=rect("market_0").get_center()
	mouse_motion(anchor,false);await frames(2);mouse_button(anchor,true);await frames(2)
	main._test_fast=true
	await prep_expire()
	check(model.phase=="service" and main._market_open and main._market_requested,"market persists across prep-to-service actual expiry")
	before=data_snapshot(p)
	mouse_button(anchor,false);await frames(4)
	check(own_inventory_unchanged(p,before),"stale pre-phase click cannot buy/alter economy")
	main.battle.time_scale=0.20
	await capture("09_market_service_persists")
	# Through actual service/result/next prep. Hold a real shop card until next prep.
	var service_anchor:Vector2=rect("market_1").get_center()
	mouse_motion(service_anchor,false);await frames(2);mouse_button(service_anchor,true);await frames(2)
	if not check(await wait_until(func():return model.phase=="prep" and model.round_number==2,25),"ordinary actual service/result advances next prep"):quit(1);return
	check(main._market_open and main._market_requested and rect("market_1").has_area(),"new prep automatically restores original open market")
	before=data_snapshot(p)
	mouse_button(service_anchor,false);await frames(4)
	check(own_inventory_unchanged(p,before),"stale service click cannot affect newly refilled next-round market")
	await capture("10_market_next_prep")
	# Prepare a real R2 enemy and own dish spread for service safe-zone checks.
	await close_market()
	q.confirmed=true
	q.slots=Board.empty_slots()
	for n in [0,4,6,8]:
		q.slots[n]=model._new_card("guihuabing")
		model._add_level(q.slots[n],119 if n==0 else 11)
	p.slots=Board.empty_slots()
	p.slots[0]=model._new_card("kaozaojianbing");model._add_level(p.slots[0],5)
	p.slots[1]=model._new_card("zhimaibao");model._add_level(p.slots[1],11)
	p.slots[2]=model._new_card("mizhili");model._add_level(p.slots[2],5)
	p.slots[8]=model._new_card("guihuabing");model._add_level(p.slots[8],35)
	model.changed.emit()
	main.battle.battle_event.connect(audit_service_event)
	# The confirmed fixture must be locked through real confirm, not stale snapshot.
	q.confirmed=false
	q.chef_level=5;model._refresh_level(1)
	check(model.confirm_ready(1),"R2 opponent real lock")
	var pair:Dictionary=model.human_pair()
	for pp:Dictionary in model.pairings:
		pp.guest_specs=[]
		for n in range(8):
			pp.guest_specs.append({"species":"moon_rabbit","initial_requirement":100 if n<2 else 1,"entry_tick":n*4,"direction":"L" if n%2==0 else "R"})
	# Start a real drag then time out during it. No stale drop may affect service.
	await open_market()
	var start_p:Vector2=rect("market_0").get_center()
	var d:Vector2=slot_point(1)
	mouse_motion(start_p,false);await frames(2);mouse_button(start_p,true);await frames(2)
	mouse_motion(start_p.lerp(d,0.55),true);await frames(4)
	check(main._dragging,"actual held drag starts before prep deadline")
	await prep_expire()
	check(model.phase=="service" and main._market_requested and main._market_open and not main._dragging,"phase change cancels drag and restores requested market")
	before=data_snapshot(p)
	mouse_motion(d,true);await frames(1);mouse_button(d,false);await frames(4)
	check(own_inventory_unchanged(p,before),"stale dragged card cannot deploy/buy/sell across phase")
	await close_market()
	check(not main._market_requested and not main._market_open,"explicit close clears market intent")
	main.battle.time_scale=0.25
	var summary:Rect2=rect("round_summary")
	check(summary.has_area() and summary.position.x>root.size.x*0.80,"round summary at right safe HUD strip")
	for i in range(Board.SLOT_COUNT):
		var id:String="opponent_%s"%i
		var r:Rect2=rect(id)
		if not r.has_area():continue
		check(not r.intersects(summary),id+" enemy dish click area not obscured by detail button")
		var parent:Control=main._hit_nodes.get(id,null)
		if is_instance_valid(parent):
			var bar:Control=parent.find_child("DishPortions",true,false)
			if is_instance_valid(bar):check(not box(bar).intersects(summary),id+" portion HUD does not overlap right detail button")
	await capture("11_summary_safe_zone")
	await click("round_summary")
	check(main._summary_open and rect("close_round_summary").has_area(),"right-side relocated detail button still shows actual last-round summary")
	await click("close_round_summary")
	check(not main._summary_open,"details close normally")
	var deadline:int=Time.get_ticks_msec()+25000
	while model.phase=="service" and Time.get_ticks_msec()<deadline:
		var badges:Array=[]
		for g:Dictionary in main.battle._guests.values():
			var badge:Control=g.get("badge") as Control
			if is_instance_valid(badge) and badge.visible:badges.append(badge)
		var hints:Array=main.battle._compare_nodes.filter(func(n):return is_instance_valid(n) and n.visible and not n.is_queued_for_deletion())
		var actual_obstacles:Array=main._battle_hud_obstacles_world()
		for g:Dictionary in main.battle.get_guest_targets():
			if g.body_rect.has_area():actual_obstacles.append(g.body_rect)
		if badges.size()>=2 and badge_checks<1:
			var reserved:Array=actual_obstacles.duplicate()
			for n:Control in badges:
				check(n.has_meta("layout_rect"),"guest heart carries actual layout placement")
				var r:Rect2=n.get_meta("layout_rect",Rect2())
				check(r.has_area(),"guest heart full icon extent present")
				check(reserved.all(func(a):return not r.intersects(a)),"guest heart/icons avoid actual portion HUD, guest bodies, prior badges")
				reserved.append(r)
			badge_checks+=1
			await capture("12_guest_badges")
		if not hints.is_empty() and compare_checks<1:
			var reserved:Array=actual_obstacles.duplicate()
			for n:Control in badges:
				var r:Rect2=n.get_meta("layout_rect",Rect2())
				if r.has_area():reserved.append(r)
			for n:Control in hints:
				var r:Rect2=n.get_meta("layout_rect",Rect2())
				check(r.has_area() and reserved.all(func(a):return not r.intersects(a)),"comparison popup avoids actual dish and guest/badge rectangles")
				reserved.append(r)
				var gid:int=int(n.get_meta("guest_id",-1))
				var history:Array=service_events.filter(func(e):return e.type=="compare" and int(e.get("guest_id",-2))==gid)
				if not history.is_empty():
					var e:Dictionary=history.back()
					for token:Control in n.find_children("ComparisonScore_*","Control",true,false):
						var side:String=token.name.get_slice("_",1)
						var score:int=int(e.scores.get(side,-1))
						var need:int=int(e.requirement)
						check(int(token.get_meta("effective",-2))==score and int(token.get_meta("requirement",-1))==need and int(token.get_meta("gap",-1))==maxi(0,need-score),"visible compare icon actual score, requirement, gap")
			compare_checks+=1
			await capture("13_compare_layout")
		if badge_checks>0 and compare_checks>0 and not guest_detail_checked:
			var targets:Array=main.battle.get_guest_targets()
			for g:Dictionary in targets:
				var pos:Vector2=logical(main._world_point(g.body_rect.get_center()))
				if pos.x<100 or pos.x>root.size.x-100:continue
				mouse_motion(pos,false);await frames(2)
				if main.get_tooltip_info().get("type","")!="guest":continue
				check(not main.get_tooltip_info().get("pinned",true),"actual guest hover is compact")
				mouse_button(pos,true);await frames(1);mouse_button(pos,false);await frames(3)
				check(main.get_tooltip_info().get("type","")=="guest" and main.get_tooltip_info().get("pinned",false),"actual guest click pins expanded details")
				await capture("13b_guest_pinned")
				await click_pos(logical(Vector2(800,105)))
				guest_detail_checked=true
				break
		if link_pending and not link_captured:
			await capture("14_service_source_target_link")
			link_captured=true
		if badge_checks>0 and compare_checks>0 and link_captured and guest_detail_checked:break
		await process_frame
	check(badge_checks>0 and compare_checks>0,"actual guest heart and comparison HUD both rendered")
	await wait_until(func():return model.phase=="prep" and model.round_number==3,30)
	check(actual_link_events>0 and link_flights.size()==actual_link_events and link_captured,"actual source-to-target service link flights all accounted, no duplicate")
	check(guest_detail_checked,"actual guest compact and pinned details exercised")
	check(model.phase=="prep" and model.round_number==3 and not main._market_open and not main._market_requested,"explicit closed market stays closed into subsequent prep")
	print("QA_V055_INTERACTIONS ",JSON.stringify({"fails":failures,"growth_events":growth.size(),"badge_checks":badge_checks,"compare_checks":compare_checks,"service_link_events":actual_link_events,"service_link_visuals":link_flights.size()}))
	quit(0 if failures.is_empty() else 1)
