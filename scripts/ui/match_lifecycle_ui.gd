extends Control
## Isolated native UI for selection/loading/final rankings. No model writes, no procedural art.
signal choose_chef(chef_id:String)
signal confirm_chef
signal return_to_menu

const DESIGN:=Vector2(1672,941)
const UI:="res://assets/ui/"
const BOARD:="res://assets/board/street.png"
const Catalog=preload("res://scripts/gameplay/production_catalog.gd")
const ChefPortrait=preload("res://scripts/ui/chef_portrait.gd")
const CHEFS:={
	"human_female":{"name":"花铃","file":"Chef_Human_Female"},
	"human_male":{"name":"麦舟","file":"Chef_Human_Male"},
	"fox":{"name":"叶巡","file":"Chef_Fox"},
	"mushroom":{"name":"菌翁","file":"Chef_Mushroom"},
	"stone":{"name":"石砧","file":"Chef_Stone"},
	"plant":{"name":"藤若","file":"Chef_Plant"},
	"tide":{"name":"潮吟","file":"Chef_Tide"},
	"ember":{"name":"炭团","file":"Chef_Ember"}
}
const ART:="res://assets/chefs/"
const CREAM:=Color("#f6e8d2")
const GOLD:=Color("#efc67e")
const MUTED:=Color("#d9c9df")

var _mode:String=""
var _font:Font
var _title_font:Font
var _texture_cache:Dictionary={}
var _buttons:Dictionary={}
var _seat_views:Array=[]
var _candidate_buttons:Dictionary={}
var _confirm_button:TextureButton
var _seconds_label:Label
var _ban_label:Label
var _skill_label:RichTextLabel
var _exclusive_label:RichTextLabel
var _selected_chef:String=""

func _ready()->void:
	size=DESIGN
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	_ensure_fonts()
	hide()

func _ensure_fonts()->void:
	if _font!=null: return
	var body: FontFile=load(UI+"font.otf")
	var title: FontFile=load(UI+"font_title.otf")
	var symbols: Font=load(UI+"font_symbols.ttf")
	body.fallbacks=[symbols]
	title.fallbacks=[symbols]
	body.allow_system_fallback=false
	title.allow_system_fallback=false
	_font=body
	_title_font=title

func _tex(path:String)->Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	var texture:Texture2D=null
	if ResourceLoader.exists(path):
		texture=load(path) as Texture2D
	# Pre-import development fallback is still the same independent art file.
	if texture==null and FileAccess.file_exists(path):
		var img:=Image.new()
		if img.load(path)==OK:
			texture=ImageTexture.create_from_image(img)
	if texture!=null:
		_texture_cache[path]=texture
	return texture

func _chef_texture(id:String,portrait:bool=false)->Texture2D:
	var descriptor:Dictionary=CHEFS.get(id,CHEFS["human_female"])
	var texture:=_tex(ART+String(descriptor["file"])+("_portrait" if portrait else "")+".png")
	if texture==null and portrait:texture=_tex(ART+String(descriptor["file"])+".png")
	if texture==null:texture=_tex(UI+"placeholder_talent.svg")
	return ChefPortrait.tight_texture(texture) if portrait else texture

func _place_control(node:Control,area:Rect2)->void:
	node.position=area.position
	node.size=area.size

func _texture(parent:Node,path:String,area:Rect2,keep_aspect:bool=false)->TextureRect:
	var image:=TextureRect.new()
	image.texture=_tex(path)
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED if keep_aspect else TextureRect.STRETCH_SCALE
	image.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	_place_control(image,area)
	return image

func _label(parent:Node,text:String,area:Rect2,pixels:int=26,tint:Color=CREAM,align:int=HORIZONTAL_ALIGNMENT_CENTER,title:bool=false)->Label:
	var node:=Label.new()
	node.mouse_filter=Control.MOUSE_FILTER_IGNORE
	node.text=text
	node.horizontal_alignment=align
	node.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	node.clip_text=true
	node.add_theme_font_override("font",_title_font if title else _font)
	node.add_theme_font_size_override("font_size",pixels)
	node.add_theme_color_override("font_color",tint)
	node.add_theme_color_override("font_outline_color",Color("#24172b"))
	node.add_theme_constant_override("outline_size",4 if title else 2)
	parent.add_child(node)
	_place_control(node,area)
	return node

