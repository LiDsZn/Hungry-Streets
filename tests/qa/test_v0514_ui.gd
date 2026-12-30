extends "res://tests/qa/test_v0511_unified_dish_hud.gd"
const Sim=preload("res://scripts/gameplay/service_simulator.gd")
var reserve_count:int=0
var tether_checks:int=0
var sample_count:int=0
var compare_visible:int=0
var compare_hidden:int=0
var bank_count:int=0
var compare_seen:Dictionary={}
var compare_ever_visible:Dictionary={}
var peak_compare:int=0

func proj_map(seat:int,lower:bool)->Dictionary:
	var out:Dictionary={}
	for entry:Dictionary in main._public_prep_display(seat,lower):
		out[int(entry.card.uid)]=int(entry.slot)
	return out

func prep_projection(seat:int,lower:bool)->void:
	var shown:Array=main._public_prep_display(seat,lower)
	var seen:Dictionary={}
	var positions:Array=ServicePresenter.DEFAULT_B if lower else ServicePresenter.DEFAULT_A
	for i:int in range(shown.size()):
		var entry:Dictionary=shown[i]
		var slot:int=entry.slot
		var uid:int=entry.card.uid
		var id:String=("slot_" if lower else "opponent_")+str(i)
		var node:Control=main._hit_nodes[id]
		check(Board.is_local_slot_allowed(slot if lower else Board.rotate_slot(slot)) and not seen.has(slot),"public dummy slot legal unique "+id)
		seen[slot]=true
		check(node.get_meta("visual_slot")==slot and node.position+Vector2(51,40)==positions[slot],"public dish uses real projected grid center "+id)
		check(main._get_card(id).uid==uid and main._public_spell_target(seat,uid)==positions[slot],"public detail and spell target follow same dummy identity")
		check(not main._get_card(id).has("merge_progress") and not main._get_card(id).has("slot"),"no private progress or physical slot exposed")

# Fitted artwork has transparent corners. A bounding-box collision is a
# diagnostic candidate, not a visible collision; sample the real cropped
# texture alpha in the overlap before asserting failure.
func opaque_overlap(art:TextureRect,fitted:Rect2,other:Rect2)->int:
	var intersection:=fitted.intersection(other)
	if not intersection.has_area():return 0
	var img:Image=art.texture.get_image()
	if art.texture is AtlasTexture:
		var atlas:AtlasTexture=art.texture
		img=atlas.atlas.get_image().get_region(Rect2i(atlas.region))
	if img==null or img.is_empty():return ceili(intersection.get_area())
	var visible_count:int=0
	for y:int in range(floori(intersection.position.y),ceili(intersection.end.y)):
		for x:int in range(floori(intersection.position.x),ceili(intersection.end.x)):
			var point:=Vector2(float(x)+0.5,float(y)+0.5)
			if not intersection.has_point(point):continue
			var uv:Vector2=(point-fitted.position)/fitted.size
			var col:int=clampi(floori(uv.x*img.get_width()),0,img.get_width()-1)
			var row:int=clampi(floori(uv.y*img.get_height()),0,img.get_height()-1)
			if img.get_pixel(col,row).a>=16.0/255.0:visible_count+=1
	return visible_count

