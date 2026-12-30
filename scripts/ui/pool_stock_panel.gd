extends Control
## Read-only view of the authoritative shared dish pool. It owns no game state.
## Create once and update the live aggregate; never rebuild rows on a count change.
signal closed
const DESIGN := Vector2(1672, 941)
const SIDEBAR_RECT := Rect2(1210, 85, 440, 748)
const UI := "res://assets/ui/"
const ROMANS := ["", "I", "II", "III", "IV", "V"]
const CREAM := Color("#fff0d2")
const GOLD := Color("#f5ce83")
const MUTED := Color("#cbbbcf")
const BANNED := Color("#b6a8b9")
const EMPTY := Color("#eea397")

var _font: Font
var _title_font: Font
var _scroll: ScrollContainer
var _list: VBoxContainer
var _counts: Dictionary = {}
var _rows: Dictionary = {}
var _signature := ""
var _thumbs: Dictionary = {}
var _mouse_drag := false
var _drag_origin_y := 0.0
var _drag_origin_scroll := 0
var _restore_scroll := 0

func configure_fonts(normal: Font, title: Font) -> void:
	_font = normal
	_title_font = title

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO
	size = DESIGN
	if _font == null:
		var bundled: FontFile = load(UI + "font.otf")
		bundled.fallbacks = [load(UI + "font_symbols.ttf")]
		bundled.allow_system_fallback = false
		_font = bundled
	if _title_font == null:
		_title_font = _font
	_build_shell()
	hide()

func contains_logical_point(p: Vector2) -> bool:
	return visible and SIDEBAR_RECT.has_point(p)

func open_panel(rows: Array) -> void:
	if _list == null:
		return
	update_stock(rows)
	show()
	_scroll.set_deferred("scroll_vertical", _restore_scroll)

func close_panel() -> void:
	if not visible:
		return
	_restore_scroll = _scroll.scroll_vertical if _scroll != null else 0
	_mouse_drag = false
	hide()
	closed.emit()

func _place(parent: Node, node: Control, area: Rect2) -> void:
	parent.add_child(node)
	node.position = area.position
	node.size = area.size

func _label(parent: Node, id: String, caption: String, area: Rect2, px: int, color: Color = CREAM, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, title := false) -> Label:
	var l := Label.new()
	l.name = id
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = caption
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.add_theme_font_override("font", _title_font if title else _font)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	_place(parent, l, area)
	return l

