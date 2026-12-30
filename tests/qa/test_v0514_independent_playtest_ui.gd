extends "res://tests/qa/test_v0512_geometry.gd"
const EncyclopediaModel=preload("res://scripts/ui/encyclopedia_catalog.gd")
var compare_frames:int=0
var compare_ids:Dictionary={}
var compare_values:Dictionary={}
var compare_max_gap:float=0.0
var compare_worst:Dictionary={}
var compare_violations:Dictionary={}
var last_drag_ms:Array=[]
var hud_bounds:Array=[]
var timing_count:int=0

func clean_copy(s:String)->String:
	return s.replace("**","").replace("[b]","").replace("[/b]","").replace("\n","").replace(" ","").replace("　","").replace("\t","")
func copy_present(node:Node, expected:String)->bool:
	return clean_copy(displayed_text(node)).contains(clean_copy(expected))

func find_exact_entry(id:String)->void:
	await click("clear_search")
	await click("search")
	for i:int in range(id.length()):
		var ev:=InputEventKey.new()
		ev.pressed=true;ev.unicode=id.unicode_at(i);ev.keycode=ev.unicode
		root.push_input(ev,true)
		await frames(1)
	await frames(2)
	if not check(id in main.get_visible_ids(),"encyclopedia search finds "+id):return
	await click("entry_"+id)
	check(main.get_selected_entry().id==id,"encyclopedia selected "+id)

func check_encyclopedia()->void:
	await click("encyclopedia");await frames(10);main=current_scene
	if not check(main.scene_file_path.ends_with("encyclopedia.tscn"),"actual encyclopedia entry"):return
	await click("category_chef")
	for chef:String in Cat.CHEF_RULES:
		await find_exact_entry(chef)
		var actual:Dictionary=Cat.CHEF_RULES[chef]
		var exclusive:Dictionary=Cat.TALENT_RULES[Cat.EXCLUSIVE_TALENTS[chef]]
		check(main.get_selected_entry().effect==actual.effect,"catalog chef effect "+chef)
		check(copy_present(main._detail_layer,actual.effect),"visible actual chef passive "+chef)
		check(copy_present(main._detail_layer,exclusive.effect),"visible actual exclusive effect "+chef)
		if chef=="human_female" or chef=="tide" or chef=="ember":await capture("encyclopedia_chef_"+chef)
	await click("category_talent")
	for key:String in Cat.TALENT_RULES:
		var actual:Dictionary=Cat.TALENT_RULES[key]
		await find_exact_entry(actual.id)
		check(main.get_selected_entry().effect==actual.effect,"catalog talent data "+actual.id)
		check(copy_present(main._detail_layer,actual.effect),"visible actual talent "+actual.id)
		if actual.id in ["kaimenjianxi","jinbangmanjie","shengshixi","sijiliuxiang","mingchuzhaoke"]:await capture("encyclopedia_talent_"+actual.id)
	await click("back");await frames(5);main=current_scene
	check(main.scene_file_path.ends_with("main.tscn"),"encyclopedia returns actual lobby")

func drag_fast(start:Vector2,dest:Vector2)->void:
	mouse_motion(start,false);mouse_button(start,true);await frames(1)
	mouse_motion(start.lerp(dest,0.18),true);await frames(1)
	mouse_motion(dest,true);await frames(1)
	mouse_button(dest,false)
	var start_time:int=Time.get_ticks_msec()
	await frames(1)
	last_drag_ms.append(Time.get_ticks_msec()-start_time)

func fresh_deploy(p:Dictionary,index:int,slot:int)->void:
	var source:=rect("market_%s"%index)
	if not check(source.has_area(),"fresh draggable market_"+str(index)):return
	var uid:int=p.market[index].uid
	var gold:int=p.gold
	await drag_fast(source.get_center(),slot_point(slot))
	check(p.slots[slot].get("uid",-1)==uid,"fresh market exact UID deployed slot "+str(slot))
	check(p.gold==gold-3,"fresh trade exact gold")
	check(main._market_open and main._market_requested and rect("market_0").has_area(),"market restored by next frame without animation wait")
	timing_count+=1

