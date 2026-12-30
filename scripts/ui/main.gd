extends Control
## Main scene — first actual vertical slice; no mock-up screenshot is used as a UI texture.
const DESIGN_SIZE := Vector2(1672, 941)
const PREP_DURATION := 45.0
const MATCH_SIZES := [2, 4, 6, 8]
const MATCH_SIZE_META := "hungry_match_size"
const POSITIONS: Array[Vector2] = [
	Vector2(365, 760), Vector2(594, 720), Vector2(815, 607),
	Vector2(1030, 465), Vector2(1235, 477)
]
const BOARD := "res://assets/board/street.png"
const CHEF := "res://assets/chefs/Chef_Human_Female.png"
const FOX := "res://assets/chefs/Chef_Fox.png"
const UI := "res://assets/ui/"
const PlayerLanguage=preload("res://scripts/ui/player_language.gd")
const CuisinePalette=preload("res://scripts/ui/cuisine_palette.gd")
const SpiritVisuals=preload("res://scripts/battle/spirit_visuals.gd")
const ROMANS := ["", "I", "II", "III", "IV", "V"]
# Runtime atlas regions preserve the transparent asset originals while removing excess canvas.
const DISH_REGIONS := {
	"guimisu": Rect2(45, 128, 420, 350),
	"huagao": Rect2(36, 142, 444, 337),
	"qinglugeng": Rect2(50, 84, 409, 395),
	"qingquangeng": Rect2(42, 94, 430, 385),
	"suanweifen": Rect2(22, 53, 467, 427)
}
const CREAM := Color("#fff2ce")
const GOLD := Color("#f6d17b")
const INK := Color("#362018")
const DIM := Color("#b5a4ba")

var state
var battle
var _font: Font
var _title_font: Font
var _board_layer: Control
var _market_layer: Control
var _hud_layer: Control
var _hand_layer: Control
var _menu_layer: Control
var _drag_layer: Control
var _toast_layer: Control
var _tip_layer: Control
var _countdown_label: Label
var _countdown: float = PREP_DURATION
var _market_open: bool = false
var _settings_open: bool = false
var _in_game: bool = false
var _service_running: bool = false
var _art_ready: bool = false
var _hit_rects: Dictionary = {}
var _hit_nodes: Dictionary = {}
var _hit_order: Array[String] = []
var _texture_cache: Dictionary = {}
var _pressed_id: String = ""
var _pressed_pos := Vector2.ZERO
var _pressed_uid: int = -1
var _hover_suppressed_id: String = ""
var _hover_id: String = ""
var _dragging: bool = false
var _drag_source: String = ""
var _drag_card: Dictionary = {}
var _drag_from_market: bool = false
var _drag_overlay_was_open: bool = false
var _drag_started_phase: String = ""
var _drag_round: int = 0
var _pinned_info: Dictionary = {}
var _tip_info: Dictionary = {}
var _tip_bounds := Rect2()
var _press_on_tooltip: bool = false
var _ghost: Control
var _last_pos := Vector2.ZERO

func _ready() -> void:
	var audio:=get_node_or_null("/root/GameAudio")
	if audio!=null:audio.set_stage("lobby")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = _make_font(false)
	_title_font = _make_font(true)
	_texture(self, BOARD, Rect2(Vector2.ZERO, DESIGN_SIZE), false)
	_board_layer = _layer("Board", 1)
	battle = load("res://scripts/battle/battle_presenter.gd").new()
	battle.name = "BattlePresenter"
	add_child(battle)
	battle.size = DESIGN_SIZE
	battle.z_index = 2
	battle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_market_layer = _layer("Market", 3)
	_hud_layer = _layer("HUD", 4)
	_hand_layer = _layer("Hand", 5)
	_tip_layer = _layer("Tooltip", 6)
	_menu_layer = _layer("MainMenu", 7)
	_drag_layer = _layer("DragPreview", 9)
	_toast_layer = _layer("TransientNotice", 10)
	_show_menu()

func _make_font(title: bool) -> Font:
	var bundled: FontFile = load(UI + ("font_title.otf" if title else "font.otf"))
	var symbols: Font = load(UI + "font_symbols.ttf")
	bundled.fallbacks = [symbols]
	bundled.allow_system_fallback = false
	return bundled

func _layer(layer_name: String, layer_z: int) -> Control:
	var c := Control.new()
	c.name = layer_name
	c.position = Vector2.ZERO
	c.size = DESIGN_SIZE
	c.z_index = layer_z
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c

func _clear(c: Node) -> void:
	for child: Node in c.get_children():
		c.remove_child(child)
		child.queue_free()

func _control(parent: Node, area: Rect2, control_name: String = "") -> Control:
	var c := Control.new()
	if not control_name.is_empty():
		c.name = control_name
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	c.position = area.position
	c.size = area.size
	return c

