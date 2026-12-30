extends RefCounted
## Layer-local decorative cues; callers supply actual gameplay event positions.
## Nothing here changes simulation, thresholds, cards or timing.
const SPEC:Dictionary={
	"merge":{"asset":"dish_merge","seconds":0.42,"size":130.0},
	"milestone":{"asset":"dish_milestone","seconds":0.56,"size":140.0},
	"spice":{"asset":"spice_equip","seconds":0.42,"size":112.0},
	"sold_out":{"asset":"dish_sold_out","seconds":0.46,"size":108.0},
	"lead":{"asset":"popularity_lead","seconds":0.50,"size":114.0}
}
static var _cache:Dictionary={}

static func _atlas(kind:String)->SpriteFrames:
	if _cache.has(kind):return _cache[kind]
	if not SPEC.has(kind):return null
	var path:String="res://assets/vfx/"+String(SPEC[kind].asset)+".png"
	if not ResourceLoader.exists(path):return null
	var tex:Texture2D=load(path) as Texture2D
	if tex==null or tex.get_width()!=tex.get_height()*4:return null
	var cell:int=tex.get_height()
	var frames:=SpriteFrames.new()
	frames.remove_animation(&"default")
	frames.add_animation(&"fx")
	frames.set_animation_loop(&"fx",false)
	frames.set_animation_speed(&"fx",4.0/float(SPEC[kind].seconds))
	for i in range(4):
		var frame:=AtlasTexture.new()
		frame.atlas=tex
		frame.region=Rect2(i*cell,0,cell,cell)
		frame.filter_clip=true
		frames.add_frame(&"fx",frame)
	_cache[kind]=frames
	return frames

static func play(parent:CanvasItem,center:Vector2,kind:String)->AnimatedSprite2D:
	if not is_instance_valid(parent) or not SPEC.has(kind):return null
	var frames:=_atlas(kind)
	if frames==null:return null
	# Limit saturated simultaneous decorative sprites rather than flooding the street.
	var active:Array[Node]=[]
	for child in parent.get_children():
		if child.has_meta("dish_feedback"):active.append(child)
	if active.size()>=6:
		var oldest:Node=active[0]
		parent.remove_child(oldest)
		oldest.queue_free()
	var node:=AnimatedSprite2D.new()
	node.name="DishFeedback_"+kind
	node.set_meta("dish_feedback",kind)
	node.sprite_frames=frames
	node.position=center
	var cell:float=float(frames.get_frame_texture(&"fx",0).get_width())
	node.scale=Vector2.ONE*(float(SPEC[kind].size)/maxf(1.0,cell))
	node.modulate.a=0.90
	parent.add_child(node)
	node.animation_finished.connect(node.queue_free)
	# Authored atlas itself supplies progression. Final brief translucent fade.
	var fade:=node.create_tween()
	fade.tween_property(node,"modulate:a",0.0,0.12).set_delay(float(SPEC[kind].seconds)-0.12)
	node.play(&"fx")
	return node