func _build_shell() -> void:
	var shell := Control.new()
	shell.name = "PoolSideBar"
	shell.mouse_filter = Control.MOUSE_FILTER_STOP
	_place(self, shell, SIDEBAR_RECT)
	var skin := NinePatchRect.new()
	skin.texture = load(UI + "panel.svg") as Texture2D
	skin.patch_margin_left = 40
	skin.patch_margin_right = 40
	skin.patch_margin_top = 34
	skin.patch_margin_bottom = 34
	skin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(shell, skin, Rect2(Vector2.ZERO, SIDEBAR_RECT.size))
	_label(shell, "PoolTitle", "菜市场库存", Rect2(28, 15, 270, 44), 33, GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var close := TextureButton.new()
	close.name = "PoolClose"
	close.texture_normal = load(UI + "button_round.svg") as Texture2D
	close.ignore_texture_size = true
	close.stretch_mode = TextureButton.STRETCH_SCALE
	close.focus_mode = Control.FOCUS_NONE
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_place(shell, close, Rect2(365, 14, 51, 51))
	_label(close, "CloseCaption", "×", Rect2(0, 0, 51, 50), 33, CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	close.pressed.connect(close_panel)
	close.mouse_entered.connect(func() -> void: close.self_modulate = Color(1.16, 1.1, 1.0))
	close.mouse_exited.connect(func() -> void: close.self_modulate = Color.WHITE)
	_label(shell, "PoolColumnCaption", "剩余数量 / 总量", Rect2(28, 60, 373, 30), 21, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_scroll = ScrollContainer.new()
	_scroll.name = "PoolScroll"
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.clip_contents = true
	_scroll.focus_mode = Control.FOCUS_NONE
	_place(shell, _scroll, Rect2(26, 100, 388, 620))
	var bar := _scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 15
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#241a31")
	track.set_corner_radius_all(5)
	track.content_margin_left = 3.0
	track.content_margin_right = 3.0
	var thumb := StyleBoxFlat.new()
	thumb.bg_color = Color("#c99c5a")
	thumb.set_corner_radius_all(5)
	thumb.content_margin_left = 3.0
	thumb.content_margin_right = 3.0
	thumb.content_margin_top = 10.0
	thumb.content_margin_bottom = 10.0
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("grabber", thumb)
	bar.add_theme_stylebox_override("grabber_highlight", thumb)
	bar.add_theme_stylebox_override("grabber_pressed", thumb)
	_list = VBoxContainer.new()
	_list.name = "PoolRows"
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size.x = 361
	_list.add_theme_constant_override("separation", 3)
	_scroll.add_child(_list)
	_scroll.gui_input.connect(_scroll_input)

func _scroll_input(event: InputEvent) -> void:
	# Desktop left-button drag complements the native wheel, thumb drag and touch.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_drag = event.pressed
		if _mouse_drag:
			_drag_origin_y = event.position.y
			_drag_origin_scroll = _scroll.scroll_vertical
	elif event is InputEventMouseMotion and _mouse_drag:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_mouse_drag = false
		else:
			_scroll.scroll_vertical = _drag_origin_scroll + roundi(_drag_origin_y - event.position.y)

func _sort_rows(a: Dictionary, b: Dictionary) -> bool:
	if bool(a.get("banned", false)) != bool(b.get("banned", false)):
		return not bool(a.get("banned", false))
	if int(a.get("tier", 1)) != int(b.get("tier", 1)):
		return int(a.get("tier", 1)) < int(b.get("tier", 1))
	# The model provides canonical cuisine ordering; stable sort keys also make
	# refreshes independent of caller's array order.
	var cuisines := ["云都", "镜湖", "赤炉", "星野"]
	if str(a.get("cuisine", "")) != str(b.get("cuisine", "")):
		return cuisines.find(str(a.get("cuisine", ""))) < cuisines.find(str(b.get("cuisine", "")))
	return str(a.get("id", "")) < str(b.get("id", ""))

func update_stock(rows: Array) -> void:
	if _list == null:
		return
	var sorted_rows: Array[Dictionary] = []
	for raw in rows:
		if raw is Dictionary and not str(raw.get("id", "")).is_empty():
			sorted_rows.append(raw)
	sorted_rows.sort_custom(_sort_rows)
	var parts := PackedStringArray()
	for data: Dictionary in sorted_rows:
		parts.append("%s:%s:%s:%s:%s" % [data.id, data.name, data.tier, data.cuisine, data.banned])
	var structure := "|".join(parts)
	if structure != _signature or _rows.size() != sorted_rows.size():
		var previous := _scroll.scroll_vertical
		_rebuild(sorted_rows)
		_signature = structure
		_scroll.set_deferred("scroll_vertical", previous)
		if not visible:
			_restore_scroll = previous
	for data: Dictionary in sorted_rows:
		var id := str(data.id)
		if not _counts.has(id):
			continue
		var label: Label = _counts[id]
		var available := int(data.available)
		var banned := bool(data.banned)
		var caption := "禁用" if banned else "%d/%d" % [available, int(data.capacity)]
		if label.text != caption:
			label.text = caption
			label.add_theme_color_override("font_color", BANNED if banned else (EMPTY if available == 0 else GOLD))

func _rebuild(rows: Array[Dictionary]) -> void:
	for node: Node in _list.get_children():
		_list.remove_child(node)
		node.queue_free()
	_counts.clear()
	_rows.clear()
	var tier := -1
	var in_banned := false
	for data: Dictionary in rows:
		var banned := bool(data.banned)
		if banned and not in_banned:
			in_banned = true
			tier = -1
			_add_header("本局禁用 · " + str(data.cuisine), BANNED, true)
		var t := clampi(int(data.tier), 1, 5)
		if not banned and t != tier:
			tier = t
			_add_header(ROMANS[t] + " 阶", GOLD)
		_add_row(data)

func _add_header(caption: String, color: Color, large := false) -> void:
	var row := Control.new()
	row.name = "Section"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.custom_minimum_size.y = 42 if large else 36
	_list.add_child(row, true)
	_label(row, "SectionCaption", caption, Rect2(4, 2, 350, row.custom_minimum_size.y - 4), 23 if large else 24, color, HORIZONTAL_ALIGNMENT_LEFT, true)

func _dish_thumbnail(id: String) -> Texture2D:
	if _thumbs.has(id):
		return _thumbs[id]
	var path := "res://assets/dishes/%s.png" % id
	if not ResourceLoader.exists(path):
		path = UI + "placeholder_dish.svg"
	var tex := load(path) as Texture2D
	if tex != null and path.ends_with(".png"):
		var img: Image = tex.get_image()
		if img != null and not img.is_empty():
			var used: Rect2i = img.get_used_rect()
			if used.has_area():
				used = used.grow(6).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
				var atlas := AtlasTexture.new()
				atlas.atlas = tex
				atlas.region = Rect2(used)
				atlas.filter_clip = true
				tex = atlas
	_thumbs[id] = tex
	return tex

func _add_row(data: Dictionary) -> void:
	var id := str(data.id)
	var banned := bool(data.banned)
	var row := Control.new()
	row.name = "Dish_" + id
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.custom_minimum_size.y = 60
	row.set_meta("dish_id", id)
	_list.add_child(row)
	var icon := TextureRect.new()
	icon.name = "DishIcon"
	icon.texture = _dish_thumbnail(id)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = Color(0.72, 0.69, 0.74) if banned else Color.WHITE
	_place(row, icon, Rect2(1, 2, 71, 56))
	_label(row, "DishName", str(data.name), Rect2(81, 0, 190, 32), 22, BANNED if banned else CREAM)
	var meta: String = str(data.cuisine) + (" · " + ROMANS[clampi(int(data.tier), 1, 5)] + "阶" if banned else "")
	_label(row, "DishMeta", meta, Rect2(81, 33, 190, 24), 17, BANNED if banned else MUTED)
	var count: Label = _label(row, "StockCount", "", Rect2(272, 0, 88, 60), 25, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	_rows[id] = row
	_counts[id] = count
