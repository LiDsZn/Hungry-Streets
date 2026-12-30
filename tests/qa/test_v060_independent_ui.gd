extends "res://tests/qa/test_v055_independent_interactions.gd"
const QueueSim=preload("res://scripts/gameplay/service_simulator.gd")
func fresh_dish_ids()->Array:
	var ids:Array=[]
	for id in Cat.CARDS:
		if Cat.CARDS[id].kind=="dish" and Cat.CARDS[id].cuisine!=model.banned_cuisine and int(Cat.CARDS[id].tier)==1:ids.append(id)
	return ids
func _run()->void:
	screenshots="--capture-rendered" in OS.get_cmdline_user_args()
	for arg:String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-folder="):capture_folder=arg.get_slice("=",1)
	change_scene_to_file("res://scenes/main.tscn");await frames(10);main=current_scene
	var audio:Node=root.get_node("GameAudio")
	await click("settings")
	check(rect("settings_music").has_area() and rect("settings_sfx").has_area(),"lobby actual independent audio controls")
	check(rect("settings_guidance").has_area(),"lobby guidance toggle")
	var initial_guidance:bool=audio.is_beginner_guidance_enabled()
	await click("settings_guidance")
	check(audio.is_beginner_guidance_enabled()!=initial_guidance,"lobby toggle independent")
	if not audio.is_beginner_guidance_enabled():await click("settings_guidance")
	check(audio.is_beginner_guidance_enabled(),"guide on before match")
	var old_music:bool=audio.is_music_enabled()
	var old_sfx:bool=audio.is_sfx_enabled()
	await click("settings_music")
	check(audio.is_music_enabled()!=old_music and audio.is_sfx_enabled()==old_sfx,"lobby music toggles alone")
	await click("settings_sfx")
	check(audio.is_music_enabled()!=old_music and audio.is_sfx_enabled()!=old_sfx,"lobby SFX toggles alone")
	await capture("01_lobby_settings")
	await click("settings_close")
	var natural_size:int=8 if root.size.x>=1600 else 4
	await click("match_size_%d"%natural_size);await click("start");await frames(10);main=current_scene;model=main.state
	await click("chef_fox");await click("confirm_chef")
	if model.phase=="selection":model.advance_lobby_time(31.0)
	if not check(await wait_until(func():return model.phase=="prep" and not main._loading,20),"actual lobby to prep"):quit(1);return
	check(model.player_count==natural_size,"actual chosen match size %d"%natural_size)
	check(audio.is_music_enabled()!=old_music and audio.is_sfx_enabled()!=old_sfx,"audio settings persist entering match")
	await send_escape()
	check(rect("match_menu_music").has_area() and rect("match_menu_sfx").has_area(),"ESC displays two separate audio toggles")
	await click("match_menu_music")
	check(audio.is_music_enabled()==old_music and audio.is_sfx_enabled()!=old_sfx,"match BGM toggles alone")
	await click("match_menu_sfx")
	check(audio.is_music_enabled()==old_music and audio.is_sfx_enabled()==old_sfx,"match SFX toggles alone")
	await capture("02_match_settings")
	await click("match_menu_continue")
	var market_rect:Rect2=rect("market")
	var ready_rect:Rect2=rect("ready")
	check(absf(ready_rect.get_center().x-market_rect.get_center().x)<2 and ready_rect.end.y<market_rect.position.y,"ready directly above market")
	check(absf(ready_rect.size.x/market_rect.size.x-117.0/136.0)<0.03,"ready reduced 10 percent")
	await open_market()
	check(model.market.size()==4 and not rect("market_4").has_area(),"natural market only four cards")
	for i in range(4):check(rect("market_%d"%i).has_area(),"actual market cell %d"%i)
	await capture("03_natural_market")
	var p:Dictionary=model.players[0]
	var before:Dictionary=data_snapshot(p)
	await click_pos(logical(Vector2(810,590)))
	check(not main._market_open and own_inventory_unchanged(p,before),"blank click dismisses market unchanged")
	var ids:Array=fresh_dish_ids()
	print("FIXTURE_BEGIN explicit legal prep loadout, opponent public information, guest queue")
	p.gold=100
	p.slots=Board.empty_slots()
	p.hand=[]
	p.market=[model._new_card(ids[0]),model._new_card(ids[1]),model._new_card("shiweixiang"),model._new_card(ids[2])]
	p.slots[0]=model._new_card(ids[0])
	p.equipment_inventory=Cat.EQUIPMENT.slice(0,5)
	for seat in range(1,model.player_count):
		if not model.players[seat].confirmed:model.confirm_ready(seat)
		model.players[seat].hand=[model._new_card("shiweixiang"),model._new_card("shiweixiang")]
	model.changed.emit();await frames(6)
	await open_market()
	check(visible_nodes("MarketPurchaseGuide*").is_empty(),"no beginner text overlay")
	await send_escape()
	await click("match_menu_guidance")
	check(not audio.is_beginner_guidance_enabled(),"match guidance off")
	var saved:=ConfigFile.new()
	check(saved.load(audio.audio_settings_path())==OK and not bool(saved.get_value("gameplay","beginner_guidance",true)),"off persisted in browser/native config")
	check(audio.is_music_enabled()==old_music and audio.is_sfx_enabled()==old_sfx,"guidance does not alter audio settings")
	await click("match_menu_continue")
	check(visible_nodes("MarketMergeGlow*").size()>0,"normal merge highlight persists with guide off")
	# Remove the same-name offer to isolate optional recommendation.
	p.market[0]=model._new_card(ids[2]);model.changed.emit();await frames(4)
	check(visible_nodes("MarketRecommendationGlow*").is_empty(),"no beginner border when off")
	await send_escape()
	await click("match_menu_guidance")
	check(audio.is_beginner_guidance_enabled(),"match guidance on")
	await click("match_menu_continue")
	check(visible_nodes("MarketRecommendationGlow*").size()==1,"one contextual border when on")
	var border:CanvasItem=visible_nodes("MarketRecommendationGlow*")[0]
	var alpha:float=border.modulate.a
	await create_timer(0.3).timeout
	check(not is_equal_approx(visible_nodes("MarketRecommendationGlow*")[0].modulate.a,alpha),"recommendation border dynamically pulses")
	check(visible_nodes("MarketPurchaseGuide*").is_empty(),"no text even when guide on")
	await capture("guide_border_only")
	p.market[0]=model._new_card(ids[0]);model.changed.emit();await frames(4)
	var glows:Array=visible_nodes("MarketMergeGlow*")
	check(glows.size()>0,"same-name match highlight actually visible")
	if not glows.is_empty():
		var glow:CanvasItem=glows[0]
		var initial:Color=glow.modulate
		var changed:bool=false
		for k in range(4):
			await create_timer(0.12).timeout
			var current:Array=visible_nodes("MarketMergeGlow*")
			if not current.is_empty() and not current[0].modulate.is_equal_approx(initial):changed=true
		check(changed,"highlight pulse changes own modulation over real time")
	await capture("04_context_glow")
	var moved_uid:int=p.slots[0].uid
	var old_gold:int=p.gold
	await drag("slot_0",slot_point(2))
	check(main._market_open and p.slots[2].get("uid",-1)==moved_uid and p.slots[0].is_empty() and p.gold==old_gold,"real lower-board drag while market open")
	check(rect("ready").has_area() and absf(rect("ready").get_center().x-rect("market").get_center().x)<2,"ready remains directly above market while market open")
	await capture("05_market_board_moved")
	var offer_uid:int=p.market[1].uid
	var hc:int=p.hand.size()
	await click("market_1")
	check(main._market_open and p.hand.size()==hc+1 and p.hand.any(func(c):return c.uid==offer_uid) and p.market.size()==4,"actual purchase replenishes four cards without dismiss")
	await click("market")
	check(not main._market_open and rect("market").is_equal_approx(market_rect),"market fixed toggle position")
	check(not displayed_text(main._hand_layer).contains("/8"),"hand limit not displayed in hand area")
	check(rect("spice_stack_toggle").has_area(),"five available rare spices render stack control")
	await click("spice_stack_toggle")
	for i in range(5):check(rect("equipment_%d"%i).has_area(),"expanded spice %d is accessible"%i)
	await capture("06_expanded_spice_stack")
	var spice:String=p.equipment_inventory[4]
	await drag("equipment_4",slot_point(2))
	check(str(p.slots[2].get("equipment",""))==spice and p.equipment_inventory.size()==4,"last item of expanded stack actually equips")
	await capture("07_spice_equipped")
	await click("player_1")
	check(main._inspect_seat==1,"actual player information opens")
	var inspect_text:String=displayed_text(main._inspect_layer)
	var hand_count:Label=main._inspect_layer.find_child("InspectHandCount",true,false)
	check(hand_count!=null and hand_count.text.contains("2"),"opponent displays actual 2-card hand count")
	check(not inspect_text.contains("\u5237\u65b0 ×") and not inspect_text.contains("\u5237\u65b0\u5269\u4f59"),"inspection no refresh count (passive may mention refresh)")
	check(not rect("inspect_hand_0").has_area() and not rect("inspect_market_0").has_area(),"opponent private objects absent")
	await capture("08_player_inspect")
	await click("close_inspect")
	var expected_guests:Array=[]
	for seed in range(10000):
		expected_guests=QueueSim.make_guest_specs(5,715+seed,11)
		if expected_guests.size()==11:break
	check(expected_guests.size()==11,"dense stress fixture has eleven real one-appetite guests")
	for pair in model.pairings:
		pair.guest_specs=expected_guests.duplicate(true)
	model.changed.emit();await frames(4)
	var queue:Array=visible_nodes("GuestQueuePreview_*")
	check(queue.size()==expected_guests.size(),"all actual guest individuals rendered")
	var distinct:Dictionary={}
	var animating:bool=false
	var guest_samples:Dictionary={}
	for n in queue:
		var idx:int=int(str(n.name).get_slice("_",1))
		var sprite:AnimatedSprite2D=n.get_node_or_null("GuestSprite")
		check(sprite!=null and sprite.sprite_frames.get_frame_count("walk")==4,"actual four-frame animation on guest %d"%idx)
		check(rect("preview_guest_%d"%idx).has_area(),"each individual has actual hit area")
		distinct[rect("preview_guest_%d"%idx).get_center()]=true
		if sprite!=null:guest_samples[idx]=[sprite.frame,sprite.position,n.position]
	for j in range(6):
		await create_timer(0.15).timeout
		for n in visible_nodes("GuestQueuePreview_*"):
			var idx:int=int(str(n.name).get_slice("_",1))
			var sprite:AnimatedSprite2D=n.get_node_or_null("GuestSprite")
			if sprite!=null and guest_samples.has(idx) and ([sprite.frame,sprite.position,n.position]!=guest_samples[idx]):animating=true
	check(distinct.size()==queue.size(),"each actual guest has individual distinct position")
	check(animating,"waiting queue visibly animated over time")
	await capture("09_waiting_crowd")
	await hover("preview_guest_0")
	check(not main.get_tooltip_info().get("data",{}).is_empty(),"actual guest individual inspectable")
	await capture("10_individual_guest_detail")
	await click_pos(logical(Vector2(810,590)))
	p.last_round_summary={"round":1,"result":"loss"}
	model.changed.emit();await frames(5)
	check(rect("round_summary").has_area(),"previous round details accessible for living player")
	p.alive=false;p.hp=0
	model.changed.emit();await frames(6)
	check(not rect("round_summary").has_area(),"eliminated spectator cannot access own last-round details")
	await capture("11_spectator_no_previous_detail")
	print("QA_V0516_INDEPENDENT_UI ", JSON.stringify({"failures":failures,"queue_size":queue.size()}))
	quit(0 if failures.is_empty() else 1)