func audit_geometry(stage:String)->void:
	var arts:Array=visible_nodes("BoardDishArt",main._board_layer)
	var boxes:Array=[]
	var labels:Array=[]
	for n:TextureRect in arts:
		var p:Control=n.get_parent()
		var tr:Vector2=n.texture.get_size()
		var fit:Vector2=tr*minf(n.size.x/tr.x,n.size.y/tr.y)
		var r:=Rect2(p.position+n.position+(n.size-fit)*0.5,fit)
		var bar:Control=p.get_node("DishPortions")
		var med:Control=p.get_node("DishLevelMedallion")
		boxes.append([str(p.name),r,n])
		labels.append([str(p.name),Rect2(p.position+med.position,med.size)])
		if str(p.name).begins_with("slot_"):
			for bound:Rect2 in [Rect2(p.position+med.position,med.size),Rect2(p.position+bar.position,bar.size)]:
				var safe:bool=true
				for x:int in range(floori(bound.position.x),ceili(bound.end.x)+1,2):
					if bound.position.y<ServicePresenter.lower_bank_edge_y(float(x))+9.9:safe=false
				check(safe,stage+" HUD clears projected stone bank "+str(p.name))
				bank_count+=1
		for row:Control in bar.get_children():labels.append([str(p.name),Rect2(p.position+bar.position+row.position,row.size)])
		var screen:Rect2=main._world_rect(r)
		check(screen.position.y>=0 and screen.end.y<=941.0,stage+" food inside projected screen "+str(p.name))
	var clashes:Array=[]
	var rectangles:Array=[]
	for a:Array in boxes:
		for b:Array in labels:
			if a[0]==b[0]:continue
			var area:float=Rect2(a[1]).intersection(b[1]).get_area()
			if area<=0.0:continue
			var opaque:int=opaque_overlap(a[2],a[1],b[1])
			rectangles.append([a[0],b[0],area,opaque])
			if opaque>0:clashes.append([a[0],b[0],area,opaque])
	print("QA_GEOMETRY_RAW_RECTANGLES ",stage," ",JSON.stringify(rectangles))
	check(clashes.is_empty(),stage+" no neighboring visible dish pixels and unified HUD overlap "+str(clashes))

func on_service_event(e:Dictionary)->void:
	if e.type!="reserve":return
	reserve_count+=1
	var g:Dictionary=main.battle._guests[e.guest_id]
	var line:Line2D=g.get("lock_line")
	if not is_instance_valid(line):return
	var center:Vector2=main._service_position(str(e.side),int(e.slot))
	check(absf(line.points[-1].distance_to(center)-10.0)<0.3,"actual reservation tether follows newly projected slot")
	tether_checks+=1

func right_click(pos:Vector2)->void:
	var e:=InputEventMouseButton.new()
	e.position=pos;e.global_position=pos;e.button_index=MOUSE_BUTTON_RIGHT;e.pressed=true;e.button_mask=MOUSE_BUTTON_MASK_RIGHT
	root.push_input(e,true);await frames(1)
	e=InputEventMouseButton.new();e.position=pos;e.global_position=pos;e.button_index=MOUSE_BUTTON_RIGHT;e.pressed=false
	root.push_input(e,true);await frames(1)