func record_hud(stage:String)->void:
	var arts:=visible_nodes("BoardDishArt",main._board_layer)
	for a:TextureRect in arts:
		var n:Control=a.get_parent()
		var bar:Control=n.get_node("DishPortions")
		var med:Control=n.get_node("DishLevelMedallion")
		var uid:int=int(main._get_card(str(n.name)).get("uid",-1))
		var coords:Array=[]
		for r:Control in [med,bar]:
			var rr:=Rect2(n.position+r.position,r.size)
			coords.append([rr.position.x,rr.position.y,rr.size.x,rr.size.y])
		var own:bool=n.name.begins_with("slot_")
		var slot:int=int(n.get_meta("visual_slot",-1))
		hud_bounds.append({"stage":stage,"own":own,"slot":slot,"uid":uid,"rects":coords})
		check(Rect2(Vector2.ZERO,Vector2(1672,941)).encloses(main._world_rect(Rect2(n.position+med.position,med.size))),stage+" visible badge in screen "+n.name)
		check(absf(med.position.x+med.size.x-bar.position.x-DishPortionBarOverlap())<1.1,stage+" HUD remains joined "+n.name)
	audit_geometry(stage)

func DishPortionBarOverlap()->float:
	return float(preload("res://scripts/ui/dish_portion_bar.gd").JOIN_OVERLAP)

func rect_gap(a:Rect2,b:Rect2)->float:
	return Vector2(maxf(0,maxf(a.position.x-b.end.x,b.position.x-a.end.x)),maxf(0,maxf(a.position.y-b.end.y,b.position.y-a.end.y))).length()

func on_compare_event(e:Dictionary)->void:
	if str(e.type)!="compare":return
	compare_values[int(e.guest_id)]=e.duplicate(true)

func audit_compare()->void:
	var presenter=main.battle
	var observed:Dictionary={}
	for group:Control in presenter._compare_nodes:
		if not is_instance_valid(group) or group.is_queued_for_deletion() or not group.visible or group.modulate.a<0.1:continue
		var gid:int=int(group.get_meta("guest_id",-1))
		var body:Rect2=presenter._guest_body_rect(gid)
		if not body.has_area():continue
		var r:Rect2=group.get_meta("layout_rect",Rect2(group.position,group.size))
		var gap:float=rect_gap(r,body)
		var screen:Rect2=main._world_rect(r)
		var outside:bool=not Rect2(0,0,1672,941).encloses(screen)
		var far:bool=gap>100.0
		if gap>compare_max_gap:
			compare_max_gap=gap;compare_worst={"gid":gid,"body":str(body),"group":str(r),"screen":str(screen)}
		compare_ids[gid]=true;compare_frames+=1
		if outside:compare_violations["outside"]=int(compare_violations.get("outside",0))+1
		if far:compare_violations["far"]=int(compare_violations.get("far",0))+1
		if observed.has(gid):compare_violations["duplicate"]=int(compare_violations.get("duplicate",0))+1
		observed[gid]=true
		if compare_values.has(gid):
			var e:Dictionary=compare_values[gid]
			for child:Control in group.get_children():
				if not child.name.begins_with("ComparisonScore_"):continue
				var side:String=child.name.get_slice("_",1)
				var score:int=int(e.get("scores",{}).get(side,-1))
				var need:int=int(e.get("requirement",0))
				if score!=int(child.get_meta("effective",-10)) or need!=int(child.get_meta("requirement",-10)):
					compare_violations["score_mismatch"]=int(compare_violations.get("score_mismatch",0))+1

func fixture_card_ids()->Array:
	var ids:Array=[]
	for key:String in Cat.CARDS:
		var c:Dictionary=Cat.CARDS[key]
		if c.kind=="dish" and c.cuisine!=model.banned_cuisine and int(c.tier)==1:ids.append(key)
	for key:String in Cat.CARDS:
		var c:Dictionary=Cat.CARDS[key]
		if c.kind=="dish" and c.cuisine!=model.banned_cuisine and int(c.tier)==2:ids.append(key)
	return ids

