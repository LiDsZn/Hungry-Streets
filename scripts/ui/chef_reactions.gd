extends RefCounted
## Presentation-only round-result reactions. Each chef has four authored PNG frames:
## indexes 0/1 celebrate, 2/3 resign, played as two-pose looping expressions.
static var _cache:Dictionary={}

static func _reaction(id:String,outcome:String)->Dictionary:
	var key:String=id+":"+outcome
	if _cache.has(key):return _cache[key]
	var path:String="res://assets/animations/chef_%s_reaction.png"%id
	if not ResourceLoader.exists(path):return {}
	var texture:Texture2D=load(path) as Texture2D
	if texture==null or texture.get_width()!=texture.get_height()*4:return {}
	var cell:int=texture.get_height()
	var image:Image=texture.get_image()
	if image==null or image.is_empty():return {}
	var frames:=SpriteFrames.new()
	frames.remove_animation(&"default")
	frames.add_animation(&"react")
	frames.set_animation_speed(&"react",4.0)
	frames.set_animation_loop(&"react",true)
	var start:int=0 if outcome=="win" else 2
	var bounds:=Rect2i()
	for i in range(start,start+2):
		var r:=Rect2i(i*cell,0,cell,cell)
		var frame:=AtlasTexture.new()
		frame.atlas=texture
		frame.region=Rect2(r)
		frame.filter_clip=true
		frames.add_frame(&"react",frame)
		var used:Rect2i=image.get_region(r).get_used_rect()
		if used.has_area():bounds=used if not bounds.has_area() else bounds.merge(used)
	if not bounds.has_area():return {}
	var info:Dictionary={"frames":frames,"cell":cell,"bounds":bounds}
	_cache[key]=info
	return info

static func show(e:Dictionary,outcome:String)->bool:
	if outcome not in ["win","loss"] or not is_instance_valid(e.get("node")):return false
	var id:String=str(e.get("id","human_female"))
	var info:=_reaction(id,outcome)
	if info.is_empty():return false
	clear(e)
	var root:Control=e.node
	var sprite:=AnimatedSprite2D.new()
	sprite.name="ChefReaction"
	sprite.sprite_frames=info.frames
	sprite.flip_h=bool(e.get("cook").flip_h) if is_instance_valid(e.get("cook")) else false
	var cell:float=float(info.cell)
	var bounds:Rect2i=info.bounds
	var goal_h:float=root.size.y*0.87
	sprite.scale=Vector2.ONE*minf(goal_h/float(bounds.size.y),root.size.x/float(bounds.size.x))
	sprite.position=Vector2(root.size.x*0.5,root.size.y-5.0)
	sprite.offset=Vector2(cell*0.5-float(bounds.position.x)-float(bounds.size.x)*0.5,cell*0.5-float(bounds.end.y))
	root.add_child(sprite)
	for part in ["idle","walk","cook","bench"]:
		if is_instance_valid(e.get(part)):e[part].hide()
	for part in ["walk","cook"]:
		if is_instance_valid(e.get(part)):e[part].pause()
	e["reaction"]=sprite
	e["reaction_active"]=true
	sprite.play(&"react")
	return true

static func clear(e:Dictionary)->void:
	if not bool(e.get("reaction_active",false)):return
	if is_instance_valid(e.get("reaction")):
		var node:AnimatedSprite2D=e.reaction
		node.hide()
		node.queue_free()
	e.erase("reaction")
	e["reaction_active"]=false
	if is_instance_valid(e.get("idle")):e.idle.show()
	if is_instance_valid(e.get("bench")):e.bench.show()
