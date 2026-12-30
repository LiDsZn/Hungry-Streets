extends RefCounted
## Chef locomotion and cooking state are presentation only. Feet follow legal
## ground waypoints without occupying serving tables. No gameplay state changes.
const SPEED := 186.0
const STEP := 28.0
const AREA := Rect2(92,360,1440,481)
const BENCH_PATH := "res://assets/board/prep_workbench.png"

static func create_workbench(parent:Control,chef_area:Rect2,opponent:bool)->TextureRect:
	var bench:=TextureRect.new()
	bench.name="ChefWorkbench"
	bench.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bench.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	bench.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(BENCH_PATH):bench.texture=load(BENCH_PATH)
	bench.size=Vector2(112,89)
	bench.position=chef_area.position+Vector2(46.0 if opponent else 67.0,52.0)
	bench.flip_h=opponent
	parent.add_child(bench)
	return bench

static func _feet(e:Dictionary)->Vector2:
	var n:Control=e.node
	return n.position+Vector2(n.size.x*0.5,n.size.y-5.0)

static func _ground_limit(x:float,slots:Array)->float:
	if slots.size()<8:return 620.0
	if x<float(slots[0].x):return float(slots[0].y)-47.0
	for i in range(1,8):
		if x<=float(slots[i].x):
			var a:Vector2=slots[i-1]
			var b:Vector2=slots[i]
			return lerpf(a.y,b.y,clampf((x-a.x)/(b.x-a.x),0.0,1.0))-45.0
	return float(slots[7].y)-47.0

static func _clear(p:Vector2,slots:Array,occupied:Array)->bool:
	if not AREA.has_point(p) or p.y<_ground_limit(p.x,slots):return false
	for i in range(mini(slots.size(),occupied.size())):
		if occupied[i] is Dictionary and not occupied[i].is_empty():
			var c:Vector2=slots[i]
			if Rect2(c+Vector2(-46,-30),Vector2(92,71)).has_point(p):return false
	return true

static func _segment_hits(a:Vector2,b:Vector2,r:Rect2)->bool:
	# Slab test catches tiny corner crossings missed by discrete sampling.
	var t0:=0.0
	var t1:=1.0
	var d:=b-a
	for axis in range(2):
		if absf(d[axis])<0.001:
			if a[axis]<r.position[axis] or a[axis]>r.end[axis]:return false
		else:
			var enter:float=(r.position[axis]-a[axis])/d[axis]
			var leave:float=(r.end[axis]-a[axis])/d[axis]
			t0=maxf(t0,minf(enter,leave))
			t1=minf(t1,maxf(enter,leave))
			if t0>t1:return false
	return true

static func _line_clear(a:Vector2,b:Vector2,slots:Array,occupied:Array)->bool:
	for i in range(mini(slots.size(),occupied.size())):
		if occupied[i] is Dictionary and not occupied[i].is_empty():
			var c:Vector2=slots[i]
			if _segment_hits(a,b,Rect2(c+Vector2(-46,-30),Vector2(92,71))):return false
	var steps:=maxi(1,ceili(a.distance_to(b)/4.0))
	for i in range(1,steps+1):
		if not _clear(a.lerp(b,float(i)/float(steps)),slots,occupied):return false
	return true

