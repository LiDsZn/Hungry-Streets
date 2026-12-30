extends RefCounted
## Shared spatial/population configuration for the full match.
const COLUMNS := 8
const ROWS := 2
const SLOT_COUNT := COLUMNS * ROWS
const PLACEMENT_LIMITS := [4,4,5,5,6,7]
const LOCAL_BLOCKED_REAR := [9,10] # persistent lower-bank prep view, columns 2 and 3 (left tight bend)
const USABLE_SLOT_COUNT := SLOT_COUNT - 2

static func is_local_slot_allowed(index:int) -> bool:
	return index>=0 and index<SLOT_COUNT and index not in LOCAL_BLOCKED_REAR

## 180-degree rotation of the street: reverse the column, keep front/rear depth.
static func rotate_slot(index:int) -> int:
	if index<0 or index>=SLOT_COUNT: return -1
	return (COLUMNS-1-index%COLUMNS)+(COLUMNS if index>=COLUMNS else 0)

static func world_slot_from_local(index:int,side:int) -> int:
	return rotate_slot(index) if side==0 else index

static func local_slot_from_world(index:int,side:int) -> int:
	return world_slot_from_local(index,side) # involution

static func is_world_slot_allowed(index:int,side:int) -> bool:
	return side in [0,1] and is_local_slot_allowed(local_slot_from_world(index,side))

static func world_slots_from_local(source:Array,side:int) -> Array:
	var world:Array=empty_slots()
	for index in range(SLOT_COUNT):
		world[world_slot_from_local(index,side)]=source[index].duplicate(true)
	return world

static func empty_slots() -> Array:
	var slots: Array = []
	for _i in range(SLOT_COUNT):
		slots.append({})
	return slots