func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg:String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	check(str(ProjectSettings.get_setting("application/config/version"))=="0.5.14","authoritative project version set")
	var version_label:bool=false
	for label:Label in main._menu_layer.find_children("*","Label",true,false):
		if label.text=="v0.5.14":version_label=true
	check(version_label,"real lobby displays v0.5.14")
	await capture("00_lobby_version")
	await click("match_size_2");await click("start");await frames(10);main=current_scene;model=main.state
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"real lobby to preparation"):quit(1);return
	main._test_fast=false
	var chef:Dictionary=main._chef_actors["OwnChef"]
	var home:Rect2=ServicePresenter.LOWER_CHEF_AREA
	check(home.position.x>1000 and chef.node.position==home.position and chef.base==home.position,"own chef starts at right empty ground")
	check(chef.bench.position.x>1000 and main._chef_actors["OpponentChef"].node.position==ServicePresenter.UPPER_CHEF_AREA.position,"own bench relocates; enemy chef stays upper left")
	check(main._presenter_chef_source(main._view_side).distance_to(home.position+home.size*Vector2(0.5,0.70))<1.0,"spell presenter source is new chef station")
	for col:int in range(Board.COLUMNS):
		check(ServicePresenter.DEFAULT_B[col].x==ServicePresenter.DEFAULT_B[col+8].x,"lower front/rear aligned "+str(col+1))
		check(ServicePresenter.DEFAULT_A[col].x==ServicePresenter.DEFAULT_A[col+8].x,"upper front/rear aligned "+str(col+1))
	check(not rect("upgrade").intersects(rect("slot_8")),"upgrade no longer covers first rear hitbox")
	check(not rect("own_profile_name").intersects(rect("slot_8")),"profile name no longer covers first rear hitbox")
	var old_chef:Vector2=chef.node.position
	var move_target:=Vector2(1040,754)
	await right_click(logical(main._world_point(move_target)))
	check(await wait_until(func():return chef.node.position.distance_to(old_chef)>25.0,4),"actual right-click movement works from new station")
	check(await wait_until(func():return chef.node.position.distance_to(move_target-Vector2(chef.node.size.x*0.5,chef.node.size.y-5.0))<5.0,5),"actual movement reaches empty ground")
	await right_click(logical(main._world_point(home.position+Vector2(home.size.x*0.5,home.size.y-5.0))))
	check(await wait_until(func():return chef.node.position.distance_to(home.position)<5.0 and chef.cook.visible,6),"chef can return to new right-side cooking base")
	await capture("00_actual_opening")
	var own:Dictionary=model.players[0]
	# Real input fast drops with no idle frame between them; one deliberately
	# coalesced press/release to simulate an OS that skips intermediate motion.
	own.gold=50;model.changed.emit();await frames(2)
	await click("market")
	if not main._market_open:await click("market_toggle")
	check(main._market_open,"market opens for fast pointer stress")
	var sources:Array[int]=[]
	var names:Dictionary={}
	for attempt:int in range(12):
		sources.clear();names.clear()
		for i:int in range(model.market.size()):
			var card:Dictionary=model.market[i]
			if card.get("kind","")=="dish" and not names.has(card.id):
				sources.append(i);names[card.id]=true
		if sources.size()>=2:break
		await click("refresh")
	check(sources.size()>=2,"two actual distinct dish offers available")
	if sources.size()>=2:
		var gold_before:int=model.gold
		for j:int in range(2):
			var source:String="market_%s"%sources[j]
			var target:String="slot_%s"%[0,3][j]
			var uid:int=model.market[sources[j]].uid
			var begin:Vector2=rect(source).get_center()
			var end:Vector2=rect(target).get_center()
			mouse_motion(begin,false);mouse_button(begin,true)
			if j==0:
				mouse_motion(end,true)
				check(main._dragging and not main._market_layer.visible and not rect(source).has_area(),"market hidden instantly and no stale hitbox")
			mouse_button(end,false)
			check(main._market_open and main._market_layer.visible,"market instantly restored after drop")
			check(model.slots[[0,3][j]].get("uid",-1)==uid,"consecutive pointer commits exact offer UID")
		check(model.gold==gold_before-6,"two purchases charge exactly once each")
		var stale_index:int=sources[0]
		var stale_source:String="market_%s"%stale_index
		var stale_begin:Vector2=rect(stale_source).get_center()
		var stale_end:Vector2=rect("slot_2").get_center()
		var stale_uid:int=model.market[stale_index].uid
		mouse_motion(stale_begin,false);mouse_button(stale_begin,true)
		model.refresh_market()
		check(model.market[stale_index].get("uid",-1)!=stale_uid,"market really replenished while pointer held")
		var after_refresh_gold:int=model.gold
		var after_refresh_board:Array=model.slots.duplicate(true)
		mouse_button(stale_end,false)
		check(model.slots==after_refresh_board and model.gold==after_refresh_gold and not main._dragging,"stale held offer cannot buy replacement")
	if main._market_open:await click("market")
	if main._market_open:await click("market_toggle")
	await capture("00_rapid_market")
	# No player-facing phantom price: new first-sale talent must show the
	# actual refund and consume it only on the successful first sale.
	if not own.slots[0].is_empty() and not own.slots[3].is_empty():
		own.talents=["以旧换新"];model.changed.emit();await frames(2)
		for index:int in [0,3]:
			var source:String="slot_%s"%index
			var origin:Vector2=rect(source).get_center()
			var expected:int=3 if index==0 else 1
			check(model.sale_price(own.slots[index])==expected,"authoritative offered sale price")
			mouse_motion(origin,false);mouse_button(origin,true);mouse_motion(origin+Vector2(0,-18),true)
			var sell:Control=main._hit_nodes.get("sell")
			var displayed:bool=false
			if is_instance_valid(sell):
				for label:Label in sell.find_children("*","Label",true,false):
					if label.text==str(expected):displayed=true
			check(displayed,"drag sale control displays current actual sale price")
			var target:Vector2=rect("sell").get_center()
			var gold_before:int=model.gold
			mouse_motion(target,true);mouse_button(target,false)
			check(model.gold==gold_before+expected and own.slots[index].is_empty(),"real sale matches quoted gold exactly")
		own.talents=[]

	own.gold=7;model.changed.emit();await frames(4)
	await click("upgrade")
	check(model.players[0].chef_level==2 and not model.talent_offer.is_empty(),"compact upgrade button executes real level-up")
	if rect("talent_choice_0").has_area():await click("talent_choice_0")
	check(model.talent_offer.is_empty(),"real talent choice closes after compact upgrade");var other:Dictionary=model.players[1]
	model.banned_cuisine="镜湖";model.round_number=12
	for row:Dictionary in [own,other]:
		row.slots=Board.empty_slots();row.hand=[];row.gold=40;row.chef_level=6;model._refresh_level(row.seat)
		row.talents=[];row.talent_offer=[];row.talent_pending=0
		var ids:Array=["qiancengyunta","huachaoyan","luhuobing","wanluquanxi","guihuabing","zhimaibao","xingheyan"]
		for j:int in range(7):
			var i:int=[0,8,1,5,6,13,14][j]
			var dish:Dictionary=model._new_card(ids[j])
			model._add_level(dish,[101,131,4,31,18,102,6][j])
			dish.equipment=Cat.EQUIPMENT[j%Cat.EQUIPMENT.size()]
			dish.merge_progress=j%3;dish.copies=1+j%3
			row.slots[i]=dish
	other.confirmed=false;model.confirm_ready(1)
	model.changed.emit();await frames(5)
	for i:int in range(Board.SLOT_COUNT):
		var id:String="slot_%s"%i
		check(rect(id).has_area()==Board.is_local_slot_allowed(i),"14/16 unchanged placement registry "+id)
		if not Board.is_local_slot_allowed(i):continue
		var node:Control=main._hit_nodes[id]
		check(node.position+Vector2(51,40)==ServicePresenter.DEFAULT_B[i],"true own station center")
		if own.slots[i].is_empty():
			var marker:TextureRect=node.get_node("SlotMarker")
			var expected:Rect2=main._board_tile_rect(i,true)
			check(marker.size==expected.size and marker.position==expected.position and marker.size.x>1.5*marker.size.y and marker.texture!=null,"perspective shallow tile "+id)
	for i:int in range(Board.SLOT_COUNT):
		if not Board.is_local_slot_allowed(i):continue
		var area:=Rect2(ServicePresenter.DEFAULT_B[i]+Vector2(-51,-40),Vector2(102,70))
		for j:int in range(i+1,Board.SLOT_COUNT):
			var other_area:=Rect2(ServicePresenter.DEFAULT_B[j]+Vector2(-51,-40),Vector2(102,70))
			check(not area.intersects(other_area),"legal cell never intersects another or blocked hit rect "+str(i)+":"+str(j))
	prep_projection(1,false)
	var before:=proj_map(1,false)
	# Swap actual hidden positions and redraw. No visible position can change.
	var a:Dictionary=other.slots[0]
	other.slots[0]=other.slots[5]
	other.slots[5]=a
	model.changed.emit();await frames(4)
	check(before==proj_map(1,false),"private real rearrangement leaves entire opponent dummy arrangement unchanged")
	prep_projection(1,false)
	# Spectator projection also uses valid lower-bank stations without private layout.
	main._observed_seat=1;main._render();await frames(3)
	prep_projection(1,true)
	main._observed_seat=0;main._render();await frames(3)
	check(before==proj_map(1,false),"spectator redraw keeps prior observer arrangement stable")
	# Real viewport movement onto free legal cell and back, and blocked bend rejects.
	var uid:int=own.slots[8].uid
	var dest:Vector2=rect("slot_4").get_center()
	var start:Vector2=rect("slot_8").get_center()
	mouse_motion(start,false);await frames(2);mouse_button(start,true);await frames(2)
	for i:int in range(1,9):mouse_motion(start.lerp(dest,i/8.0),true);await frames(1)
	var marker:TextureRect=main._hit_nodes["slot_4"].get_node_or_null("DropMarker")
	check(main._dragging and is_instance_valid(marker) and marker.visible and marker.size==main._board_tile_rect(4,true).size,"actual drag highlighted on same projected tile")
	await capture("00_projected_drag")
	mouse_button(dest,false);await frames(4)
	check(own.slots[4].get("uid",-1)==uid,"actual drag legal cell matches display")
	await drag("slot_4",rect("slot_8").get_center())
	check(own.slots[8].get("uid",-1)==uid,"actual return drag to deepest left rear")
	var old:Array=own.slots.duplicate(true)
	await drag("slot_8",logical(main._world_point(ServicePresenter.DEFAULT_B[9])))
	check(old==own.slots,"actual blocked bend drag cannot place dish")
	await create_timer(1.1).timeout
	audit_geometry("prep")
	await capture("01_dense_prep")
	for pair:Dictionary in model.pairings:pair.guest_specs=Sim.make_guest_specs(12,177,11)
	main.battle.battle_event.connect(on_service_event)
	model.advance_lobby_time(model.preparation_seconds_left+1.0)
	if not check(await wait_until(func():return model.phase=="service" and not main._visual_result.is_empty(),15),"actual service reached"):quit(1);return
	await create_timer(0.35).timeout
	for art:TextureRect in visible_nodes("BoardDishArt",main._board_layer):
		var node:Control=art.get_parent()
		var local:int=int(node.get_meta("visual_slot"))
		var lower:bool=str(node.name).begins_with("slot_")
		var side:String=main._view_side if lower else ("B" if main._view_side=="A" else "A")
		var world:int=main._display_slot(local)
		check(node.position+Vector2(51,40)==main._service_position(side,world),"real service physical slot revealed "+str(node.name))
		var line:Array=main._visual_a if side=="A" else main._visual_b
		check(main._get_card(str(node.name)).uid==line[world].uid,"service identity is actual model snapshot not prep dummy")
	audit_geometry("service")
	await capture("02_dense_service")
	var captured:bool=false
	var deadline:int=Time.get_ticks_msec()+35000
	while model.phase=="service" and Time.get_ticks_msec()<deadline:
		await RenderingServer.frame_post_draw
		sample_count+=1
		var concurrent:int=0
		for group:Control in main.battle._compare_nodes:
			if not is_instance_valid(group) or group.is_queued_for_deletion():continue
			concurrent+=1
			var instance:int=group.get_instance_id()
			compare_seen[instance]=true
			if not group.visible:
				compare_hidden+=1
				continue
			var body:Rect2=main.battle._guest_body_rect(int(group.get_meta("guest_id",-1)))
			var panel:Rect2=group.get_meta("layout_rect",Rect2())
			if not body.has_area():continue
			var dist:=Vector2(maxf(0.0,maxf(body.position.x-panel.end.x,panel.position.x-body.end.x)),maxf(0.0,maxf(body.position.y-panel.end.y,panel.position.y-body.end.y)))
			check(dist.length()<=9.0,"comparison remains next to its actual customer")
			var visible_rect:Rect2=main._world_rect(panel)
			check(Rect2(4,39,1664,759).encloses(visible_rect),"comparison visible inside projected screen")
			compare_visible+=1
			compare_ever_visible[instance]=true
		peak_compare=maxi(peak_compare,concurrent)
		if not captured and reserve_count>0:
			await capture("03_actual_guest_tether");captured=true

	check(reserve_count>0 and tether_checks>0,"actual real locks target shared projection")
	check(compare_visible>0,"real attraction hints visible near customers")
	check(compare_ever_visible.size()>=ceili(float(compare_seen.size())*0.8),"at least 80% of actual comparison events visible, not suppressed by dense guests")
	print("QA_V0514_UI ",JSON.stringify({"reserve_count":reserve_count,"tether_checks":tether_checks,"frames":sample_count,"bank_count":bank_count,"compare_visible":compare_visible,"compare_hidden":compare_hidden,"events":compare_seen.size(),"events_visible":compare_ever_visible.size(),"peak_compare":peak_compare,"service_finished":model.phase!="service","fails":failures}))
	var audio:Node=root.get_node_or_null("GameAudio")
	if audio!=null:audio.stop_all()
	quit(0 if failures.is_empty() else 1)