func _button(parent:Node,id:String,area:Rect2,caption:String="",pixels:int=28,skin:String="button_wide.svg")->TextureButton:
	var button:=TextureButton.new()
	button.name=id
	button.texture_normal=_tex(UI+skin)
	button.texture_pressed=button.texture_normal
	button.ignore_texture_size=true
	button.stretch_mode=TextureButton.STRETCH_SCALE
	button.mouse_filter=Control.MOUSE_FILTER_STOP
	button.focus_mode=Control.FOCUS_ALL
	button.custom_minimum_size=area.size
	button.set_meta("base_tint",Color.WHITE)
	parent.add_child(button)
	_place_control(button,area)
	button.mouse_entered.connect(func(): 
		if not button.disabled:
			button.self_modulate=button.get_meta("base_tint",Color.WHITE)*Color(1.13,1.07,1.02))
	button.mouse_exited.connect(func():button.self_modulate=button.get_meta("base_tint",Color.WHITE))
	if caption!="":
		_label(button,caption,Rect2(Vector2.ZERO,area.size),pixels,GOLD)
	_buttons[id]=button
	return button

func _button_tint(button:TextureButton,tint:Color)->void:
	button.set_meta("base_tint",tint)
	button.self_modulate=tint

func _clear()->void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_buttons.clear()
	_seat_views.clear()
	_candidate_buttons.clear()
	_confirm_button=null
	_seconds_label=null
	_ban_label=null
	_skill_label=null
	_exclusive_label=null

func _activate(mode:String)->bool:
	_ensure_fonts()
	size=DESIGN
	show()
	if _mode==mode and get_child_count()>0:
		return false
	_clear()
	_mode=mode
	var background_path:String=UI+"lobby_background.png"
	if _tex(background_path)==null: background_path=BOARD
	_texture(self,background_path,Rect2(Vector2.ZERO,DESIGN))
	# Readability overlay only; scene/seat/badge art comes from real assets.
	var dim:=ColorRect.new()
	dim.color=Color(0.08,0.035,0.11,0.36)
	dim.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_place_control(dim,Rect2(Vector2.ZERO,DESIGN))
	return true

func _header(title:String)->void:
	_texture(self,UI+"panel.svg",Rect2(526,27,620,77))
	_label(self,title,Rect2(540,29,592,70),44,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)

