extends Control
## ENC-01 standalone read-only encyclopedia. External sprite and UI textures only.
signal back_requested
const Catalog = preload("res://scripts/ui/encyclopedia_catalog.gd")
const CuisinePalette=preload("res://scripts/ui/cuisine_palette.gd")
const DESIGN := Vector2(1672,941)
const UI := "res://assets/ui/"
const BOARD := "res://assets/board/street.png"
const CREAM := Color("#fff0d2")
const GOLD := Color("#f5ce83")
const INK := Color("#362018")
const MUTED := Color("#cbbbcf")
const ROMANS := ["","I","II","III","IV","V"]

var category: String = "rules"
var cuisine_filter: String = ""
var tier_filter: int = 0
var selected_id: String = ""
var _filtered: Array[Dictionary] = []
var _font: Font
var _title_font: Font
var _textures: Dictionary = {}
var _art_textures: Dictionary = {}
var _click_nodes: Dictionary = {}
var _category_buttons: Dictionary = {}
var _entry_buttons: Dictionary = {}
var _filter_layer: Control
var _list_layer: Control
var _detail_layer: Control
var _list_scroll: ScrollContainer
var _search: LineEdit

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = _make_font(false)
	_title_font = _make_font(true)
	_texture(self,BOARD,Rect2(Vector2.ZERO,DESIGN),false)
	var dim := ColorRect.new()
	dim.color = Color(0.08,0.035,0.12,0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.size = DESIGN
	_top()
	_sidebar()
	_panel(self,Rect2(252,116,602,798))
	_panel(self,Rect2(870,116,778,798))
	_filter_layer = _control(self,Rect2(270,139,566,109))
	_list_layer = _control(self,Rect2(268,135,570,757))
	_detail_layer = _control(self,Rect2(886,130,746,764))
	_set_category("rules")

func _make_font(title: bool) -> Font:
	var bundled: FontFile = load(UI + ("font_title.otf" if title else "font.otf"))
	var symbols: Font = load(UI + "font_symbols.ttf")
	bundled.fallbacks = [symbols]
	bundled.allow_system_fallback = false
	return bundled

func _control(parent: Node, rect: Rect2) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	c.position = rect.position
	c.size = rect.size
	return c

func _clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _tex(path: String) -> Texture2D:
	if _textures.has(path):
		return _textures[path]
	if not path.is_empty() and ResourceLoader.exists(path):
		var tex: Texture2D = load(path) as Texture2D
		if tex != null:
			_textures[path] = tex
			return tex
	return null

func _texture(parent: Node,path: String,area: Rect2,keep: bool=true) -> TextureRect:
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if keep else TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.texture = _tex(path)
	parent.add_child(t)
	t.position = area.position
	t.size = area.size
	return t

func _texture_region(parent: Node,path: String,area: Rect2,region: Rect2) -> TextureRect:
	var t := _texture(parent,path,area,false)
	if t.texture != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = t.texture
		atlas.region = region
		atlas.filter_clip = true
		t.texture = atlas
	return t

func _art(parent: Node,entry: Dictionary,area: Rect2) -> TextureRect:
	var path: String = Catalog.resolve_art(entry)
	var t := _texture(parent,path,area)
	if _art_textures.has(path):
		t.texture = _art_textures[path]
		return t
	# Runtime crop from original transparency; source files unchanged.
	if path.ends_with(".png") and path!=BOARD and t.texture!=null:
		var img: Image = t.texture.get_image()
		if img!=null and not img.is_empty():
			var used: Rect2i = img.get_used_rect()
			if used.has_area():
				var margin: int = maxi(5,int(maxi(used.size.x,used.size.y)*0.05))
				used = used.grow(margin).intersection(Rect2i(Vector2i.ZERO,img.get_size()))
				var atlas := AtlasTexture.new()
				atlas.atlas = t.texture
				atlas.region = Rect2(used)
				atlas.filter_clip = true
				_art_textures[path] = atlas
				t.texture = atlas
	return t

func _panel(parent: Node,area: Rect2) -> NinePatchRect:
	var p := NinePatchRect.new()
	p.texture = _tex(UI+"panel.svg")
	p.patch_margin_left = 40
	p.patch_margin_right = 40
	p.patch_margin_top = 34
	p.patch_margin_bottom = 34
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	p.position = area.position
	p.size = area.size
	return p

func _label(parent: Node,caption: String,area: Rect2,px: int,tint: Color=CREAM,align: int=HORIZONTAL_ALIGNMENT_CENTER,title: bool=false) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = caption
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.add_theme_font_override("font",_title_font if title else _font)
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",tint)
	parent.add_child(l)
	l.position = area.position
	l.size = area.size
	return l

func _set_button_base(b: TextureButton,tint: Color) -> void:
	b.set_meta("base_tint",tint)
	b.self_modulate = tint

func _make_button(parent: Node,key: String,area: Rect2,caption: String="",px: int=24,round_btn: bool=false,skin: String="") -> TextureButton:
	var b := TextureButton.new()
	b.name = key
	var tex: Texture2D = _tex(skin if not skin.is_empty() else UI+("button_round.svg" if round_btn else "button_wide.svg"))
	b.texture_normal = tex
	b.texture_hover = tex
	b.texture_pressed = tex
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = area.size
	parent.add_child(b)
	b.position = area.position
	b.size = area.size
	_set_button_base(b,Color.WHITE)
	b.mouse_entered.connect(func() -> void: b.self_modulate=b.get_meta("base_tint",Color.WHITE)*Color(1.18,1.1,1.04))
	b.mouse_exited.connect(func() -> void: b.self_modulate=b.get_meta("base_tint",Color.WHITE))
	b.focus_entered.connect(func() -> void: b.self_modulate=b.get_meta("base_tint",Color.WHITE)*Color(1.14,1.1,1.03))
	b.focus_exited.connect(func() -> void: b.self_modulate=b.get_meta("base_tint",Color.WHITE))
	if not caption.is_empty():
		_label(b,caption,Rect2(4,4,area.size.x-8,area.size.y-8),px)
	_click_nodes[key] = b
	return b

func _top() -> void:
	var back := _make_button(self,"back",Rect2(22,22,78,76),"↩",35,true)
	back.pressed.connect(_back)
	var title := _label(self,"百科",Rect2(108,19,136,84),49,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	title.add_theme_color_override("font_outline_color",Color("#241729"))
	title.add_theme_constant_override("outline_size",5)
	_panel(self,Rect2(260,26,590,66))
	_search = LineEdit.new()
	_search.name="SearchField"
	_search.placeholder_text="搜索名称或关键词"
	_search.max_length=80
	_search.clear_button_enabled=false
	_search.add_theme_font_override("font",_font)
	_search.add_theme_font_size_override("font_size",24)
	_search.add_theme_color_override("font_color",CREAM)
	_search.add_theme_color_override("font_placeholder_color",MUTED)
	_search.add_theme_color_override("caret_color",GOLD)
	_search.add_theme_color_override("selection_color",Color("#6e4a6c"))
	for style: String in ["normal","focus","read_only"]:
		_search.add_theme_stylebox_override(style,StyleBoxEmpty.new())
	add_child(_search)
	_search.position=Vector2(280,34)
	_search.size=Vector2(497,50)
	_search.text_changed.connect(_on_search)
	_click_nodes["search"]=_search
	var clear := _make_button(self,"clear_search",Rect2(789,30,53,53),"×",30,true)
	clear.pressed.connect(_clear_search)
	_label(self,"Hungry Streets",Rect2(1112,22,515,74),37,GOLD,HORIZONTAL_ALIGNMENT_RIGHT,true)

func _sidebar() -> void:
	_panel(self,Rect2(19,116,217,798))
	var i: int = 0
	for c: Dictionary in Catalog.categories():
		var id: String = c.id
		var b := _make_button(self,"category_"+id,Rect2(31,146+i*101,193,76),str(c.name),27)
		b.pressed.connect(_set_category.bind(id))
		_category_buttons[id]=b
		i+=1

func _set_category(value: String) -> void:
	category=value
	cuisine_filter=""
	tier_filter=0
	selected_id=""
	_search.set_block_signals(true)
	_search.clear()
	_search.set_block_signals(false)
	for id: String in _category_buttons:
		_set_button_base(_category_buttons[id],Color(1.40,1.25,0.90) if id==category else Color(0.81,0.78,0.85))
	_rebuild_filters()
	_refresh_list(true)

func _on_search(_value: String) -> void:
	_refresh_list(true)

func _clear_search() -> void:
	_search.clear()
	_refresh_list(true)

func _filter_cuisine(value: String) -> void:
	cuisine_filter=value
	_rebuild_filters()
	_refresh_list(true)

func _filter_tier(value: int) -> void:
	tier_filter=value
	_rebuild_filters()
	_refresh_list(true)


func _rebuild_filters() -> void:
	_clear(_filter_layer)
	if category in ["dish","seasoning"]:
		var names := ["全部","云都","镜湖","赤炉","星野"] if category=="dish" else ["全部","通用","云都","镜湖","赤炉","星野"]
		var ids := ["all","yundu","jinghu","chilu","xingye"] if category=="dish" else ["all","generic","yundu","jinghu","chilu","xingye"]
		var stride:float=112.0 if category=="dish" else 94.0
		for i in range(names.size()):
			var value: String="" if i==0 else names[i]
			var b := _make_button(_filter_layer,"cuisine_"+ids[i],Rect2(i*stride,0,stride-5,43),names[i],19)
			_set_button_base(b,Color(1.4,1.25,0.9) if value==cuisine_filter else Color(0.83,0.81,0.86))
			b.pressed.connect(_filter_cuisine.bind(value))
	if category in ["dish","seasoning"]:
		var y: float=51.0
		for i in range(6):
			var key: String="tier_all" if i==0 else "tier_"+str(i)
			var b := _make_button(_filter_layer,key,Rect2(i*94,y,90,43),"全部" if i==0 else ROMANS[i],21)
			_set_button_base(b,Color(1.4,1.25,0.9) if i==tier_filter else Color(0.83,0.81,0.86))
			b.pressed.connect(_filter_tier.bind(i))

func _refresh_list(reset_scroll: bool) -> void:
	var previous: int=0
	if is_instance_valid(_list_scroll) and _list_scroll.is_inside_tree():
		previous=_list_scroll.scroll_vertical
	_clear(_list_layer)
	_entry_buttons.clear()
	_filtered=Catalog.get_filtered(category,_search.text,cuisine_filter,tier_filter)
	var ids: Array[String]=get_visible_ids()
	if not ids.has(selected_id):
		selected_id="" if ids.is_empty() else ids[0]
	var y: float=109.0 if category in ["dish","seasoning"] else 0.0
	_list_scroll=ScrollContainer.new()
	_list_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	_list_scroll.follow_focus=true
	_list_layer.add_child(_list_scroll)
	_list_scroll.position=Vector2(0,y)
	_list_scroll.size=Vector2(570,752-y)
	var grid := GridContainer.new()
	grid.columns=1 if category=="rules" else (3 if category in ["dish","seasoning"] else 2)
	grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",12)
	_list_scroll.add_child(grid)
	if _filtered.is_empty():
		var empty := _label(grid,"没有找到",Rect2(0,0,545,148),25,MUTED)
		empty.custom_minimum_size=Vector2(545,148)
	else:
		for entry: Dictionary in _filtered:
			_tile(grid,entry)
		if not reset_scroll:
			_list_scroll.set_deferred("scroll_vertical",previous)
	_refresh_detail()

func _tile(parent: GridContainer,entry: Dictionary) -> void:
	var kind: String=entry.category
	var dimension := Vector2(542,173) if kind=="rules" else (Vector2(177,242) if kind in ["dish","seasoning"] else Vector2(267,247))
	var id: String=entry.id
	var b := _make_button(parent,"entry_"+id,Rect2(Vector2.ZERO,dimension),"",23,false,UI+"panel.svg")
	if kind in ["dish","seasoning","rules"]:
		b.texture_normal=null
		b.texture_hover=null
		b.texture_pressed=null
	_entry_buttons[id]=b
	_set_button_base(b,Color(1.5,1.32,0.9) if id==selected_id else Color(0.82,0.79,0.85))
	b.pressed.connect(_select.bind(id))
	var inner := _control(b,Rect2(Vector2.ZERO,dimension))
	if kind in ["dish","seasoning","rules"]:
		inner.name="FlatEntry"
		inner.modulate=Color(1.20,1.15,1.0) if id==selected_id else Color.WHITE
		b.mouse_entered.connect(func()->void: inner.modulate=Color(1.20,1.15,1.0))
		b.mouse_exited.connect(func()->void: inner.modulate=Color(1.20,1.15,1.0) if id==selected_id else Color.WHITE)
	if kind=="rules":
		_label(inner,str(entry.name),Rect2(10,12,dimension.x-20,58),30,GOLD,HORIZONTAL_ALIGNMENT_LEFT,true)
		var hint:=_label(inner,str(entry.summary),Rect2(10,73,dimension.x-20,85),23,CREAM,HORIZONTAL_ALIGNMENT_LEFT)
		hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	elif kind in ["dish","seasoning"]:
		_art(inner,entry,Rect2(18,9,dimension.x-36,154))
		var accent:Color=CuisinePalette.accent(str(entry.get("cuisine",""))) if kind=="dish" else GOLD
		_label(inner,ROMANS[clampi(int(entry.tier),1,5)],Rect2(5,3,42,34),22,accent,HORIZONTAL_ALIGNMENT_CENTER,true)
		_label(inner,str(entry.name),Rect2(2,160,dimension.x-4,41),23,accent,HORIZONTAL_ALIGNMENT_CENTER,true)
		if kind=="dish":
			_label(inner,(str(entry.get("cuisine",""))+(" · 【甜品】" if entry.get("dessert",false) else "")),Rect2(5,201,dimension.x-10,30),17,CREAM,HORIZONTAL_ALIGNMENT_CENTER,true)

	else:
		_art(inner,entry,Rect2(14,12,dimension.x-28,151))
		if kind=="talent" and entry.has("exclusive_chef"):
			_label(inner,str(entry.name),Rect2(8,156,dimension.x-16,35),25,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
			_label(inner,str(entry.exclusive_chef)+" · 6级专属",Rect2(8,191,dimension.x-16,28),18,CREAM)
		else:
			_label(inner,str(entry.name),Rect2(8,166,dimension.x-16,39),25,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)

func _card(parent: Node,entry: Dictionary,rect: Rect2) -> void:
	var c:=_control(parent,rect)
	c.clip_contents=true
	var w:=rect.size.x
	var h:=rect.size.y
	var dish:bool=entry.category=="dish"
	var path:="res://assets/cards/dish_shell.png" if dish else "res://assets/cards/seasoning_shell.png"
	if ResourceLoader.exists(path):
		var shell:=_texture(c,path,Rect2(Vector2.ZERO,rect.size),false)
		CuisinePalette.apply_shell(shell,entry)
		_label(c,ROMANS[clampi(int(entry.tier),1,5)],Rect2(w*(0.083 if dish else 0.0584),h*(0.031 if dish else 0.0247),w*(0.18 if dish else 0.165),h*(0.12 if dish else 0.105)),int(w*0.132),GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	else:
		var fallback_shell:=_texture_region(c,"res://assets/cards/dish_frame.png" if dish else "res://assets/cards/seasoning_frame.png",Rect2(Vector2.ZERO,rect.size),Rect2(9,25,522,763) if dish else Rect2(15,27,513,761))
		CuisinePalette.apply_shell(fallback_shell,entry)
		var badge:=Rect2(w*0.012,h*0.006,w*0.26,h*0.17)
		_texture(c,UI+("tier_blue.svg" if dish else "tier_red.svg"),badge,false)
		_label(c,ROMANS[clampi(int(entry.tier),1,5)],badge,int(w*0.135),GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	_art(c,entry,Rect2(w*0.08,h*0.12,w*0.84,h*0.58))
	_label(c,str(entry.name),Rect2(w*0.045,h*0.69,w*0.91,h*0.13),maxi(18,int(w*0.125)),INK,HORIZONTAL_ALIGNMENT_CENTER,true)
	if dish:
		_label(c,(str(entry.get("cuisine",""))+(" · 【甜品】" if entry.get("dessert",false) else "")),Rect2(w*0.065,h*0.83,w*0.87,h*0.095),maxi(16,int(w*0.085)),INK,HORIZONTAL_ALIGNMENT_CENTER,true)

func _select(id: String) -> void:
	if not get_visible_ids().has(id):
		return
	selected_id=id
	for entry_id: String in _entry_buttons:
		_set_button_base(_entry_buttons[entry_id],Color(1.5,1.32,0.9) if entry_id==id else Color(0.82,0.79,0.85))
	_refresh_detail()

func _wrap(caption: String,width: float,size_px: int) -> String:
	var lines: Array[String]=[]
	var line: String=""
	for i in range(caption.length()):
		var ch: String=caption.substr(i,1)
		if ch=="\n":
			lines.append(line)
			line=""
		elif not line.is_empty() and _font.get_string_size(line+ch,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px).x>width:
			lines.append(line)
			line=ch
		else:
			line+=ch
	lines.append(line)
	return "\n".join(lines)

func _body(parent: VBoxContainer,caption: String,size_px: int=21,tint: Color=CREAM,centered: bool=false) -> void:
	if caption.is_empty():
		return
	var l := Label.new()
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	l.text=_wrap(caption,665,size_px)
	l.autowrap_mode=TextServer.AUTOWRAP_OFF
	l.clip_text=true
	l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment=VERTICAL_ALIGNMENT_TOP
	l.add_theme_font_override("font",_font)
	l.add_theme_font_size_override("font_size",size_px)
	l.add_theme_color_override("font_color",tint)
	l.custom_minimum_size=Vector2(680,ceilf(_font.get_height(size_px)*l.text.get_slice_count("\n"))+10.0)
	l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(l)

func _section(parent: VBoxContainer,title: String,content: String) -> void:
	_body(parent,title,20,GOLD)
	_body(parent,content,23,CREAM)

func _refresh_detail() -> void:
	_clear(_detail_layer)
	var entry: Dictionary=get_selected_entry()
	if entry.is_empty():
		_label(_detail_layer,"请选择一项",Rect2(10,240,725,110),33,MUTED)
		return
	_label(_detail_layer,str(entry.name),Rect2(12,4,719,58),36,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	_detail_layer.add_child(sc)
	sc.position=Vector2(29,69)
	sc.size=Vector2(700,686)
	var box := VBoxContainer.new()
	box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation",8)
	sc.add_child(box)
	var kind: String=entry.category
	var hero_height: float=0.0 if kind=="rules" else (326.0 if kind in ["dish","seasoning"] else 315.0)
	var hero := Control.new()
	hero.mouse_filter=Control.MOUSE_FILTER_IGNORE
	hero.custom_minimum_size=Vector2(680,hero_height)
	hero.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	box.add_child(hero)
	if kind in ["dish","seasoning"]:
		_card(hero,entry,Rect2(228,6,216,312))
	elif kind=="rules":
		pass
	else:
		_art(hero,entry,Rect2(116,4,440,hero_height-8))
	match kind:
		"rules":
			_body(box,str(entry.summary),23,CREAM)
			for paragraph: String in entry.details:
				_body(box,paragraph,22,CREAM)
		"chef":
			_section(box,"物种",str(entry.species))
			_section_rich(box,str(entry.get("skill_name","厨师被动")),str(entry.get("effect_bbcode",entry.get("effect",""))))
			var exclusive:Dictionary=entry.get("exclusive_talent",{})
			if not exclusive.is_empty():_section_rich(box,"6级专属 · "+str(exclusive.name),str(exclusive.get("effect_bbcode",exclusive.get("effect",""))))
		"guest":
			_section(box,"喜好与忌口",str(entry.preference))
			_section(box,"每回合最多吃","%s 份" % int(entry.max_consumptions))
		"dish":
			_body(box,"%s阶 · %s菜系" % [ROMANS[int(entry.tier)],entry.cuisine],23,GOLD)
			if bool(entry.get("dessert",false)):
				_section_rich(box,"","[b]【甜品】[/b]")
			_body(box,"等级 1　　吸引力 %s　　份量 1" % int(entry.base_attraction),23,CREAM)
			_body(box,Catalog.portion_growth_text(),21,CREAM)
			_section_rich(box,"卡牌效果",str(entry.get("effect_bbcode",entry.effect)))
			if entry.has("awakened_effect"):
				_section_rich(box,"觉醒后",str(entry.get("awakened_effect_bbcode",entry.awakened_effect)))
			_section_rich(box,"技能",str(entry.get("skill_bbcode",entry.skill)))
		"seasoning":
			_body(box,"%s阶" % ROMANS[int(entry.tier)],23,GOLD)
			_section_rich(box,"效果",str(entry.get("effect_bbcode",entry.effect)))
		"talent":
			if entry.has("exclusive_chef"):_body(box,str(entry.exclusive_chef)+" · 6级专属",22,GOLD)
			_section_rich(box,"效果",str(entry.get("effect_bbcode",entry.effect)))
		"equipment":
			_section_rich(box,"效果",str(entry.get("effect_bbcode",entry.effect)))

## Read-only locators for actual UI input replay.
func get_category() -> String:
	return category

func get_selected_entry() -> Dictionary:
	return Catalog.get_entry(category,selected_id)

func get_visible_ids() -> Array[String]:
	var ids: Array[String]=[]
	for e: Dictionary in _filtered:
		ids.append(str(e.id))
	return ids

func get_click_rect(id: String) -> Rect2:
	var node: Control=_click_nodes.get(id) as Control
	if not is_instance_valid(node) or not node.is_inside_tree():
		return Rect2()
	var t: Transform2D=node.get_global_transform_with_canvas()
	var start: Vector2=t*Vector2.ZERO
	return Rect2(start,(t*node.size)-start)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		_back()
		get_viewport().set_input_as_handled()

func _back() -> void:
	if not get_signal_connection_list("back_requested").is_empty():
		back_requested.emit()
	else:
		get_tree().call_deferred("change_scene_to_file","res://scenes/main.tscn")

func _section_rich(parent:VBoxContainer,title:String,content:String)->void:
	_body(parent,title,20,GOLD)
	var r:=RichTextLabel.new()
	r.bbcode_enabled=true
	r.fit_content=true
	r.scroll_active=false
	r.mouse_filter=Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_override("normal_font",_font)
	var bold:=FontVariation.new()
	bold.base_font=_font
	bold.variation_embolden=1.0
	r.add_theme_font_override("bold_font",bold)
	r.add_theme_font_size_override("normal_font_size",23)
	r.add_theme_font_size_override("bold_font_size",23)
	r.add_theme_color_override("default_color",CREAM)
	r.custom_minimum_size=Vector2(680,30)
	r.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	r.text=content
	parent.add_child(r)
