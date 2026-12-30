extends Node
## Sprite-only, non-interactive presentation helper. State is supplied by the model/UI.
## The spirit sprites are direct children of the visible dish/guest CanvasItem so that
## show_behind_parent gives genuine silhouette occlusion, not a fixed offset sticker.
const ROOT:="res://assets/spirits/"
const SPIRIT_DISPLAY_SCALE:float=1.4
const KIND_ART:={"dessert":"sweet","acid":"acid","plain":"clear","recommend":"recommend"}
const PHASE:={"dessert":0.0,"acid":TAU/3.0,"plain":TAU*2.0/3.0,"recommend":TAU*0.25}
const KEYWORD_ART:={"relay":"jielixiangcao","front_road":"qianluxiang","slow_restock":"huanhuohuiguoxiang","restock":"zaibeicanxiang","zhuixiangzi":"zhuixiangzi","nuanguolu":"nuanguolu","cuixiangjing":"cuixiangjing","shunchaoxiang":"shunchaoxiang","tianxiangnianglu":"tianxiangnianglu","suanqingjiaoxiang":"suanqingjiaoxiang","houxixingzi":"houxixingzi","liuxiangfeng":"liuxiangfeng","chenniang":"chenniang"}
static var _textures:Dictionary={}
var _anchor:CanvasItem
var _spirits:Dictionary={}
var _state:Dictionary={}
var _mode:="guest"
var _height:float=96.0
var _identity:float=0.0
var _origin:Vector2=Vector2.ZERO
var _radius:Vector2=Vector2.ONE
var _display_size:float=25.0

static func texture_for(kind:String)->Texture2D:
	var path:String=ROOT+"spirit_"+str(KIND_ART.get(kind,""))+"_atlas.png"
	return texture_path(path) if KIND_ART.has(kind) else null

static func texture_path(path:String)->Texture2D:
	if _textures.has(path):return _textures[path]
	if not ResourceLoader.exists(path):return null
	var tex:Texture2D=load(path) as Texture2D
	if tex!=null:_textures[path]=tex
	return tex

static func make_spirit(kind:String)->Sprite2D:
	var tex:=texture_for(kind)
	if tex==null:return null
	var sprite:=Sprite2D.new()
	sprite.texture=tex
	sprite.region_enabled=true
	sprite.region_filter_clip_enabled=true
	var frame_size:float=tex.get_height()
	sprite.region_rect=Rect2(0,0,frame_size,frame_size)
	sprite.set_meta("spirit_kind",kind)
	return sprite

static func set_atlas_frame(sprite:Sprite2D,seconds:float,phase:float=0.0)->void:
	if not is_instance_valid(sprite) or sprite.texture==null:return
	var h:float=sprite.texture.get_height()
	var frame_count:int=maxi(1,roundi(float(sprite.texture.get_width())/h))
	var frame:int=posmod(floori(seconds*7.0+phase*2.0),frame_count)
	sprite.region_rect=Rect2(frame*h,0,h,h)

static func _overlay(art:TextureRect,path:String,rect:Rect2,tag:String,opacity:float=1.0)->TextureRect:
	var tex:=texture_path(path)
	if tex==null:return null
	var image:=TextureRect.new()
	image.name=tag
	image.texture=tex
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter=Control.MOUSE_FILTER_IGNORE
	art.add_child(image)
	image.position=rect.position
	image.size=rect.size
	image.modulate.a=opacity
	return image