func _get_texture(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	# Avoid caching missing resources while art team is still importing the project.
	if tex != null:
		_texture_cache[path] = tex
	return tex

func _texture(parent: Node, path: String, area: Rect2, keep_aspect: bool = true, tint: Color = Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = _get_texture(path)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if keep_aspect else TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.modulate = tint
	parent.add_child(t)
	t.position = area.position
	t.size = area.size
	return t

func _texture_region(parent: Node, path: String, area: Rect2, region: Rect2, keep_aspect: bool = true) -> TextureRect:
	var t: TextureRect = _texture(parent, path, area, keep_aspect)
	if t.texture != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = t.texture
		atlas.region = region
		atlas.filter_clip = true
		t.texture = atlas
	return t

func _dish_art(parent: Node, card: Dictionary, area: Rect2) -> TextureRect:
	var path: String = _dish_path(card)
	var card_id: String = str(card.get("id", ""))
	var art:TextureRect
	if DISH_REGIONS.has(card_id) and path.ends_with(".png") and path.begins_with("res://assets/dishes/"):
		art=_texture_region(parent, path, area, DISH_REGIONS[card_id])
	else:
		art=_texture(parent, path, area)
	# One art path covers own and inspected opponent, market, hand, drag and
	# actual service cards. No hidden positions; only live instance flags.
	if PlayerLanguage.has_dish_state(card):
		SpiritVisuals.decorate_dish(art,card)
	return art

# Explicit line breaks avoid Godot Label calculating a huge minimum height before its width.
func _wrap_caption(caption: String, width: float, font_size: int, font: Font) -> String:
	var lines: Array[String] = []
	var line: String = ""
	for i in range(caption.length()):
		var ch: String = caption.substr(i, 1)
		if ch == "\n":
			lines.append(line)
			line = ""
			continue
		if not line.is_empty() and font.get_string_size(line + ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
			lines.append(line)
			line = ch
		else:
			line += ch
	lines.append(line)
	return "\n".join(lines)

func _label(parent: Node, caption: String, area: Rect2, font_size: int = 24, tint: Color = CREAM, align: int = HORIZONTAL_ALIGNMENT_CENTER, wrap: bool = false, title: bool = false) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font: Font = _title_font if title else _font
	l.text = _wrap_caption(caption, area.size.x - 3.0, font_size, font) if wrap else caption
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP if wrap else VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", tint)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.clip_text = true
	if wrap:
		l.max_lines_visible = maxi(1, int(area.size.y / maxf(1.0, font.get_height(font_size))))
	parent.add_child(l)
	l.position = area.position
	l.size = area.size
	return l

func _dim(parent: Node, area: Rect2, opacity: float) -> void:
	# Functional darkening layer, not generated game art.
	var c := ColorRect.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.color = Color(0.08, 0.04, 0.13, opacity)
	parent.add_child(c)
	c.position = area.position
	c.size = area.size

func _panel(parent: Node, area: Rect2, tint: Color = Color.WHITE) -> TextureRect:
	return _texture(parent, UI + "panel.svg", area, false, tint)

func _inspector_panel(parent: Node, area: Rect2) -> void:
	# Render the external panel texture as a nine-patch instead of stretching
	# its gold border vertically into the last skill row.
	var patch := NinePatchRect.new()
	patch.texture = _get_texture(UI + "panel.svg")
	patch.patch_margin_left = 40
	patch.patch_margin_right = 40
	patch.patch_margin_top = 34
	patch.patch_margin_bottom = 34
	patch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(patch)
	patch.position = area.position
	patch.size = area.size

func _button_bg(parent: Node, area: Rect2, round_button: bool = false, tint: Color = Color.WHITE) -> TextureRect:
	var path: String = UI + ("button_round.svg" if round_button else "button_wide.svg")
	if not ResourceLoader.exists(path):
		path = UI + ("button_round.svg" if round_button else "panel.svg")
	return _texture(parent, path, area, false, tint)

func _register(id: String, area: Rect2, c: Control) -> void:
	_hit_rects[id] = area
	_hit_nodes[id] = c
	c.set_meta("base_modulate", c.modulate)
	_hit_order.append(id)

func _action(parent: Node, id: String, area: Rect2, caption: String, font_size: int = 25, round_button: bool = false, tint: Color = Color.WHITE) -> Control:
	var c := _control(parent, area, id)
	_button_bg(c, Rect2(Vector2.ZERO, area.size), round_button, tint)
	_label(c, caption, Rect2(Vector2(5, 5), area.size - Vector2(10, 10)), font_size, CREAM)
	_register(id, area, c)
	return c

func _icon_action(parent: Node, id: String, area: Rect2, caption: String, icon_file: String) -> Control:
	var c := _control(parent, area, id)
	_button_bg(c, Rect2(Vector2.ZERO, area.size), true)
	_texture(c, UI + icon_file, Rect2(area.size.x * 0.26, area.size.y * 0.12, area.size.x * 0.48, area.size.y * 0.48))
	_label(c, caption, Rect2(3, area.size.y * 0.62, area.size.x - 6, area.size.y * 0.27), 24, CREAM)
	_register(id, area, c)
	return c

func _coin_label(parent: Node, area: Rect2, amount: int, font_size: int) -> void:
	var side: float = area.size.y * 0.72
	_texture(parent, UI + "coin.svg", Rect2(area.position.x + area.size.y * 0.13, area.position.y + area.size.y * 0.14, side, side))
	_label(parent, str(amount), Rect2(area.position.x + area.size.y * 0.86, area.position.y, area.size.x - area.size.y * 0.90, area.size.y), font_size, GOLD)

func _portrait(parent: Node, area: Rect2) -> void:
	_texture(parent, UI + "button_round.svg", area, false)
	var tex := AtlasTexture.new()
	tex.atlas = _get_texture(CHEF)
	tex.region = Rect2(305, 17, 615, 615)
	var t := TextureRect.new()
	t.texture = tex
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(t)
	t.position = area.position + area.size * 0.10
	t.size = area.size * 0.80

func _reset_hits() -> void:
	_hit_rects.clear()
	_hit_nodes.clear()
	_hit_order.clear()
	_hover_id = ""

func _show_menu() -> void:
	_settings_open = false
	_in_game = false
	_market_open = false
	_reset_hits()
	for c: Control in [_board_layer, _hud_layer, _market_layer, _hand_layer, _tip_layer, _menu_layer]:
		_clear(c)
	_menu_layer.show()
	var key_art_path:String="res://assets/ui/lobby_key_art_v050.png"
	var has_key_art:bool=ResourceLoader.exists(key_art_path)
	var art:=_texture(_menu_layer,key_art_path if has_key_art else "res://assets/ui/lobby_background.png",Rect2(Vector2.ZERO,DESIGN_SIZE),false)
	art.name="LobbyKeyArt" if has_key_art else "LobbyLegacyArt"
	if not has_key_art:
		_dim(_menu_layer, Rect2(Vector2.ZERO, DESIGN_SIZE), 0.23)
		_texture(_menu_layer, CHEF, Rect2(148, 310, 410, 500))
		_texture(_menu_layer, FOX, Rect2(1110, 295, 410, 500))
	# The key art has intentional quiet sky space above left and pavement below
	# right. Keep all chefs, the Moon Rabbit and the front banquet unobscured.
	var title_area:=Rect2(168,16,700,87) if has_key_art else Rect2(350,164,972,115)
	var title := _label(_menu_layer,"Hungry Streets",title_area,66 if has_key_art else 88,GOLD,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	title.add_theme_color_override("font_shadow_color", Color("#241428"))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 5)
	var cn_area:=Rect2(286,103,464,54) if has_key_art else Rect2(500,277,672,74)
	var title_cn := _label(_menu_layer,"百厨争霸",cn_area,41 if has_key_art else 51,CREAM,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	title_cn.add_theme_color_override("font_shadow_color", Color("#241428"))
	title_cn.add_theme_constant_override("shadow_offset_y", 4)
	var count: int = _selected_match_size()
	var count_area:=Rect2(1010,664,410,45) if has_key_art else Rect2(638,392,396,48)
	var count_title:=_label(_menu_layer,"比赛人数",count_area,27,GOLD,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	count_title.add_theme_color_override("font_outline_color",Color("#241428"))
	count_title.add_theme_constant_override("outline_size",4)
	for i in range(MATCH_SIZES.size()):
		var n:int=MATCH_SIZES[i]
		var area:=Rect2(1018+i*100,715,93,62) if has_key_art else Rect2(618+i*112,446,100,66)
		var selected:bool=n==count
		var button:=_control(_menu_layer,area,"MatchSize_%s"%n)
		_texture(button,UI+("seat_frame_selected.svg" if selected else "seat_frame.svg"),Rect2(Vector2.ZERO,area.size),false)
		_label(button,"%s 人"%n,Rect2(4,3,area.size.x-8,area.size.y-6),27 if has_key_art else 29,GOLD if selected else CREAM)
		_register("match_size_%s"%n,area,button)
	_action(_menu_layer,"start",Rect2(1050,791,330,82) if has_key_art else Rect2(671,538,330,91),"开始游戏",34)
	_action(_menu_layer,"settings",Rect2(1238,24,192,62),"设置",26)
	_action(_menu_layer,"encyclopedia",Rect2(1450,24,192,62),"百科",26)
	_label(_menu_layer,"v"+str(ProjectSettings.get_setting("application/config/version","0.6.0")),Rect2(1142,881,145,34) if has_key_art else Rect2(1500,880,145,38),20,Color("#ddd2db"))
	state = null
	_pinned_info.clear()
	_tip_info.clear()
	_tip_bounds = Rect2()
	_hover_suppressed_id = ""

func _show_audio_settings()->void:
	_show_menu()
	_settings_open=true
	_reset_hits()
	_dim(_menu_layer,Rect2(Vector2.ZERO,DESIGN_SIZE),0.70)
	_panel(_menu_layer,Rect2(555,220,562,555))
	_label(_menu_layer,"设置",Rect2(580,278,512,75),40,GOLD,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	var audio:=get_node_or_null("/root/GameAudio")
	if audio==null:
		_action(_menu_layer,"settings_close",Rect2(672,590,328,68),"关闭",29)
		return
	var music:bool=audio.is_music_enabled()
	var effects:bool=audio.is_sfx_enabled()
	_label(_menu_layer,"背景音乐",Rect2(615,376,220,66),30,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_action(_menu_layer,"settings_music",Rect2(875,376,176,66),"开启" if music else "关闭",29,false,Color(1.08,1.18,1.02) if music else Color(0.76,0.72,0.81))
	_label(_menu_layer,"音效",Rect2(615,468,220,66),30,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_action(_menu_layer,"settings_sfx",Rect2(875,468,176,66),"开启" if effects else "关闭",29,false,Color(1.08,1.18,1.02) if effects else Color(0.76,0.72,0.81))
	var guidance:bool=audio.is_beginner_guidance_enabled()
	_label(_menu_layer,"新手指引",Rect2(615,560,220,66),30,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
	_action(_menu_layer,"settings_guidance",Rect2(875,560,176,66),"开启" if guidance else "关闭",29,false,Color(1.08,1.18,1.02) if guidance else Color(0.76,0.72,0.81))
	_action(_menu_layer,"settings_close",Rect2(672,665,328,68),"关闭",29)

func _selected_match_size() -> int:
	var count:int=int(get_tree().get_meta(MATCH_SIZE_META,4))
	return count if count in MATCH_SIZES else 4

func _new_run_seed() -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--qa-seed="):
			return int(arg.trim_prefix("--qa-seed="))
	return randi()

func _phase_allows_economy() -> bool:
	return state != null and (state.phase == "prep" or state.phase == "service")

func _start_game() -> void:
	_clear(_menu_layer)
	_menu_layer.hide()
	state = load("res://scripts/gameplay/slice_state.gd").new(_new_run_seed())
	state.changed.connect(_render)
	state.phase_changed.connect(_phase_changed)
	state.consumed.connect(_on_consumed)
	_in_game = true
	_art_ready = battle.ready_for_service(state.guest_id)
	_countdown = PREP_DURATION
	_market_open = false
	_render()

func _phase_changed(phase: String) -> void:
	if phase == "prep":
		_countdown = PREP_DURATION
		_art_ready = battle.ready_for_service(state.guest_id)
	_render()

func _render() -> void:
	if not _in_game or state == null:
		return
	_reset_hits()
	for c: Control in [_board_layer, _hud_layer, _hand_layer, _market_layer, _tip_layer]:
		_clear(c)
	_countdown_label = null
	_render_board()
	if _market_open:
		_render_market()
	_render_hud()
	_render_hand()
	if _dragging:
		var sale: int = 1 if str(_drag_card.get("kind")) == "dish" else 0
		if not _drag_source.begins_with("market_"):
			var sell_area := Rect2(1460, 389, 180, 65)
			var sell_button := _action(_hud_layer, "sell", sell_area, "", 23, false, Color("#e8bfbf"))
			_label(sell_button, "出售", Rect2(8, 4, 88, 56), 23)
			_coin_label(sell_button, Rect2(91, 9, 80, 46), sale, 23)
	# Keep a pinned inspector across purchases, refreshes, animation events, and meal transitions.
	_tip_info.clear()
	_tip_bounds = Rect2()
	if not _pinned_info.is_empty():
		_render_pinned()
	if not _dragging:
		_update_hover(_last_pos)

func _render_board() -> void:
	# An actual world texture and individual transparent actor assets, never a flattened mockup.
	_texture(_board_layer, CHEF, Rect2(115, 635, 210, 200))
	# Opponent avatars/ranks deliberately omitted: this slice has no simulated opponent economy.
	for i in range(POSITIONS.size()):
		var center: Vector2 = POSITIONS[i]
		var r := Rect2(center + Vector2(-67, -75), Vector2(134, 116))
		var c := _control(_board_layer, r, "DishSlot_%s" % i)
		var card: Dictionary = state.slots[i]
		if card.is_empty():
			if state.phase == "prep":
				_texture(c, UI + "slot.svg", Rect2(5, 32, 124, 76), false, Color(1.0, 1.0, 1.0, 0.8))
		else:
			_texture(c, UI + "serving_table.svg", Rect2(0, 40, 134, 76))
			if int(card.get("stock", 0)) > 0:
				_dish_art(c, card, Rect2(5, -12, 124, 92))
			# The table remains with a small numeric level badge; eaten dish artwork disappears.
			_texture(c, UI + "button_round.svg", Rect2(48, 79, 38, 38))
			_label(c, str(card.get("level", 1)), Rect2(48, 77, 38, 38), 19, GOLD)
		if state.phase == "prep" or not card.is_empty():
			_register("slot_%s" % i, r, c)

func _dish_path(card: Dictionary) -> String:
	var id: String = str(card.get("id", ""))
	var path: String = "res://assets/dishes/%s.png" % id
	if ResourceLoader.exists(path):
		return path
	var fallback: String = "res://assets/dishes/%s.svg" % id
	if ResourceLoader.exists(fallback):
		return fallback
	var generic: String = "res://assets/ui/placeholder_dish.svg" if card.get("kind") == "dish" else "res://assets/ui/placeholder_seasoning.svg"
	if not ResourceLoader.exists(generic):
		generic = "res://assets/ui/placeholder_dish.svg"
	return generic if ResourceLoader.exists(generic) else ("res://assets/cards/dish_frame.png" if card.get("kind") == "dish" else "res://assets/cards/seasoning_frame.png")

func _roman(tier: int) -> String:
	return ROMANS[clampi(tier, 1, 5)]

func _card(parent: Node, card: Dictionary, area: Rect2, large: bool) -> Control:
	var c := _control(parent, area)
	var w: float = area.size.x
	var h: float = area.size.y
	var is_dish: bool = str(card.get("kind", "")) == "dish"
	c.clip_contents = true
	# Purchased market cards disappear; never resurrect a faded frame with the sample numeral 5.
	if card.is_empty():
		return c
	_card_shell(c,card,area.size)
	if large:

		_dish_art(c, card, Rect2(w * 0.08, h * 0.155, w * 0.84, h * 0.42))
		_label(c, str(card.get("name", "")), Rect2(w * 0.07, h * 0.56, w * 0.86, h * 0.11), 27, INK, HORIZONTAL_ALIGNMENT_CENTER, false, true)
		_label(c, str(card.get("effect", "")), Rect2(w * 0.105, h * 0.675, w * 0.79, h * 0.20), 18, INK, HORIZONTAL_ALIGNMENT_LEFT, true)
		_label(c, str(card.get("cuisine", ""))+(" · 【甜品】" if card.get("dessert",false) else ""), Rect2(w * 0.08, h * 0.875, w * 0.84, h * 0.075), 17, INK,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	else:
		_dish_art(c, card, Rect2(w * 0.055, h * 0.18, w * 0.89, h * 0.53))
		_label(c, str(card.get("name", "")), Rect2(w * 0.05, h * 0.76, w * 0.90, h * 0.16), maxi(16, int(w * 0.17)), INK, HORIZONTAL_ALIGNMENT_CENTER, false, true)
	return c

func _card_shell(c:Control,card:Dictionary,dimension:Vector2)->void:
	var w:=dimension.x
	var h:=dimension.y
	var dish:=str(card.get("kind",""))=="dish"
	var path:="res://assets/cards/dish_shell.png" if dish else "res://assets/cards/seasoning_shell.png"
	if ResourceLoader.exists(path):
		var shell:=_texture(c,path,Rect2(Vector2.ZERO,dimension),false)
		CuisinePalette.apply_shell(shell,card)
		_label(c,_roman(int(card.get("tier",1))),Rect2(w*(0.083 if dish else 0.0584),h*(0.031 if dish else 0.0247),w*(0.18 if dish else 0.165),h*(0.12 if dish else 0.105)),int(w*0.132),GOLD,HORIZONTAL_ALIGNMENT_CENTER,false,true)
	else:
		var old_path:="res://assets/cards/dish_frame.png" if dish else "res://assets/cards/seasoning_frame.png"
		var fallback_shell:=_texture_region(c,old_path,Rect2(Vector2.ZERO,dimension),Rect2(9,25,522,763) if dish else Rect2(15,27,513,761),false)
		CuisinePalette.apply_shell(fallback_shell,card)
		var badge:=Rect2(w*0.014,h*0.005,w*0.28,h*0.17)
		_texture(c,UI+("tier_blue.svg" if dish else "tier_red.svg"),badge,false)
		_label(c,_roman(int(card.get("tier",1))),badge.grow(-3),int(w*0.13),GOLD,HORIZONTAL_ALIGNMENT_CENTER,false,true)

func _render_market() -> void:
	_dim(_market_layer, Rect2(Vector2.ZERO, DESIGN_SIZE), 0.61)
	_panel(_market_layer, Rect2(120, 18, 308, 54))
	_label(_market_layer, "⊘ 本局禁用：%s菜系" % state.banned_cuisine, Rect2(127, 18, 294, 54), 22)
	for i in range(5):
		var area := Rect2(162 + i * 254, 145, 241, 380)
		var card: Dictionary = state.market[i]
		var c := _card(_market_layer, card, area, true)
		c.name = "MarketCard_%s" % i
		if not card.is_empty():
			if state.gold < int(card.get("price", 0)) or not _phase_allows_economy():
				c.modulate = Color(0.67, 0.64, 0.67)
			_register("market_%s" % i, area, c)
	_action(_market_layer, "close_market", Rect2(1527, 130, 72, 72), "×", 38, true)
	_action(_market_layer, "refresh", Rect2(1500, 270, 139, 139), "↻\n刷新", 29, true)
	_panel(_market_layer, Rect2(1506, 416, 125, 46))
	_label(_market_layer, "×%s" % state.free_refreshes if state.free_refreshes > 0 else "1", Rect2(1506, 416, 125, 46), 26, GOLD)
	_panel(_market_layer, Rect2(392, 551, 891, 60))
	var odds: Array = state.tier_probabilities
	var odds_text: String = "品阶概率"
	for i in range(5):
		odds_text += "　　%s  %s%%" % [_roman(i + 1), int(odds[i])]
	_label(_market_layer, odds_text, Rect2(405, 551, 866, 60), 24)

func _render_hud() -> void:
	var prep: bool = state.phase == "prep"
	_panel(_hud_layer, Rect2(625, 15, 422, 62))
	var phase_caption: String = "第%s回合" % state.round_number
	_label(_hud_layer, phase_caption, Rect2(636, 15, 285 if prep else 400, 62), 29, CREAM)
	if prep:
		_countdown_label = _label(_hud_layer, "%02ds" % int(ceil(_countdown)), Rect2(921, 15, 116, 62), 33, GOLD)
		_action(_hud_layer, "exit", Rect2(14, 12, 75, 68), "↩", 35, true)
	if not _market_open:
		_panel(_hud_layer, Rect2(18, 140, 205, 73))
		_portrait(_hud_layer, Rect2(20, 137, 73, 73))
		_label(_hud_layer, "小满", Rect2(106, 142, 109, 38), 24)
		_label(_hud_layer, "上阵 %s/%s" % [_count_deployed(), state.placement_limit], Rect2(101, 176, 118, 29), 17, GOLD)
		if _phase_allows_economy():
			_icon_action(_hud_layer, "market", Rect2(1512, 452, 132, 132), "菜市场", "market.svg")
		if prep:
			_icon_action(_hud_layer, "ready", Rect2(1512, 600, 132, 132), "可出餐", "bell.svg")
		if state.round_number > 1:

			_panel(_hud_layer, Rect2(20, 226, 203, 47))
			_label(_hud_layer, "上回合人气　%s" % state.last_votes, Rect2(20, 226, 203, 47), 22, GOLD)
	if not prep:
		var score_y: float = 80.0 if _market_open else 105.0
		var score_h: float = 63.0 if _market_open else 76.0
		_panel(_hud_layer, Rect2(730, score_y, 212, score_h))
		_label(_hud_layer, "人气 %s" % (state.votes if state.phase == "service" else state.last_votes), Rect2(737, score_y, 198, score_h), 30, GOLD)
	# Persistent experience, market/hand, and gold while guests are walking.
	_panel(_hud_layer, Rect2(1448, 799, 190, 65))
	_coin_label(_hud_layer, Rect2(1453, 800, 180, 64), state.gold, 34)
	_panel(_hud_layer, Rect2(87, 830, 296, 89))
	_portrait(_hud_layer, Rect2(13, 784, 147, 147))
	var max_level: bool = state.xp_to_next <= 0
	var xp_label: String = "满级" if max_level else "%s/%s EXP" % [state.xp, state.xp_to_next]
	_label(_hud_layer, "Lv.%s" % state.chef_level, Rect2(155, 833, 142, 41), 27, CREAM)
	_label(_hud_layer, xp_label, Rect2(152, 872, 148, 39), 21, GOLD)
	var upgrade_area := Rect2(152, 831, 229, 86)
	var up := _control(_hud_layer, upgrade_area, "upgrade")
	var active: bool = not max_level and _phase_allows_economy() and state.gold > 0
	_button_bg(up, Rect2(149, 7, 77, 69), false, Color.WHITE if active else Color(0.55, 0.53, 0.58))
	_label(up, "↑", Rect2(150, 3, 76, 35), 31, GOLD if active else DIM)
	_coin_label(up, Rect2(160, 36, 53, 31), 1, 18)
	if not max_level and _phase_allows_economy():
		_register("upgrade", upgrade_area, up)

func _count_deployed() -> int:
	var count: int = 0
	for slot: Dictionary in state.slots:
		if not slot.is_empty():
			count += 1
	return count

func _render_hand() -> void:
	var n: int = state.hand.size()
	var count_area := Rect2(400, 873, 122, 46)
	_panel(_hand_layer, count_area)
	_label(_hand_layer, "%s/8" % n, count_area, 25, GOLD if n <= 8 else Color("#ff8579"))
	# The hand itself always remains at the bottom; a sparse hand never changes the board.
	var first_x: float = 544.0
	var card_w: float = 119.0
	var card_h: float = 171.0
	var stride: float = minf(121.0, (840.0 - card_w) / maxf(1.0, float(n - 1)))
	for i in range(maxi(1, n)):
		var area := Rect2(first_x + i * stride, 763, card_w, card_h)
		if n == 0:
			break
		var c := _card(_hand_layer, state.hand[i], area, false)
		c.name = "HandCard_%s" % i
		_register("hand_%s" % i, area, c)

func _logical_pos(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p

## Test and accessibility locator. Returns actual viewport rect, not OS desktop coordinates.
func get_click_rect(id: String) -> Rect2:
	var r: Rect2 = _rect_for_id(id)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return Rect2()
	var t: Transform2D = get_global_transform_with_canvas()
	return Rect2(t * r.position, (t * r.end) - (t * r.position))

func _rect_for_id(id: String) -> Rect2:
	if id == "tooltip":
		return _tip_bounds
	if id == "guest":
		return battle.get_guest_rect() if state != null and state.phase == "service" and not _market_open else Rect2()
	return _hit_rects.get(id, Rect2())

func get_tooltip_info() -> Dictionary:
	return _tip_info.duplicate(true)

func _hit(p: Vector2) -> String:
	var guest_rect: Rect2 = _rect_for_id("guest")
	for i in range(_hit_order.size() - 1, -1, -1):
		var id: String = _hit_order[i]
		if _market_open and id.begins_with("slot_"):
			continue
		var r: Rect2 = _hit_rects[id]
		if r.has_point(p):
			if id.begins_with("slot_") and guest_rect.has_area() and guest_rect.has_point(p):
				return "guest"
			return id
	if guest_rect.has_area() and guest_rect.has_point(p):
		return "guest"
	return ""

func _slot_at(p: Vector2) -> int:
	for i in range(POSITIONS.size()):
		var id: String = "slot_%s" % i
		if _hit_rects.has(id):
			var hit_rect: Rect2 = _hit_rects[id]
			if hit_rect.has_point(p):
				return i
	return -1

func _id_index(id: String) -> int:
	return int(id.get_slice("_", 1))

func _get_card(id: String) -> Dictionary:
	if state == null:
		return {}
	var index: int = _id_index(id)
	if id.begins_with("hand_") and index < state.hand.size():
		return state.hand[index]
	if id.begins_with("market_") and index < state.market.size():
		return state.market[index]
	if id.begins_with("slot_") and index < state.slots.size():
		return state.slots[index]
	return {}

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed or event is InputEventKey and event.pressed:
		var audio:=get_node_or_null("/root/GameAudio")
		if audio!=null:audio.unlock_audio()
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _settings_open:
				_show_menu()
			elif _dragging:
				_finish_drag(Vector2(-100, -100))
			elif not _pinned_info.is_empty():
				_clear_pin()
			elif _market_open:
				_market_open = false
				_render()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_last_pos = _logical_pos(event.position)
		if _press_on_tooltip:
			return
		if not _pressed_id.is_empty() and not _dragging and _last_pos.distance_to(_pressed_pos) > 11.0:
			_try_drag(_pressed_id)
		if _dragging and is_instance_valid(_ghost):
			_ghost.position = _last_pos - _ghost.size * 0.5
			_highlight_drop(_last_pos)
			get_viewport().set_input_as_handled()
		else:
			_update_hover(_last_pos)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_last_pos = _logical_pos(event.position)
		if event.pressed:
			_pressed_pos = _last_pos
			# An inspector is not an invisible click-through purchase/upgrade hotspot.
			_press_on_tooltip = not _pinned_info.is_empty() and _tip_bounds.has_point(_last_pos)
			if _press_on_tooltip:
				_pressed_id = ""
				get_viewport().set_input_as_handled()
				return
			_pressed_id = _hit(_last_pos)
			_pressed_uid = int(_get_card(_pressed_id).get("uid", -1)) if state != null else -1
			if not _pinned_info.is_empty():
				_clear_pin()
			if not _pressed_id.is_empty():
				get_viewport().set_input_as_handled()
		else:
			if _press_on_tooltip:
				_press_on_tooltip = false
				get_viewport().set_input_as_handled()
				return
			var before: String = _pressed_id
			var before_uid: int = _pressed_uid
			_pressed_id = ""
			_pressed_uid = -1
			if _dragging:
				_finish_drag(_last_pos)
				get_viewport().set_input_as_handled()
			elif not before.is_empty() and _release_matches(before, _last_pos):
				_activate(before, before_uid)
				get_viewport().set_input_as_handled()

func _release_matches(id: String, at: Vector2) -> bool:
	return _hit(at) == id

func _activate(id: String, pressed_uid: int = -1) -> void:
	if id=="settings":
		_show_audio_settings()
		return
	if _settings_open:
		if id=="settings_close":
			_show_menu()
			return
		var audio:=get_node_or_null("/root/GameAudio")
		if audio!=null:
			if id=="settings_music":audio.set_music_enabled(not audio.is_music_enabled())
			elif id=="settings_sfx":audio.set_sfx_enabled(not audio.is_sfx_enabled())
			elif id=="settings_guidance":audio.set_beginner_guidance_enabled(not audio.is_beginner_guidance_enabled())
			else:return
			_show_audio_settings()
		return
	if id.begins_with("match_size_") and not _in_game:
		var count:int=int(id.get_slice("_",2))
		if count in MATCH_SIZES:
			get_tree().set_meta(MATCH_SIZE_META,count)
			_show_menu()
		return
	if id == "encyclopedia":
		get_tree().call_deferred("change_scene_to_file","res://scenes/encyclopedia.tscn")
		return
	if id == "start":
		if "--qa-slice" in OS.get_cmdline_user_args():
			_start_game()
		else:
			get_tree().call_deferred("change_scene_to_file","res://scenes/match_room.tscn")
		return
	if state == null:
		return
	if id == "guest":
		var info: Dictionary = battle.get_guest_info()
		if not info.is_empty():
			_pin_inspector("guest", info, _rect_for_id("guest"))
		return
	if id.begins_with("hand_") or id.begins_with("slot_"):
		var card: Dictionary = _get_card(id)
		if not card.is_empty():
			_pin_inspector("card", card, _rect_for_id(id))
		return
	if id.begins_with("market_"):
		var offered: Dictionary = _get_card(id).duplicate(true)
		var r: Rect2 = _rect_for_id(id)
		if not offered.is_empty():
			if pressed_uid >= 0 and int(offered.get("uid", -1)) != pressed_uid:
				_notice("牌面已更新")
				return
			# Buying immediately replaces the market slot. Pin the card actually bought,
			# not the new offer at the same index.
			if _phase_allows_economy() and not state.buy_market(_id_index(id), pressed_uid):
				_notice("金币不足")
			_pin_inspector("card", offered, r)
		return
	match id:
		"exit":
			if state.phase == "prep":
				_show_menu()
		"market":
			if _phase_allows_economy():
				_market_open = true
				_render()
		"close_market":
			_market_open = false
			_render()
		"refresh":
			if _phase_allows_economy() and not state.refresh_market():
				_notice("金币不足")
		"upgrade":
			if _phase_allows_economy() and not state.buy_xp():
				_notice("金币不足" if state.xp_to_next > 0 else "已达最高等级")
		"ready":
			if state.phase == "prep":
				_begin_service()

func _try_drag(id: String) -> void:
	if not _in_game or not _phase_allows_economy():
		return
	# In service the only drag allowed is taking a hand card to the sale zone.
	if state.phase != "prep" and not id.begins_with("hand_"):
		return
	var card: Dictionary = _get_card(id)
	if card.is_empty() or (_pressed_uid >= 0 and int(card.get("uid", -1)) != _pressed_uid):
		return
	# A seasoning card in the market is bought by click; only dish cards may deploy directly.
	if id.begins_with("market_") and card.get("kind") != "dish":
		return
	_dragging = true
	_drag_started_phase = state.phase
	_drag_round = state.round_number
	_clear_pin()
	_drag_source = id
	_drag_card = card.duplicate(true)
	_drag_from_market = id.begins_with("market_")
	_drag_overlay_was_open = _market_open
	_market_open = false
	_clear(_tip_layer)
	_render()
	_clear(_drag_layer)
	if id.begins_with("slot_"):
		_ghost = _control(_drag_layer, Rect2(_last_pos - Vector2(67, 58), Vector2(134, 116)))
		_texture(_ghost, UI + "serving_table.svg", Rect2(0, 40, 134, 76))
		_dish_art(_ghost, card, Rect2(5, -12, 124, 92))
	else:
		_ghost = _card(_drag_layer, card, Rect2(_last_pos - Vector2(59, 85), Vector2(119, 171)), false)
	_ghost.modulate = Color(1.0, 1.0, 1.0, 0.90)
	Input.set_default_cursor_shape(Input.CURSOR_DRAG)

func _highlight_drop(p: Vector2) -> void:
	var target: int = _slot_at(p) if state.phase == "prep" and _drag_started_phase == "prep" else -1
	for i in range(POSITIONS.size()):
		var id := "slot_%s" % i
		if _hit_nodes.has(id) and is_instance_valid(_hit_nodes[id]):
			_hit_nodes[id].modulate = Color(1.55, 1.38, 0.76) if i == target else Color.WHITE
	if _hit_nodes.has("sell"):
		_hit_nodes["sell"].modulate = Color(1.65, 1.1, 1.1) if _hit(p) == "sell" else Color.WHITE

func _finish_drag(p: Vector2) -> void:
	var source: String = _drag_source
	var slot_under: int = _slot_at(p)
	var to_sell: bool = _hit(p) == "sell"
	var was_market_open: bool = _drag_overlay_was_open
	var begun_in_prep: bool = _drag_started_phase == "prep" and state != null and _drag_round == state.round_number
	var dragged_uid: int = int(_drag_card.get("uid", -1))
	_dragging = false
	_drag_source = ""
	_drag_card = {}
	_clear(_drag_layer)
	_ghost = null
	var ok: bool = false
	if _phase_allows_economy():
		if slot_under >= 0 and state.phase == "prep" and begun_in_prep:
			if source.begins_with("hand_"):
				ok = state.deploy_hand(_id_index(source), slot_under)
			elif source.begins_with("market_"):
				ok = state.deploy_market(_id_index(source), slot_under, dragged_uid)
			elif source.begins_with("slot_"):
				ok = state.move_dish(_id_index(source), slot_under)
		elif to_sell:
			if source.begins_with("hand_"):
				ok = state.sell_hand(_id_index(source))
			elif source.begins_with("slot_") and state.phase == "prep" and begun_in_prep:
				ok = state.sell_slot(_id_index(source))
	_market_open = was_market_open and not ok
	_render()
	if not ok and slot_under >= 0:
		_notice("营业中不可上阵" if state.phase != "prep" or not begun_in_prep else "此位置无法放置")
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _clear_pin() -> void:
	_hover_suppressed_id = _hit(_last_pos)
	if _hit_nodes.has(_hover_id) and is_instance_valid(_hit_nodes[_hover_id]):
		_hit_nodes[_hover_id].modulate = _hit_nodes[_hover_id].get_meta("base_modulate", Color.WHITE)
	_pinned_info.clear()
	_tip_info.clear()
	_tip_bounds = Rect2()
	_clear(_tip_layer)
	_hover_id = ""

func _pin_inspector(kind: String, data: Dictionary, anchor: Rect2) -> void:
	_pinned_info = {"type": kind, "data": data.duplicate(true), "anchor": anchor}
	_render_pinned()

func _find_card(uid: int) -> Dictionary:
	if state == null or uid < 0:
		return {}
	for collection: Array in [state.market, state.hand, state.slots]:
		for card: Dictionary in collection:
			if not card.is_empty() and int(card.get("uid", -1)) == uid:
				return card
	return {}

func _find_card_slot(uid: int) -> int:
	if state == null or uid < 0:
		return -1
	for i in range(state.slots.size()):
		if int(state.slots[i].get("uid", -2)) == uid:
			return i
	return -1

func _render_pinned() -> void:
	if _pinned_info.is_empty():
		return
	var kind: String = _pinned_info.type
	var data: Dictionary = _pinned_info.data
	if kind == "card":
		var fresh: Dictionary = _find_card(int(data.get("uid", -1)))
		if not fresh.is_empty():
			data = fresh.duplicate(true)
	elif kind == "guest" and state != null and state.phase == "service":
		var current: Dictionary = battle.get_guest_info()
		if not current.is_empty() and current.get("id") == data.get("id"):
			data = current.duplicate(true)
	_pinned_info["data"] = data.duplicate(true)
	_show_inspector(kind, data, _pinned_info.anchor, true)

func _update_hover(p: Vector2) -> void:
	if _dragging:
		return
	var id := _hit(p)
	if not _hover_suppressed_id.is_empty():
		if id == _hover_suppressed_id:
			return
		_hover_suppressed_id = ""
	if id == _hover_id:
		return
	if _hit_nodes.has(_hover_id) and is_instance_valid(_hit_nodes[_hover_id]):
		_hit_nodes[_hover_id].modulate = _hit_nodes[_hover_id].get_meta("base_modulate", Color.WHITE)
	_hover_id = id
	Input.set_default_cursor_shape(Input.CURSOR_ARROW if id.is_empty() else Input.CURSOR_POINTING_HAND)
	if _hit_nodes.has(id):
		_hit_nodes[id].modulate = _hit_nodes[id].get_meta("base_modulate", Color.WHITE) * Color(1.10, 1.07, 1.02)
	if not _pinned_info.is_empty():
		return
	_clear(_tip_layer)
	_tip_info.clear()
	_tip_bounds = Rect2()
	if id == "guest":
		var guest: Dictionary = battle.get_guest_info()
		if not guest.is_empty():
			_show_inspector("guest", guest, _rect_for_id("guest"), false)
		return
	if id.begins_with("hand_") or id.begins_with("slot_") or id.begins_with("market_"):
		var card: Dictionary = _get_card(id)
		if not card.is_empty():
			_show_inspector("card", card, _rect_for_id(id), false)

func _show_inspector(kind: String, data: Dictionary, anchor: Rect2, pinned: bool) -> void:
	_clear(_tip_layer)
	var rows: Array[Dictionary] = []
	var title: String
	if kind == "guest":
		title = str(data.get("name", "食客"))
		rows.append({"caption": PlayerLanguage.guest_preference(data), "tint": CREAM})
		var cap: int = int(data.get("max_consumptions", 1))
		var used: int = int(data.get("consumption_count", 0))
		rows.append({"caption": "已吃 %s/%s 份　还可吃 %s 份" % [used, cap, int(data.get("remaining_consumptions", maxi(0, cap-used)))], "tint": GOLD})
		for caption:String in PlayerLanguage.guest_state_lines(data):
			rows.append({"caption": caption, "tint": Color("#e3c6f1")})
	else:
		var is_dish: bool = data.get("kind") == "dish"
		title = "%s · %s" % [_roman(int(data.get("tier", 1))), str(data.get("name", ""))]
		if is_dish:
			var base_attraction: int = int(data.get("attraction", 1))
			rows.append({"caption": "等级 %s　吸引力 %s　份量 %s" % [int(data.get("level", 1)), base_attraction, int(data.get("stock", 1))], "tint": GOLD})
			rows.append({"caption": "%s菜系%s%s" % [str(data.get("cuisine", "")), " · 【甜品】" if bool(data.get("dessert", false)) else "", " · 【酸味】" if bool(data.get("acid", false)) else ""], "tint": CREAM})
			var slot_index: int = _find_card_slot(int(data.get("uid", -1)))
			if slot_index >= 0 and state.phase == "service":
				var effective: int = state.effective_attraction(slot_index)
				rows.append({"caption": "当前食客吸引力　%s" % str(effective) if effective >= 0 else "食客不会选择此菜", "tint": CREAM})
		else:
			rows.append({"caption": "神奇调料", "tint": GOLD})
		var effect: String = str(data.get("effect", ""))
		if not effect.is_empty():
			rows.append({"caption": "卡牌效果\n%s" % effect, "tint": CREAM})
		var skill: String = PlayerLanguage.legacy_text(str(data.get("skill", "")))
		if not skill.is_empty():
			rows.append({"caption": "技能\n%s" % skill, "tint": Color("#e3c6f1")})
	# Layout dynamic vertical rows by actual font width and height. No clipped descriptions.
	var w: float = 386.0
	var row_heights: Array[float] = []
	var h: float = 66.0
	for row: Dictionary in rows:
		var cap: String = str(row.caption)
		var wrapped: String = _wrap_caption(cap, w - 48.0, 18, _font)
		var line_height: float = _font.get_height(18) + 1.0
		var row_height: float = ceilf(float(wrapped.get_slice_count("\n")) * line_height) + 8.0
		row_heights.append(row_height)
		h += row_height
	h += 32.0
	var x: float
	var y: float
	if _market_open:
		# Right-hand lower area, safely below the offer centers, not a purchase target.
		x = 10.0
		y = maxf(455.0, 783.0 - h)
	else:
		x = clampf(anchor.get_center().x - w * 0.5, 232.0, 1488.0 - w)
		y = anchor.position.y - h - 10.0
		if y < 82.0:
			y = clampf(anchor.end.y + 12.0, 82.0, DESIGN_SIZE.y - h - 12.0)
		y = clampf(y, 82.0, DESIGN_SIZE.y - h - 12.0)
	_tip_bounds = Rect2(x, y, w, h)
	_tip_info = {"type": kind, "pinned": pinned, "name": str(data.get("name", "")), "id": data.get("id", ""), "data": data.duplicate(true)}
	if data.has("uid"):
		_tip_info["uid"] = data.uid
	_tip_info[kind] = data.duplicate(true)
	_inspector_panel(_tip_layer, _tip_bounds)
	_label(_tip_layer, title, Rect2(x + 17, y + 23, w - 34, 37), 26, GOLD)
	var top: float = y + 65.0
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		_label(_tip_layer, str(row.caption), Rect2(x + 24, top, w - 48, row_heights[i]), 18, row.tint, HORIZONTAL_ALIGNMENT_LEFT, true)
		top += row_heights[i]

func _process(delta: float) -> void:
	if not _in_game or state == null:
		return
	# A moving guest can enter a stationary mouse cursor; update pointer inspection
	# throughout service, not only on desktop mouse motion.
	if state.phase == "service" and not _dragging and _pinned_info.is_empty():
		_update_hover(_last_pos)
	if state.phase != "prep" or _service_running:
		return
	# Never enter service with an unavailable animation; this is a production acceptance gate.
	if battle == null or not _art_ready:
		return
	_countdown = maxf(0.0, _countdown - delta)
	if is_instance_valid(_countdown_label):
		_countdown_label.text = "%02ds" % int(ceil(_countdown))
	if _countdown <= 0.0:
		_begin_service()

func _begin_service() -> void:
	if _service_running or state == null or state.phase != "prep":
		return
	_art_ready = battle.ready_for_service(state.guest_id)
	if not _art_ready:
		_notice("正在准备营业，请稍候")
		_countdown = PREP_DURATION
		return
	_service_running = true
	_dragging = false
	_clear(_drag_layer)
	_pressed_id = ""
	if not state.start_service():
		_service_running = false
		return
	_render()
	var ok: bool = await battle.play(state, POSITIONS)
	_service_running = false
	if not ok:
		_notice("本回合尚未结束")
	_render()

func _on_consumed(slot_index: int, votes: int) -> void:
	if slot_index < 0 or slot_index >= POSITIONS.size():
		return
	# Numeric vote feedback; game art comes from external assets.
	var p: Vector2 = POSITIONS[slot_index]
	var popup := _label(_toast_layer, "+1", Rect2(p.x - 64, p.y - 150, 128, 56), 32, GOLD)
	popup.add_theme_color_override("font_outline_color", Color("#2b172c"))
	popup.add_theme_constant_override("outline_size", 7)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(popup, "position:y", popup.position.y - 70, 1.1)
	tw.tween_property(popup, "modulate:a", 0.0, 1.1).set_delay(0.35)
	tw.chain().tween_callback(popup.queue_free)

func _notice(message: String) -> void:
	var box := _control(_toast_layer, Rect2(660, 100, 352, 62))
	_panel(box, Rect2(Vector2.ZERO, box.size))
	_label(box, message, Rect2(Vector2.ZERO, box.size), 24)
	await get_tree().create_timer(1.3).timeout
	if is_instance_valid(box):
		box.queue_free()