func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg:String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	check(main.find_children("*","Label",true,false).any(func(l):return l.is_visible_in_tree() and l.text=="v0.5.14"),"actual lobby v0.5.14")
	await capture("00_lobby_version")
	await check_encyclopedia()
	await click("match_size_2");await click("start");await frames(10);main=current_scene;model=main.state
	for chef:String in Cat.CHEF_RULES:
		await click("chef_"+chef)
		var data:Dictionary=Cat.CHEF_RULES[chef]
		check(copy_present(main.lifecycle,data.effect),"actual chef selection copy "+chef)
		check(copy_present(main.lifecycle,Cat.TALENT_RULES[Cat.EXCLUSIVE_TALENTS[chef]].effect),"actual chef 6-level selection copy "+chef)
		if chef=="human_female" or chef=="ember":await capture("selection_"+chef)
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"natural real lobby -> selection -> prep"):quit(1);return
	main._test_fast=false
	# Natural first purchase/deploy. All deterministic injection starts only after it.
	await open_market()
	var market_idx:int=model.market.find_custom(func(c):return c.get("kind","")=="dish")
	if market_idx<0:
		await click("refresh")
		market_idx=model.market.find_custom(func(c):return c.get("kind","")=="dish")
	if check(market_idx>=0,"ordinary available dish"):await fresh_deploy(model.players[0],market_idx,0)
	await capture("01_natural_purchase")
	print("FIXTURE_BEGIN controlled legal available tier-I offers, fixed preparation budget and empty placement cells")
	var p:Dictionary=model.players[0]
	var q:Dictionary=model.players[1]
	var ids:Array=fixture_card_ids()
	if not check(ids.size()>=7,"fixture available tier I dishes"):quit(1);return
	p.talents=[];p.gold=40;p.hand=[];p.slots=Board.empty_slots();p.chef_level=6;model._refresh_level(0);p.talent_offer=[]
	for i:int in range(p.market.size()):p.market[i]=model._new_card(ids[i])
	model.changed.emit();await frames(4)
	if not main._market_open:await open_market()
	# Important: sequential extra clicks start immediately after first pointer-up plus one frame.
	await fresh_deploy(p,0,0)
	await fresh_deploy(p,1,1)
	await fresh_deploy(p,2,2)
	check(timing_count>=4 and p.slots.filter(func(c):return not c.is_empty()).size()==3,"three immediate drags succeeded independently")
	check(p.hand.is_empty(),"no erroneous hand purchase during board drags")
	await capture("02_rapid_market_three_placements")
	# Drag stale UID; replace market offer after press but before release.
	var source:=rect("market_3").get_center()
	var destination:=slot_point(3)
	mouse_motion(source,false);mouse_button(source,true);await frames(1)
	mouse_motion(source.lerp(destination,0.18),true);await frames(1)
	var stale_uid:int=p.market[3].uid
	p.market[3]=model._new_card(ids[5])
	model.changed.emit();await frames(1)
	var frozen:Dictionary=data_snapshot(p)
	mouse_motion(destination,true);await frames(1);mouse_button(destination,false);await frames(2)
	check(own_inventory_unchanged(p,frozen) and p.market[3].uid!=stale_uid,"stale drag cannot acquire replacement or charge")
	check(main._market_open,"stale drag restores market")
	# Actual invalid inner bend target.
	var forbidden:Dictionary=data_snapshot(p)
	await drag_fast(rect("market_4").get_center(),logical(main._world_point(ServicePresenter.DEFAULT_B[9])))
	check(own_inventory_unchanged(p,forbidden),"blocked bend market drag atomic rejection")
	await click("pool_stock_button")
	if check(main.pool_panel.visible,"stock modal opens"):
		var snap:Dictionary=data_snapshot(p)
		var close:Control=main.pool_panel.find_child("PoolClose",true,false)
		if is_instance_valid(close):
			await click_pos(close.get_global_transform_with_canvas()*(close.size*0.5))
			check(own_inventory_unchanged(p,snap) and main._market_open,"stock close no transaction through underlying market")
	await close_market()
	# Dense fresh legal fixture for all targeted left placements and representative high-serving bars.
	p.gold=40;p.hand=[];p.slots=Board.empty_slots();q.hand=[];q.slots=Board.empty_slots()
	q.chef_level=6;model._refresh_level(1);q.talents=[];p.talents=[]
	model.round_number=5
	for side:Dictionary in [p,q]:
		for j:int in range(7):
			var index:int=[0,1,2,3,5,8,13][j]
			var c:Dictionary=model._new_card(ids[j])
			model._add_level(c,[132,30,7,3,18,1,121][j]-1)
			if j==0:
				c.awakened=true;c.copies=4;c.merge_progress=3
			side.slots[index]=c
	# Give full current slots and keep stable tooltip UI.
	model.changed.emit();await frames(4)
	record_hud("prep")
	await capture("03_dense_left_hud_prep")
	# Lower attractiveness for varied compare failures before actual reservation; preserve public board shape.
	for side:Dictionary in [p,q]:
		for d:Dictionary in side.slots:
			if not d.is_empty():
				d.level=1;d.copies=1;d.awakened=false;d.merge_progress=0;d.attraction=1
	model.changed.emit();await frames(3)
	if not q.confirmed:model.confirm_ready(1)
	for pair:Dictionary in model.pairings:pair.guest_specs=Sim.make_guest_specs(5,715,11)
	main.battle.battle_event.connect(on_compare_event)
	await open_market()
	var held:=rect("market_0").get_center()
	mouse_motion(held,false);mouse_button(held,true);await frames(1)
	model.advance_lobby_time(model.preparation_seconds_left+1.0)
	if not check(await wait_until(func():return model.phase=="service" and not main._visual_result.is_empty(),15),"actual prep expires to service"):quit(1);return
	var before_release:Dictionary=data_snapshot(p)
	mouse_button(held,false);await frames(2)
	check(own_inventory_unchanged(p,before_release),"cross-phase stale pointer release cannot buy")
	check(main._market_open,"market intent across actual service")
	await close_market()
	while model.phase=="service" and main._visual_result.is_empty():await frames(1)
	record_hud("service")
	await capture("04_service_initial")
	var captured:int=0
	var deadline:int=Time.get_ticks_msec()+45000
	while model.phase=="service" and Time.get_ticks_msec()<deadline:
		await RenderingServer.frame_post_draw
		audit_compare()
		if compare_frames>0 and captured<3 and compare_frames>captured*40:
			await capture("05_real_compare_"+str(captured));captured+=1
	check(compare_frames>0 and compare_ids.size()>=2,"real comparison UI across multiple guests")
	check(not compare_violations.has("outside"),"comparison group never outside visible screen")
	check(not compare_violations.has("far"),"comparison hints stay within 100 design pixels of real guest")
	check(not compare_violations.has("duplicate"),"at most one group per actual guest")
	check(not compare_violations.has("score_mismatch"),"visible comparison score source and threshold equal simulator event")
	var status:Dictionary={"huds":hud_bounds,"compare_frames":compare_frames,"unique_guests":compare_ids.size(),"max_gap":compare_max_gap,"worst":compare_worst,"compare_violations":compare_violations,"rapid_drag_frame_ms":last_drag_ms,"fails":failures}
	print("V0514_QA_INDEPENDENT_UI "+JSON.stringify(status))
	var path:=ProjectSettings.globalize_path("res://userdata/qa/"+capture_folder+"/metrics.json")
	var file:=FileAccess.open(path,FileAccess.WRITE)
	if file!=null:file.store_string(JSON.stringify(status))
	var audio:Node=root.get_node_or_null("GameAudio")
	if audio!=null:audio.stop_all()
	quit(0 if failures.is_empty() else 1)
