extends "res://scripts/ui/main.gd"
## Full local selectable-size match UI. Reuses the proven VS01 asset and input components.
## All rules, score, rank and hidden-information policy come from MatchState/adapter.
const MatchModel = preload("res://scripts/gameplay/match_state.gd")
const MatchAdapter = preload("res://scripts/gameplay/match_ui_adapter.gd")
const CatalogData = preload("res://scripts/ui/encyclopedia_catalog.gd")
const RuleData = preload("res://scripts/gameplay/production_catalog.gd")
const Presenter = preload("res://scripts/battle/full_battle_presenter.gd")
const ChefStage=preload("res://scripts/ui/chef_stage.gd")
const ChefPortrait=preload("res://scripts/ui/chef_portrait.gd")
const BattleSceneMotion=preload("res://scripts/ui/battle_scene_motion.gd")
const DishPortionBar=preload("res://scripts/ui/dish_portion_bar.gd")
const BoardDishArt=preload("res://scripts/ui/board_dish_art.gd")
const UPPER_POS = Presenter.DEFAULT_A
const LOWER_POS = Presenter.DEFAULT_B
const BoardRules = preload("res://scripts/gameplay/board_rules.gd")
const GRID_COLS := BoardRules.COLUMNS
const GRID_SIZE := BoardRules.SLOT_COUNT
const MARKET_BUTTON_RECT := Rect2(1514,694,136,136)
const READY_BUTTON_RECT := Rect2(1523.5,565,117,117)
const DEPLOYMENT_COUNT_RECT := Rect2(960,680,160,76)
const TALENT_ROW_ORIGIN := Vector2(1433,8)
const TALENT_ROW_SIZE := Vector2(220,42)
const TALENT_ROW_STEP := 44.0
const PROMOTION_SECONDS := 0.27
const AWAKENED_GOLD_ART = preload("res://scripts/ui/awakened_gold_art.gdshader")
const AWAKENED_SHELL_FULL := "res://assets/cards/awakened_gold_card_full.png"
const AWAKENED_SHELL_COMPACT := "res://assets/cards/awakened_gold_card_compact.png"
const CHEF_FILES := {"human_female":"Chef_Human_Female","human_male":"Chef_Human_Male","fox":"Chef_Fox","mushroom":"Chef_Mushroom","stone":"Chef_Stone","plant":"Chef_Plant","tide":"Chef_Tide","ember":"Chef_Ember"}

var adapter
var lifecycle
var sfx
var _background: TextureRect
var _inspect_layer: Control
var _extra_layer: Control
var _result_layer: Control
var _loading: bool=false
var _seen_selection: bool=true
var _selection_stamp: String=""
var _result_animating: bool=false
var _observed_seat: int=0
var _public_prep_slot_maps:Dictionary={}
var _public_prep_slot_round:int=-1
var _inspect_seat: int=-1
var _inspect_cards: Dictionary={}
var _match_menu_open:bool=false
var _match_menu_confirm:bool=false
var _menu_rects:Dictionary={}
var _menu_nodes:Dictionary={}
var _menu_pressed:String=""
var _menu_close_guard_until:int=0
var _menu_close_guard_pos:=Vector2.ZERO
var _menu_swallow_release:bool=false
var _choice_mode: String=""
var _special_drag: String=""
var _special_index: int=-1
var _visual_result: Dictionary={}
var _visual_a: Array=[]
var _visual_b: Array=[]
var _visual_dishes: Dictionary={} # stable service key -> dish snapshot, including sold-out cards
var _promotion_motion: Dictionary={} # stable service key -> from/to screen positions and start time
var _view_side: String="B"
var _vote_a: int=0
var _vote_b: int=0
var _last_non_tie_lead:int=0
var _watch_tick: int=0
var _test_fast: bool=false
var _pending_seasoning: Dictionary={}
var _drop_status: Dictionary={}
var _forbidden_drop: Control
var _last_spell_payload: Dictionary={}
var _fx_layer: Control
var _actor_layer: Control
var _chef_actors: Dictionary={}
var _chef_frames: Dictionary={}
var _actor_clock:=0.0
var _guest_press_info:Dictionary={}
var _guest_press_anchor:=Rect2()
var _last_guest_hover:Dictionary={}
var _bold_font: Font
var _cooking_pending:Dictionary={}
var _restock_flights:Dictionary={}
var pool_panel
var _odds_open:bool=false
var _serve_sound_round:int=-1
var _world_layer:Control
var _world_fx_layer:Control
var _world_hit_ids:Dictionary={}
var _level_snapshots:Dictionary={}
var _level_feedback_nodes:Dictionary={}
var _choice_countdown_label:Label
var _ready_countdown_label:Label
var _ready_guard_until:int=0
var _pressed_round:int=-1
var _market_seen_uids:Dictionary={}
var _market_fade_started:Dictionary={}
var _summary_open:bool=false
# Player intent survives normal phase transitions; visibility is derived from this.
var _market_requested:bool=false
var _market_blank_press:bool=false
var _market_blank_pos:=Vector2.ZERO
var _market_blank_round:int=-1
var _spices_expanded:bool=false
var _highlight_clock:float=0.0
var _committing_pointer:bool=false
var _stock_refresh_clock:float=0.0
var _pending_growth_events:Array[Dictionary]=[]
var _watch_speed:float=1.0
var _skip_running:bool=false
var _last_clock_sfx:int=-1
var _last_clock_round:int=-1
var _drop_preview:Control
var _chef_reactions
var _dish_feedback
var _awakening_nodes: Array[Control]=[]
var _awakened_art_material:ShaderMaterial

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	_font=_make_font(false)
	_title_font=_make_font(true)
	# All nested world CanvasItem z-offsets stay below fixed UI, including
	# presenter heart badges (z+3) and lock comparisons (z+4).
	_world_layer=_layer("StreetWorld",-10)
	_world_layer.size=DESIGN_SIZE
	_background=_texture(_world_layer,BOARD,Rect2(Vector2.ZERO,DESIGN_SIZE),false)
	_board_layer=_layer("Board",1)
	_board_layer.reparent(_world_layer,false)
	_actor_layer=_layer("Chefs",0)
	_actor_layer.reparent(_world_layer,false)
	battle=Presenter.new()
	battle.name="FullBattlePresenter"
	_world_layer.add_child(battle)
	_world_fx_layer=_layer("StreetFX",2)
	_world_fx_layer.reparent(_world_layer,false)
	_fx_layer=_layer("UIFX",6)
	battle.size=DESIGN_SIZE
	battle.z_index=2
	battle.mouse_filter=Control.MOUSE_FILTER_IGNORE
	battle.chef_source_resolver=_presenter_chef_source
	battle.hud_obstacles_resolver=_battle_hud_obstacles_world
	battle.battle_event.connect(_timeline_event)
	battle.tick_changed.connect(_timeline_tick)
	battle.playback_finished.connect(_timeline_finished)
	battle.playback_failed.connect(_timeline_failed)
	_market_layer=_layer("Market",3)
	_inspect_layer=_layer("OpponentInspection",3)
	_hud_layer=_layer("HUD",4)
	_hand_layer=_layer("Hand",5)
	_tip_layer=_layer("Tooltip",6)
	_extra_layer=_layer("Choices",7)
	_result_layer=_layer("ResultTransition",8)
	_drag_layer=_layer("DragPreview",9)
	_toast_layer=_layer("TransientNotice",10)
	_menu_layer=_layer("MatchMenu",30)
	_menu_layer.hide()
	var lifecycle_script=load("res://scripts/ui/match_lifecycle_ui.gd")
	if lifecycle_script==null:
		push_error("Match lifecycle UI unavailable")
		return
	lifecycle=lifecycle_script.new()
	lifecycle.name="Lifecycle"
	add_child(lifecycle)
	lifecycle.size=DESIGN_SIZE
	lifecycle.z_index=20
	lifecycle.choose_chef.connect(_choose_chef)
	lifecycle.confirm_chef.connect(_confirm_chef)
	lifecycle.return_to_menu.connect(_on_lifecycle_return)
	if ResourceLoader.exists("res://scripts/ui/pool_stock_panel.gd"):
		pool_panel=load("res://scripts/ui/pool_stock_panel.gd").new()
		pool_panel.name="PoolStockPanel"
		pool_panel.configure_fonts(_font,_title_font)
		add_child(pool_panel)
		pool_panel.size=DESIGN_SIZE
		pool_panel.z_index=12
	sfx=get_node_or_null("/root/GameAudio")
	if not is_instance_valid(sfx) and ResourceLoader.exists("res://scripts/audio/sfx_manager.gd"):
		sfx=load("res://scripts/audio/sfx_manager.gd").new()
		add_child(sfx)
	if is_instance_valid(sfx) and sfx.has_method("set_stage"):sfx.set_stage("selection")
	if ResourceLoader.exists("res://scripts/ui/chef_reactions.gd"):_chef_reactions=load("res://scripts/ui/chef_reactions.gd")
	if ResourceLoader.exists("res://scripts/ui/dish_feedback.gd"):_dish_feedback=load("res://scripts/ui/dish_feedback.gd")
	for arg: String in OS.get_cmdline_user_args():
		if arg=="--qa-fast-battle":
			_test_fast=true
			battle.time_scale=0.05
	state=MatchModel.new(_new_run_seed(),{},_selected_match_size())
	adapter=MatchAdapter.new(state)
	state.changed.connect(_on_match_changed)
	state.phase_changed.connect(_phase_changed)
	if state.has_signal("seasoning_applied"):state.connect("seasoning_applied",_on_seasoning_applied)
	if state.has_signal("rare_spice_awarded"):state.connect("rare_spice_awarded",_on_rare_spice_awarded)
	if state.has_signal("dish_awakened"):state.connect("dish_awakened",_on_dish_awakened)
	if state.has_signal("dish_growth_applied"):state.connect("dish_growth_applied",_on_dish_growth_applied)
	_in_game=true
	_render()

func _sound(event_name: String) -> void:
	if is_instance_valid(sfx):
		sfx.play_event(event_name)

func _show_menu() -> void:
	_close_pool()
	if is_instance_valid(battle):
		battle.stop()
	get_tree().call_deferred("change_scene_to_file","res://scenes/main.tscn")

func _open_match_menu() -> void:
	if _match_menu_open:return
	# Escape while holding a card never commits it, and restores a market
	# closed only to start that drag. A release after ESC is ignored.
	if _dragging:_finish_drag(Vector2(-100,-100))
	_pressed_id=""
	_pressed_uid=-1
	_press_on_tooltip=false
	_guest_press_info.clear()
	_market_blank_press=false
	_menu_pressed=""
	_menu_swallow_release=false
	_menu_close_guard_until=0
	_match_menu_open=true
	_match_menu_confirm=false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_render_match_menu()

func _close_match_menu() -> void:
	_match_menu_open=false
	_match_menu_confirm=false
	_menu_pressed=""
	_menu_rects.clear()
	_menu_nodes.clear()
	_clear(_menu_layer)
	_menu_layer.hide()
	_hover_id=""
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_render()

func _menu_action(id:String,area:Rect2,caption:String,tint:Color=CREAM) -> void:
	var c:=_control(_menu_layer,area,id)
	_texture(c,UI+"button_wide.svg",Rect2(Vector2.ZERO,area.size),false)
	_label(c,caption,Rect2(6,4,area.size.x-12,area.size.y-8),29,tint)
	_menu_rects[id]=area
	_menu_nodes[id]=c

func _render_match_menu() -> void:
	_clear(_menu_layer)
	_menu_rects.clear()
	_menu_nodes.clear()
	_menu_layer.show()
	_dim(_menu_layer,Rect2(Vector2.ZERO,DESIGN_SIZE),0.66)
	_soft_surface(_menu_layer,Rect2(565,248,542,480),0.98,true)
	if _match_menu_confirm:
		_hud_text(_menu_layer,"返回大厅？",Rect2(600,302,472,69),38,GOLD)
		_hud_text(_menu_layer,"当前对局将结束。",Rect2(590,387,492,55),24,CREAM)
		_menu_action("match_menu_cancel",Rect2(602,501,216,70),"取消")
		_menu_action("match_menu_confirm_exit",Rect2(854,501,216,70),"返回大厅",Color("#ffd0c7"))
	else:
		_hud_text(_menu_layer,"对局菜单",Rect2(600,302,472,69),38,GOLD)
		_menu_action("match_menu_continue",Rect2(672,402,328,70),"继续对局")
		_menu_action("match_menu_exit",Rect2(672,510,328,70),"返回大厅",Color("#ffd0c7"))
		if is_instance_valid(sfx) and sfx.has_method("is_music_enabled"):
			_menu_action("match_menu_music",Rect2(602,590,216,57),"背景音乐："+ ("开启" if sfx.is_music_enabled() else "关闭"))
			_menu_action("match_menu_guidance",Rect2(672,655,328,57),"新手指引："+ ("开启" if sfx.is_beginner_guidance_enabled() else "关闭"))
			_menu_action("match_menu_sfx",Rect2(854,590,216,57),"音效："+ ("开启" if sfx.is_sfx_enabled() else "关闭"))

func _menu_hit(p:Vector2) -> String:
	for id:String in _menu_rects:
		if Rect2(_menu_rects[id]).has_point(p):return id
	return ""