static func _route(start:Vector2,goal:Vector2,slots:Array,occupied:Array)->Array[Vector2]:
	if _line_clear(start,goal,slots,occupied):return [goal]
	var graph:=AStar2D.new()
	var lookup:Dictionary={}
	var coords:Dictionary={}
	var index:=0
	for y in range(ceili(AREA.size.y/STEP)):
		for x in range(ceili(AREA.size.x/STEP)):
			var c:=Vector2i(x,y)
			var p:=AREA.position+Vector2(c)*STEP
			if not _clear(p,slots,occupied):continue
			graph.add_point(index,p)
			lookup[c]=index
			coords[index]=c
			index+=1
	for id in coords:
		var c:Vector2i=coords[id]
		for d in [Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(-1,1)]:
			if lookup.has(c+d):
				var other:int=lookup[c+d]
				if _line_clear(graph.get_point_position(id),graph.get_point_position(other),slots,occupied):
					graph.connect_points(id,other)
	var a:=index
	var b:=index+1
	graph.add_point(a,start);graph.add_point(b,goal)
	for id in coords:
		var p:Vector2=graph.get_point_position(id)
		if start.distance_to(p)<STEP*2.5 and _line_clear(start,p,slots,occupied):graph.connect_points(a,id)
		if goal.distance_to(p)<STEP*2.5 and _line_clear(goal,p,slots,occupied):graph.connect_points(b,id)
	var route:Array[Vector2]=[]
	var points:PackedVector2Array=graph.get_point_path(a,b)
	if points.size()<2:return route
	for i in range(1,points.size()):route.append(points[i])
	# Simplify navigation to avoid jitter at every grid node.
	var smooth:Array[Vector2]=[]
	var cursor:=start
	while not route.is_empty():
		var far:=0
		for i in range(route.size()-1,-1,-1):
			if _line_clear(cursor,route[i],slots,occupied):
				far=i
				break
		cursor=route[far]
		smooth.append(cursor)
		route=route.slice(far+1)
	return smooth

static func set_destination(e:Dictionary,point:Vector2,slots:Array,occupied:Array)->bool:
	if not is_instance_valid(e.get("node")) or not _clear(point,slots,occupied):return false
	var start:=_feet(e)
	var path:=_route(start,point,slots,occupied)
	if path.is_empty():return false
	e["path"]=path
	e["nav_slots"]=slots.duplicate()
	e["nav_occupied"]=occupied.duplicate(true)
	return true

static func advance(e:Dictionary,delta:float,clock:float,phase:String,cooking:bool,opponent:bool=false)->void:
	var root_node:Control=e.node
	if not is_instance_valid(root_node):return
	var bench:Control=e.bench
	if is_instance_valid(bench):bench.show()
	var idle:TextureRect=e.idle
	var walk:AnimatedSprite2D=e.walk
	var cook:AnimatedSprite2D=e.cook
	var base:Vector2=e.base
	var casting:bool=Time.get_ticks_msec()<int(e.cast_until)
	var path:Array=e.get("path",[])
	var movement:=Vector2.ZERO
	# During service the real cook/restock event retains the original workstation.
	if phase!="prep":
		if str(e.get("nav_phase","prep"))=="prep":
			path.clear()
			var stations:Vector2=base+Vector2(root_node.size.x*0.5,root_node.size.y-5.0)
			if e.has("nav_slots") and _feet(e).distance_to(stations)>1.0:
				path=_route(_feet(e),stations,e.nav_slots,e.nav_occupied)
				e["path"]=path
	e["nav_phase"]=phase
	if not path.is_empty() and not casting:
		movement=Vector2(path[0])-_feet(e)
	if movement.length()>0.9 and not casting:
		var step:=movement.limit_length(SPEED*maxf(0.0,delta))
		root_node.position+=step
		if not path.is_empty() and _feet(e).distance_to(Vector2(path[0]))<1.0:path.pop_front()
		if bool(e.has_walk):
			cook.hide();idle.hide();walk.show()
			if absf(step.x)>0.2:walk.flip_h=step.x<0.0
			if not walk.is_playing():walk.play(&"walk")
			return
	if not path.is_empty() and movement.length()<=0.9 and not casting:path.pop_front()
	walk.hide()
	walk.pause()
	var at_station:=root_node.position.distance_to(base)<5.0
	var do_cook:=bool(e.has_cook) and not casting and ((phase=="prep" and at_station) or (phase=="service" and cooking and at_station))
	if do_cook:
		if is_instance_valid(bench):bench.hide()
		idle.hide();cook.show()
		if not cook.is_playing():cook.play(&"cook")
		return
	cook.hide();cook.pause();idle.show()
	# A chef without authored motion frames remains a true static illustration.
	# Only deliberate player navigation changes that chef's position; no fake
	# autonomous wobble or another chef's walk/cook art is substituted.
	if not bool(e.has_walk) and not bool(e.has_cook):
		idle.scale=Vector2.ONE
		idle.rotation=0.0
	else:
		idle.scale=Vector2(1.0+sin(clock*2.0)*0.009,1.0+sin(clock*2.0)*0.015)
		idle.rotation=sin(clock*(8.0 if casting else 2.0))*(0.053 if casting else 0.012)
