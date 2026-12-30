extends RefCounted
## Pure presentation transform shared by world layers and world-space hit targets.
## Horizontal extent stays unchanged: road entrances touch the viewport edges.
const CENTER := Vector2(836.0, 470.5)
const SERVICE_SCALE := Vector2(1.0, 1.075)
const SECONDS := 0.70

static func advance(world:Control, dt:float, focused:bool)->void:
	if not is_instance_valid(world):return
	var target:Vector2=SERVICE_SCALE if focused else Vector2.ONE
	# Smooth approach with a time-based response; snap near the endpoint.
	world.scale=world.scale.lerp(target,1.0-exp(-maxf(0.0,dt)*5.8/SECONDS))
	if world.scale.distance_to(target)<0.0006:world.scale=target
	world.position=CENTER*(Vector2.ONE-world.scale)

static func world_rect(world:Control,r:Rect2)->Rect2:
	if not is_instance_valid(world):return r
	return Rect2(world.position+r.position*world.scale,r.size*world.scale)

static func world_point(world:Control,p:Vector2)->Vector2:
	if not is_instance_valid(world):return p
	return (p-world.position)/world.scale
