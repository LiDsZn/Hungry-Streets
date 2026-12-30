extends SceneTree
const Queue = preload("res://scripts/ui/guest_queue_preview.gd")
const Simulator = preload("res://scripts/gameplay/service_simulator.gd")
const Appearance = preload("res://scripts/battle/guest_appearance.gd")
const Presenter = preload("res://scripts/battle/full_battle_presenter.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)
func _initialize()->void:
	call_deferred("_run")
func _run()->void:
	var host:=Control.new()
	root.add_child(host)
	for round_number:int in [1,2,3,6,9,15]:
		for seed:int in range(10):
			var specs:=Simulator.make_guest_specs(round_number,seed)
			var original:=specs.duplicate(true)
			for rotated:bool in [false,true]:
				var entries:=Queue.mount(host,specs,rotated)
				check(entries.size()==specs.size(),"one actor per guest")
				check(host.get_child_count()==specs.size(),"no labels/group nodes")
				var events:Array[Dictionary]=[]
				for i in range(specs.size()):
					events.append({"type":"enter","guest_id":i,"species":specs[i].species})
				var variants:=Appearance.allocate(events)
				var ids:Dictionary={}
				for entry:Dictionary in entries:
					var i:int=entry.info.guest_id
					var node:Control=entry.node
					var sprite:AnimatedSprite2D=node.get_node("GuestSprite")
					var expected_direction:String=specs[i].direction
					if rotated:expected_direction="R" if expected_direction=="L" else "L"
					check(entry.id=="preview_guest_%d"%i and not ids.has(entry.id),"unique actual guest hit id")
					ids[entry.id]=true
					check(entry.info.species==specs[i].species and entry.info.direction==expected_direction,"species/rotated direction")
					check(entry.info.max_consumptions==specs[i].max_consumptions and entry.info.requirement==specs[i].requirement,"appetite/threshold")
					check(entry.info.entry_tick==specs[i].entry_tick and entry.info.arrival_index==i+1,"arrival")
					check(int(entry.info.appearance_variant)==int(variants[i]) and node.get_meta("appearance_variant")==variants[i],"actual service variant")
					check(node.get_child_count()==1 and sprite.sprite_frames.get_frame_count(&"walk")==4,"real atlas frame count")
					var atlas:AtlasTexture=sprite.sprite_frames.get_frame_texture(&"walk",0)
					var next:AtlasTexture=sprite.sprite_frames.get_frame_texture(&"walk",1)
					check(atlas.atlas==next.atlas and atlas.region!=next.region,"different atlas frames")
					check(sprite.flip_h==(expected_direction=="R"),"faces inward")
					var rect:Rect2=entry.rect
					check(rect.size.y>=68.0 and Rect2(0,0,1672,941).encloses(rect),"size on screen")
					check(rect.end.y<Presenter.lower_bank_edge_y(rect.get_center().x),"inside road")
				check(specs==original,"no state mutation")
				for child in host.get_children():child.free()
	# Measure actual animation frames across a full idle/shuffle cycle.
	var dense:Array=Simulator.make_guest_specs(15,1,11)
	var crowd:=Queue.mount(host,dense,false)
	var frames_seen:Dictionary={}
	for entry:Dictionary in crowd:frames_seen[entry.id]={}
	for sample in range(25):
		await create_timer(0.16).timeout
		for entry:Dictionary in crowd:
			frames_seen[entry.id][entry.node.sprite.frame]=true
	for id:String in frames_seen:check(frames_seen[id].size()>=3,"real animation over time")
	# Repeated HUD rebuild must preserve animation phase.
	var rebuilt_seen:Dictionary={}
	for entry:Dictionary in crowd:rebuilt_seen[entry.id]={}
	for sample:int in range(40):
		for child in host.get_children():child.free()
		crowd=Queue.mount(host,dense,false)
		for entry:Dictionary in crowd:rebuilt_seen[entry.id][entry.node.sprite.frame]=true
		await create_timer(0.10).timeout
	for id:String in rebuilt_seen:check(rebuilt_seen[id].size()>=3,"actual animation survives frequent redraw")

	print("QUEUE PREVIEW ",checks," checks; ",failures," failures")
	quit(1 if failures else 0)
