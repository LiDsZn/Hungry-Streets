extends RefCounted
## Presentation-only waiting crowd; same animation artwork and cosmetic identity
## as the actual service guests. No game state or RNG is changed.
const Presenter = preload("res://scripts/battle/full_battle_presenter.gd")
const Appearance = preload("res://scripts/battle/guest_appearance.gd")
const Catalog = preload("res://scripts/ui/encyclopedia_catalog.gd")
static var _frames:Dictionary={}
static var _materials:Dictionary={}

class WaitingGuest extends Control:
	var sprite:AnimatedSprite2D
	var anchor:=Vector2.ZERO
	var phase:=0.0
	var facing:=1.0
	func _process(_delta:float)->void:
		if sprite==null:return
		var t:=float(Time.get_ticks_msec())*0.001+phase
		var step:=fposmod(t,3.6)
		# Rest between short actual four-frame shuffling cycles.
		var frame:=int(step*6.0)%4 if step<1.34 else 0
		sprite.set_frame_and_progress(frame,0.0)
		var shuffle:=sin(step*PI/1.34)*3.2 if step<1.34 else 0.0
		sprite.position=anchor+Vector2(facing*shuffle,sin(t*2.7)*1.5)

static func _walk_frames(species:String)->SpriteFrames:
	if _frames.has(species):return _frames[species]
	var details:Dictionary=Presenter.SPECIES.get(species,{})
	if details.is_empty():return null
	var tex:Texture2D=load("res://assets/animations/"+str(details.atlas)+"_walk.png") as Texture2D
	if tex==null:return null
	var frames:=SpriteFrames.new()
	frames.remove_animation(&"default")
	frames.add_animation(&"walk")
	frames.set_animation_speed(&"walk",6.0)
	for i in range(4):
		var region:=AtlasTexture.new()
		region.atlas=tex
		var x0:=roundi(float(tex.get_width())*i/4.0)
		var x1:=roundi(float(tex.get_width())*(i+1)/4.0)
		region.region=Rect2(x0,0,x1-x0,tex.get_height())
		region.filter_clip=true
		frames.add_frame(&"walk",region)
	_frames[species]=frames
	return frames

static func _material(species:String,variant:int)->ShaderMaterial:
	var key:="%s:%d"%[species,variant]
	if not _materials.has(key):_materials[key]=Appearance.material_for(species,variant)
	return _materials[key]

static func _info(spec:Dictionary,species:String,direction:String,i:int,variant:int)->Dictionary:
	var e:Dictionary=Catalog.get_entry("guest",species)
	e["queue_preview"]=true
	e["species"]=species
	e["direction"]=direction
	e["requirement"]=int(spec.get("initial_requirement",spec.get("requirement",1)))
	e["initial_requirement"]=e.requirement
	e["max_consumptions"]=int(spec.get("max_consumptions",e.get("max_consumptions",1)))
	e["remaining_consumptions"]=e.max_consumptions
	e["arrival_index"]=i+1
	e["entry_tick"]=int(spec.get("entry_tick",i*4))
	e["appearance_variant"]=variant
	e["guest_id"]=i
	return e

## One inspectable actor per actual queued guest; original 1672x941 board space.
static func mount(parent:Control,specs:Array,rotate:bool)->Array[Dictionary]:
	var entries:Array[Dictionary]=[]
	var groups:Dictionary={"L":[],"R":[]}
	var ordered:Array[Dictionary]=[]
	for i in range(specs.size()):
		var spec:Dictionary=specs[i]
		var direction:String=str(spec.get("direction","L"))
		var species:String=str(spec.get("species",spec.get("id","")))
		if not Presenter.SPECIES.has(species):continue
		if rotate:direction="R" if direction=="L" else "L"
		var item:Dictionary={"type":"enter","guest_id":i,"species":species,"entry_tick":int(spec.get("entry_tick",i*4)),"direction":direction,"spec":spec}
		ordered.append(item)
		groups[direction].append(item)
	ordered.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		if a.entry_tick==b.entry_tick:return int(a.guest_id)<int(b.guest_id)
		return int(a.entry_tick)<int(b.entry_tick))
	var variants:=Appearance.allocate(ordered)
	var pending:Array[Dictionary]=[]
	for direction:String in ["L","R"]:
		var group:Array=groups[direction]
		group.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
			if a.entry_tick==b.entry_tick:return int(a.guest_id)<int(b.guest_id)
			return int(a.entry_tick)<int(b.entry_tick))
		var columns:=mini(3,group.size())
		for j in range(group.size()):
			var item:Dictionary=group[j]
			var i:int=item.guest_id
			var species:String=item.species
			var variant:int=variants.get(i,posmod(i,Appearance.VARIANT_COUNT))
			var flip:=direction=="R"
			var column:=j%columns
			var row:=floori(float(j)/float(columns))
			var center_x:=112.0 if direction=="L" else 1560.0
			var inward:=1.0 if direction=="L" else -1.0
			var x:=center_x+inward*((float(columns-1)*0.5-float(column))*67.0)
			var y:=Presenter.lower_bank_edge_y(x)-16.0-float(row)*66.0
			var height:=float(Presenter.SPECIES[species].height)*0.78
			# Keep the eight-player leaderboard unobstructed even for a tall rear guest.
			if direction=="L":y=maxf(y,368.0+height)
			var width:=maxf(48.0,height*0.72)
			var rect:=Rect2(x-width*0.5,y-height,width,height)
			pending.append({"item":item,"rect":rect,"foot_y":y,"variant":variant,"flip":flip,"height":height,"direction":direction})
	# Depth-sort the feet: near guests occlude the back of the waiting crowd.
	pending.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return float(a.foot_y)<float(b.foot_y))
	for data:Dictionary in pending:
		var item:Dictionary=data.item
		var i:int=item.guest_id
		var species:String=item.species
		var frames:=_walk_frames(species)
		if frames==null:continue
		var actor:=WaitingGuest.new()
		actor.name="GuestQueuePreview_%d"%i
		actor.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var rect:Rect2=data.rect
		actor.position=rect.position
		actor.size=rect.size
		actor.set_meta("queue_preview",true)
		actor.set_meta("guest_id",i)
		actor.set_meta("species",species)
		actor.set_meta("direction",data.direction)
		actor.set_meta("appearance_variant",data.variant)
		actor.phase=float(i)*0.613
		actor.facing=-1.0 if bool(data.flip) else 1.0
		var sprite:=AnimatedSprite2D.new()
		sprite.name="GuestSprite"
		sprite.sprite_frames=frames
		sprite.animation=&"walk"
		sprite.flip_h=bool(data.flip)
		sprite.material=_material(species,int(data.variant))
		sprite.set_meta("appearance_variant",data.variant)
		var source_size:Vector2=frames.get_frame_texture(&"walk",0).get_size()
		sprite.scale=Vector2.ONE*float(data.height)/source_size.y
		sprite.offset=Vector2(0,-source_size.y*0.439)
		actor.anchor=Vector2(rect.size.x*0.5,rect.size.y-1.0)
		sprite.position=actor.anchor
		actor.sprite=sprite
		actor.add_child(sprite)
		parent.add_child(actor)
		actor._process(0.0)
		entries.append({"id":"preview_guest_%d"%i,"info":_info(item.spec,species,data.direction,i,int(data.variant)),"rect":rect,"node":actor})
	return entries