func _input_match_menu(event:InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hit:String=_menu_hit(_logical_pos(event.position))
		Input.set_default_cursor_shape(Input.CURSOR_ARROW if hit.is_empty() else Input.CURSOR_POINTING_HAND)
		for id:String in _menu_nodes:_menu_nodes[id].modulate=Color(1.18,1.12,1.04) if id==hit else Color.WHITE
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var hit:String=_menu_hit(_logical_pos(event.position))
		if event.pressed:
			if Time.get_ticks_msec()<_menu_close_guard_until and _logical_pos(event.position).distance_to(_menu_close_guard_pos)<18.0:
				_menu_pressed=""
			else:_menu_pressed=hit
		else:
			var before:String=_menu_pressed
			_menu_pressed=""
			if hit!=before or hit.is_empty():return
			_sound("click")
			match hit:
				"match_menu_continue":
					# A quick second click at the same button must not buy a card
					# or choose an offer newly revealed underneath the modal.
					_menu_close_guard_pos=_logical_pos(event.position)
					_menu_close_guard_until=Time.get_ticks_msec()+400
					_close_match_menu()
				"match_menu_exit":
					# The confirmation is a distinct, intentional click, not
					# the second half of a double-click on Return to Lobby.
					_menu_close_guard_pos=_logical_pos(event.position)
					_menu_close_guard_until=Time.get_ticks_msec()+400
					_match_menu_confirm=true
					_render_match_menu()
				"match_menu_cancel":
					_menu_close_guard_pos=_logical_pos(event.position)
					_menu_close_guard_until=Time.get_ticks_msec()+400
					_match_menu_confirm=false
					_render_match_menu()
				"match_menu_music":
					if is_instance_valid(sfx):sfx.set_music_enabled(not sfx.is_music_enabled())
					_render_match_menu()
				"match_menu_sfx":
					if is_instance_valid(sfx):sfx.set_sfx_enabled(not sfx.is_sfx_enabled())
					_render_match_menu()
				"match_menu_guidance":
					if is_instance_valid(sfx):sfx.set_beginner_guidance_enabled(not sfx.is_beginner_guidance_enabled())
					_render_match_menu()
				"match_menu_confirm_exit":_show_menu()

func _on_lifecycle_return()->void:
	if state!=null and state.phase=="selection":_open_match_menu()
	else:_show_menu()

func _presenter_chef_source(side:String)->Vector2:
	var name_text:String="OwnChef" if side==_view_side else "OpponentChef"
	if _chef_actors.has(name_text):
		var actor:Control=_chef_actors[name_text].node
		if is_instance_valid(actor):return actor.position+actor.size*Vector2(0.5,0.70)
	var home:Rect2=Presenter.LOWER_CHEF_AREA if side==_view_side else Presenter.UPPER_CHEF_AREA
	return home.position+home.size*Vector2(0.5,0.70)

func _choose_chef(id: String) -> void:
	if state.select_chef(id):
		_sound("click")

func _confirm_chef() -> void:
	if state.confirm_chef():
		_sound("click")

func _on_match_changed() -> void:
	if not _skip_running and not _committing_pointer:_render()

func _phase_changed(phase: String) -> void:
	if _skip_running:return
	# Invalidate every press and drag across a phase boundary (even when the
	# market remains available at identical coordinates in the next phase).
	_abort_phase_pointer()
	if phase!="prep":_clear_awakening_visuals()
	_pressed_id=""
	_pressed_uid=-1
	_pressed_round=-1
	_press_on_tooltip=false
	_summary_open=false
	_close_pool()
	if is_instance_valid(sfx) and sfx.has_method("set_stage"):
		var stage:String={"selection":"selection","prep":"loading" if _seen_selection else "preparation","service":"service","result":"settlement","finished":"settlement"}.get(phase,"preparation")
		sfx.set_stage(stage)
	_odds_open=false
	if phase=="prep":
		_pending_growth_events.clear()
		_ready_guard_until=Time.get_ticks_msec()+350
		_last_clock_sfx=-1
		_last_clock_round=state.round_number
		_market_seen_uids.clear()
		_market_fade_started.clear()
		for e:Dictionary in _chef_actors.values():
			if _chef_reactions!=null:_chef_reactions.clear(e)
		_clear_restock_visuals()
		_service_running=false
		_result_animating=false
		_visual_result={}
		_level_snapshots.clear()
		_level_feedback_nodes.clear()
		_clear(_world_fx_layer)
		_pending_seasoning.clear()
		_inspect_seat=-1
		_choice_mode=""
		_market_open=false
		_clear_pin()
		_clear(_toast_layer)
		battle.stop()
		if bool(_own().get("alive",true)):
			_observed_seat=0
		else:
			_observed_seat=_first_alive()
		if _seen_selection:
			_market_requested=false
			_seen_selection=false
			_loading=true
			if is_instance_valid(sfx) and sfx.has_method("set_stage"):sfx.set_stage("loading")
			lifecycle.show_loading(state)
			_finish_loading()
		else:
			lifecycle.hide_all()
	elif phase=="service":
		_market_open=false
		_inspect_seat=-1
		_clear_pin()
		# A closed prep can interrupt a just-cast spell. No stale seasoning
		# state captions or particle animation may spill into service.
		_clear_preparation_spell_visuals()
		_clear(_toast_layer)
		_clear(_world_fx_layer)
		_level_feedback_nodes.clear()
		_loading=false
		lifecycle.hide_all()
		_choice_mode=""
		_pending_seasoning.clear()
		_dragging=false
		_clear(_drag_layer)
		_service_running=true
		if _serve_sound_round!=state.round_number:
			_serve_sound_round=state.round_number
			_sound("serve")
		_observed_seat=0 if bool(_own().get("alive",true)) else _first_alive()
		call_deferred("_start_observed_battle",0)
	elif phase in ["result","finished"]:
		_market_open=false
		if phase=="finished" or not bool(_own().get("alive",false)):_market_requested=false
		_inspect_seat=-1
		_choice_mode=""
		_clear_pin()
		_present_result()
	_render()

# Never commit a stale mouse-up or drag to a new phase/round or refill slot.
func _abort_phase_pointer()->void:
	_dragging=false
	_drag_source=""
	_drag_card={}
	_drag_overlay_was_open=false
	_drag_from_market=false
	_special_drag=""
	_special_index=-1
	_clear(_drag_layer)
	_ghost=null
	if is_instance_valid(_drop_preview):_drop_preview.queue_free()
	_drop_preview=null
	if _chef_actors.has("OwnChef") and is_instance_valid(_chef_actors["OwnChef"].get("node")):
		_chef_actors["OwnChef"].node.modulate=Color.WHITE
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _finish_loading() -> void:
	await get_tree().create_timer(0.15 if _test_fast else 1.45).timeout
	if not is_inside_tree() or state==null or state.phase!="prep":
		return
	_loading=false
	if is_instance_valid(sfx) and sfx.has_method("set_stage"):sfx.set_stage("preparation")
	lifecycle.hide_all()
	_render()

func _own() -> Dictionary:
	return adapter.public_player(0,0) if adapter!=null else {}

func _player(seat: int) -> Dictionary:
	return adapter.public_player(seat,0) if adapter!=null else {}

func _first_alive() -> int:
	var alive: Array=state.alive_ids()
	return int(alive[0]) if not alive.is_empty() else 0

func _has_recruit_offer()->bool:
	# Authoritative model reserves actual copies and controls population/stock.
	return state!=null and state.phase=="prep" and state.get("recruit_offer")!=null and not state.recruit_offer.is_empty()

func _phase_allows_economy() -> bool:
	return state!=null and bool(_own().get("alive",false)) and state.phase in ["prep","service"] and not _loading and not _has_recruit_offer() and state.talent_offer.is_empty() and state.ready_seconds_left<=0.0 and (state.phase=="service" or not bool(_own().get("confirmed",false)))

func _can_position() -> bool:
	return _phase_allows_economy() and state.phase=="prep" and not bool(_own().get("confirmed",false))

func _process(delta: float) -> void:
	BattleSceneMotion.advance(_world_layer,delta*(9.0 if _test_fast else 1.0),state!=null and state.phase in ["service","result","finished"])
	_animate_chefs(delta)
	_advance_market_refills(delta)
	_animate_action_highlights(delta)
	if state==null or _loading:
		return
	if state.phase in ["selection","prep"] and not _result_animating:
		state.advance_lobby_time(delta*(_watch_speed if not bool(_own().get("alive",true)) else 1.0))
		if state.phase=="selection":
			lifecycle.set_selection_seconds(state.selection_seconds_left)
		elif state.phase=="prep":
			if is_instance_valid(_countdown_label):_countdown_label.text="%02ds" % int(ceil(state.preparation_seconds_left))
			if is_instance_valid(_ready_countdown_label):_ready_countdown_label.text="%s秒后锁定"%ceili(state.ready_seconds_left)
			if state.choice_seconds_left<=0.0:
				var seconds:int=ceili(state.preparation_seconds_left)
				if seconds>=1 and seconds<=5 and seconds!=_last_clock_sfx and bool(_own().get("alive",false)) and not bool(_own().get("confirmed",false)):
					_last_clock_sfx=seconds
					_sound("countdown")
	elif state.phase=="service":
		if state.choice_seconds_left>0.0:state.advance_lobby_time(delta)
	if is_instance_valid(_choice_countdown_label):_choice_countdown_label.text="%02ds"%ceili(state.choice_seconds_left)
	_stock_refresh_clock+=delta
	if _stock_refresh_clock>=0.20:
		_stock_refresh_clock=0.0
		_refresh_pinned_stock()
	if state.phase=="service" and not _dragging and not _match_menu_open:
		if _pinned_info.is_empty():
			_update_hover(_last_pos)
		elif str(_pinned_info.get("type",""))=="guest":
			_refresh_pinned_guest()

func _input(event: InputEvent) -> void:
	if state==null:return
	if event is InputEventMouseButton and event.pressed and is_instance_valid(sfx) and sfx.has_method("unlock_audio"):sfx.unlock_audio()
	if event is InputEventKey and event.pressed and is_instance_valid(sfx) and sfx.has_method("unlock_audio"):sfx.unlock_audio()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		if _match_menu_open:_close_match_menu()
		elif _summary_open:
			_summary_open=false
			_render()
		else:_open_match_menu()
		get_viewport().set_input_as_handled()
		return
	if _match_menu_open:
		_input_match_menu(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if not event.pressed and _menu_swallow_release:
			_menu_swallow_release=false
			get_viewport().set_input_as_handled()
			return
		if event.pressed and Time.get_ticks_msec()<_menu_close_guard_until and _logical_pos(event.position).distance_to(_menu_close_guard_pos)<18.0:
			_menu_swallow_release=true
			get_viewport().set_input_as_handled()
			return
		if event.pressed:_menu_close_guard_until=0
	if _loading or state.phase in ["selection","finished"] or _result_animating:
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
		var pos:Vector2=_logical_pos(event.position)
		var hit:String=_hit(pos)
		var empty_ground:bool=hit.is_empty() or (hit.begins_with("slot_") and _id_index(hit)>=0 and _id_index(hit)<state.slots.size() and state.slots[_id_index(hit)].is_empty())
		if _can_position() and _observed_seat==0 and not _market_open and _inspect_seat<0 and _choice_mode.is_empty() and _pending_seasoning.is_empty() and not _dragging and empty_ground and not _tip_bounds.has_point(pos) and _chef_actors.has("OwnChef"):
			var entry:Dictionary=_chef_actors["OwnChef"]
			var target:Vector2=_to_world(pos)
			var bench:Control=entry.get("bench") as Control
			if is_instance_valid(bench) and Rect2(bench.position,bench.size).has_point(target):
				var actor:Control=entry.node
				target=Vector2(entry.base)+Vector2(actor.size.x*0.5,actor.size.y-5.0)
			if ChefStage.set_destination(entry,target,LOWER_POS,state.slots):
				_clear_pin()
				get_viewport().set_input_as_handled()
		return
	if is_instance_valid(pool_panel) and pool_panel.visible:
		if event is InputEventMouse and pool_panel.contains_logical_point(_logical_pos(event.position)):
			# Manual board/card hit testing must never click through the sidebar.
			# Leave the event to the actual ScrollContainer / close button.
			_last_pos=_logical_pos(event.position)
			_market_blank_press=false
			if not _pressed_id.is_empty():
				_pressed_id=""
				_pressed_uid=-1
			if _dragging:
				_finish_drag(Vector2(-100,-100))
			_update_hover(_last_pos)
			return
	# Only a complete blank-space click closes the market. Starting a drag,
	# using a card/button/tooltip, or moving over empty ground is not a close.
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var at:Vector2=_logical_pos(event.position)
		if event.pressed:
			_market_blank_press=_is_market_blank(at)
			if _market_blank_press:
				_market_blank_pos=at
				_market_blank_round=state.round_number
				_pressed_id=""
				_pressed_uid=-1
				_press_on_tooltip=false
				get_viewport().set_input_as_handled()
				return
		elif _market_blank_press:
			_market_blank_press=false
			if _market_blank_round==state.round_number and at.distance_to(_market_blank_pos)<=11.0 and _is_market_blank(at):
				_activate("close_market")
			get_viewport().set_input_as_handled()
			return
	var pressed_guest:String=""
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		_guest_press_info.clear()
		_guest_press_anchor=Rect2()
		if state.phase=="service" and not _market_open and _inspect_seat<0 and _choice_mode.is_empty():
			var pos:Vector2=_logical_pos(event.position)
			var current:String=_hit(pos)
			if current.begins_with("guest_"):
				pressed_guest=current
				_guest_press_info=_guest_info_for(current).duplicate(true)
				_guest_press_anchor=_rect_for_id(current)
			elif not _last_guest_hover.is_empty() and Time.get_ticks_msec()-int(_last_guest_hover.get("time",0))<180:
				var prev:Rect2=_last_guest_hover.get("rect",Rect2())
				var candidate:String=str(_last_guest_hover.get("id",""))
				if prev.grow(10.0).has_point(pos) and not _guest_info_for(candidate).is_empty():
					pressed_guest=candidate
					_guest_press_info=_guest_info_for(candidate).duplicate(true)
					_guest_press_anchor=prev
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:_pressed_round=state.round_number
		elif _pressed_round!=state.round_number:
			_pressed_id=""
			_pressed_uid=-1
			_press_on_tooltip=false
			return
		elif not _dragging and not _press_on_tooltip and _pressed_uid>=0 and _can_position() and (_pressed_id.begins_with("market_") or _pressed_id.begins_with("hand_") or _pressed_id.begins_with("slot_")):
			var release_pos:Vector2=_logical_pos(event.position)
			if release_pos.distance_to(_pressed_pos)>11.0:
				_last_pos=release_pos
				_try_drag(_pressed_id)
	super._input(event)
	if not pressed_guest.is_empty() and not _press_on_tooltip:
		_pressed_id=pressed_guest
		_pressed_uid=-1
		get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
		_guest_press_info.clear()
		_guest_press_anchor=Rect2()
	if event is InputEventMouseMotion and _dragging and is_instance_valid(_ghost):
		_ghost.position=_last_pos-_ghost.size*Vector2(0.5,0.88)
		_ghost.modulate.a=0.84

func _begin_service() -> void:
	if _can_position() and Time.get_ticks_msec()>=_ready_guard_until:
		if state.request_ready():_sound("click")
	_render()

func _start_observed_battle(at_tick: int=0) -> void:
	if state==null or state.phase!="service":
		return
	var result: Dictionary=adapter.battle_result_for_seat(_observed_seat)
	if result.is_empty():
		_timeline_failed("暂时无法开始营业")
		return
	_visual_result=result
	_view_side=str(result.get("own_side","B"))
	_visual_a=result.get("initial_slots_a",[]).duplicate(true)
	_visual_b=result.get("initial_slots_b",[]).duplicate(true)
	if _visual_a.size()!=GRID_SIZE or _visual_b.size()!=GRID_SIZE:
		_timeline_failed("暂时无法开始营业")
		return
	_visual_dishes.clear()
	_promotion_motion.clear()
	_clear_restock_visuals()
	_clear(_world_fx_layer)
	for side_index in range(2):
		var line: Array=_visual_a if side_index==0 else _visual_b
		for slot_index in range(GRID_SIZE):
			if line[slot_index].is_empty():continue
			var key: int=int(line[slot_index].get("dish_key",side_index*GRID_SIZE+slot_index))
			line[slot_index]["_ui_dish_key"]=key
			_visual_dishes[key]=line[slot_index]
	_vote_a=0
	_vote_b=0
	_last_non_tie_lead=0
	_watch_tick=maxi(0,at_tick)
	_clear_pin()
	var pos_a: Array=_service_positions("A")
	var pos_b: Array=_service_positions("B")
	# Authoritative simulator timeline; presentation is the only consumer of event data.
	battle.time_scale=0.05 if _test_fast else 1.0/_watch_speed
	var started: bool=battle.start_timeline(result,pos_a,pos_b,_watch_tick,adapter.round_duration_ticks(),_view_side=="A")
	if started:
		_render()
		_flush_growth_events()

func _timeline_event(event: Dictionary) -> void:
	if state==null or state.phase!="service":
		return
	var kind: String=str(event.get("type",""))
	if not battle.is_reconstructing():
		match kind:
			"reserve":_sound("guest_lock")
			"sold_out":_sound("sold_out")
			"buff":_sound("spirit_hit")
	var side: String=str(event.get("side",""))
	var slot_index: int=int(event.get("slot_index",event.get("slot",-1)))
	if kind=="restock_scheduled" and side in ["A","B"]:
		_cooking_pending[int(event.dish_key)]=event.duplicate(true)
		return
	if kind in ["consume","restore","sold_out","promote","passive","spice_shared"] and slot_index>=0 and slot_index<GRID_SIZE and side in ["A","B"]:
		var board: Array=_visual_a if side=="A" else _visual_b
		var key: int=int(event.get("dish_key",(0 if side=="A" else GRID_SIZE)+slot_index))
		if kind=="spice_shared":
			if not board[slot_index].is_empty():
				board[slot_index]["shared_equipment"]=str(event.get("shared_equipment",""))
				_visual_dishes[key]=board[slot_index]
		elif kind=="promote":
			var prior: int=int(event.get("from_slot",-1))
			if prior>=0 and prior<GRID_SIZE and not board[prior].is_empty():
				var card: Dictionary=event.get("card",board[prior]).duplicate(true)
				key=int(board[prior].get("_ui_dish_key",key))
				card["_ui_dish_key"]=key
				if event.has("bonus_portions"):card["bonus_portions"]=int(event.bonus_portions)
				board[prior]={}
				board[slot_index]=card
				_visual_dishes[key]=card
				if not battle.is_reconstructing():
					var positions: Array=_service_positions(side)
					_promotion_motion[key]={"from":positions[prior],"to":positions[slot_index],"start":Time.get_ticks_msec()}
					if int(event.get("bonus_portions",0))>0:
						_portion_growth_popup(positions[slot_index],int(event.bonus_portions))
		elif kind=="restore":
			_cooking_pending.erase(key)
			# Restore the original card instance at the model's current free location,
			# not the old slot and not a copy of the replacement which is serving there.
			var card: Dictionary=event.get("card",_visual_dishes.get(key,{})).duplicate(true)
			if not card.is_empty():
				card["_ui_dish_key"]=key
				card["stock"]=int(event.get("stock_remaining",1))
				card["initial_stock"]=int(event.get("initial_stock",card.get("initial_stock",card.stock)))
				board[slot_index]=card
				_visual_dishes[key]=card
				if not battle.is_reconstructing():_fly_restock(card,side,slot_index,key)
		elif kind=="sold_out":
			if not battle.is_reconstructing():_play_dish_feedback(_service_position(side,slot_index),"sold_out")
			_cancel_restock_flight(key)
			if not board[slot_index].is_empty():
				var card: Dictionary=board[slot_index]
				card["stock"]=0
				_visual_dishes[int(card.get("_ui_dish_key",key))]=card
				board[slot_index]={}
		elif kind=="passive":
			if not board[slot_index].is_empty():
				board[slot_index]["battle_bonus"]=int(event.get("battle_bonus",0))
		else:
			if not board[slot_index].is_empty():
				board[slot_index]["stock"]=int(event.get("stock_remaining",0))
				board[slot_index]["initial_stock"]=int(event.get("initial_stock",board[slot_index].get("initial_stock",board[slot_index].stock)))
			_vote_a=int(event.get("votes_a",_vote_a))
			_vote_b=int(event.get("votes_b",_vote_b))
			var after_lead:int=_vote_a-_vote_b
			if after_lead!=0:
				if not battle.is_reconstructing() and _last_non_tie_lead!=0 and signi(_last_non_tie_lead)!=signi(after_lead):_play_dish_feedback(Vector2(836,170),"lead")
				_last_non_tie_lead=after_lead
			if not battle.is_reconstructing():
				_sound("eat")
				_vote_popup(side,slot_index)
		if kind in ["passive","spice_shared"] and not battle.is_reconstructing():_show_battle_link(event)
		_render()
	elif kind=="finish":
		_clear_restock_visuals()
		_vote_a=int(event.get("votes_a",_vote_a))
		_vote_b=int(event.get("votes_b",_vote_b))
		_render()

func _timeline_tick(tick: int) -> void:
	_watch_tick=tick
	if state!=null and state.phase=="service":
		state.apply_battle_tick(tick)

func _timeline_finished(_result: Dictionary) -> void:
	if _service_running and state!=null and state.phase=="service":
		_service_running=false
		state.end_service()

func _timeline_failed(reason: String) -> void:
	_service_running=false
	_notice("营业暂时中断")
	push_error(reason)

func _vote_popup(side: String,slot_index: int) -> void:
	var p: Vector2=_service_position(side,slot_index)
	var popup_y: float=maxf(143.0,p.y-95.0)
	var popup:=_label(_world_fx_layer,"+1",Rect2(p.x-64,popup_y,128,56),30,GOLD)
	popup.name="PopularityGain"
	popup.set_meta("amount",1)
	popup.set_meta("side",side)
	popup.set_meta("slot",slot_index)
	popup.add_theme_color_override("font_outline_color",Color("#2b172c"))
	popup.add_theme_constant_override("outline_size",6)
	var tw:=popup.create_tween().set_parallel(true)
	tw.tween_property(popup,"position:y",popup.position.y-55,0.95)
	tw.tween_property(popup,"modulate:a",0.0,0.8).set_delay(0.3)
	tw.chain().tween_callback(popup.queue_free)

func _present_result() -> void:
	if _result_animating:
		return
	_result_animating=true
	_clear(_result_layer)
	var low:int=_vote_a if _view_side=="A" else _vote_b
	var high:int=_vote_b if _view_side=="A" else _vote_a
	var outcome:String="win" if low>high else ("loss" if low<high else "tie")
	var label:String={"win":"本回合获胜","tie":"本回合平局","loss":"本回合落败"}.get(outcome,"本回合结束")
	if _observed_seat!=0:label="%s · %s"%[_short_player_name(_observed_seat),{"win":"获胜","tie":"平局","loss":"落败"}.get(outcome,"本回合结束")]
	if _chef_reactions!=null:
		if _chef_actors.has("OwnChef"):_chef_reactions.show(_chef_actors["OwnChef"],outcome)
		if _chef_actors.has("OpponentChef"):_chef_reactions.show(_chef_actors["OpponentChef"],"loss" if outcome=="win" else ("win" if outcome=="loss" else "tie"))
	var color: Color=GOLD if outcome=="win" else CREAM
	var r:=_label(_result_layer,label,Rect2(620,224,432,92),52,color,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	r.add_theme_color_override("font_outline_color",Color("#2b172c"))
	r.add_theme_constant_override("outline_size",8)
	var score:=_label(_result_layer,"人气  %s : %s" % [low,high],Rect2(620,307,432,74),42,GOLD)
	score.add_theme_color_override("font_outline_color",Color("#2b172c"))
	score.add_theme_constant_override("outline_size",7)
	var result_order:=_sorted_player_seats()
	for seat in range(state.player_count):
		var settled:Dictionary=_player(seat)
		var damage:int=int(settled.get("last_damage",0)) if int(settled.get("last_settled_round",-1))==state.round_number else 0
		if damage>0:
			var opponent_area:=_opponent_hud_area(seat,result_order)
			var area:=Rect2(opponent_area.end.x-8,opponent_area.position.y,80,opponent_area.size.y)
			var f:=_label(_result_layer,"−%s" % damage,area,25,Color("#ff746c"))
			f.add_theme_color_override("font_outline_color",Color("#2b172c"))
			f.add_theme_constant_override("outline_size",6)
			create_tween().tween_property(f,"position:y",f.position.y-25,0.8)
	if int(_own().get("last_settled_round",-1))==state.round_number:
		if int(_own().get("last_damage",0))>0:
			_sound("damage")
			_sound("round_loss")
		elif _own().get("last_outcome")=="win":_sound("round_win")
	await get_tree().create_timer(0.15 if _test_fast else 2.1/_watch_speed).timeout
	if not is_inside_tree():
		return
	_clear(_result_layer)
	for e:Dictionary in _chef_actors.values():
		if _chef_reactions!=null:_chef_reactions.clear(e)
	_result_animating=false
	if state.phase=="finished":
		if is_instance_valid(sfx) and sfx.has_method("set_stage"):sfx.set_stage("match_end")
		_sound("rank")
		lifecycle.show_ranking(state)
	elif state.phase=="result":
		state.next_round()
	_render()


func _register(id:String,area:Rect2,c:Control)->void:
	super._register(id,area,c)
	if is_instance_valid(_world_layer) and _world_layer.is_ancestor_of(c):_world_hit_ids[id]=true

func _reset_hits()->void:
	super._reset_hits()
	_world_hit_ids.clear()

func _world_rect(r:Rect2)->Rect2:
	if not r.has_area() or not is_instance_valid(_world_layer):return r
	var transform:Transform2D=_world_layer.get_transform()
	return Rect2(transform*r.position,transform*r.end-transform*r.position)

func _world_point(p:Vector2)->Vector2:
	return _world_layer.get_transform()*p if is_instance_valid(_world_layer) else p

func _to_world(p:Vector2)->Vector2:
	return _world_layer.get_transform().affine_inverse()*p if is_instance_valid(_world_layer) else p

func _render() -> void:
	if state==null:
		return
	if state.phase=="selection":
		_close_pool()
		var stamp: String=""
		for p: Dictionary in adapter.public_players(0):
			stamp+="%s/%s;" % [p.chef_id,p.chef_confirmed]
		if stamp!=_selection_stamp:
			_selection_stamp=stamp
			lifecycle.show_selection(state)
		lifecycle.set_selection_seconds(state.selection_seconds_left)
		return
	if _loading:
		return
	if state.phase=="finished" and not _result_animating:
		_close_pool()
		lifecycle.show_ranking(state)
		return
	lifecycle.hide_all()
	_reset_hits()
	_inspect_cards.clear()
	for c: Control in [_board_layer,_hud_layer,_hand_layer,_market_layer,_tip_layer,_inspect_layer,_extra_layer]:
		_clear(c)
	_countdown_label=null
	_choice_countdown_label=null
	_ready_countdown_label=null
	_tip_info.clear()
	_tip_bounds=Rect2()
	var bg: String={"午餐":"res://assets/board/street_noon.png","晚餐":"res://assets/board/street_dinner.png"}.get(state.meal_name,BOARD)
	_background.texture=_get_texture(bg) if ResourceLoader.exists(bg) else _get_texture(BOARD)
	if _has_recruit_offer():
		if _choice_mode!="recruit":
			_choice_mode="recruit"
			# Forget old hover identity/pinned state on modal entry.
			_pinned_info.clear()
			_hover_id=""
			_hover_suppressed_id=""
		_inspect_seat=-1
		_market_open=false
		_odds_open=false
		_close_pool()
	elif _choice_mode=="recruit":
		# No stale offer when selected, expired or auto-resolved at round end.
		_choice_mode=""
		_hover_id=""
		_hover_suppressed_id=""
	if state.phase in ["prep","service"] and not state.talent_offer.is_empty() and _choice_mode!="recruit":
		_choice_mode="talent"
		_summary_open=false
		_inspect_seat=-1
		_pinned_info.clear()
		_close_pool()
	elif _choice_mode=="talent" and state.talent_offer.is_empty():_choice_mode=""
	if _choice_mode in ["talent","recruit"]:
		_summary_open=false
		_market_requested=false
		_market_open=false
		_odds_open=false
	# The ordinary market remains the user's choice. Result/ready lock/drag
	# temporarily hide it; mandatory choices above explicitly clear intent.
	if not bool(_own().get("alive",false)):
		_market_requested=false
		_summary_open=false
		_spices_expanded=false
	_market_open=_market_requested and _phase_allows_economy() and not _dragging and _inspect_seat<0 and not _summary_open
	_market_layer.visible=_market_open
	# Recruitment cards must place their hover details above the modal itself.
	_tip_layer.z_index=8 if _choice_mode=="recruit" else 6
	_tip_layer.visible=_choice_mode!="talent"
	if not _pool_can_view():_close_pool()
	elif is_instance_valid(pool_panel) and pool_panel.visible:pool_panel.update_stock(adapter.public_dish_pool())
	_render_board()
	if _market_open and _phase_allows_economy():
		_render_market()
	if _inspect_seat>=0:
		_render_inspect()
	if _summary_open:_render_round_summary()
	_render_hud()
	# Reflow current guest badges before the newly visible fixed HUD is drawn.
	if is_instance_valid(battle):battle.refresh_hud_layout()
	if bool(_own().get("alive",false)):
		_render_hand()
	_reconcile_awakening_visuals()
	if not _choice_mode.is_empty():
		_render_choices()
	if _dragging and _special_drag.is_empty() and not _drag_source.begins_with("market_"):
		var sale:int=state.sale_price(_drag_card,0)
		var sell_button:=_light_action(_hud_layer,"sell",Rect2(1460,389,180,65),"",23,Color("#edaaaa"))
		if _drag_source.begins_with("hand_") and _awakening_sale_blocked(_id_index(_drag_source),int(_drag_card.get("uid",-1))):
			_hud_text(sell_button,"出售",Rect2(Vector2.ZERO,sell_button.size),23,Color("#bf9595"))
		else:
			_label(sell_button,"出售",Rect2(8,4,88,56),23)
			_coin_label(sell_button,Rect2(91,9,80,46),sale,23)
	if not _pinned_info.is_empty():
		_render_pinned()
	if not _dragging:
		_update_hover(_last_pos)
	if _dragging or not _pending_seasoning.is_empty():_highlight_drop(_last_pos)

func _opponent_for(seat: int) -> int:
	var pair: Dictionary=adapter.pair_for_seat(seat)
	if pair.is_empty():
		return -1
	return int(pair.get("b",-1)) if int(pair.get("a",-1))==seat else int(pair.get("a",-1))

func _chef_path(seat: int,portrait: bool=false) -> String:
	var p: Dictionary=_player(seat)
	var file: String=CHEF_FILES.get(str(p.get("chef_id","human_female")),"Chef_Human_Female")
	var full: String="res://assets/chefs/"+file+".png"
	var portrait_path: String="res://assets/chefs/"+file+"_portrait.png"
	if portrait and ResourceLoader.exists(portrait_path):return portrait_path
	return full if ResourceLoader.exists(full) else UI+"placeholder_talent.svg"

func _portrait_player(parent: Node,seat: int,rect: Rect2) -> void:
	var portrait:=_texture(parent,_chef_path(seat,true),rect)
	portrait.texture=ChefPortrait.tight_texture(portrait.texture)

# Service events use physical world indices. The player always sees their
# layout from below, which requires rotating both rows and the route when A.
func _display_slot(world_slot:int) -> int:
	return BoardRules.rotate_slot(world_slot) if _view_side=="A" else world_slot

func _service_position(side:String,world_slot:int) -> Vector2:
	var positions:Array=LOWER_POS if side==_view_side else UPPER_POS
	return positions[_display_slot(world_slot)]

func _service_positions(side:String) -> Array:
	var positions:Array=[]
	for world_slot in range(GRID_SIZE):
		positions.append(_service_position(side,world_slot))
	return positions

# Presentation-only projection of a physical square through the board camera:
# distant rows are slightly smaller, and the depth axis is foreshortened.
func _board_tile_rect(local_slot:int,lower:bool)->Rect2:
	var rear:bool=local_slot>=GRID_COLS
	var dimensions:=Vector2(84,52) if rear else Vector2(78,46)
	if not lower:dimensions=Vector2(67,40) if rear else Vector2(72,43)
	return Rect2(Vector2(51,47)-dimensions*0.5,dimensions)

# Public lineup contains no physical position; give each stable visible UID a
# dummy station via a dedicated visual RNG, never the simulation/shop RNG.
# Keep assignments across unrelated redraws and hidden opponent rearrangement.
func _public_prep_display(seat:int,lower:bool)->Array:
	if _public_prep_slot_round!=state.round_number:
		_public_prep_slot_maps.clear()
		_public_prep_slot_round=state.round_number
	var key:="%s:%s"%[seat,lower]
	var roster:Array=adapter.public_board_for_prep(seat,0)
	var assignments:Dictionary=_public_prep_slot_maps.get(key,{})
	var alive:Dictionary={}
	for card:Dictionary in roster:alive[int(card.get("uid",-1))]=true
	for uid in assignments.keys():
		if not alive.has(uid):assignments.erase(uid)
	var available:Array[int]=[]
	for i:int in range(GRID_SIZE):
		if BoardRules.is_local_slot_allowed(i if lower else BoardRules.rotate_slot(i)):available.append(i)
	var rng:=RandomNumberGenerator.new()
	rng.seed=int(state.seed_value)+int(state.round_number)*1000003+seat*8191+(19 if lower else 37)
	for i:int in range(available.size()-1,0,-1):
		var j:int=rng.randi_range(0,i)
		var swap:int=available[i]
		available[i]=available[j]
		available[j]=swap
	for occupied:int in assignments.values():available.erase(occupied)
	var display:Array=[]
	for card:Dictionary in roster:
		var uid:int=int(card.get("uid",-1))
		if not assignments.has(uid):
			if available.is_empty():continue
			assignments[uid]=available.pop_front()
		display.append({"card":card,"slot":int(assignments[uid])})
	_public_prep_slot_maps[key]=assignments
	return display

func _render_board() -> void:
	var service: bool=state.phase in ["service","result","finished"] and not _visual_result.is_empty()
	var own_visual: int=_observed_seat
	var opponent: int=_opponent_for(own_visual)
	if service:
		own_visual=int(_visual_result.get("a",0)) if _view_side=="A" else int(_visual_result.get("b",0))
		opponent=int(_visual_result.get("b",1)) if _view_side=="A" else int(_visual_result.get("a",1))
	_update_chef_actor("OwnChef",own_visual,Presenter.LOWER_CHEF_AREA)
	if opponent>=0:_update_chef_actor("OpponentChef",opponent,Presenter.UPPER_CHEF_AREA)
	else:_remove_actor("OpponentChef")
	if service:
		var lower: Array=_visual_a if _view_side=="A" else _visual_b
		var upper: Array=_visual_b if _view_side=="A" else _visual_a
		# Rear first on the upper side, front first on the lower side: draw depth
		# follows screen y, while stable model indices remain front 0-7/rear 8-15.
		for local in range(GRID_SIZE):
			var up: int=(local+GRID_COLS)%GRID_SIZE
			var upper_world:int=_display_slot(up) # rotation is its own inverse
			var lower_world:int=_display_slot(local)
			_draw_dish_position(upper[upper_world],UPPER_POS[up],"opponent_%s"%up,false)
			_draw_dish_position(lower[lower_world],LOWER_POS[local],"slot_%s"%local,false)
	else:
		if own_visual==0:
			for i in range(mini(GRID_SIZE,state.slots.size())):
				if not BoardRules.is_local_slot_allowed(i):continue
				_draw_dish_position(state.slots[i],LOWER_POS[i],"slot_%s"%i,true,i)
		else:
			var public_lower:Array=_public_prep_display(own_visual,true)
			for i:int in range(public_lower.size()):
				var entry:Dictionary=public_lower[i]
				var visual_slot:int=entry.slot
				_draw_dish_position(entry.card,LOWER_POS[visual_slot],"slot_%s"%i,false,visual_slot)
		# Keep the compact public roster IDs for inspection, but visually put
		# each dish at a real mirrored legal dummy station, not a floating line.
		if opponent>=0:
			var preview:Array=_public_prep_display(opponent,false)
			for i:int in range(preview.size()):
				var entry:Dictionary=preview[i]
				var visual_slot:int=entry.slot
				_draw_dish_position(entry.card,UPPER_POS[visual_slot],"opponent_%s"%i,false,visual_slot)

func _draw_dish_position(card: Dictionary,center: Vector2,id: String,allow_empty: bool,visual_slot:int=-1) -> void:
	# Hit rects are non-overlapping across all 16 own slots. The actual table and
	# dish are independent external assets, not background art or drawn circles.
	var r:=Rect2(center+Vector2(-51,-40),Vector2(102,70))
	if card.is_empty() and not allow_empty:return
	if not card.is_empty() and state.phase!="prep" and int(card.get("stock",1))<=0:return
	var c:=_control(_board_layer,r,id)
	if visual_slot<0:visual_slot=_id_index(id)
	c.set_meta("visual_slot",visual_slot)
	if card.is_empty():
		var tile_rect:=_board_tile_rect(visual_slot,id.begins_with("slot_"))
		var marker:=_texture(c,UI+"board_square_slot.svg",tile_rect,false,Color(0.73,0.96,0.81,0.88))
		marker.name="SlotMarker"
		# A clear own-side serving area without painting the neutral street.
		var base:=Panel.new()
		base.name="OwnSlotGuide"
		base.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var style:=StyleBoxFlat.new()
		style.bg_color=Color.TRANSPARENT
		style.border_color=Color.TRANSPARENT
		style.set_border_width_all(2)
		style.set_corner_radius_all(2)
		base.add_theme_stylebox_override("panel",style)
		c.add_child(base)
		base.position=tile_rect.position;base.size=tile_rect.size
		_register(id,r,c)
		return
	var table:=_texture(c,UI+"serving_table.svg",Rect2(22,34,58,26),false)
	table.name="DishServingTable"
	# Steam is behind the dish and never crosses the head-up information.
	_add_steam(c,card)
	var art:=_dish_art(c,card,Rect2(0,6,102,66))
	art.name="BoardDishArt"
	art.texture=BoardDishArt.texture(str(card.get("id","")),_get_texture(_dish_path(card)))
	var private_progress:bool=state.phase=="prep" and _observed_seat==0 and id.begins_with("slot_")
	# Prep derives servings from permanent level. Replay follows the real
	# current stock and maximum capacity (including actual promotion bonuses).
	# The own/other color is relative to the current observer, never world A/B.
	var base_portions:int=RuleData.dish_portions(int(card.get("level",1)))
	var live:bool=state.phase in ["service","result","finished"]
	var portions:int=int(card.get("stock",base_portions)) if live else base_portions
	var capacity:int=int(card.get("initial_stock",base_portions)) if live else base_portions
	# A single compact HUD: a circular level medallion (private awakening
	# progress on its rim) joins the true serving cells on the right.
	# Opponents get the same neutral level disc, but no incomplete ring.
	var bar:=DishPortionBar.build(c,portions,capacity,id.begins_with("slot_"),Vector2(51,5))
	bar.z_index=2
	# Keep the integrated HUD clear of the projected stone bank, not just
	# the dish centre. Sample the full two-dimensional horizontal footprint.
	if id.begins_with("slot_"):
		var hud_bounds:=DishPortionBar.medallion_rect(bar).merge(Rect2(bar.position,bar.size))
		var world_bounds:=Rect2(r.position+hud_bounds.position,hud_bounds.size)
		var safe_y:float=0.0
		for x:int in range(floori(world_bounds.position.x),ceili(world_bounds.end.x)+1,2):
			safe_y=maxf(safe_y,Presenter.lower_bank_edge_y(float(x))+10.0)
		bar.position.y+=maxf(0.0,safe_y-world_bounds.position.y)
	var badge_rect:=DishPortionBar.medallion_rect(bar)
	var medallion:=Panel.new()
	medallion.name="DishLevelMedallion"
	medallion.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var medallion_style:=StyleBoxFlat.new()
	medallion_style.bg_color=DishPortionBar.FRAME_FILL
	medallion_style.border_color=Color("#4a4050")
	medallion_style.set_border_width_all(2)
	medallion_style.set_corner_radius_all(int(DishPortionBar.MEDALLION_SIZE*0.5))
	medallion.add_theme_stylebox_override("panel",medallion_style)
	c.add_child(medallion)
	medallion.position=badge_rect.position
	medallion.size=badge_rect.size
	medallion.z_index=2
	var ring:=_awakening_ring(c,card,badge_rect,private_progress,"DishAwakeningRing")
	if ring!=null:ring.z_index=3
	var level_text:String=str(card.get("level",1))
	var level_px:int=18
	while level_px>7 and _font.get_string_size(level_text,HORIZONTAL_ALIGNMENT_LEFT,-1,level_px).x>badge_rect.size.x-10.0:level_px-=1
	var lvl:=_hud_text(c,level_text,badge_rect,level_px,GOLD if bool(card.get("awakened",false)) else CREAM)
	lvl.name="DishLevel"
	lvl.z_index=4
	lvl.add_theme_constant_override("outline_size",2)
	lvl.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	lvl.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	if state.phase=="prep" and id.begins_with("slot_") and _observed_seat==0:
		_track_level_growth(card,center,lvl)
	# The UI stores only the viewable copy, including service snapshots.
	_inspect_cards[id]=_visible_awakening_card(card,private_progress)
	_register(id,r,c)
	var equip: String=str(card.get("equipment",""))
	var shared:bool=equip.is_empty() and not str(card.get("shared_equipment","")).is_empty()
	if shared:equip=str(card.shared_equipment)
	if not equip.is_empty() and equip!="<null>":
		var e:=_special_entry("equipment",equip)
		var local_rect:=Rect2(69,32,30,30)
		var area:=Rect2(r.position+local_rect.position,local_rect.size)
		var button:=_control(c,local_rect)
		_rare_spice_frame(button,Rect2(Vector2.ZERO,area.size))
		_texture(button,CatalogData.resolve_art(e),Rect2(3,3,25,25))
		button.name="SharedSpice" if shared else "EquippedSpice"
		if shared:
			var frame:Panel=button.get_node_or_null("RareSpiceFrame") as Panel
			if frame!=null:
				var shared_style:=StyleBoxFlat.new()
				shared_style.bg_color=Color("#234a3e")
				shared_style.border_color=Color("#a7e8bc")
				shared_style.set_border_width_all(2)
				shared_style.set_corner_radius_all(7)
				frame.add_theme_stylebox_override("panel",shared_style)
			button.modulate=Color(0.85,1.00,0.89)
			_hud_text(button,"共",Rect2(17,-6,24,22),15,Color("#b7f3c6"))
			e=e.duplicate(true)
			e["shared_equipment"]=true
		var eid: String="equipped_"+id.get_slice("_",1) if not shared and id.begins_with("slot_") and _can_position() else id+"_equip"
		_inspect_cards[eid]=e
		_register(eid,area,button)
	var key: int=int(card.get("_ui_dish_key",-1))
	if state.phase=="service" and _restock_flights.has(key):
		var remaining:float=float(_restock_flights[key].get("until",0)-Time.get_ticks_msec())*0.001
		if remaining>0:
			c.modulate.a=0.0
			c.create_tween().tween_property(c,"modulate:a",1.0,0.025).set_delay(remaining)
	if state.phase=="service" and _promotion_motion.has(key):
		var motion: Dictionary=_promotion_motion[key]
		var seconds: float=PROMOTION_SECONDS*maxf(0.01,battle.time_scale)
		var elapsed: float=float(Time.get_ticks_msec()-int(motion.start))*0.001
		if elapsed<seconds:
			var old_center: Vector2=motion.from
			var progress: float=clampf(elapsed/seconds,0.0,1.0)
			c.position=r.position+(old_center-center)*(1.0-progress)
			var tween:=c.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tween.tween_property(c,"position",r.position,seconds-elapsed)
		else:
			_promotion_motion.erase(key)

# Slots retain 16 local array indices, with only 14 actual serving spaces.
# A blocked bend is never registered as a hit target or drawn as a placeable tile.
func _slot_at(p: Vector2) -> int:
	for i in range(GRID_SIZE):
		var id: String="slot_%s"%i
		if _hit_rects.has(id) and _rect_for_id(id).has_point(p):return i
	return -1

func _blocked_slot_at(p:Vector2) -> int:
	if not _can_position() or _observed_seat!=0:return -1
	for i in range(GRID_SIZE):
		if BoardRules.is_local_slot_allowed(i):continue
		var r:=Rect2(LOWER_POS[i]+Vector2(-51,-40),Vector2(102,70))
		if _world_rect(r).has_point(p):return i
	return -1

func _show_blocked_drop(p:Vector2) -> void:
	# A small red invalid feedback appears ONLY while targeting the blocked
	# area. No slot artwork, click rectangle, or persistent tile is created.
	var blocked:int=_blocked_slot_at(p) if _dragging or not _pending_seasoning.is_empty() else -1
	if is_instance_valid(_ghost):
		# Tint the moving card/plate as well, so the ghost itself never hides
		# the red invalid feedback beneath it.
		_ghost.modulate=Color(1.0,0.55,0.55,_ghost.modulate.a) if blocked>=0 else Color(1.0,1.0,1.0,_ghost.modulate.a)
	if blocked<0:
		if is_instance_valid(_forbidden_drop):_forbidden_drop.hide()
		return
	if not is_instance_valid(_forbidden_drop) or not _forbidden_drop.is_inside_tree():
		_forbidden_drop=_control(_board_layer,Rect2(Vector2.ZERO,Vector2(74,44)),"ForbiddenDropFeedback")
		_hud_text(_forbidden_drop,"×",Rect2(Vector2.ZERO,Vector2(74,44)),44,Color("#ff6a76"))
	_forbidden_drop.position=LOWER_POS[blocked]+Vector2(-37,-22)
	_forbidden_drop.show()

func _own_play_area(p:Vector2)->bool:
	if not _can_position() or _observed_seat!=0 or _blocked_slot_at(p)>=0:return false
	var hit:String=_hit(p)
	if not hit.is_empty() and not hit.begins_with("slot_") and not hit.begins_with("equipped_"):return false
	# Exact board targets, including the rear edge, remain valid.
	if _slot_at(p)>=0:return true
	var world:=_to_world(p)
	if world.x<92.0 or world.x>1440.0:return false
	# The rear-most legal station extends below the ordinary play bank;
	# modest off-cell snaps are allowed immediately around that station only.
	if world.y>812.0:
		for index:int in range(GRID_COLS,GRID_SIZE):
			if not BoardRules.is_local_slot_allowed(index):continue
			if Rect2(LOWER_POS[index]+Vector2(-51,-40),Vector2(102,70)).grow(10.0).has_point(world):return true
		return false
	return world.y>=Presenter.lower_bank_edge_y(world.x)+7.0

func _drag_kind()->String:
	return _special_drag if not _special_drag.is_empty() else _drag_source.get_slice("_",0)

func _is_direct_drag()->bool:
	if _drag_card.get("kind","")!="seasoning":return false
	if _drag_source.begins_with("market_"):return str(_drag_card.get("target_mode",_drag_card.get("effect_rule",{}).get("target_mode","one")))=="direct"
	return _drag_source.begins_with("hand_") and state.has_method("seasoning_is_direct") and state.seasoning_is_direct(_id_index(_drag_source),0)

func _legal_drop_at(slot:int)->bool:
	if not _dragging or not _can_position() or _drag_started_phase!="prep" or _drag_round!=state.round_number:return false
	if int(_drag_card.get("uid",-1))>=0 and _drag_source.begins_with("market_"):
		var index:int=_id_index(_drag_source)
		if index<0 or index>=state.market.size() or int(state.market[index].get("uid",-2))!=int(_drag_card.uid):return false
	if _is_direct_drag():return state.can_deploy_market(_id_index(_drag_source),-1,0) if _drag_source.begins_with("market_") else state.can_use_seasoning(_id_index(_drag_source),-1,-1,0)
	return state.can_drop(_drag_kind(),_id_index(_drag_source),slot,0,-1)

# -1 rejects, -2 is a legal direct cast with no dish target.
func _drag_merge_preview()->Dictionary:
	if not _dragging or not _can_position() or _drag_round!=state.round_number or _drag_started_phase!="prep":return {}
	if _drag_card.get("kind","")!="dish":return {}
	var kind:String=_drag_kind()
	var index:int=_id_index(_drag_source)
	if kind=="market" and state.has_method("market_merge_preview"):
		if index>=0 and index<state.market.size() and int(state.market[index].get("uid",-2))==int(_drag_card.get("uid",-1)):
			return _market_merge_preview(index)
	if kind=="hand" and state.has_method("hand_merge_preview"):
		if index>=0 and index<state.hand.size() and int(state.hand[index].get("uid",-2))==int(_drag_card.get("uid",-1)):
			return state.hand_merge_preview(index,0)
	return {}

func _merge_drop_target()->int:
	if not _dragging or not _can_position() or _drag_started_phase!="prep" or _drag_round!=state.round_number:return -1
	var kind:String=_drag_kind()
	if _drag_card.get("kind","")!="dish" or kind not in ["hand","market"]:return -1
	var index:int=_id_index(_drag_source)
	var merge:int=state.hand_merge_target(index,0) if kind=="hand" else state.market_merge_target(index,0)
	return merge if merge>=0 and _legal_drop_at(merge) else -1

func _resolve_drop(p:Vector2)->int:
	if not _dragging or not _own_play_area(p) or _drag_started_phase!="prep" or _drag_round!=state.round_number:return -1
	if _is_direct_drag():return -2 if _legal_drop_at(-1) else -1
	var kind:String=_drag_kind()
	# Correct target is the existing same-name dish independent of
	# nearest open cell and deployed count. Every legal bank release becomes it.
	var merge:int=_merge_drop_target()
	if merge>=0:return merge
	var exact:int=_slot_at(p)
	if exact>=0:return exact if _legal_drop_at(exact) else -1
	# In the ground between registered tiles, choose nearest legal destination.
	# For a single-target spice/seasoning never jump across the board or apply
	# to an unrelated target: snap only within a generous local tolerance.
	var nearest:int=-1
	var best:float=INF
	var target_only:bool=_drag_card.get("kind","")=="seasoning" or kind in ["equipment","equipped"]
	for i in range(GRID_SIZE):
		if not BoardRules.is_local_slot_allowed(i) or not _legal_drop_at(i):continue
		var distance:float=p.distance_to(_world_point(LOWER_POS[i]))
		if distance<best:
			best=distance
			nearest=i
	if target_only and best>105.0:return -1
	return nearest

func _highlight_drop(p: Vector2) -> void:
	var target:int=_resolve_drop(p)
	var direct:bool=_is_direct_drag()
	var merge:int=_merge_drop_target()
	var merge_preview:=_drag_merge_preview()
	var preview_slot:int=target if _dragging and target>=0 and merge<0 and merge_preview.is_empty() and _drag_card.get("kind","")=="dish" and target<state.slots.size() and state.slots[target].is_empty() else -1
	if is_instance_valid(_drop_preview) and (not _drop_preview.is_inside_tree() or int(_drop_preview.get_meta("slot",-1))!=preview_slot):
		_drop_preview.queue_free()
		_drop_preview=null
	if preview_slot>=0 and not is_instance_valid(_drop_preview):
		_drop_preview=_control(_board_layer,Rect2(LOWER_POS[preview_slot]+Vector2(-45,-42),Vector2(90,70)),"PlacementPreview")
		_drop_preview.set_meta("slot",preview_slot)
		var preview_art:=_dish_art(_drop_preview,_drag_card,Rect2(0,8,90,66))
		preview_art.texture=BoardDishArt.texture(str(_drag_card.get("id","")),_get_texture(_dish_path(_drag_card)))
		_drop_preview.modulate=Color(1.05,1.15,1.0,0.62)
	var raw_slot:int=_slot_at(p)
	_show_blocked_drop(p)
	_drop_status.clear()
	for i in range(GRID_SIZE):
		var id:String="slot_%s"%i
		if not _hit_nodes.has(id) or not is_instance_valid(_hit_nodes[id]):continue
		var node:Control=_hit_nodes[id]
		var legal:bool=_legal_drop_at(i) or merge>=0
		_drop_status[i]=legal
		var current:bool=i==target
		var rejected:bool=target==-1 and raw_slot==i
		node.set_meta("drop_selected",current)
		# A global card highlights the chef and the own play region, not a
		# fictional specific target. Legal tiles only appear as a gentle guide.
		var marker:TextureRect=node.get_node_or_null("DropMarker") as TextureRect
		if marker==null:
			marker=_texture(node,UI+"board_square_slot.svg",_board_tile_rect(i,true),false)
			marker.name="DropMarker"
		var col:=Color(0.70,1.23,0.83,0.64) if legal else Color(1.30,0.35,0.42,0.84)
		if (direct or merge>=0) and legal and not current:col.a=0.28
		if current or rejected:col.a=1.0
		marker.visible=legal or rejected
		marker.modulate=col
		marker.set_meta("drop_base_alpha",col.a)
		var outline:Panel=node.get_node_or_null("DropOutline") as Panel
		if outline==null:
			outline=Panel.new()
			outline.name="DropOutline"
			outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
			node.add_child(outline)
			var tile_rect:=_board_tile_rect(i,true)
			outline.position=tile_rect.position
			outline.size=tile_rect.size
		var style:=StyleBoxFlat.new()
		style.bg_color=Color.TRANSPARENT
		style.set_corner_radius_all(2)
		style.set_border_width_all(3 if current or rejected else 1)
		style.border_color=Color.TRANSPARENT # projected SVG supplies the visible outline
		outline.add_theme_stylebox_override("panel",style)
		outline.visible=legal or rejected
		outline.set_meta("legal",legal)
		outline.set_meta("selected",current)
		outline.set_meta("rejected",rejected)
		node.modulate=Color(1.14,1.28,1.10) if current and legal else (Color(1.22,0.80,0.82) if rejected else Color.WHITE)
	# A hand-resident identity can be the real merge destination. Never show
	# a false deployed-dish ghost on the empty cell that merely accepts it.
	if int(merge_preview.get("slot",-1))<0 and not merge_preview.is_empty():
		var hand_target:=_awakening_hand_node(int(merge_preview.get("target_uid",-1)))
		if is_instance_valid(hand_target):hand_target.modulate=Color(1.14,1.28,1.10) if target>=0 else Color.WHITE
	if is_instance_valid(_ghost):
		var locked_sale:bool=_hit(p)=="sell" and _drag_source.begins_with("hand_") and _awakening_sale_blocked(_id_index(_drag_source),int(_drag_card.get("uid",-1)))
		var valid:bool=(target!=-1 or _hit(p) in ["sell","equipment_return"]) and not locked_sale
		_ghost.modulate=Color(1.0,1.0,1.0,0.90) if valid else Color(1.0,0.55,0.55,0.90)
	if _chef_actors.has("OwnChef") and is_instance_valid(_chef_actors["OwnChef"].get("node")):
		_chef_actors["OwnChef"].node.modulate=Color(1.18,1.35,1.05) if target==-2 else Color.WHITE
	if _hit_nodes.has("sell"):_hit_nodes["sell"].modulate=Color(1.65,1.1,1.1) if _hit(p)=="sell" else Color.WHITE

func _pending_hand_index()->int:
	if _pending_seasoning.is_empty() or state==null:return -1
	for i in range(state.hand.size()):
		if int(state.hand[i].get("uid",-2))==int(_pending_seasoning.get("uid",-1)):return i
	return -1

# A common hand strip, not a second ground inventory. Rare spices use their
# own purple/gold frame and are independent of the eight-card hand limit.
func _rare_spice_frame(parent:Node,area:Rect2)->void:
	var panel:=Panel.new()
	panel.name="RareSpiceFrame"
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var style:=StyleBoxFlat.new()
	style.bg_color=Color("#35234e")
	style.border_color=Color("#ffdda0")
	style.set_border_width_all(2)
	style.set_corner_radius_all(7)
	panel.add_theme_stylebox_override("panel",style)
	parent.add_child(panel)
	panel.position=area.position
	panel.size=area.size

func _render_hand() -> void:
	var n:int=state.hand.size()
	var inventory:Array=state.equipment_inventory
	var discard:Array[int]=[]
	if state.phase=="prep" and state.has_method("hand_service_overflow_indices"):
		discard=state.hand_service_overflow_indices(0)
	var total_gears:int=inventory.size()
	if total_gears<=2:_spices_expanded=false
	var expanded:bool=_spices_expanded and not _dragging
	var gears:int=mini(total_gears,2)
	var count_area:=Rect2(418,873,91,46)
	_hud_text(_hand_layer,"手牌 %s"%n,count_area,22,GOLD if n<=8 else Color("#ff8579"))
	var hand_w:float=112.0
	var gear_w:float=100.0
	var card_h:float=139.0
	var row_width:float=878.0
	var separation:float=12.0 if n>0 and gears>0 else 0.0
	var hand_span:float=hand_w+114.0*float(n-1) if n>0 else 0.0
	var gear_span:float=gear_w+104.0*float(gears-1) if gears>0 else 0.0
	if hand_span+separation+gear_span>row_width:
		# Reserve a meaningful region for rare spices before compacting the
		# shared strip. Keep card art full-size; only the inter-card distance
		# shrinks. Each overlapped card has its own visible, clickable strip.
		gear_span=minf(gear_span,row_width*(0.45 if n>0 else 1.0))
		hand_span=minf(hand_span,row_width-separation-gear_span)
	var hand_stride:float=clampf((hand_span-hand_w)/maxf(1.0,float(n-1)),6.0,114.0)
	var gear_stride:float=clampf((gear_span-gear_w)/maxf(1.0,float(gears-1)),6.0,104.0)
	var start_x:float=clampf(836.0-(hand_span+separation+gear_span)*0.5,514.0,1392.0-hand_span-separation-gear_span)
	for i in range(n):
		var area:=Rect2(start_x+i*hand_stride,802,hand_w,card_h)
		var c:=_card(_hand_layer,state.hand[i],area,false)
		c.name="HandCard_%s"%i
		c.set_meta("hand_base_position",c.position)
		var hit_area:=area
		if i<n-1:hit_area.size.x=minf(hand_w,hand_stride)
		if i in discard:
			var hint:=_action_outline(c,Rect2(2,2,maxf(4.0,hit_area.size.x-4),card_h-4),Color("#ffaa68"),3,"OverflowDiscardHint",5)
			hint.set_meta("uid",int(state.hand[i].get("uid",-1)))
			# Bright warning swatch on the visible strip stays distinguishable
			# from the ordinary red/gold seasoning border even in a fanned hand.
			var stripe:=ColorRect.new()
			stripe.name="OverflowDiscardStripe"
			stripe.color=Color("#ff9860")
			stripe.mouse_filter=Control.MOUSE_FILTER_IGNORE
			hint.add_child(stripe)
			stripe.position=Vector2(2,37)
			stripe.size=Vector2(6,52)
			if hit_area.size.x>=22.0:_hud_text(hint,"!",Rect2(4,35,17,29),23,Color("#ffad6d"))
			c.set_meta("will_discard",true)
		_register("hand_%s"%i,hit_area,c)
	var start:float=start_x+hand_span+separation
	if total_gears>2:
		var stack_toggle:=_light_action(_hand_layer,"spice_stack_toggle",Rect2(start,590 if expanded else 759,maxf(gear_span,102.0),39),"收起香料" if expanded else "香料 ×%s ▾"%total_gears,19,GOLD)
		stack_toggle.z_index=4
	if expanded:
		var tray:=_soft_surface(_hand_layer,Rect2(500,630,900,164),0.97,true)
		tray.name="RareSpiceExpandedPanel"
		tray.z_index=2
		var stride:float=clampf(778.0/maxf(1,float(total_gears-1)),12.0,104.0)
		var full:float=gear_w+stride*(total_gears-1)
		var left:float=950-full*0.5
		for i in range(total_gears):
			_render_inventory_spice(inventory,i,Rect2(left+i*stride,644,gear_w,card_h),stride,i==total_gears-1,3)
	else:
		for i in range(gears):
			_render_inventory_spice(inventory,total_gears-gears+i,Rect2(start+i*gear_stride,802,gear_w,card_h),gear_stride,i==gears-1)
	if _special_drag=="equipped":
		# Explicit return action appears only during drag, without hiding cards.
		_light_action(_hand_layer,"equipment_return",Rect2(1450,505,192,44),"取回香料",21)

func _render_inventory_spice(inventory:Array,i:int,area:Rect2,stride:float,last:bool,base_z:int=0)->void:
	var e:=_special_entry("equipment",str(inventory[i]))
	var c:=_control(_hand_layer,area,"HandSpice_%s"%i)
	c.z_index=base_z
	c.set_meta("hand_base_z",base_z)
	c.set_meta("hand_base_position",c.position)
	_rare_spice_frame(c,Rect2(Vector2.ZERO,area.size))
	_hud_text(c,"稀有香料",Rect2(2,4,area.size.x-4,22),16,GOLD)
	_texture(c,CatalogData.resolve_art(e),Rect2(7,27,area.size.x-14,72))
	_hud_text(c,str(e.get("name","")),Rect2(2,102,area.size.x-4,31),16,CREAM)
	_inspect_cards["equipment_%s"%i]=e
	var hit_area:=area
	if not last:hit_area.size.x=minf(area.size.x,stride)
	_register("equipment_%s"%i,hit_area,c)

func _special_entry(kind: String, name_text: String) -> Dictionary:
	for e: Dictionary in CatalogData.entries(kind):
		if str(e.name)==name_text or str(e.id)==name_text or str(e.get("model_key",""))==name_text:
			return e
	return {"name":name_text,"category":kind,"kind":kind,"id":name_text}

func _sorted_player_seats()->Array[int]:
	var seats:Array[int]=[]
	if state==null:return seats
	var snapshot:Dictionary={}
	for seat:int in range(state.player_count):
		seats.append(seat)
		snapshot[seat]=_player(seat)
	seats.sort_custom(func(a:int,b:int)->bool:
		var pa:Dictionary=snapshot[a]
		var pb:Dictionary=snapshot[b]
		var alive_a:bool=bool(pa.get("alive",false))
		var alive_b:bool=bool(pb.get("alive",false))
		if alive_a!=alive_b:return alive_a
		if alive_a and int(pa.get("hp",0))!=int(pb.get("hp",0)):return int(pa.hp)>int(pb.hp)
		if not alive_a and int(pa.get("rank",99))!=int(pb.get("rank",99)):return int(pa.get("rank",99))<int(pb.get("rank",99))
		return a<b)
	return seats

func _opponent_hud_area(seat:int,known_order:Array[int]=[])->Rect2:
	var order:Array[int]=_sorted_player_seats() if known_order.is_empty() else known_order
	var row:int=order.find(seat)
	if row<0:return Rect2()
	var h:float=32.0 if state.player_count>6 else (40.0 if state.player_count>4 else 58.0)
	return Rect2(13,94+row*(h+2.0),280,h)

func _short_player_name(seat:int)->String:
	return str(_player(seat).get("name","—")) if seat>=0 else "—"

func _display_pair()->Dictionary:
	if not _visual_result.is_empty() and state.phase in ["service","result","finished"]:
		return _visual_result.get("pair",{})
	return adapter.pair_for_seat(_observed_seat)

func _opponent_name_for_pair(seat:int)->String:
	var name_text:=_short_player_name(seat)
	var pair:=_display_pair()
	if (int(pair.get("a",-1))==seat and bool(pair.get("mirror_a",false))) or (int(pair.get("b",-1))==seat and bool(pair.get("mirror_b",false))):name_text+="（镜像）"
	return name_text

func _render_matchup(prep:bool)->void:
	var lower:int=_observed_seat
	var upper:int=_opponent_for(lower)
	if not prep and not _visual_result.is_empty():
		lower=int(_visual_result.get("a",0)) if _view_side=="A" else int(_visual_result.get("b",0))
		upper=int(_visual_result.get("b",-1)) if _view_side=="A" else int(_visual_result.get("a",-1))
	if upper<0:return
	var watch:bool=lower!=0
	var text_lower:String=("下方 · " if watch else "己方 · ")+_short_player_name(lower)
	var text_upper:String=("上方 · " if watch else "对手 · ")+_opponent_name_for_pair(upper)
	if _market_open or _inspect_seat>=0:return # keep overlay headers clear.
	# The upper outside-bend rear cells reach the top of the zoomed battle
	# view. Keep the real opponent name/score on the clear upper-left of
	# center, without shifting any slot or guest approach coordinate.
	var caption_left:=Rect2(409,76,157,36) if prep else Rect2(405,54,130,34)
	var caption_right:=Rect2(645,76,130,36) if prep else Rect2(637,54,132,34)
	var lower_name:=_hud_text(_hud_layer,text_lower,caption_left,22 if prep else 19,Color("#bff0d5"),HORIZONTAL_ALIGNMENT_RIGHT)
	lower_name.name="MatchupOwnName"
	var upper_font:int=22 if prep else 19
	while upper_font>14 and _font.get_string_size(text_upper,HORIZONTAL_ALIGNMENT_LEFT,-1,upper_font).x>caption_right.size.x-4:upper_font-=1
	var upper_name:=_hud_text(_hud_layer,text_upper,caption_right,upper_font,Color("#ffd0ba"),HORIZONTAL_ALIGNMENT_LEFT)
	upper_name.name="MatchupOpponentName"
	if prep:_hud_text(_hud_layer,"观战" if watch else "对阵",Rect2(581,76,51,36),19,GOLD)
	else:
		var low:int=_vote_a if _view_side=="A" else _vote_b
		var high:int=_vote_b if _view_side=="A" else _vote_a
		var score:=_hud_text(_hud_layer,"%s : %s"%[low,high],Rect2(535,45,102,42),28,GOLD)
		score.name="MatchupScore"
		var popularity:=_hud_text(_hud_layer,"人气",Rect2(536,87,100,22),16,GOLD)
		popularity.name="MatchupPopularity"

func _pool_can_view()->bool:
	return state!=null and state.phase in ["prep","service"] and not _loading and not _result_animating and _inspect_seat<0 and _choice_mode.is_empty() and not _dragging and (_market_open and _phase_allows_economy() or not bool(_own().get("alive",false)))

func _close_pool()->void:
	if is_instance_valid(pool_panel) and pool_panel.visible:
		pool_panel.close_panel()

func _toggle_pool()->void:
	if not is_instance_valid(pool_panel):return
	if pool_panel.visible:
		pool_panel.close_panel()
	elif _pool_can_view():
		_clear_pin()
		pool_panel.open_panel(adapter.public_dish_pool())

func _render_hud() -> void:
	var prep: bool=state.phase=="prep"
	var own: Dictionary=_own()
	var phase_caption: String="第%s回合"%state.round_number
	var round_title:=_hud_text(_hud_layer,phase_caption,Rect2(607,17,458,51) if prep else Rect2(607,3,458,44),32,CREAM)
	round_title.name="RoundTitle"
	if prep:
		_countdown_label=_hud_text(_hud_layer,"%02ds"%int(ceil(state.preparation_seconds_left)),Rect2(1060,17,105,51),31,GOLD)
		_countdown_label.name="RoundCountdown"
		_light_action(_hud_layer,"exit",Rect2(16,16,66,62),"↩",34)
	if not _market_open:
		var order:=_sorted_player_seats()
		for row in range(order.size()):
			var seat:int=order[row]
			var p:Dictionary=_player(seat)
			var area:=_opponent_hud_area(seat,order)
			var pnode:=_control(_hud_layer,area,"PlayerHUD_%s"%seat)
			var is_self:bool=seat==0
			var matched:bool=seat==_observed_seat or seat==_opponent_for(_observed_seat)
			if is_self:_soft_surface(pnode,Rect2(Vector2.ZERO,area.size),0.72,true)
			elif matched:_soft_surface(pnode,Rect2(Vector2.ZERO,area.size),0.27)
			else:_soft_surface(pnode,Rect2(Vector2.ZERO,area.size),0.12)
			var rank_text:String=str(row+1) if bool(p.alive) else str(p.get("rank",0))
			var name_color:Color=Color("#bff0d5") if is_self else (GOLD if matched else CREAM)
			var hp_text:String="♥ %s"%int(p.hp) if bool(p.alive) else "第%s名"%int(p.rank)
			var hp_color:Color=Color("#ff9e98") if bool(p.alive) else DIM
			if state.player_count>4:
				var h:float=area.size.y
				_hud_text(pnode,rank_text,Rect2(1,0,24,h),19,GOLD)
				_portrait_player(pnode,seat,Rect2(26,0,h,h))
				_hud_text(pnode,str(p.name),Rect2(26+h+5,0,94,h),22,name_color,HORIZONTAL_ALIGNMENT_LEFT)
				_hud_text(pnode,hp_text,Rect2(164,0,65,h),22,hp_color,HORIZONTAL_ALIGNMENT_LEFT)
				_hud_text(pnode,"Lv.%s"%int(p.chef_level),Rect2(229,0,50,h),19,GOLD)
			else:
				_hud_text(pnode,rank_text,Rect2(0,0,25,area.size.y),21,GOLD)
				_portrait_player(pnode,seat,Rect2(28,2,54,54))
				_hud_text(pnode,str(p.name),Rect2(88,1,172,28),24,name_color,HORIZONTAL_ALIGNMENT_LEFT)
				_hud_text(pnode,hp_text,Rect2(88,28,96,29),23,hp_color,HORIZONTAL_ALIGNMENT_LEFT)
				_hud_text(pnode,"Lv.%s"%int(p.chef_level),Rect2(187,28,79,29),20,GOLD)
			if not bool(p.alive):pnode.modulate=Color(0.72,0.68,0.74)
			_register("player_%s"%seat,area,pnode)
		if _inspect_seat<0:
			if prep:_render_guest_preview()
			if not _phase_allows_economy() and _pool_can_view():_light_action(_hud_layer,"pool_stock_button",Rect2(1230,17,145,54),"库存",26)
	if _inspect_seat<0 and not _summary_open:
		if _phase_allows_economy():
			# One physical toggle in both market states. The original close id
			# is a read-only test/accessibility alias, never a second hit target.
			var toggle:=_icon_action(_hud_layer,"market",MARKET_BUTTON_RECT,"关闭市场" if _market_open else "菜市场","market.svg")
			toggle.name="MarketToggle"
			toggle.set_meta("market_open",_market_open)
			if _market_open:
				_hit_rects["close_market"]=MARKET_BUTTON_RECT
				_hit_nodes["close_market"]=toggle
				_action_outline(toggle,Rect2(3,3,130,130),Color(0.70,0.91,0.82,0.76),2,"MarketOpenOutline",65)
		if prep and state.ready_seconds_left>0.0:
			_light_action(_hud_layer,"cancel_ready",Rect2(READY_BUTTON_RECT.position,Vector2(117,77)),"撤销就绪",22)
			_ready_countdown_label=_hud_text(_hud_layer,"%s秒后锁定"%ceili(state.ready_seconds_left),Rect2(READY_BUTTON_RECT.position+Vector2(-19,77),Vector2(156,35)),21,GOLD)
		elif _can_position():_icon_action(_hud_layer,"ready",READY_BUTTON_RECT,"可出餐","bell.svg")
		elif prep and bool(own.get("alive",false)) and bool(own.get("confirmed",false)):_hud_text(_hud_layer,"已就绪",READY_BUTTON_RECT,27,GOLD)
		if prep and bool(own.get("alive",false)) and _observed_seat==0:
			var deployed:int=_count_deployed()
			var limit:int=state.placement_limit
			var count:=_hud_text(_hud_layer,"%s/%s"%[deployed,limit],DEPLOYMENT_COUNT_RECT,48,GOLD)
			count.name="DeploymentCount"
			count.set_meta("deployed",deployed)
			count.set_meta("limit",limit)
	if _inspect_seat<0:_render_talents_equipment()
	if bool(own.get("alive",false)) and not state.last_round_summary(0).is_empty() and _choice_mode.is_empty() and not _market_open and _inspect_seat<0 and not _summary_open:
		_light_action(_hud_layer,"round_summary",Rect2(1490,238,164,48),"上回合明细",20)
	_render_matchup(prep)
	if not prep and (_market_open or _inspect_seat>=0):
		var low_votes:int=_vote_a if _view_side=="A" else _vote_b
		var high_votes:int=_vote_b if _view_side=="A" else _vote_a
		var low_seat:int=int(_visual_result.get("a",_observed_seat)) if _view_side=="A" else int(_visual_result.get("b",_observed_seat))
		var high_seat:int=int(_visual_result.get("b",-1)) if _view_side=="A" else int(_visual_result.get("a",-1))
		_hud_text(_hud_layer,"人气 · %s  %s:%s  %s"%[_short_player_name(low_seat),low_votes,high_votes,_opponent_name_for_pair(high_seat)],Rect2(568,66,536,33),22,GOLD)
	if not bool(own.get("alive",false)):
		_hud_text(_hud_layer,"已淘汰 · 第%s名"%int(own.get("rank",0)),Rect2(15,836,358,84),27,GOLD)
		if not _summary_open and state.phase in ["prep","service"]:
			_light_action(_hud_layer,"watch_speed_2",Rect2(1140,850,125,55),"×2" if _watch_speed!=2.0 else "×2 ✓",24)
			_light_action(_hud_layer,"watch_speed_4",Rect2(1276,850,125,55),"×4" if _watch_speed!=4.0 else "×4 ✓",24)
			_light_action(_hud_layer,"watch_finish",Rect2(1412,850,236,55),"直达最终排名",23)
		return
	_soft_surface(_hud_layer,Rect2(1406,850,191,74),0.23)
	_texture(_hud_layer,UI+"coin.svg",Rect2(1418,866,47,47))
	_hud_text(_hud_layer,str(state.gold),Rect2(1471,850,104,74),43,GOLD)
	var own_area:=Rect2(13,802,130,130)
	var own_portrait:=_control(_hud_layer,own_area)
	_portrait_player(own_portrait,0,Rect2(Vector2.ZERO,own_area.size))
	_register("own_profile",own_area,own_portrait)
	var own_name_area:=Rect2(145,798,128,34)
	var own_name:=_hud_text(_hud_layer,"%s · %s"%[str(own.get("name","玩家")),str(own.get("chef_name",""))],own_name_area,20,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_register("own_profile_name",own_name_area,own_name)
	_hud_text(_hud_layer,"♥ %s"%int(own.hp),Rect2(145,833,66,32),23,Color("#ff9e98"),HORIZONTAL_ALIGNMENT_LEFT)
	_hud_text(_hud_layer,"Lv.%s"%state.chef_level,Rect2(211,833,63,32),21,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	if str(own.get("chef_id",""))=="stone":
		var reserve_area:=Rect2(145,762,129,33)
		var reserve:=_hud_text(_hud_layer,"暂存 %s"%int(state.transfer_levels),reserve_area,18,Color("#b7f3c6"))
		reserve.name="StoneTransferLevels"
		_register("stone_transfer",reserve_area,reserve)
	var max_level: bool=state.xp_to_next<=0
	var cost: int=int(state.get("upgrade_cost")) if state.get("upgrade_cost")!=null else maxi(0,state.xp_to_next-state.xp)
	_hud_text(_hud_layer,"满级" if max_level else "%s/%s XP"%[state.xp,state.xp_to_next],Rect2(145,864,129,28),19,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	if not max_level and _phase_allows_economy():
		var up_area:=Rect2(144,891,130,40)
		var up:=_light_action(_hud_layer,"upgrade",up_area,"",24)
		_hud_text(up,"↑ 升级",Rect2(3,0,69,40),18,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
		_coin_label(up,Rect2(72,2,54,36),cost,19)
		var can_afford:bool=state.gold>=cost
		up.set_meta("affordable",can_afford)
		if can_afford:
			_action_outline(up,Rect2(2,2,up_area.size.x-4,up_area.size.y-4),Color(0.65,0.96,0.82,0.8),2,"UpgradeAvailableHint",8)
		else:up.modulate=Color(0.61,0.60,0.65);up.set_meta("base_modulate",up.modulate)

func _render_guest_preview() -> void:
	var pair:Dictionary=adapter.pair_for_seat(_observed_seat)
	var specs:Array=pair.get("guest_specs",[]).duplicate(true)
	if specs.is_empty():return
	var rotate:bool=adapter.own_side_for_result(pair,_observed_seat)=="A"
	for visitor:Dictionary in preload("res://scripts/ui/guest_queue_preview.gd").mount(_hud_layer,specs,rotate):
		_inspect_cards[visitor.id]=visitor.info
		_register(visitor.id,visitor.rect,visitor.node)

func _render_talents_equipment() -> void:
	if not bool(_own().get("alive",false)):return
	var talents:Array=state.talents
	for i in range(talents.size()):
		var e:=_special_entry("talent",str(talents[i]))
		var a:=Rect2(TALENT_ROW_ORIGIN+Vector2(0.0,TALENT_ROW_STEP*i),TALENT_ROW_SIZE)
		var c:=_control(_hud_layer,a,"SelectedTalent_%s"%i)
		var ring:=_texture(c,UI+"button_round.svg",Rect2(0,0,42,42),false)
		ring.name="SelectedTalentRing"
		var art:=_texture(c,CatalogData.resolve_art(e),Rect2(4,4,34,34))
		art.name="SelectedTalentIcon"
		var title:String=str(e.get("name",""))
		var px:int=22
		while px>16 and _font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>169.0:px-=1
		var name_label:=_hud_text(c,title,Rect2(48,0,172,42),px,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
		name_label.name="SelectedTalentName"
		c.set_meta("talent_name",title)
		_inspect_cards["talent_%s"%i]=e
		_register("talent_%s"%i,a,c)
	if _phase_allows_economy() and state.get("talent_offer")!=null and not state.talent_offer.is_empty():
		_light_action(_hud_layer,"talent_offer",Rect2(1470,77,168,40),"选择天赋",21)

func _render_market() -> void:
	_dim(_market_layer,Rect2(0,0,DESIGN_SIZE.x,535),0.50)
	_hud_text(_market_layer,"⊘ 本局禁用：%s菜系"%state.banned_cuisine,Rect2(105,18,410,54),23,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_light_action(_market_layer,"pool_stock_button",Rect2(490,18,110,54),"库存",25)
	var guide_index:int=_market_purchase_guide()
	for i in range(state.market.size()):
		var area:=Rect2(178+i*302,103,260,380)
		var card: Dictionary=state.market[i].duplicate(true)
		if not card.is_empty():card["price"]=state.market_price(i,0)
		var c:=_card(_market_layer,card,area,true)
		var preview:=_market_merge_preview(i)
		if not preview.is_empty():_market_awakening_hint(c,preview)
		elif guide_index==i:
			var rim:=_action_outline(c,Rect2(4,4,c.size.x-8,c.size.y-8),Color("#e7ffb2"),5,"MarketRecommendationGlow",8)
			_pulse_hint(rim)
		if not card.is_empty():
			var uid:int=int(card.get("uid",-1))
			if _market_seen_uids.has(i) and int(_market_seen_uids[i])!=uid:_market_fade_started[i]=0.20
			_market_seen_uids[i]=uid
			var affordable:bool=int(state.gold)>=int(card.price)
			c.set_meta("affordable",affordable)
			var tag:=Rect2(area.position.x+(area.size.x-117)*0.5,area.end.y+6,117,44)
			var price:=_control(_market_layer,tag,"MarketPrice_%s"%i)
			price.set_meta("affordable",affordable)
			_texture(price,UI+"coin.svg",Rect2(18,3,36,36))
			var amount:=_hud_text(price,str(card.price),Rect2(59,0,40,44),31,GOLD if affordable else Color("#ff9c94"))
			amount.name="MarketPriceAmount"
			_register("market_%s"%i,Rect2(area.position,Vector2(area.size.x,area.size.y+50)),c)
			var remaining:float=float(_market_fade_started.get(i,0.0))
			c.modulate.a=lerpf(1.0,0.84,clampf(remaining/0.20,0.0,1.0))
			c.set_meta("is_refilling",remaining>0.0)
	var refresh:=_light_action(_market_layer,"refresh",Rect2(1501,215,137,156),"")
	_hud_text(refresh,"↻",Rect2(13,5,111,56),43,GOLD)
	_hud_text(refresh,"刷新",Rect2(0,61,137,37),25,CREAM)
	var refresh_count:=_hud_text(refresh,"×%s"%state.free_refreshes if state.free_refreshes>0 else "1",Rect2(0,102,137,40),27,GOLD)
	refresh_count.name="MarketRefreshCount"
	var special_tier:int=int(state.special_refresh_tier)
	var special_count:int=int(state.special_refresh_count)
	if special_tier>0 and special_count>0:
		var special:=_light_action(_market_layer,"special_refresh",Rect2(1488,382,161,108),"",23,Color("#b7f3c6"))
		_hud_text(special,"专场刷新",Rect2(5,5,151,34),22,Color("#b7f3c6"))
		_hud_text(special,"下次 %s阶"%_roman(special_tier),Rect2(5,38,151,32),20,CREAM)
		var special_label:=_hud_text(special,"×%s"%special_count,Rect2(5,70,151,34),21,GOLD)
		special_label.name="SpecialRefreshCount"
	_light_action(_market_layer,"toggle_odds",Rect2(1500,500 if special_count>0 else 386,138,50),"品阶概率 ▴" if _odds_open else "品阶概率 ▾",20)
	if _odds_open:
		var odds:String=""
		for i in range(5):odds+=("　　" if i>0 else "")+"%s  %s%%"%[_roman(i+1),int(state.tier_probabilities[i])]
		var odds_panel:=_soft_surface(_market_layer,Rect2(359,583,954,86),0.83,true)
		odds_panel.name="TierOddsPanel"
		_hud_text(odds_panel,odds,Rect2(9,0,936,43),25,CREAM)
		var spice_pct:int=RuleData.MARKET_SEASONING_PERCENT
		_hud_text(odds_panel,"菜品 %s%%　　调料 %s%%"%[100-spice_pct,spice_pct],Rect2(9,44,936,34),20,GOLD)

func _market_purchase_guide()->int:
	if is_instance_valid(sfx) and sfx.has_method("is_beginner_guidance_enabled") and not sfx.is_beginner_guidance_enabled():return -1
	if not _can_position() or _observed_seat!=0:return -1
	var dish:int=-1
	var spice:int=-1
	var merge:int=-1
	for i in range(state.market.size()):
		var card:Dictionary=state.market[i]
		if card.is_empty() or int(state.gold)<int(state.market_price(i,0)):continue
		if merge<0 and not _market_merge_preview(i).is_empty():merge=i
		var legal:bool=card.get("kind","")=="seasoning" and str(card.get("target_mode",card.get("effect_rule",{}).get("target_mode","one")))=="direct" and state.can_deploy_market(i,-1,0)
		if not legal:
			for slot:int in range(GRID_SIZE):
				if BoardRules.is_local_slot_allowed(slot) and state.can_deploy_market(i,slot,0):
					legal=true
					break
		if legal:
			if card.get("kind","")=="dish" and dish<0:dish=i
			elif card.get("kind","")=="seasoning" and spice<0:spice=i
	if merge>=0:return merge
	if _count_deployed()<state.placement_limit and dish>=0:
		return dish
	if spice>=0:
		return spice
	if dish>=0:return dish
	return -1

func _render_inspect() -> void:
	var p: Dictionary=_player(_inspect_seat)
	if p.is_empty():return
	_dim(_inspect_layer,Rect2(Vector2.ZERO,DESIGN_SIZE),0.58)
	_soft_surface(_inspect_layer,Rect2(276,92,1211,666),0.94,true)
	var chef_area:=Rect2(286,106,76,76)
	var chef_icon:=_control(_inspect_layer,chef_area,"InspectChefPortrait")
	_portrait_player(chef_icon,_inspect_seat,Rect2(Vector2.ZERO,chef_area.size))
	_register("inspect_chef",chef_area,chef_icon)
	_label(_inspect_layer,"%s  ·  %s" % [p.name,p.chef_name],Rect2(365,106,590,37),28,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	var xp_text:String="满级" if int(p.xp_to_next)<=0 else "%s/%s"%[p.xp,p.xp_to_next]
	_label(_inspect_layer,"♥ %s　金币 %s　等级 %s　经验 %s" % [p.hp,p.gold,p.chef_level,xp_text],Rect2(365,146,880,40),22,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_action(_inspect_layer,"close_inspect",Rect2(1400,108,62,62),"×",32,true)
	if state.phase=="service" and bool(p.alive):
		_action(_inspect_layer,"watch_pair",Rect2(1210,106,177,58),"观战",22)
	var chef:Dictionary=_chef_entry(_inspect_seat)
	_label(_inspect_layer,"厨师被动 · "+str(chef.get("skill_name","")),Rect2(305,208,740,39),26,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	var passive:=_rich(_inspect_layer,str(chef.get("effect_bbcode",chef.get("effect",""))),Rect2(305,252,1130,64),23,CREAM)
	passive.name="InspectChefPassive"
	var hand_count:=_label(_inspect_layer,"手牌 %s 张" % int(p.get("hand_count",0)),Rect2(1100,208,340,40),24,GOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	hand_count.name="InspectHandCount"
	# Public lineup is compact and ordered by identity, not station order.
	# Even in service the inspection display does not unnecessarily show a grid;
	# actual visible positions can be watched in the combat scene.
	var board:Array=adapter.public_board_for_prep(_inspect_seat,0)
	_inspect_row("上阵菜品",board,"inspect_board",345)
	var names: Array[String]=[]
	for t: Variant in p.get("talents",[]):names.append(str(t))
	_label(_inspect_layer,"天赋　"+("、".join(names) if not names.is_empty() else "—"),Rect2(305,501,1140,50),22,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	var gears: Array[String]=[]
	for g: Variant in p.get("equipment_inventory",[]):
		gears.append(str(_special_entry("equipment",str(g)).get("name",g)))
	for card: Dictionary in board:
		if not str(card.get("equipment","")).is_empty():
			gears.append("%s：%s" % [card.name,_special_entry("equipment",str(card.equipment)).get("name",card.equipment)])
	_rich(_inspect_layer,"稀有香料　"+("、".join(gears) if not gears.is_empty() else "—"),Rect2(305,569,1135,143),22,CREAM)

func _inspect_row(title: String,cards: Array,prefix: String,y: float) -> void:
	_label(_inspect_layer,title,Rect2(286,y+12,129,55),24,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	var stride: float=minf(89.0,1000.0/float(maxi(1,cards.size())))
	for i in range(cards.size()):
		var card: Dictionary=cards[i]
		if card.is_empty():
			continue
		var r:=Rect2(431+i*stride,y,80,125)
		var c:=_card(_inspect_layer,card,r,false)
		_card_progress(c,card,"InspectAwakeningRing",_inspect_seat==0)
		var id: String=prefix+"_"+str(i)
		_inspect_cards[id]=_visible_awakening_card(card,_inspect_seat==0)
		_register(id,r,c)

func _render_choices() -> void:
	_dim(_extra_layer,Rect2(Vector2.ZERO,DESIGN_SIZE),0.53)
	_hud_text(_extra_layer,"选择倒计时",Rect2(974,56,168,42),22,GOLD)
	_choice_countdown_label=_hud_text(_extra_layer,"%02ds"%ceili(state.choice_seconds_left),Rect2(1128,56,95,42),30,GOLD)
	_choice_countdown_label.name="ChoiceCountdown"
	if _choice_mode=="recruit":
		var cards:Array=state.recruit_offer
		if cards.is_empty():return
		var width:float=282.0
		var spacing:float=38.0
		var start:float=(DESIGN_SIZE.x-(float(cards.size())*width+float(cards.size()-1)*spacing))*0.5
		# Keep the actual round number and live preparation timer readable above
		# the modal dim. The model, not this overlay, owns timeout resolution.
		_hud_text(_extra_layer,"第%s回合"%state.round_number,Rect2(607,17,458,51),32,CREAM)
		_countdown_label=_hud_text(_extra_layer,"%02ds"%int(ceil(state.preparation_seconds_left)),Rect2(1060,17,105,51),31,GOLD)
		_hud_text(_extra_layer,"选择1道赤炉菜品",Rect2(455,124,762,68),42,GOLD)
		for i in range(cards.size()):
			var card:Dictionary=cards[i]
			var r:=Rect2(start+i*(width+spacing),222,width,445)
			var c:=_card(_extra_layer,card,r,true)
			c.name="RecruitChoice_%s"%i
			var id:String="recruit_choice_%s"%i
			_inspect_cards[id]=card.duplicate(true)
			_register(id,r,c)
		return
	if _choice_mode=="talent":
		var list: Array=state.talent_offer
		_hud_text(_extra_layer,"选择天赋",Rect2(455,124,762,68),42,GOLD)
		for i in range(list.size()):
			var e:=_special_entry(_choice_mode,str(list[i]))
			var r:=Rect2(306+i*354,205,340,530)
			var c:=_control(_extra_layer,r)
			_soft_surface(c,Rect2(Vector2.ZERO,r.size),0.91,true)
			_texture(c,CatalogData.resolve_art(e),Rect2(82,22,176,146))
			_hud_text(c,str(e.name),Rect2(9,172,322,53),29,GOLD)
			var description:=_rich(c,str(e.get("effect_bbcode",_keyword_markup(str(e.get("effect",""))))),Rect2(23,232,294,270),23,CREAM)
			description.name="TalentDescription_%s"%i
			description.scroll_active=true
			description.mouse_filter=Control.MOUSE_FILTER_PASS
			var id: String=_choice_mode+"_choice_%s"%i
			_inspect_cards[id]=e
			_register(id,r,c)

func _chef_entry(seat:int) -> Dictionary:
	return CatalogData.get_entry("chef",str(_player(seat).get("chef_id","")))

func _get_card(id: String) -> Dictionary:
	if id in ["own_profile","own_profile_name","stone_transfer"]:return _chef_entry(0)
	if id=="inspect_chef":return _chef_entry(_inspect_seat)
	if id.begins_with("player_"):return _chef_entry(_id_index(id))
	if _inspect_cards.has(id):
		return _inspect_cards[id]
	return super._get_card(id)

func _rect_for_id(id: String) -> Rect2:
	if id=="guest" or id.begins_with("guest_"):
		if state!=null and state.phase=="service" and not _market_open and _inspect_seat<0:
			var guests: Array=battle.get_guest_targets()
			if id=="guest":
				return _world_rect(guests[0].get("body_rect",guests[0].rect)) if not guests.is_empty() else Rect2()
			# Exposed clickable anchor remains a real body even when its compact
			# badge is nudged aside to prevent overlaps. _hit separately permits the badge.
			return _world_rect(battle._guest_body_rect(int(id.get_slice("_",1))))
		return Rect2()
	# A temporarily hidden market retains its nodes during a drag but must
	# not continue receiving manual hit tests through the board.
	if not _market_open and _hit_nodes.has(id):
		var node:Control=_hit_nodes[id]
		if is_instance_valid(node) and _market_layer.is_ancestor_of(node):return Rect2()
	var rect:Rect2=super._rect_for_id(id)
	return _world_rect(rect) if _world_hit_ids.has(id) else rect

func get_click_rect(id: String) -> Rect2:
	if _match_menu_open:
		var area:Rect2=_menu_rects.get(id,Rect2())
		if not area.has_area():return Rect2()
		var transform:Transform2D=get_global_transform_with_canvas()
		var a:Vector2=transform*area.position
		return Rect2(a,transform*area.end-a)
	if is_instance_valid(lifecycle) and (state.phase=="selection" or _loading or (state.phase=="finished" and not _result_animating)):
		return lifecycle.get_click_rect(id)
	return super.get_click_rect(id)

func _hit(p: Vector2) -> String:
	if is_instance_valid(pool_panel) and pool_panel.visible and pool_panel.contains_logical_point(p):return ""
	if _summary_open:
		return "close_round_summary" if _hit_rects.get("close_round_summary",Rect2()).has_point(p) else ""
	if _has_recruit_offer() or _choice_mode=="recruit":
		for i in range(_hit_order.size()-1,-1,-1):
			var key:String=_hit_order[i]
			if key.begins_with("recruit_choice_") and _hit_rects[key].has_point(p):return key
		return ""
	if _choice_mode=="talent":
		for i in range(_hit_order.size()-1,-1,-1):
			var key: String=_hit_order[i]
			if (key.begins_with("talent_choice_") or key.begins_with("equipment_choice_") or key=="close_choice") and _hit_rects[key].has_point(p):return key
		return ""
	var guest_id: String=""
	if state!=null and state.phase=="service" and not _market_open and _inspect_seat<0:
		for g: Dictionary in battle.get_guest_targets():
			var body:Rect2=g.get("body_rect",g.rect)
			var badge:Rect2=g.get("badge_rect",Rect2())
			if _world_rect(body).grow(8.0).has_point(p) or (badge.has_area() and _world_rect(badge).grow(3.0).has_point(p)):
				guest_id="guest_%s"%int(g.guest_id)
	for i in range(_hit_order.size()-1,-1,-1):
		var id: String=_hit_order[i]
		if _inspect_seat>=0 and (id.begins_with("slot_") or id.begins_with("opponent_") or id.begins_with("equipped_")):continue
		if _market_open and (id.begins_with("opponent_") or ((id.begins_with("slot_") or id.begins_with("equipped_")) and not _can_position())):continue
		if _spices_expanded and not _dragging and Rect2(500,630,900,164).has_point(p) and (id.begins_with("slot_") or id.begins_with("equipped_") or id.begins_with("opponent_")):continue
		var rect: Rect2=_rect_for_id(id)
		if rect.has_point(p):
			return guest_id if not guest_id.is_empty() and (id.begins_with("slot_") or id.begins_with("opponent_")) else id
	return guest_id

func _is_market_blank(at:Vector2)->bool:
	if not _market_open or _dragging or not _choice_mode.is_empty() or not _pending_seasoning.is_empty():return false
	if not _pinned_info.is_empty() and _tip_bounds.has_point(at):return false
	if _odds_open and Rect2(359,583,954,86).has_point(at):return false
	if _spices_expanded and Rect2(500,630,900,164).has_point(at):return false
	if _can_position() and Rect2(166,536,1200,42).has_point(at):return false
	var id:String=_hit(at)
	if id.is_empty():return true
	return id.begins_with("slot_") and _get_card(id).is_empty()

func _release_matches(id: String, at: Vector2) -> bool:
	# A walking guest can move between button-down and button-up. Retain the
	# identity captured at press, not whichever target happens to move under it.
	if id.begins_with("guest_") and at.distance_to(_pressed_pos)<=11.0:
		return not _guest_info_for(id).is_empty() or not _guest_press_info.is_empty()
	return super._release_matches(id,at)

func _guest_info_for(id: String) -> Dictionary:
	var rect: Rect2=_rect_for_id(id)
	if not rect.has_area():
		return {}
	if id=="guest":
		var targets: Array=battle.get_guest_targets()
		return targets[0].info if not targets.is_empty() else {}
	return battle.get_guest_info(int(id.get_slice("_",1)))

func _activate(id: String,pressed_uid: int=-1) -> void:
	if _match_menu_open:return
	if id=="exit":
		_open_match_menu()
		return
	if id=="cancel_ready":
		if state.cancel_ready():_sound("click")
		_render()
		return
	if id=="round_summary":
		if not bool(_own().get("alive",false)):return
		_summary_open=true
		_market_requested=false
		_market_open=false
		_close_pool()
		_clear_pin()
		_render()
		return
	if id=="close_round_summary":
		_summary_open=false
		_render()
		return
	if id in ["watch_speed_2","watch_speed_4"] and not bool(_own().get("alive",false)):
		var speed:float=2.0 if id=="watch_speed_2" else 4.0
		_watch_speed=1.0 if _watch_speed==speed else speed
		battle.time_scale=0.05 if _test_fast else 1.0/_watch_speed
		_render()
		return
	if id=="watch_finish" and not bool(_own().get("alive",false)):
		call_deferred("_skip_to_final")
		return
	if _has_recruit_offer():
		if id.begins_with("recruit_choice_"):
			var index:int=int(id.get_slice("_",2))
			var cards:Array=state.recruit_offer
			if index>=0 and index<cards.size():
				var candidate:Dictionary=cards[index].duplicate(true)
				# Ignore a stale pointer selection if a forced timeout or redraw
				# changed the candidate identity while the mouse was down.
				if pressed_uid>=0 and pressed_uid!=int(candidate.get("uid",-1)):return
				var choice_rect:=_rect_for_id(id)
				_clear_pin()
				if state.choose_recruit(index,0):
					_sound("click")
					_market_open=false
					# Reuse movement animation only; no price is rendered and
					# unlike a purchase there is no refilled market slot.
					_play_purchase(candidate,choice_rect,"")
				_render()
		return
	if id.begins_with("recruit_choice_"):return
	if id=="spice_stack_toggle":
		_spices_expanded=not _spices_expanded
		_clear_pin()
		_render()
		return
	if id=="pool_stock_button":
		_toggle_pool()
		_sound("click")
		return
	if id=="special_refresh":
		if _phase_allows_economy() and _market_open and state.refresh_special_market(0):
			_sound("refresh")
			_clear_pin()
			_render()
		return
	if id=="toggle_odds":
		_odds_open=not _odds_open
		_clear_pin()
		_render()
		return
	if id=="close_market":
		_close_pool()
		_odds_open=false
		_market_requested=false
		_market_open=false
		_clear_pin()
		_render()
		return
	if id=="talent_offer":
		_choice_mode="talent"
		_render()
		return
	if id.begins_with("talent_choice_"):
		if state.choose_talent(int(id.get_slice("_",2)),0):_sound("click")
		_choice_mode=""
		_render()
		return
	if id=="upgrade":
		if _phase_allows_economy() and state.has_method("buy_upgrade"):
			if state.buy_upgrade(0):_sound("level_up")
			else:_notice("金币不足" if state.xp_to_next>0 else "已满级")
			_render()
			return
	if id.begins_with("player_") or id in ["own_profile","own_profile_name","stone_transfer"]:
		_close_pool()
		var seat: int=0 if id in ["own_profile","own_profile_name","stone_transfer"] else _id_index(id)
		_inspect_seat=-1 if _inspect_seat==seat else seat
		_market_requested=false
		_market_open=false
		_choice_mode=""
		_clear_pin()
		_sound("click")
		_render()
		return
	if id=="close_inspect":
		_inspect_seat=-1
		_clear_pin()
		_render()
		return
	if id=="watch_pair":
		var tick: int=battle.get_current_tick()
		_observed_seat=_inspect_seat
		_inspect_seat=-1
		_market_requested=false
		_market_open=false
		battle.stop()
		_start_observed_battle(maxi(0,tick))
		return
	if id=="close_choice":
		_choice_mode=""
		_render()
		return
	if id.begins_with("preview_guest_") or id.begins_with("preview_group_"):
		var info:Dictionary=_get_card(id)
		if not info.is_empty():_pin_inspector("guest",info,_rect_for_id(id))
		return
	if id.begins_with("guest_") or id=="guest":
		var info:=_guest_info_for(id)
		var anchor:Rect2=_rect_for_id(id)
		if info.is_empty() and not _guest_press_info.is_empty():
			info=_guest_press_info.duplicate(true)
			anchor=_guest_press_anchor
		if not info.is_empty():_pin_inspector("guest",info,anchor)
		return
	if id=="inspect_chef":
		var chef:Dictionary=_get_card(id)
		if not chef.is_empty():_pin_inspector("chef",chef,_rect_for_id(id))
		return
	if id.begins_with("inspect_") or id.begins_with("opponent_") or id.begins_with("talent_") or id.begins_with("equipment_") or id.begins_with("equipped_") or id.ends_with("_equip"):
		var card:=_get_card(id)
		if not card.is_empty():
			_pin_inspector(str(card.get("category","card")) if card.get("category") in ["talent","equipment"] else "card",card,_rect_for_id(id))
		return
	if id=="market":
		if _phase_allows_economy() and _choice_mode.is_empty():
			var opening:bool=not _market_open
			_clear_pin()
			_inspect_seat=-1
			_odds_open=false
			if not opening:_close_pool()
			_market_requested=opening
			_render()
		return
	if id=="ready":
		_begin_service()
		return
	var before_gold: int=state.gold
	var before_level: int=state.chef_level
	var before_hand: int=state.hand.size()
	var before_free: int=state.free_refreshes
	var bought: Dictionary=_get_card(id).duplicate(true) if id.begins_with("market_") else {}
	var offer_rect: Rect2=_rect_for_id(id)
	super._activate(id,pressed_uid)
	if state==null:
		return
	if id.begins_with("market_") and state.hand.size()>before_hand:
		_sound("buy")
		_play_purchase(bought,offer_rect,id)
	elif id=="refresh" and (state.gold!=before_gold or state.free_refreshes!=before_free):
		_sound("refresh")
	elif id=="upgrade" and state.gold<before_gold:
		_sound("level_up" if state.chef_level>before_level else "click")


func _try_drag(id: String) -> void:
	if not _pending_seasoning.is_empty() or not _choice_mode.is_empty():return
	if id.begins_with("equipment_") and id.get_slice_count("_")==2 or id.begins_with("equipped_"):
		if not _can_position():
			return
		var card: Dictionary=_get_card(id)
		if card.is_empty():
			return
		_clear(_toast_layer)
		_special_drag="equipped" if id.begins_with("equipped_") else "equipment"
		_special_index=_id_index(id)
		_dragging=true
		_drag_source=id
		_drag_started_phase=state.phase
		_drag_round=state.round_number
		_drag_card=card.duplicate(true)
		_drag_overlay_was_open=_market_open
		_market_open=false
		_inspect_seat=-1
		_clear_pin()
		_render()
		_clear(_drag_layer)
		_ghost=_control(_drag_layer,Rect2(_last_pos-Vector2(42,42),Vector2(84,84)))
		_texture(_ghost,UI+"button_round.svg",Rect2(Vector2.ZERO,_ghost.size))
		_texture(_ghost,CatalogData.resolve_art(card),Rect2(8,8,68,68))
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
		return
	if not (id.begins_with("hand_") or id.begins_with("market_") or id.begins_with("slot_")):
		return
	if (id.begins_with("market_") or id.begins_with("slot_")) and not _can_position():
		if state.phase=="service":
			_pressed_id=""
			_pressed_uid=-1
			_notice("营业中不可上阵")
		return
	_inspect_seat=-1
	if id.begins_with("market_"):
		var card:Dictionary=_get_card(id)
		if card.is_empty() or (_pressed_uid>=0 and _pressed_uid!=int(card.get("uid",-1))):return
		# The market is fully hit-testable from its first rendered frame. The
		# original UID, not the later replacement occupying this spot, is dragged.
		_dragging=true
		_drag_started_phase=state.phase
		_drag_round=state.round_number
		_clear_pin()
		_drag_source=id
		_drag_card=card.duplicate(true)
		_drag_from_market=true
		_drag_overlay_was_open=_market_open
		_market_open=false
		# Preserve the ready board/hand/hit nodes instead of rebuilding the
		# whole view just to hide the market between pointer-down and drop.
		_market_layer.hide()
		_close_pool()
		_clear(_drag_layer)
		_ghost=_card(_drag_layer,card,Rect2(_last_pos-Vector2(59,85),Vector2(119,171)),false)
		_ghost.modulate.a=0.9
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
	else:super._try_drag(id)
	if _dragging:
		_clear(_toast_layer)
		_highlight_drop(_last_pos)

func _awakening_sale_blocked(index:int,uid:int)->bool:
	if state==null or not state.has_method("is_awakening_return_in_hand"):return false
	if index<0 or index>=state.hand.size() or int(state.hand[index].get("uid",-2))!=uid:return false
	return state.is_awakening_return_in_hand(index,0)

func _finish_drag(p: Vector2) -> void:
	# Resolve while the source/phase/round and original hand UID still exist.
	# Preview and commit use this exact same resolution function.
	var target:int=_resolve_drop(p)
	var merge_target:int=_merge_drop_target()
	var merge_preview:=_drag_merge_preview()
	var source:String=_drag_source
	var index:int=_id_index(source)
	var special:String=_special_drag
	var was_market_open:bool=_drag_overlay_was_open
	var begun_in_prep:bool=_drag_started_phase=="prep" and _drag_round==state.round_number
	var dragged_uid:int=int(_drag_card.get("uid",-1))
	var hit:String=_hit(p)
	var blocked:bool=_blocked_slot_at(p)>=0
	var direct:bool=_is_direct_drag()
	var before_gold:int=state.gold
	var own_area:bool=_own_play_area(p)
	_dragging=false
	_drag_source=""
	_drag_card={}
	_special_drag=""
	_special_index=-1
	_clear(_drag_layer)
	_ghost=null
	if is_instance_valid(_drop_preview):_drop_preview.queue_free()
	_drop_preview=null
	if _chef_actors.has("OwnChef") and is_instance_valid(_chef_actors["OwnChef"].get("node")):_chef_actors["OwnChef"].node.modulate=Color.WHITE
	var ok:bool=false
	var awakening_sale_refused:bool=false
	_committing_pointer=true
	if _phase_allows_economy():
		if not special.is_empty():
			if _can_position() and begun_in_prep:
				if target>=0:ok=state.move_equipment(index,target) if special=="equipped" else state.equip_from_inventory(index,target)
				elif (hit=="equipment_return" or hit.begins_with("equipment_")) and special=="equipped":ok=state.unequip(index)
		elif _can_position() and begun_in_prep and (target>=0 or target==-2):
			if source.begins_with("hand_"):
				# Never apply a stale dragged hand slot after another economy event.
				if index>=0 and index<state.hand.size() and int(state.hand[index].get("uid",-2))==dragged_uid:
					ok=state.use_seasoning(index,-1,-1,0) if direct else state.deploy_hand(index,target)
			elif source.begins_with("market_"):ok=state.deploy_market(index,-1 if direct else target,dragged_uid)
			elif source.begins_with("slot_"):ok=state.move_dish(index,target)
		elif hit=="sell":
			if source.begins_with("hand_") and index>=0 and index<state.hand.size() and int(state.hand[index].get("uid",-2))==dragged_uid:
				var protected_return:bool=_awakening_sale_blocked(index,dragged_uid)
				ok=state.sell_hand(index)
				awakening_sale_refused=protected_return and not ok
			elif source.begins_with("slot_") and _can_position() and begun_in_prep:ok=state.sell_slot(index)
	_committing_pointer=false
	# Restore the same open market after either a successful or rejected
	# temporary drag. An actual mandatory choice overrides the request.
	if was_market_open and not _has_recruit_offer() and state.talent_offer.is_empty():_market_requested=true
	_render()
	if ok:
		if source.begins_with("market_"):_sound("buy")
		if target>=0 and not bool(merge_preview.get("will_awaken",false)):
			if merge_target>=0 and target==merge_target:
				_play_dish_feedback(LOWER_POS[target],"merge")
				_sound("merge")
			elif not merge_preview.is_empty() and int(merge_preview.get("slot",-1))<0:
				_flash_hand_awaken(int(merge_preview.get("target_uid",-1)),false)
				_sound("merge")
		if not special.is_empty() and target>=0:
			_play_dish_feedback(LOWER_POS[target],"spice")
			_sound("spice_equip")
	elif awakening_sale_refused:
		_awakening_sale_notice()
	elif state.phase=="service" and not source.is_empty() and hit!="sell":
		_notice("营业中不可上阵")
	elif blocked or own_area or _slot_at(p)>=0:
		_notice("营业中不可上阵" if state.phase!="prep" or not begun_in_prep else ("此位置无法放置稀有香料" if not special.is_empty() else "此处无法打出"))
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _find_card(uid: int) -> Dictionary:
	if uid<0:
		return {}
	if state.phase=="service":
		for board: Array in [_visual_a,_visual_b]:
			for card: Dictionary in board:
				if int(card.get("uid",-2))==uid:
					return card
		# A card just sold out remains a real, stable instance for possible
		# restoration; a pinned inspector should show its actual stock (0),
		# not the unconsumed persistent lineup in the public preparation data.
		for card:Dictionary in _visual_dishes.values():
			if int(card.get("uid",-2))==uid:return card
	for p: Dictionary in adapter.public_players(0):
		for cards: Array in [p.get("board",[]),p.get("hand",[]),p.get("market",[])]:
			for card: Dictionary in cards:
				if int(card.get("uid",-2))==uid:
					return card
	return {}

func _find_card_slot(_uid: int) -> int:
	# The full simulator owns guest-specific calculations; UI shows the actual
	# base/result card snapshot rather than re-evaluating attraction independently.
	return -1

func _render_pinned() -> void:
	if _pinned_info.is_empty():
		return
	var kind: String=str(_pinned_info.type)
	var data: Dictionary=_pinned_info.data
	if kind=="card":
		var fresh: Dictionary=_find_card(int(data.get("uid",-1)))
		if not fresh.is_empty():
			data=fresh.duplicate(true)
	elif kind=="guest" and state.phase=="service":
		data=_current_pinned_guest(data)
	_pinned_info["data"]=data.duplicate(true)
	_show_inspector(kind,data,_pinned_info.anchor,true)

func _current_pinned_guest(previous:Dictionary)->Dictionary:
	var guest:Dictionary=battle.get_guest_info(int(previous.get("guest_id",previous.get("id",-1))))
	if not guest.is_empty():return guest
	# A pinned panel stays open until explicitly dismissed, but cannot keep
	# displaying a departed guest's transient effects as live information.
	var left:Dictionary=previous.duplicate(true)
	left["departed"]=true
	left["buffs"]={}
	left["recommendations"]={}
	left["scoped_bonuses"]={}
	return left

func _guest_detail_changed(old:Dictionary,fresh:Dictionary)->bool:
	for key:String in ["buffs","recommendations","scoped_bonuses","remaining_consumptions","requirement","stage","departed","target_side","target_slot","compare_scores"]:
		if old.get(key)!=fresh.get(key):return true
	return false

func _refresh_pinned_guest()->void:
	var previous:Dictionary=_pinned_info.data
	var current:Dictionary=_current_pinned_guest(previous)
	if not _guest_detail_changed(previous,current):return
	_pinned_info["data"]=current.duplicate(true)
	_show_inspector("guest",current,_pinned_info.anchor,true)

func _update_hover(p: Vector2) -> void:
	if _match_menu_open or _dragging or _summary_open:
		return
	var id:=_hit(p)
	if id.begins_with("guest_"):
		_last_guest_hover={"id":id,"rect":_rect_for_id(id),"time":Time.get_ticks_msec()}
	if not _hover_suppressed_id.is_empty():
		if id==_hover_suppressed_id:
			return
		_hover_suppressed_id=""
	if id==_hover_id and (id.is_empty() or not _tip_info.is_empty() or not _pinned_info.is_empty()):
		# The same walking guest may gain or lose real effects while the cursor
		# is stationary. Refresh only changed detail data, not every frame.
		if _pinned_info.is_empty() and id.begins_with("guest_"):
			var current:Dictionary=_guest_info_for(id)
			if not current.is_empty() and _guest_detail_changed(_tip_info.get("data",{}),current):
				_show_inspector("guest",current,_rect_for_id(id),false)
		return
	if _hit_nodes.has(_hover_id) and is_instance_valid(_hit_nodes[_hover_id]):
		var previous:Control=_hit_nodes[_hover_id]
		var previous_alpha:float=previous.modulate.a
		previous.modulate=previous.get_meta("base_modulate",Color.WHITE)
		previous.modulate.a=previous_alpha
		if previous.has_meta("hand_base_position"):
			previous.z_index=int(previous.get_meta("hand_base_z",0))
			previous.position=previous.get_meta("hand_base_position")
	_hover_id=id
	Input.set_default_cursor_shape(Input.CURSOR_ARROW if id.is_empty() else Input.CURSOR_POINTING_HAND)
	if _hit_nodes.has(id):
		var hovering:Control=_hit_nodes[id]
		var hover_alpha:float=hovering.modulate.a
		hovering.modulate=hovering.get_meta("base_modulate",Color.WHITE)*Color(1.10,1.07,1.02)
		hovering.modulate.a=hover_alpha
		if hovering.has_meta("hand_base_position"):
			hovering.z_index=int(hovering.get_meta("hand_base_z",0))+1
			hovering.position=Vector2(hovering.get_meta("hand_base_position"))-Vector2(0,18)
	if not _pinned_info.is_empty():
		return
	_clear(_tip_layer)
	_tip_info.clear()
	_tip_bounds=Rect2()
	if _choice_mode=="talent":return
	if id.begins_with("guest_") or id=="guest":
		var info:=_guest_info_for(id)
		if not info.is_empty():
			_show_inspector("guest",info,_rect_for_id(id),false)
		return
	var card: Dictionary=_get_card(id)
	if not card.is_empty():
		var kind: String=str(card.get("category","card"))
		_show_inspector(kind if kind in ["talent","equipment","guest","chef"] else "card",card,_rect_for_id(id),false)

func _show_inspector(kind: String,data: Dictionary,anchor: Rect2,pinned: bool) -> void:
	_clear(_tip_layer)
	var copy: Dictionary=_visible_awakening_card(data,_is_owned_dish(int(data.get("uid",-1))))
	# An owned hand card never presents partial merge progress, including an
	# unusual restored hand snapshot. Its true awakened state stays visible.
	var card_uid:int=int(copy.get("uid",-1))
	if kind=="card" and card_uid>=0:
		for held:Dictionary in state.hand:
			if int(held.get("uid",-2))==card_uid:
				copy.erase("merge_progress")
				break
	var title:String=str(copy.get("name",""))
	var rows:Array[String]=[]
	if kind=="card" and state.phase=="prep" and state.has_method("hand_service_overflow_indices"):
		for i:int in state.hand_service_overflow_indices(0):
			if int(copy.get("uid",-1))==int(state.hand[i].get("uid",-2)):
				rows.append("[color=#ffaa68]出餐时弃置[/color]")
				break
	var art_entry: Dictionary=copy.duplicate(true)
	if kind=="guest":
		art_entry=CatalogData.get_entry("guest",str(copy.get("species","")))
		rows.append(PlayerLanguage.guest_preference(copy))
		if copy.has("arrivals"):
			var arrivals:Array=copy.arrivals
			var appetite:int=int(arrivals[0].get("max_consumptions",1)) if not arrivals.is_empty() else int(copy.get("max_consumptions",1))
			var uniform:bool=arrivals.all(func(entry:Dictionary):return int(entry.get("max_consumptions",1))==appetite)
			var header_text:String="%s侧入口 · %s位"%["左" if copy.get("direction","L")=="L" else "右",copy.get("arrival_count",1)]
			if uniform:header_text+=" · 食量 %s份"%appetite
			rows.append(header_text)
			if pinned:
				for entry:Dictionary in arrivals:
					var line:String="第%s位　%.1fs　心动 %s"%[entry.arrival_index,float(entry.entry_tick)*0.5,entry.requirement]
					if not uniform:line+="　食量 %s份"%entry.max_consumptions
					rows.append(line)
			elif not arrivals.is_empty():
				var min_need:int=int(arrivals[0].requirement)
				var max_need:int=min_need
				for entry:Dictionary in arrivals:
					min_need=mini(min_need,int(entry.requirement))
					max_need=maxi(max_need,int(entry.requirement))
				rows.append("心动要求  %s"%(str(min_need) if min_need==max_need else "%s–%s"%[min_need,max_need]))
		elif bool(copy.get("queue_preview",false)):
			rows.append("食量 %s份 · %s侧入口" % [copy.get("max_consumptions",1),"左" if copy.get("direction","L")=="L" else "右"])
			rows.append("心动要求 %s" % copy.get("requirement",0))
			if pinned:rows.append("第%s位入场 · %.1fs" % [copy.get("arrival_index",1),float(copy.get("entry_tick",0))*0.5])
		elif bool(copy.get("departed",false)):
			rows.append("已离场")
		else:
			rows.append("剩余食量  %s/%s份"%[copy.get("remaining_consumptions",0),copy.get("max_consumptions",1)])
			if copy.has("requirement"):rows.append("心动要求  %s"%copy.requirement)
			var comparisons:Dictionary=copy.get("compare_scores",{})
			if pinned and not comparisons.is_empty():
				var own_score:int=int(comparisons.get(_view_side,-1))
				var other_score:int=int(comparisons.get("B" if _view_side=="A" else "A",-1))
				rows.append("上次比较：己方 %s · 对手 %s"%[str(own_score) if own_score>=0 else "—",str(other_score) if other_score>=0 else "—"])
			if pinned and copy.has("arrival_index"):
				rows.append("第%s位入场 · %s侧入口"%[copy.arrival_index,"左" if copy.get("display_direction",copy.get("direction","L"))=="L" else "右"])
			var states:Array[String]=PlayerLanguage.guest_state_lines(copy,_view_side)
			if not states.is_empty():
				var state_text:String=_keyword_markup("\n".join(states))
				for status:String in ["喜甜","喜酸","喜清"]:
					state_text=state_text.replace(status+"：","[b]【"+status+"】[/b]：")
				rows.append("[color=#e5c5f7]当前增益[/color]\n"+state_text)
	elif kind in ["talent","equipment","chef"]:
		if kind=="chef":rows.append("厨师被动 · "+str(copy.get("skill_name","")))
		if kind=="talent" and copy.has("exclusive_chef"):rows.append(str(copy.exclusive_chef)+" · 6级专属")
		if kind=="equipment" and copy.get("shared_equipment",false):rows.append("共享香料 · 本回合生效")
		rows.append(str(copy.get("effect_bbcode",_keyword_markup(str(copy.get("effect",""))))))
		if kind=="chef" and pinned:
			var exclusive:Dictionary=copy.get("exclusive_talent",{})
			if not exclusive.is_empty():
				rows.append("[color=#e8c778]6级专属 · %s[/color]\n%s"%[exclusive.name,exclusive.get("effect_bbcode",exclusive.get("effect",""))])
			if str(copy.get("id",""))=="stone" and str(_own().get("chef_id",""))=="stone" and anchor.position.y>=790:
				rows.append("暂存等级：%s"%int(state.transfer_levels))
	else:
		var dish:bool=copy.get("kind")=="dish"
		art_entry["category"]="dish" if dish else "seasoning"
		art_entry["asset_path"]=_dish_path(copy)
		title="%s · %s"%[_roman(int(copy.get("tier",1))),title]
		if dish:
			var level:int=int(copy.get("level",1))
			var base_attraction:int=RuleData.dish_attraction(int(copy.get("tier",1)),level)
			var bonus:int=int(copy.get("battle_bonus",0))
			var base_portions:int=RuleData.dish_portions(level)
			var live:bool=state.phase in ["service","result","finished"] and copy.has("_ui_dish_key")
			var stock_text:String="%s/%s"%[int(copy.get("stock",base_portions)),int(copy.get("initial_stock",base_portions))] if live else str(base_portions)
			rows.append("等级 %s　吸引力 %s　份量 %s"%[level,base_attraction+bonus,stock_text])
			var category_line:String=str(copy.get("cuisine",""))+"菜系"+(" · [b]【甜品】[/b]" if copy.get("dessert",false) else "")
			if bool(copy.get("awakened",false)):
				category_line+=" · [color=#e8c778]已觉醒[/color]"
			elif int(copy.get("merge_progress",0))>0:
				category_line+=" · 觉醒 %s/3"%clampi(int(copy.merge_progress),1,2)
			rows.append(category_line)
			if pinned and bonus!=0:rows.append("基础吸引力 %s　临时 %+d"%[base_attraction,bonus])
			var states:Array[String]=PlayerLanguage.dish_state_lines(copy)
			if not states.is_empty():
				rows.append("[color=#e5c5f7]调味状态[/color]\n"+_keyword_markup("\n".join(states)))
		else:rows.append(PlayerLanguage.seasoning_type(copy))
		var effect:String=str(copy.get("effect_bbcode",_keyword_markup(str(copy.get("effect","")))))
		if not effect.is_empty():
			var heading:String="卡牌效果 · 已觉醒" if dish and bool(copy.get("awakened",false)) else ("卡牌效果" if dish else "效果")
			rows.append("[color=#e8c778]"+heading+"[/color]\n"+effect)
		if dish:
			var original:Dictionary=RuleData.CARDS.get(str(copy.get("id","")),{})
			if pinned and bool(copy.get("awakened",false)):
				var normal:String=str(original.get("effect_bbcode",_keyword_markup(str(original.get("effect","")))))
				if not normal.is_empty():rows.append("[color=#e5c5f7]觉醒前[/color]\n"+normal)
			elif pinned:
				var evolved:String=str(original.get("awakened_effect_bbcode",_keyword_markup(str(original.get("awakened_effect","")))))
				if not evolved.is_empty():rows.append("[color=#e8c778]觉醒后[/color]\n"+evolved)
		var skill:String=str(copy.get("skill_bbcode",_keyword_markup(str(copy.get("skill","")))))
		if not skill.is_empty():rows.append("[color=#e5c5f7]"+PlayerLanguage.skill_heading(copy)+"[/color]\n"+skill)
		if not str(copy.get("equipment","")).is_empty():
			var gear:=_special_entry("equipment",str(copy.equipment))
			rows.append("[color=#e8c778]稀有香料 · %s[/color]"%gear.get("name","")+("\n"+str(gear.get("effect","")) if pinned else ""))
		elif not str(copy.get("shared_equipment","")).is_empty():
			var gear:=_special_entry("equipment",str(copy.shared_equipment))
			rows.append("[color=#e8c778]共享香料 · %s[/color]"%gear.get("name","")+("\n"+str(gear.get("effect","")) if pinned else ""))
		if int(copy.get("bonus_portions",0))>0:rows.append("满锅待客：本回合额外%s份"%int(copy.bonus_portions))
	var public_stock:Dictionary={}
	if pinned and kind=="card" and str(copy.get("kind",""))=="dish":
		public_stock=_public_stock_for_dish(str(copy.get("id","")))
	var footer_height:float=38.0 if not public_stock.is_empty() else 0.0
	var width:float=396.0 if pinned else 326.0
	var px:int=19 if pinned else 18
	var header:float=78.0 if pinned else 60.0
	var heights:Array[float]=[]
	var total:float=header+13.0+footer_height
	# Market offers occupy y=103..533. Even a fixed long card inspector never
	# turns the next offer's click rectangle into an invisible blocked region.
	var in_market:bool=_market_open
	var body_width:float=width-44.0
	for row:String in rows:
		var plain:=row.replace("[b]","").replace("[/b]","").replace("[color=#e8c778]","").replace("[color=#e5c5f7]","").replace("[/color]","")
		var h:float=ceilf(float(_wrap_caption(plain,body_width-5.0,px,_font).get_slice_count("\n"))*(_font.get_height(px)+3.0))+(10.0 if pinned else 6.0)
		heights.append(h)
		total+=h
	var max_height:float=388.0 if in_market else DESIGN_SIZE.y-96.0
	var height:float=minf(total,max_height)
	var x:float=anchor.end.x+9 if anchor.get_center().x<836 else anchor.position.x-width-9
	var y:float=anchor.get_center().y-height*0.5
	if in_market:x=15;y=541
	x=clampf(x,12,DESIGN_SIZE.x-width-12)
	y=clampf(y,84,DESIGN_SIZE.y-height-12)
	_tip_bounds=Rect2(x,y,width,height)
	var surface:=_soft_surface(_tip_layer,_tip_bounds,0.94,true)
	surface.name="PinnedInspector" if pinned else "CompactHoverInspector"
	surface.set_meta("pinned",pinned)
	var shown_rows:Array[String]=rows.duplicate()
	if not public_stock.is_empty():shown_rows.append(_public_stock_caption(public_stock))
	surface.set_meta("visible_rows",shown_rows)
	var visual:String=CatalogData.resolve_art(art_entry)
	if kind=="card":visual=_dish_path(copy)
	var art_box:=Rect2(12,7,65 if pinned else 48,64 if pinned else 46)
	if kind=="card" and copy.get("kind")=="dish":
		var detail_art:=_dish_art(surface,copy,art_box)
		if bool(copy.get("awakened",false)):_apply_awakened_gold(detail_art)
	else:
		_texture(surface,visual,art_box)
	var name_x:float=art_box.end.x+8.0
	_hud_text(surface,title,Rect2(name_x,7,width-name_x-12,art_box.size.y),25 if pinned else 22,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	var content:Control=surface
	var cx:float=18.0
	var cy:float=header
	if total>height:
		# A fixed full detail remains fully readable via actual scrolling while
		# maximally compact hover never covers the market offer row.
		var scroll:=ScrollContainer.new()
		scroll.name="InspectorScroll"
		scroll.mouse_filter=Control.MOUSE_FILTER_STOP if pinned else Control.MOUSE_FILTER_IGNORE
		scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
		surface.add_child(scroll)
		scroll.position=Vector2(16,header)
		scroll.size=Vector2(width-30,height-header-8.0-footer_height)
		content=Control.new()
		content.custom_minimum_size=Vector2(body_width,total-header-2.0-footer_height)
		content.mouse_filter=Control.MOUSE_FILTER_IGNORE
		scroll.add_child(content)
		cx=0.0;cy=0.0
		if pinned:
			var saved:int=int(_pinned_info.get("scroll_y",0))
			scroll.set_deferred("scroll_vertical",saved)
			scroll.get_v_scroll_bar().value_changed.connect(func(value:float):
				if is_instance_valid(scroll) and scroll.is_inside_tree() and not _pinned_info.is_empty():_pinned_info["scroll_y"]=int(value))
	for i in range(rows.size()):
		_rich(content,rows[i],Rect2(cx,cy,body_width,heights[i]),px,CREAM)
		cy+=heights[i]
	if not public_stock.is_empty():
		var footer:=_hud_text(surface,_public_stock_caption(public_stock),Rect2(18,height-footer_height,width-36,footer_height-3),20,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
		footer.name="PublicDishStock"
		footer.set_meta("dish_id",str(public_stock.get("id","")))
		footer.set_meta("available",int(public_stock.get("available",0)))
		footer.set_meta("capacity",int(public_stock.get("capacity",0)))
		footer.set_meta("banned",bool(public_stock.get("banned",false)))
	_tip_info={"type":kind,"pinned":pinned,"name":copy.get("name",""),"id":copy.get("id",copy.get("species","")),"data":copy.duplicate(true)}
	if not public_stock.is_empty():_tip_info["public_stock"]=public_stock.duplicate(true)

func _public_stock_caption(stock:Dictionary)->String:
	return "库存　禁用" if bool(stock.get("banned",false)) else "库存　%s/%s"%[stock.get("available",0),stock.get("capacity",0)]

func _public_stock_for_dish(dish_id:String)->Dictionary:
	# Only the intentionally public pool projection; no holders, hidden hands,
	# opponent markets, slot identifiers or copies of individual cards.
	if adapter==null or dish_id.is_empty():return {}
	return adapter.public_dish_stock(dish_id)

func _refresh_pinned_stock()->void:
	if _pinned_info.is_empty() or _choice_mode=="talent" or not _tip_info.has("public_stock"):return
	var before:Dictionary=_tip_info.public_stock
	var after:=_public_stock_for_dish(str(before.get("id","")))
	if after.is_empty() or before==after:return
	var footer:Label=_tip_layer.find_child("PublicDishStock",true,false) as Label
	if not is_instance_valid(footer):return
	footer.text=_public_stock_caption(after)
	footer.set_meta("available",int(after.get("available",0)))
	footer.set_meta("capacity",int(after.get("capacity",0)))
	footer.set_meta("banned",bool(after.get("banned",false)))
	_tip_info["public_stock"]=after.duplicate(true)
	var panel:Control=_tip_layer.find_child("PinnedInspector",true,false) as Control
	if is_instance_valid(panel):
		var rows:Array=panel.get_meta("visible_rows",[])
		if not rows.is_empty():
			rows[rows.size()-1]=footer.text
			panel.set_meta("visible_rows",rows)

func get_active_guest_ids() -> Array[int]:
	var result: Array[int]=[]
	if is_instance_valid(battle):
		for target: Dictionary in battle.get_guest_targets():
			result.append(int(target.guest_id))
	return result

# Lightweight functional UI surfaces; gameplay art always comes from external files.
func _soft_surface(parent: Node, area: Rect2, opacity: float=0.72, border: bool=false) -> Panel:
	var p:=Panel.new()
	p.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var skin:=StyleBoxFlat.new()
	skin.bg_color=Color(0.10,0.067,0.16,opacity)
	skin.set_corner_radius_all(9)
	if border:
		skin.set_border_width_all(1)
		skin.border_color=Color(0.95,0.80,0.58,0.47)
	p.add_theme_stylebox_override("panel",skin)
	parent.add_child(p)
	p.position=area.position
	p.size=area.size
	return p

func _hud_text(parent: Node, caption: String, area: Rect2, font_size: int=24, tint:Color=CREAM, align:int=HORIZONTAL_ALIGNMENT_CENTER)->Label:
	var l:=_label(parent,caption,area,font_size,tint,align)
	l.add_theme_color_override("font_outline_color",Color(0.11,0.06,0.16,0.90))
	l.add_theme_constant_override("outline_size",4)
	return l

func _light_action(parent:Node,id:String,area:Rect2,caption:String,px:int=24,tint:Color=CREAM)->Control:
	var c:=_control(parent,area,id)
	_soft_surface(c,Rect2(Vector2.ZERO,area.size),0.64,true)
	_hud_text(c,caption,Rect2(Vector2.ZERO,area.size),px,tint)
	_register(id,area,c)
	return c

func _light_icon_action(parent:Node,id:String,area:Rect2,caption:String,asset:String,glyph:String="")->Control:
	var c:=_control(parent,area,id)
	_soft_surface(c,Rect2(Vector2.ZERO,area.size),0.65,true)
	if glyph.is_empty():_texture(c,UI+asset,Rect2(38,10,area.size.x-76,area.size.y*0.50))
	else:_hud_text(c,glyph,Rect2(13,7,area.size.x-26,area.size.y*0.58),48,GOLD)
	_hud_text(c,caption,Rect2(0,area.size.y*0.62,area.size.x,area.size.y*0.29),25,CREAM)
	_register(id,area,c)
	return c

func _keyword_markup(text:String)->String:
	var result:=text
	for key in ["甜品"]+RuleData.KEYWORDS.keys():
		result=result.replace("【"+key+"】","[b]【"+key+"】[/b]")
	return result

func _rich(parent:Node,source:String,area:Rect2,px:int,tint:Color=CREAM)->RichTextLabel:
	var t:=RichTextLabel.new()
	t.mouse_filter=Control.MOUSE_FILTER_IGNORE
	t.bbcode_enabled=true
	t.scroll_active=false
	t.fit_content=false
	t.add_theme_font_override("normal_font",_font)
	if _bold_font==null:
		var f:=FontVariation.new()
		f.base_font=_font
		f.variation_embolden=1.0
		_bold_font=f
	t.add_theme_font_override("bold_font",_bold_font)
	t.add_theme_font_size_override("normal_font_size",px)
	t.add_theme_font_size_override("bold_font_size",px)
	t.add_theme_color_override("default_color",tint)
	t.text=source
	parent.add_child(t)
	t.position=area.position
	t.size=area.size
	return t

# The ring is an external transparent UI asset; state, not tint or tier,
# chooses its three segments. An opponent never gets an incomplete ring.
func _awakening_ring(parent:Node,card:Dictionary,area:Rect2,show_private:bool,node_name:String)->TextureRect:
	if card.get("kind","")!="dish":return null
	var awake:bool=bool(card.get("awakened",false))
	if not awake and (not show_private or not card.has("merge_progress")):return null
	var progress:int=clampi(int(card.get("merge_progress",0)),0,2)
	var path:String=UI+"awakening_ring_full.svg" if awake else UI+"awakening_ring_%s.svg"%progress
	var icon:=_texture(parent,path,area)
	icon.name=node_name
	icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
	icon.set_meta("awakened",awake)
	if not awake and show_private:icon.set_meta("progress",progress)
	return icon

func _card_progress(c:Control,card:Dictionary,node_name:String,show_private:bool)->void:
	# Private deployed-card previews retain progress. Awakened cards use
	# their gold crest instead. Neither ordinary nor gold hand cards use a ring.
	if card.get("kind","")!="dish" or bool(card.get("awakened",false)):return
	var d:float=minf(24.0,c.size.x*0.25)
	_awakening_ring(c,card,Rect2(4,c.size.y*0.42,d,d),show_private,node_name)

func _decorate_awakened_card(c:Control,card:Dictionary)->void:
	if not bool(card.get("awakened",false)) or card.get("kind","")!="dish":return
	var d:float=clampf(c.size.x*0.22,17.0,42.0)
	var at:Vector2=Vector2(4,c.size.y*0.42) if c.size.x<150.0 else Vector2(c.size.x-d-5,7)
	var seal:=_texture(c,UI+"awakening_card_seal.svg",Rect2(at,Vector2(d,d)))
	seal.name="CardAwakeningSeal"
	seal.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _market_merge_preview(index:int)->Dictionary:
	if not _can_position() or _observed_seat!=0 or state==null or not state.has_method("market_merge_preview"):return {}
	if index<0 or index>=state.market.size():return {}
	var card:Dictionary=state.market[index]
	if card.get("kind","")!="dish" or int(state.gold)<int(state.market_price(index,0)):return {}
	var preview:Dictionary=state.market_merge_preview(index,0)
	if preview.is_empty():return {}
	var slot:int=int(preview.get("slot",-1))
	if slot>=0:
		if not state.can_deploy_market(index,slot,0):return {}
	else:
		var possible:bool=false
		for i:int in range(GRID_SIZE):
			if BoardRules.is_local_slot_allowed(i) and state.can_deploy_market(index,i,0):
				possible=true;break
		if not possible:return {}
	return preview

func _action_outline(parent:Node,area:Rect2,tint:Color,width:int,node_name:String,radius:int=8)->Panel:
	var outline:=Panel.new()
	outline.name=node_name
	outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var style:=StyleBoxFlat.new()
	style.bg_color=Color.TRANSPARENT
	style.border_color=tint
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	outline.add_theme_stylebox_override("panel",style)
	parent.add_child(outline)
	outline.position=area.position
	outline.size=area.size
	return outline

func _market_awakening_hint(c:Control,preview:Dictionary)->void:
	# Visual state, not a permanently printed merge counter. Only a model-legal
	# affordable prep merge reaches this method; no enemy hand details are read.
	var awake:bool=bool(preview.get("awakened",false))
	var progress:int=clampi(int(preview.get("merge_progress",0)),0,2)
	var imminent:bool=bool(preview.get("will_awaken",false))
	var panel:=_control(c,Rect2(c.size.x-57,7,49,49),"MarketAwakeningHint")
	panel.set_meta("target_uid",int(preview.get("target_uid",-1)))
	panel.set_meta("will_awaken",imminent)
	panel.set_meta("awakened",awake)
	if not awake:panel.set_meta("progress",progress)
	var mark:=_texture(panel,UI+"merge_hint.svg",Rect2(2,2,45,45))
	mark.name="MarketMergeIcon"
	if imminent:
		var star:=_texture(panel,UI+"awakening_card_seal.svg",Rect2(26,0,26,26))
		star.name="MarketAwakeningSoon"
	var rim:=_action_outline(c,Rect2(4,4,c.size.x-8,c.size.y-8),Color("#baffef"),5,"MarketMergeGlow",8)
	rim.set_meta("will_awaken",imminent)
	_pulse_hint(rim)

func _market_pulse_alpha()->float:
	# Persistent phase survives every economy/clock rebuild. The two glow
	# styles therefore keep moving instead of restarting on each replaced node.
	return 0.34+0.66*(cos(_highlight_clock*TAU/1.2)*0.5+0.5)

func _pulse_hint(node:Control)->void:
	node.set_meta("animated_hint",true)
	node.modulate.a=_market_pulse_alpha()

func _animate_action_highlights(delta:float)->void:
	_highlight_clock=fmod(_highlight_clock+delta,60.0)
	if _market_open and state!=null:
		var alpha:float=_market_pulse_alpha()
		for i in range(state.market.size()):
			var card:Control=_hit_nodes.get("market_%s"%i)
			if not is_instance_valid(card):continue
			for name_text:String in ["MarketMergeGlow","MarketRecommendationGlow"]:
				var glow:Control=card.get_node_or_null(name_text) as Control
				if is_instance_valid(glow):glow.modulate.a=alpha
	if not _dragging:return
	var wave:float=0.72+0.28*(sin(_highlight_clock*TAU*1.6)*0.5+0.5)
	for i in range(GRID_SIZE):
		var node:Control=_hit_nodes.get("slot_%s"%i)
		if not is_instance_valid(node):continue
		var marker:TextureRect=node.get_node_or_null("DropMarker")
		if is_instance_valid(marker) and marker.visible:
			marker.modulate.a=float(marker.get_meta("drop_base_alpha",1.0))*wave

func _is_owned_dish(uid:int)->bool:
	if state==null or uid<0:return false
	for cards:Array in [state.hand,state.slots]:
		for card:Dictionary in cards:
			if int(card.get("uid",-2))==uid and card.get("kind","")=="dish":return true
	return false

func _visible_awakening_card(card:Dictionary,owner:bool)->Dictionary:
	var copy:Dictionary=card.duplicate(true)
	if not owner:
		for key:String in ["merge_progress","copies","nonpool_copies","paid_value","paid_receipts","awakening_return_round","awakening_return_pending","has_entered"]:
			copy.erase(key)
	return copy

# Gold treatment belongs strictly to card-format presentations. The original
# dish textures on the board, placement preview, serving and restock are untouched.
func _apply_awakened_gold(art:TextureRect)->void:
	if _awakened_art_material==null:
		_awakened_art_material=ShaderMaterial.new()
		_awakened_art_material.shader=AWAKENED_GOLD_ART
	art.material=_awakened_art_material
	art.name="AwakenedGoldArt"

func _gold_card(parent:Node,card:Dictionary,area:Rect2,large:bool)->Control:
	var c:=_control(parent,area)
	c.clip_contents=true
	var w:float=area.size.x
	var h:float=area.size.y
	var shell:=_texture(c,AWAKENED_SHELL_FULL if large else AWAKENED_SHELL_COMPACT,Rect2(Vector2.ZERO,area.size),false)
	shell.name="AwakenedGoldShell"
	# A4 gives every cuisine the exact same foil, brown-gold tier badge and
	# gold luminance map. The underlying card's cuisine and tier remain text.
	var art_area:=Rect2(w*0.10,h*0.085,w*0.80,h*0.52) if large else Rect2(w*0.07,h*0.16,w*0.86,h*0.57)
	_apply_awakened_gold(_dish_art(c,card,art_area))
	_label(c,_roman(int(card.get("tier",1))),Rect2(w*0.014,h*0.003,w*0.327,h*0.177),maxi(12,int(w*0.132)),Color("#fff1d7"),HORIZONTAL_ALIGNMENT_CENTER,false,true)
	_label(c,str(card.get("name","")),Rect2(w*0.11,h*(0.598 if large else 0.748),w*0.78,h*(0.092 if large else 0.124)),26 if large else maxi(14,int(w*0.153)),Color("#fff0d5"),HORIZONTAL_ALIGNMENT_CENTER,false,true)
	var cuisine_text:String=str(card.get("cuisine",""))+(" · 【甜品】" if large and card.get("dessert",false) else "")
	_label(c,cuisine_text,Rect2(w*0.09,h*(0.885 if large else 0.883),w*0.82,h*0.066),17 if large else maxi(11,int(w*0.115)),Color("#563917"),HORIZONTAL_ALIGNMENT_CENTER,false,true)
	if large:
		var body_rect:=Rect2(w*0.13,h*0.709,w*0.74,h*0.174)
		var plain:String=str(card.get("effect",""))
		var px:int=18
		while px>11 and float(_wrap_caption(plain,body_rect.size.x-4.0,px,_font).get_slice_count("\n"))*(_font.get_height(px)+3.0)>body_rect.size.y:px-=1
		_rich(c,str(card.get("effect_bbcode",_keyword_markup(plain))),body_rect,px,Color("#4e3525"))
	_decorate_awakened_card(c,card)
	var equipment_id:String=str(card.get("equipment",""))
	if not equipment_id.is_empty():
		var item:=_special_entry("equipment",equipment_id)
		var d:float=clampf(w*0.23,24.0,43.0)
		var badge:=_control(c,Rect2(w-d-6,h*(0.17 if large else 0.10),d,d),"BoundRareSpice")
		badge.set_meta("equipment_id",equipment_id)
		_texture(badge,UI+"button_round.svg",Rect2(Vector2.ZERO,badge.size),false)
		_texture(badge,CatalogData.resolve_art(item),Rect2(3,3,d-6,d-6))
	return c

func _card(parent:Node,card:Dictionary,area:Rect2,large:bool)->Control:
	if card.get("kind","")=="dish" and bool(card.get("awakened",false)):
		return _gold_card(parent,card,area,large)
	if not large:
		var small:=super._card(parent,card,area,false)
		_decorate_awakened_card(small,card)
		return small
	var c:=_control(parent,area)
	if card.is_empty():return c
	c.clip_contents=true
	var w:float=area.size.x
	var h:float=area.size.y
	var dish:bool=card.get("kind")=="dish"
	_card_shell(c,card,area.size)
	_dish_art(c,card,Rect2(w*0.07,h*0.12,w*0.86,h*0.44))
	_label(c,str(card.get("name","")),Rect2(w*0.07,h*0.54,w*0.86,h*0.085),26,INK,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	var body_rect:=Rect2(w*0.09,h*0.632,w*0.82,h*0.248)
	var plain:String=str(card.get("effect",""))
	var px:int=18
	while px>13 and float(_wrap_caption(plain,body_rect.size.x-4.0,px,_font).get_slice_count("\n"))*(_font.get_height(px)+3.0)>body_rect.size.y:px-=1
	_rich(c,str(card.get("effect_bbcode",_keyword_markup(plain))),body_rect,px,INK)
	_label(c,(str(card.get("cuisine",""))+(" · 【甜品】" if card.get("dessert",false) else "")) if dish else PlayerLanguage.seasoning_type(card),Rect2(w*0.08,h*0.88,w*0.84,h*0.055),17,INK,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	_decorate_awakened_card(c,card)
	return c

func _awakening_hand_node(uid:int)->Control:
	if state==null:return null
	for i:int in range(state.hand.size()):
		if int(state.hand[i].get("uid",-2))!=uid:continue
		var c:Control=_hit_nodes.get("hand_%s"%i) as Control
		return c if is_instance_valid(c) and c.is_inside_tree() else null
	return null

func _clear_awakening_visuals()->void:
	for node:Control in _awakening_nodes:
		if is_instance_valid(node):
			node.hide()
			node.queue_free()
	_awakening_nodes.clear()

func _reconcile_awakening_visuals()->void:
	# Real input can re-deploy, sell or shift the hand during a return visual.
	# The existing card stays interactive; a stale animation must never show
	# a second dish or land on a different card after its fan position changes.
	for i:int in range(_awakening_nodes.size()-1,-1,-1):
		var fx:Control=_awakening_nodes[i]
		if not is_instance_valid(fx) or fx.is_queued_for_deletion():
			_awakening_nodes.remove_at(i)
			continue
		var hand:=_awakening_hand_node(int(fx.get_meta("uid",-1)))
		var moved:bool=false
		if is_instance_valid(hand) and fx.has_meta("hand_anchor"):
			var anchor:Vector2=Vector2(hand.get_meta("hand_base_position",hand.position))+hand.size*0.5
			moved=anchor.distance_to(Vector2(fx.get_meta("hand_anchor")))>4.0
		if not is_instance_valid(hand) or moved:
			fx.hide()
			fx.queue_free()
			_awakening_nodes.remove_at(i)

func _remember_awakening_fx(node:Control)->void:
	for i:int in range(_awakening_nodes.size()-1,-1,-1):
		if not is_instance_valid(_awakening_nodes[i]) or _awakening_nodes[i].is_queued_for_deletion():_awakening_nodes.remove_at(i)
	while _awakening_nodes.size()>=6:
		var first:Control=_awakening_nodes.pop_front()
		if is_instance_valid(first):
			first.hide()
			first.queue_free()
	_awakening_nodes.append(node)

func _on_dish_awakened(payload:Dictionary)->void:
	# The model signals after the original UID and committed copies have
	# returned to hand. No opponent hand, progress or return event is exposed.
	if int(payload.get("seat",-1))!=0:return
	_show_awakening.call_deferred(payload.duplicate(true))

func _show_awakening(payload:Dictionary)->void:
	if not is_inside_tree() or state==null or state.phase!="prep" or _observed_seat!=0:return
	if int(payload.get("round",-1))!=state.round_number:return
	var uid:int=int(payload.get("uid",-1))
	var hand:=_awakening_hand_node(uid)
	var card:Dictionary=payload.get("card",{})
	if card.is_empty() or not bool(card.get("awakened",false)):return
	# A player may re-deploy immediately, before the visual starts. Never fly
	# a fake extra card into hand; a brief crest then follows the actual dish.
	if not is_instance_valid(hand):
		for i:int in range(state.slots.size()):
			if int(state.slots[i].get("uid",-2))==uid:
				_play_dish_feedback(LOWER_POS[i],"milestone")
				_sound("enhance")
				return
		return
	_sound("enhance")
	var source:int=int(payload.get("from_slot",-1))
	if source<0 or source>=GRID_SIZE:
		_flash_hand_awaken(uid,true)
		return
	var destination:Vector2=Vector2(hand.get_meta("hand_base_position",hand.position))+hand.size*0.5
	var origin:Vector2=_world_point(LOWER_POS[source])
	var flight:=_card(_fx_layer,card,Rect2(origin-Vector2(56,69),Vector2(112,139)),false)
	flight.name="AwakeningFlight"
	flight.mouse_filter=Control.MOUSE_FILTER_IGNORE
	flight.set_meta("uid",uid)
	flight.set_meta("hand_anchor",destination)
	flight.pivot_offset=flight.size*0.5
	flight.scale=Vector2.ONE*0.55
	flight.modulate=Color(1.2,1.10,0.90,1.0)
	_remember_awakening_fx(flight)
	var flash:=_texture(flight,UI+"awakening_card_seal.svg",Rect2(32,29,48,48))
	flash.name="AwakeningBurst"
	var first:=flight.create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	first.tween_property(flight,"scale",Vector2.ONE*1.05,0.12)
	first.tween_property(flight,"modulate",Color.WHITE,0.18)
	first.chain().tween_property(flight,"position",destination-flight.size*0.5,0.34)
	first.parallel().tween_property(flight,"scale",Vector2.ONE,0.34)
	first.parallel().tween_property(flash,"modulate:a",0.0,0.25)
	first.chain().tween_property(flight,"modulate:a",0.0,0.08)
	first.chain().tween_callback(flight.queue_free)

func _flash_hand_awaken(uid:int,awaken:bool)->void:
	var hand:=_awakening_hand_node(uid)
	if not is_instance_valid(hand):return
	var base:Vector2=Vector2(hand.get_meta("hand_base_position",hand.position))
	var center:Vector2=base+Vector2(hand.size.x*0.5,hand.size.y*0.37)
	var effect:=_texture(_fx_layer,UI+("awakening_card_seal.svg" if awaken else "awakening_ring_full.svg"),Rect2(center-Vector2(24,24),Vector2(48,48)))
	effect.name="AwakeningHandFlash" if awaken else "HandMergeFlash"
	effect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	effect.set_meta("uid",uid)
	effect.set_meta("hand_anchor",base+hand.size*0.5)
	effect.pivot_offset=Vector2(24,24)
	effect.modulate.a=0.80
	_remember_awakening_fx(effect)
	var tw:=effect.create_tween().set_parallel(true)
	tw.tween_property(effect,"scale",Vector2.ONE*1.35,0.25)
	tw.tween_property(effect,"modulate:a",0.0,0.25)
	tw.chain().tween_callback(effect.queue_free)

func _on_rare_spice_awarded(payload:Dictionary)->void:
	if int(payload.get("seat",-1))!=0:return
	var name_text:=str(payload.get("name",""))
	if name_text.is_empty():return
	_show_spice_award.call_deferred(name_text)

func _show_spice_award(name_text:String)->void:
	var round_now:int=state.last_rare_spice_round
	while is_inside_tree() and _loading and int(state.last_rare_spice_round)==round_now:
		await get_tree().process_frame
	if not is_inside_tree() or state.phase!="prep" or int(state.last_rare_spice_round)!=round_now:return
	var newest:int=state.equipment_inventory.size()-1
	if newest<0:return
	var slot:Rect2=_rect_for_id("equipment_%s"%newest)
	if not slot.has_area():return
	var center:Vector2=slot.get_center()
	# Award immediately appears at the real hand strip, not on the street.
	# Use the actual received spice artwork and avoid a redundant explanatory toast.
	var icon:=_control(_fx_layer,Rect2(center+Vector2(-40,-112),Vector2(80,80)),"RareSpiceAward")
	_rare_spice_frame(icon,Rect2(Vector2.ZERO,icon.size))
	_texture(icon,CatalogData.resolve_art(_special_entry("equipment",name_text)),Rect2(9,9,62,62))
	var tw:=icon.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(icon,"position",center-Vector2(40,40),0.38)
	tw.tween_property(icon,"modulate:a",0.0,0.22)
	tw.tween_callback(icon.queue_free)

# Sprite sheets are external art. Reuse their real animation frames for actual
# walking, rather than translating a static single illustration along a path.
func _atlas_frames(path:String,name:StringName,fps:float=8.0)->SpriteFrames:
	if _chef_frames.has(path):return _chef_frames[path]
	if not ResourceLoader.exists(path):return null
	var tex:Texture2D=load(path) as Texture2D
	if tex==null or tex.get_width()<4:return null
	var frames:=SpriteFrames.new()
	frames.remove_animation(&"default")
	frames.add_animation(name)
	frames.set_animation_speed(name,fps)
	frames.set_animation_loop(name,true)
	for i in range(4):
		var frame:=AtlasTexture.new()
		frame.atlas=tex
		frame.region=Rect2(roundi(float(tex.get_width())*float(i)/4.0),0,roundi(float(tex.get_width())/4.0),tex.get_height())
		frame.filter_clip=true
		frames.add_frame(name,frame)
	_chef_frames[path]=frames
	return frames

func _remove_actor(name_text:String)->void:
	if _chef_actors.has(name_text):
		var entry:Dictionary=_chef_actors[name_text]
		if is_instance_valid(entry.get("node")):entry.node.queue_free()
		if is_instance_valid(entry.get("bench")):entry.bench.queue_free()
		_chef_actors.erase(name_text)

func _update_chef_actor(name_text:String,seat:int,area:Rect2)->void:
	var descriptor:Dictionary=_player(seat)
	var id:String=str(descriptor.get("chef_id","human_female"))
	if _chef_actors.has(name_text) and str(_chef_actors[name_text].get("id"))==id and int(_chef_actors[name_text].get("seat",-2))==seat:return
	_remove_actor(name_text)
	var bench:=ChefStage.create_workbench(_actor_layer,area,name_text=="OpponentChef")
	bench.name=name_text+"Workbench"
	var root_node:=_control(_actor_layer,area,name_text)
	var idle:=_texture(root_node,_chef_path(seat),Rect2(Vector2.ZERO,area.size))
	idle.name="ChefIdle"
	var goal_h:float=area.size.y*0.87
	if idle.texture!=null:
		var img:Image=idle.texture.get_image()
		if img!=null and not img.is_empty():
			var bounds:Rect2i=img.get_used_rect()
			if bounds.has_area():
				var trimmed:=AtlasTexture.new()
				trimmed.atlas=idle.texture
				trimmed.region=Rect2(bounds)
				trimmed.filter_clip=true
				idle.texture=trimmed
				var fit:float=minf(goal_h/float(bounds.size.y),area.size.x/float(bounds.size.x))
				idle.size=Vector2(bounds.size)*fit
				idle.position=Vector2((area.size.x-idle.size.x)*0.5,area.size.y-5.0-idle.size.y)
	idle.pivot_offset=idle.size*Vector2(0.5,0.98)
	var walk:=AnimatedSprite2D.new()
	walk.name="ChefWalk"
	walk.visible=false
	root_node.add_child(walk)
	walk.position=Vector2(area.size.x*0.5,area.size.y-5.0)
	var frames:=_atlas_frames("res://assets/animations/chef_%s_walk.png"%id,&"walk",8.0)
	if frames!=null:
		walk.sprite_frames=frames
		var frame:Texture2D=frames.get_frame_texture(&"walk",0)
		var union:=Rect2i()
		for i in range(4):
			var atlas:AtlasTexture=frames.get_frame_texture(&"walk",i) as AtlasTexture
			if atlas==null:continue
			var img:Image=atlas.atlas.get_image()
			if img==null or img.is_empty():continue
			var bounds:Rect2i=img.get_region(Rect2i(atlas.region)).get_used_rect()
			if bounds.has_area():union=bounds if not union.has_area() else union.merge(bounds)
		if union.has_area():
			walk.scale=Vector2.ONE*minf(goal_h/float(union.size.y),area.size.x/float(union.size.x))
			walk.offset=Vector2(float(frame.get_width())*0.5-float(union.position.x)-float(union.size.x)*0.5,float(frame.get_height())*0.5-float(union.end.y))
		else:
			walk.scale=Vector2.ONE*(goal_h/maxf(1.0,float(frame.get_height())*0.9))
			walk.offset=Vector2(0,-float(frame.get_height())*0.43)
		walk.play(&"walk")
	var cook:=AnimatedSprite2D.new()
	cook.name="ChefCook"
	cook.visible=false
	cook.flip_h=name_text=="OpponentChef"
	root_node.add_child(cook)
	cook.position=Vector2(area.size.x*0.5,area.size.y-5.0)
	var cook_frames:=_atlas_frames("res://assets/animations/chef_%s_cook.png"%id,&"cook",6.0)
	if cook_frames!=null:
		cook.sprite_frames=cook_frames
		var tex:Texture2D=cook_frames.get_frame_texture(&"cook",0)
		cook.scale=Vector2.ONE*minf(area.size.x*1.16/float(tex.get_width()),goal_h/float(tex.get_height())*1.13)
		var old_feet:Dictionary={"human_female":122.0,"human_male":126.5,"fox":152.5,"mushroom":136.0}
		if old_feet.has(id):
			cook.offset=Vector2(float(tex.get_width())*0.5-float(old_feet[id]),-float(tex.get_height())*0.43)
		else:
			# New animation sheets may use another resolution. Anchor their real
			# transparent artwork to the feet instead of assuming the old sizes.
			var bounds:=Rect2i()
			for frame_index:int in range(cook_frames.get_frame_count(&"cook")):
				var frame:AtlasTexture=cook_frames.get_frame_texture(&"cook",frame_index) as AtlasTexture
				if frame==null:continue
				var img:Image=frame.atlas.get_image()
				if img==null or img.is_empty():continue
				var used:Rect2i=img.get_region(Rect2i(frame.region)).get_used_rect()
				if used.has_area():bounds=used if not bounds.has_area() else bounds.merge(used)
			if bounds.has_area():
				cook.scale=Vector2.ONE*minf(area.size.x*1.16/float(bounds.size.x),goal_h*1.13/float(bounds.size.y))
				# The cooking art contains both chef and a separate stove. Measured
				# chef-foot x medians from the true 444px authored atlas keep
				# the chef anchored instead of centering the entire stove+actor.
				var cook_feet:Dictionary={"stone":155.0,"plant":173.0,"tide":177.0,"ember":165.0}
				var actor_x:float=float(cook_feet.get(id,float(bounds.position.x)+float(bounds.size.x)*0.5))
				cook.offset=Vector2(float(tex.get_width())*0.5-actor_x,float(tex.get_height())*0.5-float(bounds.end.y))
		cook.play(&"cook")
	_chef_actors[name_text]={"cook":cook,"has_cook":cook_frames!=null,"node":root_node,"bench":bench,"idle":idle,"walk":walk,"id":id,"seat":seat,"base":area.position,"has_walk":frames!=null,"cast_until":0,"path":[]}

func _animate_chefs(delta:float)->void:
	_actor_clock+=delta
	if state==null:return
	for name_text in _chef_actors:
		var e:Dictionary=_chef_actors[name_text]
		if not is_instance_valid(e.get("node")) or bool(e.get("reaction_active",false)):continue
		var side:String=_view_side if name_text=="OwnChef" else ("B" if _view_side=="A" else "A")
		var cooking:bool=false
		for pending:Dictionary in _cooking_pending.values():
			if str(pending.get("side",""))==side:cooking=true;break
		ChefStage.advance(e,delta,_actor_clock,str(state.phase),cooking,name_text=="OpponentChef")

func _track_level_growth(card:Dictionary,center:Vector2,label:Label)->void:
	var uid:int=int(card.get("uid",-1))
	if uid<0:return
	var level:int=int(card.get("level",1))
	var old:int=int(_level_snapshots.get(uid,level))
	_level_snapshots[uid]=level
	if level<=old:return
	for milestone:int in [6,12]:
		if old<milestone and level>=milestone:
			_play_dish_feedback(center,"milestone")
			_sound("enhance")
	var added_portions:int=RuleData.dish_portions(level)-RuleData.dish_portions(old)
	if added_portions>0:_portion_growth_popup(center,added_portions)
	if _level_feedback_nodes.has(uid) and is_instance_valid(_level_feedback_nodes[uid]):_level_feedback_nodes[uid].queue_free()
	var badge:=_control(_world_fx_layer,Rect2(center+Vector2(-36,-57),Vector2(72,55)),"LevelGrowth_%s"%uid)
	var growth_frames:=_atlas_frames("res://assets/vfx/dish_level_up.png",&"level",6.0)
	if growth_frames!=null:
		var glow:=AnimatedSprite2D.new()
		glow.name="LevelGrowthArt"
		glow.sprite_frames=growth_frames
		glow.position=Vector2(36,58)
		glow.scale=Vector2.ONE*0.39
		glow.modulate.a=0.78
		badge.add_child(glow)
		glow.play(&"level")
	_texture(badge,UI+"button_round.svg",Rect2(13,7,46,46))
	_hud_text(badge,"Lv.%s"%level,Rect2(0,1,72,54),23,GOLD)
	badge.pivot_offset=badge.size*0.5
	badge.scale=Vector2.ONE*0.82
	badge.modulate=Color(1.25,1.12,0.80,1)
	_level_feedback_nodes[uid]=badge
	var tween:=badge.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(badge,"scale",Vector2.ONE*1.14,0.24)
	tween.tween_property(badge,"scale",Vector2.ONE,0.14)
	badge.create_tween().tween_property(badge,"position:y",badge.position.y-22.0,0.75)
	tween.tween_property(badge,"modulate:a",0.0,0.36).set_delay(0.27)
	tween.tween_callback(func():
		if _level_feedback_nodes.get(uid)==badge:_level_feedback_nodes.erase(uid)
		if is_instance_valid(badge):badge.queue_free())
	label.modulate=Color(1.3,1.12,0.72)

func _portion_growth_popup(center:Vector2,amount:int)->void:
	var badge:=_control(_world_fx_layer,Rect2(center+Vector2(-42,-74),Vector2(84,48)),"PortionGrowth")
	_hud_text(badge,"+%s份"%amount,Rect2(Vector2.ZERO,badge.size),24,Color("#c1f3bd"))
	var tween:=badge.create_tween()
	tween.tween_property(badge,"position:y",badge.position.y-19.0,0.5)
	tween.parallel().tween_property(badge,"modulate:a",0.0,0.25).set_delay(0.25)
	tween.tween_callback(badge.queue_free)

func _cancel_restock_flight(key:int)->void:
	if not _restock_flights.has(key):return
	var entry:Dictionary=_restock_flights[key]
	if is_instance_valid(entry.get("node")):entry.node.queue_free()
	_restock_flights.erase(key)

func _clear_restock_visuals()->void:
	_cooking_pending.clear()
	for key in _restock_flights.keys():_cancel_restock_flight(int(key))

func _fly_restock(card:Dictionary,side:String,slot:int,key:int)->void:
	_cancel_restock_flight(key)
	var name_text:String="OwnChef" if side==_view_side else "OpponentChef"
	var origin:=_presenter_chef_source(side)
	if _chef_actors.has(name_text):
		var actor:Control=_chef_actors[name_text].node
		origin=actor.position+actor.size*Vector2(0.5,0.70)
		var e:Dictionary=_chef_actors[name_text]
		var cook:AnimatedSprite2D=e.cook
		var direction:float=1.0 if side==_view_side else -1.0
		if bool(e.has_cook) and cook.visible:
			var stove_delta:Dictionary={"stone":162.0,"plant":141.0,"tide":123.0,"ember":130.0}
			origin.x+=direction*float(cook.scale.x)*float(stove_delta.get(str(e.id),185.0))
	var target:Vector2=_service_position(side,slot)
	var flight:=_control(_world_fx_layer,Rect2(origin-Vector2(45,44),Vector2(90,84)),"RestockFlight")
	_dish_art(flight,card,Rect2(Vector2.ZERO,flight.size))
	var duration:float=minf(0.44,maxf(0.01,battle.time_scale)*0.42)
	_restock_flights[key]={"node":flight,"until":Time.get_ticks_msec()+int(duration*1000.0)}
	var tw:=flight.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(flight,"position",target-Vector2(45,55),duration)
	tw.tween_callback(_cancel_restock_flight.bind(key))

func _add_steam(parent:Control,card:Dictionary)->void:
	if card.is_empty() or not ResourceLoader.exists("res://assets/vfx/steam.png"):return
	var frames:=_atlas_frames("res://assets/vfx/steam.png",&"steam",5.0)
	if frames==null:return
	var sprite:=AnimatedSprite2D.new()
	sprite.name="Steam"
	sprite.sprite_frames=frames
	var tex:Texture2D=frames.get_frame_texture(&"steam",0)
	sprite.scale=Vector2.ONE*minf(47.0/tex.get_width(),47.0/tex.get_height())
	sprite.position=Vector2(72,8)
	sprite.modulate.a=0.36 if bool(card.get("dessert",false)) else 0.70
	parent.add_child(sprite)
	sprite.play(&"steam")
	sprite.set_frame_and_progress(posmod(int(_actor_clock*5.0),4),fposmod(_actor_clock*5.0,1.0))

func _play_purchase(card:Dictionary,offer_rect:Rect2,market_id:String)->void:
	if card.is_empty() or not offer_rect.has_area() or not is_instance_valid(_fx_layer):return
	var target:Rect2=Rect2(544,802,112,139)
	for i in range(state.hand.size()):
		if int(state.hand[i].get("uid",-2))==int(card.get("uid",-1)):
			var hit:Rect2=_rect_for_id("hand_%s"%i)
			if hit.has_area():target=hit
			break
	var c:=_card(_fx_layer,card,offer_rect,false)
	c.name="PurchasedFlight"
	c.pivot_offset=c.size*0.5
	var tween:=c.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(c,"position",target.get_center()-c.size*0.5,0.30)
	tween.tween_property(c,"scale",target.size/c.size,0.30)
	tween.tween_property(c,"modulate:a",0.0,0.14).set_delay(0.20)
	tween.chain().tween_callback(c.queue_free)
	if _hit_nodes.has(market_id) and is_instance_valid(_hit_nodes[market_id]):
		# Keep input active for the replacement; only the visible color fades.
		_market_fade_started[_id_index(market_id)]=0.20
		var refreshed:Control=_hit_nodes[market_id]
		refreshed.modulate.a=0.84
		refreshed.set_meta("is_refilling",true)

func _clear_preparation_spell_visuals()->void:
	for node:Node in _world_fx_layer.get_children():
		if bool(node.get_meta("prep_spell_fx",false)):
			_world_fx_layer.remove_child(node)
			node.queue_free()

func _public_spell_target(seat:int,target_uid:int)->Vector2:
	if seat==0:return Vector2.INF # own side uses its real slot, not the public roster
	var lower:bool=seat==_observed_seat
	if not lower and seat!=_opponent_for(_observed_seat):return Vector2.INF
	for entry:Dictionary in _public_prep_display(seat,lower):
		if int(entry.card.get("uid",-1))==target_uid:
			return LOWER_POS[int(entry.slot)] if lower else UPPER_POS[int(entry.slot)]
	return Vector2.INF

# Use only actual, currently visible stable identity. Opponent preparation
# is resolved against the sorted public roster, never its private grid.
func _growth_point(seat:int,uid:int)->Vector2:
	if uid<0:return Vector2.INF
	if state.phase=="service":
		for side:String in ["A","B"]:
			var line:Array=_visual_a if side=="A" else _visual_b
			for i:int in range(line.size()):
				if int(line[i].get("uid",-2))==uid and int(line[i].get("stock",1))>0:
					return _service_position(side,i)+Vector2(0,-23)
		return Vector2.INF
	if seat!=0:
		var public:=_public_spell_target(seat,uid)
		return public+Vector2(0,-23) if public.is_finite() else Vector2.INF
	for i:int in range(state.slots.size()):
		if int(state.slots[i].get("uid",-2))==uid:return LOWER_POS[i]+Vector2(0,-23)
	for i:int in range(state.hand.size()):
		if int(state.hand[i].get("uid",-2))==uid:
			var visible:Control=_hit_nodes.get("hand_%s"%i) as Control
			if is_instance_valid(visible):return _to_world(visible.position+visible.size*0.5)
	return Vector2.INF

func _on_dish_growth_applied(payload:Dictionary)->void:
	if state==null or int(payload.get("round",-1))!=state.round_number:return
	if int(payload.get("amount",0))<=0:return
	var source_kind:String=str(payload.get("source_kind",""))
	if source_kind not in ["dish","chef"]:return
	if source_kind=="dish" and int(payload.get("source_uid",-1))==int(payload.get("target_uid",-1)):return
	_pending_growth_events.append(payload.duplicate(true))
	# Outgoing lock effects may be emitted just before the synchronous phase
	# switch. Defer until both source and target use the correct visual board.
	_flush_growth_events.call_deferred()

func _flush_growth_events()->void:
	if state==null:return
	if state.phase=="service" and _visual_result.is_empty():return
	var events:Array[Dictionary]=_pending_growth_events.duplicate(true)
	_pending_growth_events.clear()
	if not state.phase in ["prep","service"]:return
	var delay:float=0.0
	for e:Dictionary in events:
		if int(e.get("round",-1))!=state.round_number:continue
		var seat:int=int(e.get("seat",-1))
		var uid:int=int(e.get("source_uid",-1))
		var target_uid:int=int(e.get("target_uid",-1))
		var origin:Vector2=_growth_point(seat,uid)
		if str(e.get("source_kind",""))=="chef" and seat in [0,_observed_seat,_opponent_for(_observed_seat)]:
			var actor_name:String="OwnChef" if seat==_observed_seat else "OpponentChef"
			if _chef_actors.has(actor_name):
				var actor:Control=_chef_actors[actor_name].node
				origin=actor.position+actor.size*Vector2(0.5,0.70)
		var destination:Vector2=_growth_point(seat,target_uid)
		if not origin.is_finite() or not destination.is_finite() or origin.distance_to(destination)<8.0:continue
		var visual_meta:=e.duplicate(true)
		# Do not attach hidden enemy slot indices to UI nodes even as metadata.
		if seat!=0 and state.phase=="prep":
			visual_meta.erase("source_slot")
			visual_meta.erase("target_slot")
		_link_spirit("DishGrowthFlight",origin,destination,visual_meta,state.phase=="prep",delay)
		delay=minf(0.30,delay+0.05)

func _show_battle_link(event:Dictionary)->void:
	if int(event.get("amount",1))<=0:return
	var source_uid:int=int(event.get("source_uid",-1))
	var target_uid:int=int(event.get("target_uid",-1))
	var source_key:int=int(event.get("source_dish_key",-1))
	var target_key:int=int(event.get("dish_key",-1))
	var from_side:String=str(event.get("source_side",""))
	var to_side:String=str(event.get("side",""))
	var from_slot:int=int(event.get("source_slot",-1))
	var to_slot:int=int(event.get("slot_index",event.get("slot",-1)))
	if source_uid<0 or target_uid<0 or source_uid==target_uid or source_key<0 or source_key==target_key:return
	if from_side not in ["A","B"] or to_side not in ["A","B"] or from_slot<0 or from_slot>=GRID_SIZE or to_slot<0 or to_slot>=GRID_SIZE:return
	# Source and destination must be real distinct stable entities; do not
	# interpret a legacy pure talent's source_slot as a dish.
	var source_card:Dictionary=_visual_dishes.get(source_key,{})
	var target_card:Dictionary=_visual_dishes.get(target_key,{})
	if int(source_card.get("uid",-2))!=source_uid or int(target_card.get("uid",-2))!=target_uid:return
	var meta:Dictionary={"source_uid":source_uid,"target_uid":target_uid,"source_dish_key":source_key,"target_dish_key":target_key,"source_side":from_side,"target_side":to_side,"source_slot":from_slot,"target_slot":to_slot,"source_kind":str(event.get("display_source_kind","dish")),"effect_kind":"equipment" if event.type=="spice_shared" else "attraction","amount":int(event.get("amount",1)),"tick":int(event.get("tick",-1))}
	_link_spirit("DishLinkFlight",_service_position(from_side,from_slot)+Vector2(0,-23),_service_position(to_side,to_slot)+Vector2(0,-23),meta,false,0.0)

func _link_spirit(label:String,origin:Vector2,destination:Vector2,meta:Dictionary,prep:bool,delay:float)->void:
	var node:=SpiritVisuals.make_spirit("recommend")
	if node==null:return
	node.name=label
	node.position=origin
	node.scale=Vector2.ONE*(30.0*SpiritVisuals.SPIRIT_DISPLAY_SCALE/float(node.texture.get_height()))
	node.z_index=1
	for key:String in meta:node.set_meta(key,meta[key])
	node.set_meta("origin",origin)
	node.set_meta("destination",destination)
	node.set_meta("prep_spell_fx",prep)
	_world_fx_layer.add_child(node,true)
	node.modulate.a=0.0 if delay>0.0 else 1.0
	var duration:float=0.40 if prep else maxf(0.12,0.40*battle.time_scale)
	var tween:=node.create_tween()
	if delay>0.0:tween.tween_interval(delay)
	tween.tween_method(func(t:float):
		if not is_instance_valid(node):return
		node.position=origin.lerp(destination,t)+Vector2(0,-25.0*sin(PI*t))
		node.modulate.a=1.0 if t<0.82 else lerpf(1.0,0.35,(t-0.82)/0.18)
		SpiritVisuals.set_atlas_frame(node,Time.get_ticks_msec()*0.001,t),0.0,1.0,duration)
	tween.tween_callback(node.queue_free)

# Safe regions are in the presenter's unscaled world coordinates, matching
# the guest and dish positions. Exclude actual live portion rows, level HUD,
# leaderboard, talent row, summary affordance and bottom fixed UI.
func _battle_hud_obstacles_world()->Array[Rect2]:
	var out:Array[Rect2]=[]
	for child:Node in _board_layer.get_children():
		if not child is Control or child.is_queued_for_deletion() or not child.is_visible_in_tree():continue
		var bar:Control=child.get_node_or_null("DishPortions") as Control
		if not is_instance_valid(bar):continue
		for row:Control in bar.get_children():
			out.append(Rect2(child.position+bar.position+row.position,row.size).grow(3.0))
		# These are the actual rendered dish/level/status regions, not the
		# station hitbox or a guessed dish size. Guest lock cues avoid all.
		for key:String in ["BoardDishArt","DishLevelMedallion","DishLevel","DishAwakeningRing","EquippedSpice","SharedSpice"]:
			var obstacle:Control=child.get_node_or_null(key) as Control
			if not is_instance_valid(obstacle) or not obstacle.is_visible_in_tree():continue
			var area:=Rect2(child.position+obstacle.position,obstacle.size)
			if obstacle is TextureRect and obstacle.texture!=null and obstacle.stretch_mode==TextureRect.STRETCH_KEEP_ASPECT_CENTERED:
				var tex_size:Vector2=obstacle.texture.get_size()
				var ratio:float=minf(area.size.x/tex_size.x,area.size.y/tex_size.y)
				var draw_size:Vector2=tex_size*ratio
				area=Rect2(area.get_center()-draw_size*0.5,draw_size)
			out.append(area.grow(2.0))
	# Derive the visible leaderboard from its actual row geometry, not its
	# transient input registry, which is cleared during redraw.
	if not _market_open and state!=null:
		var order:=_sorted_player_seats()
		if not order.is_empty():
			var board_rect:=_opponent_hud_area(order.front(),order).merge(_opponent_hud_area(order.back(),order))
			out.append(Rect2(_to_world(board_rect.position),_to_world(board_rect.end)-_to_world(board_rect.position)).grow(2.0))
	for id:String in _hit_rects.keys():
		if id.begins_with("talent_") or id in ["round_summary","market","ready","exit","upgrade","own_profile","own_profile_name"]:
			var a:Rect2=_hit_rects[id]
			out.append(Rect2(_to_world(a.position),_to_world(a.end)-_to_world(a.position)).grow(2.0))
	# Only the actual matchup label positions are obstacles. The level and
	# portion stack above rear dishes must not reserve a fictional old HUD.
	for key:String in ["RoundTitle","RoundCountdown","MatchupScore","MatchupOwnName","MatchupOpponentName","MatchupPopularity"]:
		var node:Label=_hud_layer.get_node_or_null(key) as Label
		if not is_instance_valid(node) or node.is_queued_for_deletion():continue
		var a:=Rect2(node.position,node.size)
		var text_width:float=minf(a.size.x,_font.get_string_size(node.text,HORIZONTAL_ALIGNMENT_LEFT,-1,node.get_theme_font_size("font_size")).x+8)
		if node.horizontal_alignment==HORIZONTAL_ALIGNMENT_CENTER:a.position.x+=(a.size.x-text_width)*0.5
		elif node.horizontal_alignment==HORIZONTAL_ALIGNMENT_RIGHT:a.position.x+=a.size.x-text_width
		a.size.x=text_width
		out.append(Rect2(_to_world(a.position),_to_world(a.end)-_to_world(a.position)).grow(2.0))
	for a:Rect2 in [Rect2(0,798,514,143),Rect2(1406,850,266,91)]:
		out.append(Rect2(_to_world(a.position),_to_world(a.end)-_to_world(a.position)))
	return out

func _spell_result_caption(card_id:String,before:Dictionary,after:Dictionary,own:bool)->String:
	var parts:Array[String]=[]
	if card_id in ["xiaohuojinghua","luxinnongsuoye","baihuami","chiluhuozhong","xingmianjiaomu","baiweijiaomu","linxichun"]:
		var level:int=int(after.get("level",1))
		if own and not before.is_empty() and int(before.get("uid",-1))==int(after.get("uid",-2)) and level>int(before.get("level",1)):
			parts.append("+%s级"%(level-int(before.get("level",1))))
		else:
			# Use the resulting level, never a guessed delta from an older or
			# differently positioned public snapshot.
			parts.append("等级 %s"%level)
	if card_id in ["suanweifen","jingquanzhu"] and bool(after.get("acid",false)):
		parts.append("【酸味】")
		if card_id=="jingquanzhu":parts.append("吸引力+1")
	if card_id=="jielixiangcao" and bool(after.get("relay",false)):parts.append("【接力】")
	if card_id=="qianluxiang" and bool(after.get("front_road",false)):parts.append("【前路】")
	if card_id=="huanhuohuiguoxiang" and bool(after.get("slow_restock",false)):parts.append("【缓火回锅】")
	if card_id in ["zaibeicanxiang","xingxiehuiguoxiang"] and bool(after.get("restock",false)):parts.append("【再备餐】")
	if card_id in ["chiluhuozhong","tongweixunxiang","tongxizhaomuxiang","zhenyaoyaoyanxiang"]:parts.append("获得菜品")
	if card_id=="shiweixiang":parts.append("免费刷新+2")
	for status_id:String in ["zhuixiangzi","nuanguolu","cuixiangjing","shunchaoxiang","tianxiangnianglu","suanqingjiaoxiang","houxixingzi","liuxiangfeng","chenniang"]:
		if card_id==status_id and bool(after.get(status_id,false)):
			parts.append(str(RuleData.CARDS.get(status_id,{}).get("name","")))
	if card_id in ["tongxizhaomuxiang","zhenyaoyaoyanxiang"] and own and not before.is_empty() and int(before.get("uid",-1))==int(after.get("uid",-2)) and int(after.get("level",1))>int(before.get("level",1)):
		parts.append("+%s级"%(int(after.level)-int(before.level)))
	return " ".join(parts)

func _on_seasoning_applied(payload:Dictionary)->void:
	if state==null or state.phase!="prep":return
	var seat:int=int(payload.get("seat",-1))
	var own:bool=seat==0
	if own:
		_last_spell_payload=payload.duplicate(true)
		# Human action feedback may dismiss an older failed-drop toast. An
		# opponent's visual must never dismiss the player's pinned inspector.
		_clear(_toast_layer)
		_clear_pin()
	else:
		if _market_open or _inspect_seat>=0 or not _choice_mode.is_empty() or _dragging:return
		if seat!=_observed_seat and seat!=_opponent_for(_observed_seat):return
	var actor_name:String="OwnChef" if own or seat==_observed_seat else "OpponentChef"
	if _chef_actors.has(actor_name):_chef_actors[actor_name]["cast_until"]=Time.get_ticks_msec()+780
	var card_id:String=str(payload.get("card_id",payload.get("seasoning_id","")))
	if card_id.is_empty():return
	var home:Rect2=Presenter.LOWER_CHEF_AREA if actor_name=="OwnChef" else Presenter.UPPER_CHEF_AREA
	var origin:Vector2=home.position+home.size*Vector2(0.75,0.35)
	if _chef_actors.has(actor_name):
		var actor:Control=_chef_actors[actor_name].node
		origin=actor.position+actor.size*Vector2(0.75,0.35)
	var effects:Array=payload.get("effects",[])
	if bool(payload.get("direct",false)) and effects.is_empty():
		_spell_fly(card_id,origin,origin+Vector2(40,-36),false,0.0,"" if card_id=="yinzaotanfen" else str(payload.get("feedback","")))
		return
	if effects.is_empty() or card_id=="tongweixunxiang":
		# Recruitment lands on the real hand rather than painting a fake dish
		# modification. An opponent's concealed hand isn't a visible target.
		if own:_spell_fly(card_id,origin,Vector2(826,824),false,0.0,"获得菜品")
		return
	for i in range(effects.size()):
		var effect:Dictionary=effects[i]
		var after:Dictionary=effect.get("card",{})
		if after.is_empty():continue
		var slot:int=int(effect.get("slot",-1))
		var target_uid:int=int(effect.get("target_uid",after.get("uid",-1)))
		var target:Vector2=Vector2.INF
		var before:Dictionary={}
		if own:
			if slot<0 or slot>=GRID_SIZE:continue
			target=LOWER_POS[slot]
			before=_inspect_cards.get("slot_%s"%slot,{})
		else:
			# Only compact, sorted PUBLIC roster coordinates are allowed during
			# prep. Actual AI slot from the signal is deliberately ignored.
			target=_public_spell_target(seat,target_uid)
		if not target.is_finite():continue
		_spell_fly(card_id,origin,target,true,float(i)*0.09,_spell_result_caption(card_id,before,after,own))

func _spell_fly(card_id:String,origin:Vector2,target:Vector2,pour:bool,delay:float,feedback:String)->void:
	if state==null or state.phase!="prep":return
	var path:String="res://assets/dishes/%s.png"%card_id
	if not ResourceLoader.exists(path):path="res://assets/ui/placeholder_seasoning.svg"
	var size_px:=Vector2(88,88)
	var visual:=_texture(_world_fx_layer,path,Rect2(origin-size_px/2.0,size_px))
	visual.name="RemoteSeasoning"
	visual.set_meta("prep_spell_fx",true)
	visual.pivot_offset=size_px/2.0
	visual.rotation=-0.2
	visual.modulate.a=0.0
	var above:=target+Vector2(0,-102 if pour else -35)
	var t:=visual.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_interval(delay)
	t.tween_property(visual,"modulate:a",1.0,0.08)
	t.set_parallel(true)
	t.tween_property(visual,"position",above-size_px/2.0,0.33)
	t.tween_property(visual,"rotation",0.2,0.33)
	t.set_parallel(false)
	if pour:
		t.tween_property(visual,"rotation",1.30,0.16)
		t.tween_callback(_pour_particles.bind(card_id,above+Vector2(26,15),target))
		t.tween_interval(0.18)
		t.tween_callback(_spell_feedback.bind(target,feedback))
		t.tween_interval(0.09)
	else:
		t.tween_property(visual,"scale",Vector2(0.46,0.46),0.19)
		t.tween_callback(_pour_particles.bind(card_id,above,target))
		t.tween_callback(_spell_feedback.bind(target,feedback))
	t.tween_property(visual,"modulate:a",0.0,0.15)
	t.tween_callback(visual.queue_free)

func _pour_particles(card_id:String,from:Vector2,target:Vector2)->void:
	if state==null or state.phase!="prep":return
	var liquid:bool=card_id in ["luxinnongsuoye","jingquanzhu","baihuami"]
	var scent:bool=card_id.contains("xiang")
	var image_file:String="seasoning_liquid.png" if liquid else ("seasoning_scent.png" if scent else "seasoning_solid.png")
	var path:String="res://assets/vfx/"+image_file
	if not ResourceLoader.exists(path):return
	for i in range(7):
		var particle:=_texture(_world_fx_layer,path,Rect2(from-Vector2(11,11),Vector2(22,22)))
		particle.name="SeasoningParticle"
		particle.set_meta("prep_spell_fx",true)
		particle.rotation=float(i)*0.5
		particle.modulate.a=0.0
		var t:=particle.create_tween().set_parallel(true)
		var delay:float=float(i)*0.027
		t.tween_property(particle,"modulate:a",0.9,0.055).set_delay(delay)
		t.tween_property(particle,"position",target+Vector2(float(i-3)*8.0,-28),0.35).set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.chain().tween_property(particle,"modulate:a",0.0,0.14)
		t.tween_callback(particle.queue_free)

# Top transient notice, animated on entry/exit and never intercepting input.
func _awakening_sale_notice()->void:
	_clear(_toast_layer)
	var box:=_control(_toast_layer,Rect2(608,110,456,54),"AwakeningSaleNotice")
	_soft_surface(box,Rect2(Vector2.ZERO,box.size),0.90,true)
	_hud_text(box,"觉醒菜品重新上阵前不可出售",Rect2(Vector2.ZERO,box.size),24,CREAM)
	box.modulate.a=0.0
	var tween:=box.create_tween()
	tween.tween_property(box,"modulate:a",1.0,0.10)
	tween.tween_interval(0.76)
	tween.tween_property(box,"modulate:a",0.0,0.14)
	tween.tween_callback(box.queue_free)

func _notice(message:String)->void:
	# Transient action feedback, not a permanent explanatory HUD panel.
	_clear(_toast_layer)
	var box:=_control(_toast_layer,Rect2(638,119,396,52))
	_soft_surface(box,Rect2(Vector2.ZERO,box.size),0.68)
	_hud_text(box,message,Rect2(Vector2.ZERO,box.size),24,CREAM)
	await get_tree().create_timer(0.95).timeout
	if is_instance_valid(box):box.queue_free()

func _spell_feedback(target:Vector2,caption:String)->void:
	if state==null or state.phase!="prep" or caption.is_empty():return
	var message:=_hud_text(_world_fx_layer,caption,Rect2(target+Vector2(-111,-72),Vector2(222,46)),26,GOLD)
	message.name="SpellResult"
	message.set_meta("prep_spell_fx",true)
	var t:=message.create_tween().set_parallel(true)
	t.tween_property(message,"position:y",message.position.y-40.0,1.20)
	t.tween_property(message,"modulate:a",0.0,0.42).set_delay(0.78)
	t.chain().tween_callback(message.queue_free)

func _play_dish_feedback(center:Vector2,kind:String)->void:
	if _dish_feedback!=null:_dish_feedback.play(_world_fx_layer,center,kind)

func _render_round_summary()->void:
	var summary:Dictionary=state.last_round_summary(0)
	if summary.is_empty():
		_summary_open=false
		return
	_dim(_inspect_layer,Rect2(Vector2.ZERO,DESIGN_SIZE),0.57)
	var panel:=_soft_surface(_inspect_layer,Rect2(355,150,962,630),0.96,true)
	panel.name="RoundSummary"
	_hud_text(panel,"第%s回合 · 营业明细"%summary.round,Rect2(30,18,820,60),36,GOLD)
	_action(_inspect_layer,"close_round_summary",Rect2(1235,166,60,60),"×",32,true)
	_hud_text(panel,"己方  %s : %s  %s"%[summary.own_popularity,summary.opponent_popularity,summary.get("opponent_name","对手")],Rect2(30,83,902,58),31,CREAM)
	if int(summary.damage)>0:
		_hud_text(panel,"失去%s点生命  =  基础%s + 人气差%s"%[summary.damage,summary.base_damage,summary.popularity_difference],Rect2(30,144,902,55),26,Color("#ff9e98"))
	else:
		_hud_text(panel,"本回合未扣血",Rect2(30,144,902,55),26,Color("#bff0d5"))
	for side:int in range(2):
		var x:float=36.0+side*450.0
		var records:Dictionary=summary.own_sales if side==0 else summary.opponent_sales
		_hud_text(panel,"己方售出" if side==0 else "对手售出",Rect2(x,212,400,44),26,GOLD)
		if records.is_empty():_hud_text(panel,"—",Rect2(x,270,400,44),24,DIM)
		var row:int=0
		for id:String in records:
			var card:Dictionary=RuleData.CARDS.get(id,{}).duplicate(true)
			card["id"]=id
			var line_y:float=264.0+row*45.0
			_dish_art(panel,card,Rect2(x+8,line_y,45,42))
			_hud_text(panel,"%s  ×%s份"%[card.get("name",id),records[id]],Rect2(x+64,line_y,333,44),24,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
			row+=1

func _skip_to_final()->void:
	if _skip_running or bool(_own().get("alive",false)):return
	_skip_running=true
	_market_requested=false
	_market_open=false
	_summary_open=false
	_inspect_seat=-1
	battle.stop()
	_clear_restock_visuals()
	_clear(_result_layer)
	for loops:int in range(256):
		if state.phase=="finished":break
		if state.phase=="prep":
			if not state.force_start_service():break
		elif state.phase=="service":
			if not state.end_service():break
		elif state.phase=="result":
			if not state.next_round():break
		else:break
	_skip_running=false
	_service_running=false
	_result_animating=false
	if state.phase=="finished":
		if is_instance_valid(sfx) and sfx.has_method("set_stage"):sfx.set_stage("match_end")
		_sound("rank")
		_render()
	else:
		_notice("暂时无法直达排名")
		_render()
		if state.phase=="service":
			_service_running=true
			_start_observed_battle()

func _advance_market_refills(delta:float)->void:
	if not _market_open or _market_fade_started.is_empty():return
	# Progress only in visible frame processing. Clamping large deltas means
	# even a slow software renderer shows a brief real fade rather than an
	# invisible elapsed wall-clock transition. No hit-test delay is imposed.
	for i in _market_fade_started.keys():
		var id:String="market_%s"%i
		if not _hit_nodes.has(id) or not is_instance_valid(_hit_nodes[id]):continue
		var node:Control=_hit_nodes[id]
		var remaining:float=maxf(0.0,float(_market_fade_started[i])-minf(delta,0.05))
		_market_fade_started[i]=remaining
		node.modulate.a=lerpf(1.0,0.84,clampf(remaining/0.20,0.0,1.0))
		node.set_meta("is_refilling",remaining>0.0)
		if remaining<=0.0:_market_fade_started.erase(i)