static func decorate_dish(art:TextureRect,card:Dictionary)->Node:
	if not is_instance_valid(art) or card.is_empty() or str(card.get("kind","dish"))!="dish":return null
	var w:float=art.size.x
	var h:float=art.size.y
	var controller:=new()
	controller.name="DishSpirits"
	art.add_child(controller)
	controller._anchor=art
	controller._mode="dish"
	controller._identity=float(int(card.get("uid",card.get("dish_key",0)))%113)*0.21
	controller._origin=Vector2(w*0.50,h*0.54)
	controller._radius=Vector2(w*0.43,h*0.23)
	controller._display_size=clampf(w*0.27,20.0,30.0)*SPIRIT_DISPLAY_SCALE
	# Innate spirits are shown on their actual skill release, never impersonating a live seasoning.
	var states:Dictionary={}
	if bool(card.get("acid",false)):
		# These are physically separate original PNGs on the actual dish art.
		_overlay(art,ROOT+"lime_glaze.png",Rect2(w*0.27,h*0.37,w*0.47,h*0.23),"SeasoningAcidGlaze",0.67)
		_overlay(art,ROOT+"lime_garnish.png",Rect2(w*0.62,h*0.26,w*0.29,h*0.28),"SeasoningAcidGarnish")
		states["acid"]=1
	controller.set_states(states)
	var count:int=0
	var icon_size:float=clampf(w*0.22,16.0,24.0)
	var columns:int=maxi(2,floori(w/icon_size))
	for key in KEYWORD_ART:
		if not bool(card.get(key,false)):continue
		var p:String=ROOT+"keyword_"+str(key)+".png"
		if not ResourceLoader.exists(p):p="res://assets/dishes/"+str(KEYWORD_ART[key])+".png"
		if not ResourceLoader.exists(p):p="res://assets/ui/placeholder_seasoning.svg"
		var i:=_overlay(art,p,Rect2(-4+float(count%columns)*icon_size,-8+float(floori(float(count)/columns))*icon_size,icon_size,icon_size),"Keyword_"+str(key))
		if i!=null:count+=1
	controller._update_orbits(Time.get_ticks_msec()*0.001)
	return controller

static func mount_guest(sprite:AnimatedSprite2D,body_height:float,guest_id:int)->Node:
	var controller:=new()
	controller.name="Spirits"
	sprite.add_child(controller)
	controller._anchor=sprite
	controller._height=body_height
	controller._identity=float(guest_id%97)*0.37
	controller._mode="guest"
	controller._display_size=clampf(body_height*0.36,31.0,43.0)*SPIRIT_DISPLAY_SCALE
	return controller

func set_states(states:Dictionary)->void:
	_state=states.duplicate(true)
	for key in _spirits.keys():
		if not _state.has(key) or int(_state[key])<=0:
			var old:Sprite2D=_spirits[key]
			if is_instance_valid(old):old.queue_free()
			_spirits.erase(key)
	for key in _state:
		if int(_state[key])<=0 or not KIND_ART.has(key) or _spirits.has(key):continue
		var spirit:=make_spirit(str(key))
		if spirit==null:continue
		spirit.name="Orbit_"+str(key)
		_anchor.add_child(spirit)
		_spirits[key]=spirit
	_update_orbits(Time.get_ticks_msec()*0.001)

func get_state()->Dictionary:
	var out:Dictionary={}
	for key in _spirits:
		var sp:Sprite2D=_spirits[key]
		if is_instance_valid(sp):
			out[key]={"position":sp.position,"front":not sp.show_behind_parent,"frame":sp.region_rect.position.x,"value":_state.get(key,0),"node":sp}
	return out

func clear_spirits()->void:
	for key in _spirits.keys():
		var sp:Sprite2D=_spirits[key]
		if is_instance_valid(sp):
			sp.visible=false
			sp.queue_free()
	_spirits.clear()
	_state.clear()

func _process(_delta:float)->void:
	_update_orbits(Time.get_ticks_msec()*0.001)

func _update_orbits(seconds:float)->void:
	if not is_instance_valid(_anchor):return
	for key in _spirits:
		var sp:Sprite2D=_spirits[key]
		if not is_instance_valid(sp):continue
		var phase:float=float(PHASE.get(key,0.0))
		var angle:float=seconds*2.62+phase+_identity
		var depth:float=sin(angle)
		var origin:Vector2=_origin
		var radius:Vector2=_radius
		var unit:float=1.0
		if _mode=="guest":
			# AnimatedSprite2D.position is feet. Face is far above the waist orbit.
			unit=maxf(0.001,absf((_anchor as AnimatedSprite2D).scale.x))
			origin=Vector2(0,-_height*0.34)/unit
			radius=Vector2(_height*0.46,_height*0.14)/unit
		sp.position=origin+Vector2(cos(angle)*radius.x,depth*radius.y)
		sp.show_behind_parent=depth<0.0
		var depth_size:float=0.83+0.18*(depth+1.0)*0.5
		var frame_size:float=float(sp.texture.get_height())
		sp.scale=Vector2.ONE*(_display_size*depth_size/maxf(1.0,frame_size)/unit)
		sp.modulate.a=0.79 if depth<0.0 else 1.0
		set_atlas_frame(sp,seconds,phase)