func _seat(parent:Node,area:Rect2,index:int)->Dictionary:
	var c:=Control.new()
	c.name="Seat_%s"%index
	c.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	_place_control(c,area)
	var frame:=_texture(c,UI+"seat_frame.svg",Rect2(Vector2.ZERO,area.size))
	var compact:bool=area.size.y<300.0
	var name_rect:=Rect2(area.size.x*0.44,20,area.size.x*0.52,53) if compact else Rect2(14,13,area.size.x-28,49)
	var art_rect:=Rect2(15,15,area.size.x*0.43,area.size.y-30) if compact else Rect2(25,74,area.size.x-50,area.size.y-150)
	var chef_rect:=Rect2(area.size.x*0.44,area.size.y*0.56,area.size.x*0.52,47) if compact else Rect2(18,area.size.y-66,area.size.x-36,49)
	var name_label:=_label(c,"",name_rect,26 if compact else 29,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	var art:=_texture(c,ART+"Chef_Human_Female.png",art_rect,true)
	var chef_label:=_label(c,"",chef_rect,24 if compact else 26,CREAM)
	var confirmed:=_label(c,"✓",Rect2(area.size.x-44,4,34,36) if compact else Rect2(area.size.x-61,12,48,48),25 if compact else 34,GOLD)
	confirmed.hide()
	return {"frame":frame,"name":name_label,"art":art,"chef":chef_label,"confirmed":confirmed}

func _update_seat(view:Dictionary,player:Dictionary,loading:bool=false)->void:
	var id:String=String(player.get("chef_id",""))
	var exists:bool=CHEFS.has(id)
	var selected:bool=!loading and int(player.get("seat",-1))==0 and exists
	view["frame"].texture=_tex(UI+("seat_frame_selected.svg" if selected else "seat_frame.svg"))
	view["name"].text=String(player.get("name",player.get("id","")))
	view["art"].texture=_chef_texture(id)
	view["art"].modulate=Color.WHITE if exists else Color(0.17,0.12,0.22,0.29)
	view["chef"].text=String(player.get("chef_name",CHEFS[id]["name"] if exists else "—")) if exists else "—"
	view["confirmed"].visible=not loading and bool(player.get("chef_confirmed",false))

## 2/4 seats retain spacious character cards; 6/8 use two balanced rows.
func _build_seats(count:int,loading:bool)->void:
	if count<=4:
		var width:=340.0
		var pitch:=366.0
		var start:=DESIGN.x*0.5-(width+float(count-1)*pitch)*0.5
		for i in range(count):
			_seat_views.append(_seat(self,Rect2(start+i*pitch,238 if loading else 135,width,455 if loading else 382),i))
	else:
		var cols:int=floori(float(count)/2.0)
		var width:=340.0
		var pitch:=366.0
		var start:=DESIGN.x*0.5-(width+float(cols-1)*pitch)*0.5
		var height:=228.0 if loading else 184.0
		var first_y:=228.0 if loading else 126.0
		for i in range(count):
			var area:=Rect2(start+(i%cols)*pitch,first_y+floori(float(i)/cols)*(height+12),width,height)
			_seat_views.append(_seat(self,area,i))

func _build_selection(count:int)->void:
	_header("选择厨师")
	var back:=_button(self,"back",Rect2(24,26,82,74),"↩",35,"button_round.svg")
	back.pressed.connect(func():return_to_menu.emit())
	_texture(self,UI+"panel.svg",Rect2(128,30,302,59))
	_ban_label=_label(self,"",Rect2(143,31,272,57),23,MUTED)
	_texture(self,UI+"panel.svg",Rect2(1390,30,230,68))
	_seconds_label=_label(self,"30s",Rect2(1400,31,210,64),38,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
	_build_seats(count,false)
	_skill_label=_skill_text(Rect2(126,526,700,152),"ChefPassivePreview")
	_exclusive_label=_skill_text(Rect2(846,526,700,152),"ChefExclusivePreview")
	_show_skill("")
	var i:int=0
	for id in CHEFS:
		var key:String="chef_"+String(id)
		var area:=Rect2(89+i*188,685,176,166)
		var button:=_button(self,key,area,"",24,"seat_frame.svg")
		var portrait:=_texture(button,ART+String(CHEFS[id]["file"])+"_portrait.png",Rect2(31,7,114,115),true)
		portrait.texture=_chef_texture(String(id),true)
		_label(button,String(CHEFS[id]["name"]),Rect2(6,119,164,40),22,CREAM)
		button.pressed.connect(_emit_chef.bind(String(id)))
		button.mouse_entered.connect(_show_skill.bind(String(id)))
		button.mouse_exited.connect(func():_show_skill(_selected_chef))
		_candidate_buttons[id]=button
		i+=1
	_confirm_button=_button(self,"confirm_chef",Rect2(1390,857,232,76),"确认",33)
	_confirm_button.pressed.connect(func():confirm_chef.emit())

func _skill_text(area:Rect2,node_name:String)->RichTextLabel:
	var label:=RichTextLabel.new()
	label.name=node_name
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.bbcode_enabled=true
	label.scroll_active=false
	label.add_theme_font_override("normal_font",_font)
	var bold:=FontVariation.new()
	bold.base_font=_font
	bold.variation_embolden=1.0
	label.add_theme_font_override("bold_font",bold)
	label.add_theme_font_size_override("normal_font_size",22)
	label.add_theme_font_size_override("bold_font_size",22)
	label.add_theme_color_override("default_color",CREAM)
	label.add_theme_color_override("font_outline_color",Color("#251529"))
	label.add_theme_constant_override("outline_size",4)
	add_child(label)
	_place_control(label,area)
	return label

func _emit_chef(id:String)->void:
	choose_chef.emit(id)

func show_selection(model)->void:
	if _activate("selection"):
		_build_selection(model.player_count)
	var own:Dictionary=model.get_player_public(0,0)
	for i in range(_seat_views.size()):
		_update_seat(_seat_views[i],model.get_player_public(i,0))
	_ban_label.text="本局禁用：%s菜系"%String(model.banned_cuisine)
	set_selection_seconds(float(model.selection_seconds_left))
	var selected:String=String(own.get("chef_id",""))
	_selected_chef=selected
	_show_skill(selected)
	var locked:bool=bool(own.get("chef_confirmed",false))
	for id in _candidate_buttons:
		var b:TextureButton=_candidate_buttons[id]
		b.texture_normal=_tex(UI+("seat_frame_selected.svg" if id==selected else "seat_frame.svg"))
		b.texture_pressed=b.texture_normal
		b.disabled=locked
		_button_tint(b,Color.WHITE if not locked or id==selected else Color(0.64,0.64,0.68))
	_confirm_button.disabled=locked or selected==""
	_button_tint(_confirm_button,Color.WHITE if not _confirm_button.disabled else Color(0.56,0.54,0.6))

func set_selection_seconds(seconds:float)->void:
	if is_instance_valid(_seconds_label):
		_seconds_label.text="%02ds"%maxi(0,ceili(seconds))

func show_loading(model)->void:
	if _activate("loading"):
		_header("赛场准备中")
		_label(self,"Hungry Streets",Rect2(522,117,628,85),44,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
		_build_seats(model.player_count,true)
	for i in range(_seat_views.size()):
		_update_seat(_seat_views[i],model.get_player_public(i,0),true)

func show_ranking(model)->void:
	# Rebuild on each completed match; rank payload is not fabricated.
	_mode=""
	_activate("ranking")
	_header("最终排名")
	var ranks:Array=model.rankings.duplicate(true)
	ranks.sort_custom(func(a:Dictionary,b:Dictionary):return int(a.get("rank",99))<int(b.get("rank",99)))
	var compact:bool=ranks.size()>4
	var rows:int=floori(float(ranks.size())/2.0) if compact else ranks.size()
	for i in range(ranks.size()):
		var row:Dictionary=ranks[i]
		var rank:int=int(row.get("rank",0))
		var column:int=floori(float(i)/rows) if compact else 0
		var row_index:int=i%rows
		var width:float=710.0 if compact else 964.0
		var x:float=109.0+float(column)*744.0 if compact else 354.0
		var y:float=146.0+float(4-rows)*75.5+float(row_index)*151.0
		var seat:=Control.new()
		seat.name="Rank_%s"%rank
		seat.mouse_filter=Control.MOUSE_FILTER_IGNORE
		add_child(seat)
		_place_control(seat,Rect2(x,y,width,137))
		var panel:=_texture(seat,UI+"panel.svg",Rect2(0,0,width,137))
		panel.modulate=Color(1.22,1.12,0.86) if rank==1 else (Color.WHITE if int(row.get("seat",-1))==0 else Color(0.90,0.86,0.93))
		_texture(seat,UI+("rank_badge_champion.svg" if rank==1 else "rank_badge.svg"),Rect2(23,21,94,94),true)
		_label(seat,str(rank) if rank>0 else "—",Rect2(39,37,62,62),42,GOLD,HORIZONTAL_ALIGNMENT_CENTER,true)
		var portrait:=TextureRect.new()
		portrait.texture=_chef_texture(String(row.get("chef_id","")),true)
		portrait.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter=Control.MOUSE_FILTER_IGNORE
		seat.add_child(portrait)
		_place_control(portrait,Rect2(142,12,114,114))
		var text_width:float=width-276-(160 if compact else 252)
		_label(seat,String(row.get("name","")),Rect2(276,16,text_width,58),30 if compact else 34,GOLD if rank==1 else CREAM,HORIZONTAL_ALIGNMENT_LEFT,true)
		_label(seat,String(row.get("chef_name","")),Rect2(278,76,text_width-2,42),24,MUTED,HORIZONTAL_ALIGNMENT_LEFT)
		_label(seat,"♥ %d"%maxi(0,int(row.get("hp",0))),Rect2(width-(160 if compact else 248),29,146 if compact else 218,77),29 if compact else 32,GOLD if rank==1 else MUTED)
	var back:=_button(self,"rank_back",Rect2(672,802,328,85),"返回大厅",32)
	back.pressed.connect(func():return_to_menu.emit())

func hide_all()->void:
	hide()

func get_click_rect(id:String)->Rect2:
	if not visible or not _buttons.has(id):
		return Rect2()
	var b:TextureButton=_buttons[id]
	if not is_instance_valid(b) or not b.is_visible_in_tree():
		return Rect2()
	var transform:Transform2D=b.get_global_transform_with_canvas()
	return Rect2(transform*Vector2.ZERO,(transform*b.size)-(transform*Vector2.ZERO))


func _show_skill(id:String)->void:
	if not is_instance_valid(_skill_label):return
	if not Catalog.CHEF_RULES.has(id):
		_skill_label.text="[center]选择厨师，查看专属被动[/center]"
		if is_instance_valid(_exclusive_label):_exclusive_label.text=""
		return
	var info:Dictionary=Catalog.CHEF_RULES[id]
	_skill_label.text="[color=#efd38b][b]%s · %s[/b][/color]\n%s"%[info.name,info.skill_name,info.effect_bbcode]
	var talent_name:String=str(Catalog.EXCLUSIVE_TALENTS.get(id,""))
	var exclusive:Dictionary=Catalog.TALENT_RULES.get(talent_name,{})
	if is_instance_valid(_exclusive_label):
		_exclusive_label.add_theme_color_override("default_color",Color("#e5d7f5"))
		_exclusive_label.text="[color=#ebc7ff][b]6级专属 · %s[/b][/color]\n%s"%[talent_name,exclusive.get("effect_bbcode",exclusive.get("effect",""))] if not exclusive.is_empty() else ""
