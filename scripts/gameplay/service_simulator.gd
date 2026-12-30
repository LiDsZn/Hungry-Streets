extends RefCounted
## Production service: symmetric local comparison; real portions, private recommendations, timed skills.
## Pure deterministic half-second timeline. No visuals, timers, scene tree or permanent mutations.

const Board := preload("res://scripts/gameplay/board_rules.gd")
# Symmetric 19x13 logical grid. Vertical turns occur on odd x coordinates,
# every column has a front cell; the inner corners omit two rear cells per bank.
const ROAD: Array[Vector2i] = [
	Vector2i(0,6), Vector2i(1,6), Vector2i(2,6), Vector2i(3,6), Vector2i(3,7),
	Vector2i(4,7), Vector2i(5,7), Vector2i(6,7), Vector2i(7,7), Vector2i(7,6),
	Vector2i(8,6), Vector2i(9,6), Vector2i(10,6), Vector2i(11,6), Vector2i(11,5),
	Vector2i(12,5), Vector2i(13,5), Vector2i(14,5), Vector2i(15,5), Vector2i(15,6),
	Vector2i(16,6), Vector2i(17,6), Vector2i(18,6)
]
const BROWSE: Array[int] = [2,5,7,10,12,15,17,20]
const SLOT_COUNT := Board.SLOT_COUNT
const COLUMNS := Board.COLUMNS

const TICKS_PER_SECOND := 2
const MAX_TICKS := 2048 # Defensive guard, not a gameplay timeout.
const Catalog := preload("res://scripts/gameplay/production_catalog.gd")
const GUEST_ORDER: Array[String] = ["moon_rabbit","spring_spirit","ember_finch","stone_ape","moss_spirit","sand_otter"]
const GUEST_DEFS := {
	"moon_rabbit":Catalog.GUESTS[0],
	"spring_spirit":Catalog.GUESTS[1],
	"ember_finch":Catalog.GUESTS[2],
	"stone_ape":Catalog.GUESTS[3],
	"moss_spirit":Catalog.GUESTS[4],
	"sand_otter":Catalog.GUESTS[5]
}
const ACTIVE_SKILLS := {
	"guimisu":Catalog.CARDS["guimisu"]["skill_rule"],
	"huachaoyan":Catalog.CARDS["huachaoyan"]["skill_rule"],
	"qinglugeng":Catalog.CARDS["qinglugeng"]["skill_rule"],
	"xuelugao":Catalog.CARDS["xuelugao"]["skill_rule"],
	"yuluzhenglu":Catalog.CARDS["yuluzhenglu"]["skill_rule"],
	"liuliyan":Catalog.CARDS["liuliyan"]["skill_rule"],
	"luxindadun":Catalog.CARDS["luxindadun"]["skill_rule"],
	"fenglingchuan":Catalog.CARDS["fenglingchuan"]["skill_rule"],
	"liuxingtang":Catalog.CARDS["liuxingtang"]["skill_rule"],
	"xingheyan":Catalog.CARDS["xingheyan"]["skill_rule"]
}
const EAT_TICKS := 2
const CAPS := Catalog.GUEST_POTENTIAL
const BASE_REQUIREMENTS := Catalog.THRESHOLD_BY_ROUND
var _seed: int
var _rng := RandomNumberGenerator.new()
var _skill_rng := RandomNumberGenerator.new()
var _tick: int
var _events: Array[Dictionary] = []
var _dishes: Array = [[], []]
var _instances: Array = [{}, {}]
var _guests: Array[Dictionary] = []
var _talents: Array = [[], []]
var _chefs: Array = ["",""]
var _votes: Array[int] = [0,0]
var _restore_counts: Array[int] = [0,0]
var _cuisine_sales: Array = [{},{}]
var _underdog_active: Array[bool] = [false,false]
# Only active while resolving a qualifying own sale, never ordinary browse/cast.
var _pair_id
var _round_number: int = 1

func _init(seed_value: int = 0) -> void:
	_seed = seed_value

static func make_guest_specs(round_number: int, seed_value: int, cap_override:int=0) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if round_number==1:
		# Exactly two independent one-portion visitors, one per entrance. No
		# two-portion species or duplicated hard aversion in the opening round.
		var eligible:Array[String]=[]
		for species in GUEST_ORDER:
			if int(GUEST_DEFS[species]["max_consumptions"])==1:eligible.append(species)
		var opening:Array[Dictionary]=[]
		for i in range(2):
			var species:String=eligible.pop_at(rng.randi_range(0,eligible.size()-1))
			var spec:Dictionary=GUEST_DEFS[species].duplicate(true)
			spec["id"]=species
			spec["species"]=species
			spec["direction"]="L" if i==0 else "R"
			spec["entry_tick"]=0
			spec["initial_requirement"]=BASE_REQUIREMENTS[0]
			spec["requirement"]=BASE_REQUIREMENTS[0]
			opening.append(spec)
		return opening
	var remaining: int = clampi(cap_override,1,11) if cap_override>0 else CAPS[clampi(round_number-1,0,CAPS.size()-1)]
	var specs: Array[Dictionary] = []
	var left_extra := rng.randi_range(0,1) == 0
	while remaining > 0:
		var eligible: Array[String] = []
		for species in GUEST_ORDER:
			if int(GUEST_DEFS[species]["max_consumptions"]) <= remaining:
				eligible.append(species)
		var species: String = eligible[rng.randi_range(0, eligible.size()-1)]
		var spec: Dictionary = GUEST_DEFS[species].duplicate(true)
		var requirement: int = BASE_REQUIREMENTS[clampi(round_number-1,0,BASE_REQUIREMENTS.size()-1)]
		if round_number > 1:
			requirement += Catalog.THRESHOLD_VARIANCE[rng.randi_range(0,2)]
		spec["id"] = species
		spec["species"] = species
		spec["initial_requirement"] = requirement
		spec["requirement"] = requirement
		spec["entry_tick"] = specs.size()*4
		remaining -= int(spec["max_consumptions"])
		specs.append(spec)
	var directions: Array[String] = []
	for i in range(specs.size()):
		directions.append("L" if (i%2==0)==left_extra else "R")
	for i in range(directions.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var temp := directions[i]
		directions[i] = directions[j]
		directions[j] = temp
	for i in range(specs.size()):
		specs[i]["direction"] = directions[i]
	return specs

static func slot_cell(side: int, slot: int) -> Vector2i:
	var cell: Vector2i = ROAD[BROWSE[slot%COLUMNS]]
	var depth: int = 1 if slot<COLUMNS else 2
	return cell+Vector2i(0,-depth if side==0 else depth)

static func distance(a:Vector2i,b:Vector2i) -> int:
	return absi(a.x-b.x)+absi(a.y-b.y)

static func side_name(side:int) -> String:
	return "A" if side==0 else "B"

func _event(kind:String,data:Dictionary={}) -> void:
	var e:Dictionary={"tick":_tick,"type":kind,"match_pair_id":_pair_id}
	e.merge(data,true)
	if e.has("slot"):
		e["slot_index"]=e["slot"]
	if e.has("votes_by_side"):
		e["votes_a"]=e["votes_by_side"]["A"]
		e["votes_b"]=e["votes_by_side"]["B"]
	_events.append(e)

func _guest_event(kind:String,g:Dictionary,data:Dictionary={}) -> void:
	var e:Dictionary={"guest_id":g["guest_id"],"species":g["species"],"road_index":g["road_index"],"cell":ROAD[g["road_index"]],"direction":g["direction"],"requirement":g["requirement"],"initial_requirement":g["initial_requirement"]}
	e.merge(data,true)
	_event(kind,e)

func _dish_event(kind:String,side:int,slot:int,data:Dictionary={}) -> void:
	var d:Dictionary=_dishes[side][slot]
	var e:Dictionary={"side":side_name(side),"slot":slot,"card_id":d["id"],"dish_key":d["dish_key"],"cell":slot_cell(side,slot),"stock_remaining":d["stock"],"initial_stock":d["initial_stock"],"reserved":d["reserved"]}
	e.merge(data,true)
	_event(kind,e)

func _prepare_dishes(source:Array,side:int) -> Array:
	var output:Array=[]
	for slot in range(SLOT_COUNT):
		var raw:Dictionary=source[slot]
		if raw.is_empty():
			output.append({})
			continue
		var d:Dictionary=Catalog.CARDS.get(raw["id"],{}).duplicate(true)
		d.merge(raw.duplicate(true),true)
		d["stock"]=Catalog.dish_portions(int(d.get("level",1)))
		d["initial_stock"]=d["stock"]
		d["base_stock"]=d["stock"]
		d["bonus_portions"]=0
		d["shared_equipment"]=""
		d["active_opened"]=false
		d["rear_support_bonus"]=false
		d["rear_promotion_bonus"]=false
		d["reserved"]=0
		d["restored"]=false
		d["restore_tick"]=-1
		d["battle_bonus"]=int(raw.get("battle_bonus",0))
		d["passive_count"]=0
		d["browse_count"]=0
		d["consumed_count"]=0
		d["promoted_by_sale"]=false
		d["attraction"]=Catalog.dish_attraction(int(d.get("tier",1)),int(d.get("level",1)))
		d["side"]=side_name(side)
		d["slot"]=slot
		d["origin_slot"]=slot
		d["dish_key"]=side*SLOT_COUNT+slot
		_instances[side][d["dish_key"]]=d
		output.append(d)
	return output

func _prepare_guests(specs:Array) -> bool:
	for i in range(specs.size()):
		if not specs[i] is Dictionary:
			return false
		var spec:Dictionary=specs[i]
		var species:=String(spec.get("species",spec.get("id","")))
		if not GUEST_DEFS.has(species):
			return false
		var g:Dictionary=GUEST_DEFS[species].duplicate(true)
		g["species"]=species
		g["id"]=species
		g["guest_id"]=i
		g["direction"]=String(spec.get("direction","L" if i%2==0 else "R"))
		if g["direction"]!="L" and g["direction"]!="R":
			return false
		g["entry_tick"]=int(spec.get("entry_tick",i*4))
		if int(g["entry_tick"])<0:
			return false
		g["road_index"]=0 if g["direction"]=="L" else ROAD.size()-1
		g["status"]="pending"
		g["initial_preferred"]=g["preferred"]
		g["initial_forbidden"]=g["forbidden"]
		g["initial_requirement"]=maxi(1,int(spec.get("initial_requirement",spec.get("requirement",BASE_REQUIREMENTS[clampi(_round_number-1,0,BASE_REQUIREMENTS.size()-1)]))))
		g["requirement"]=g["initial_requirement"]
		g["last_ordinal"]=-1
		g["buffs"]={}
		g["candidates"]=[] # Only the current column; never a historical best-choice list.
		g["seen_dishes"]=[]
		g["seen_legal"]=[{},{}]
		g["seen_sweets"]=[[],[]]
		g["browse_bonus"]={}
		g["scoped_sources"]={}
		g["recommendations"]={}
		g["recommend_sources"]={}
		g["target_side"]=-1
		g["target_slot"]=-1
		g["consume_tick"]=-1
		g["consumption_count"]=0
		_guests.append(g)
	return true

func _available(d:Dictionary) -> bool:
	return not d.is_empty() and int(d["stock"])-int(d["reserved"])>0

func _stocked(d:Dictionary) -> bool:
	return not d.is_empty() and int(d["stock"])>0

func _legal(g:Dictionary,d:Dictionary) -> bool:
	if d.is_empty():
		return false
	if g["forbidden"]=="dessert" and bool(d.get("dessert",false)):
		return false
	if g["forbidden"]=="acid" and bool(d.get("acid",false)):
		return false
	return true

func _unlocked(g:Dictionary) -> bool:
	return g["status"]=="browsing"

func _ordinal(g:Dictionary,column:int) -> int:
	return column if g["direction"]=="L" else COLUMNS-1-column

func _target_key(side:int,slot:int) -> int:
	return int(_dishes[side][slot].get("dish_key",-1))

func _target_not_passed(g:Dictionary,slot:int) -> bool:
	var col:=slot%COLUMNS
	var ord:=_ordinal(g,col)
	if ord<=int(g["last_ordinal"]):
		return false
	var road_index:=int(g["road_index"])
	return BROWSE[col]>=road_index if g["direction"]=="L" else BROWSE[col]<=road_index

# Display metadata is descriptive only; it cannot participate in selection or score.
func _display_source(side:int,slot:int,kind:String="dish") -> Dictionary:
	var d:Dictionary=_dishes[side][slot] if slot>=0 and slot<SLOT_COUNT else {}
	return {"source_side":side_name(side),"source_slot":slot,"source_dish_key":int(d.get("dish_key",-1)),"source_card_id":String(d.get("id","")),"display_source_kind":kind}

func _buff_label(key:String) -> String:
	return String({"dessert":"喜甜","acid":"喜酸","plain":"喜清"}.get(key,""))

func _chef_is(side:int,id:String,display_name:String) -> bool:
	return _chefs[side] in [id,display_name]

# A strict future column: road position has not reached its browsing node yet.
func _future_front(g:Dictionary,side:int,slot:int,allow_done:bool=false) -> bool:
	if slot<0 or slot>=COLUMNS or (not _unlocked(g) and not (allow_done and g["status"]=="done_consuming")): return false
	var ahead:bool=BROWSE[slot]>int(g["road_index"]) if g["direction"]=="L" else BROWSE[slot]<int(g["road_index"])
	return ahead and _target_not_passed(g,slot) and _available(_dishes[side][slot]) and _legal(g,_dishes[side][slot])

func _next_front(g:Dictionary,side:int,column:int,reach:int=COLUMNS,allow_done:bool=false) -> int:
	var direction:int=1 if g["direction"]=="L" else -1
	for step in range(1,reach+1):
		var slot:=column+step*direction
		if slot<0 or slot>=COLUMNS: break
		if _future_front(g,side,slot,allow_done): return slot
	return -1

# Only a genuine, increased dish-skill preference may trigger 潮吟. The
# recommendation is private; the underlying taste remains public.
func _recommend_from_preference(g:Dictionary,key:String,source_side:int) -> void:
	if key not in ["dessert","acid","plain"] or not _unlocked(g): return
	for side in range(2):
		if not _chef_is(side,"tide","潮吟"): continue
		if side!=source_side and not _talents[side].has("万人传唱"): continue
		var candidates:Array[int]=[]
		for local_slot in range(COLUMNS):
			var slot:int=Board.world_slot_from_local(local_slot,side)
			if not _future_front(g,side,slot): continue
			var d:Dictionary=_dishes[side][slot]
			if int(g["recommendations"].get(d["dish_key"],0))>=Catalog.RECOMMEND_CAP: continue
			candidates.append(slot)
		if not candidates.is_empty():
			var chosen:int=candidates[_skill_rng.randi_range(0,candidates.size()-1)]
			_recommend(g,side,chosen,2,"闻香识味",false,-1,"chef")

func _add_buff(g:Dictionary,key:String,magnitude:int,side:int,slot:int,source:String,source_kind:String="dish") -> void:
	var previous:int=int(g["buffs"].get(key,0))
	if not _unlocked(g) or previous>=magnitude:
		return
	g["buffs"][key]=magnitude
	var data:Dictionary={"side":side_name(side),"slot":slot,"dish_key":_target_key(side,slot),"source":source,"buff":key,"value":magnitude,"buffs":g["buffs"].duplicate(true),"previous_value":previous,"amount":magnitude-previous}
	data.merge(_display_source(side,slot,source_kind),true)
	data["buff_label"]=_buff_label(key)
	_guest_event("buff",g,data)
	if source_kind=="dish": _recommend_from_preference(g,key,side)

func _scoped(g:Dictionary,side:int,slot:int,amount:int,source:String,allow_rear:bool=false) -> bool:
	if not _unlocked(g) or slot<0 or slot>=SLOT_COUNT or (slot>=COLUMNS and not allow_rear):
		return false
	var d:Dictionary=_dishes[side][slot]
	if not _available(d) or not _legal(g,d) or not _target_not_passed(g,slot):
		return false
	var key:=int(d["dish_key"])
	var token: String=str(key)+":"+source
	if g["scoped_sources"].has(token):
		return false
	g["scoped_sources"][token]=true
	g["browse_bonus"][key]=int(g["browse_bonus"].get(key,0))+amount
	_guest_event("scoped_bonus",g,{"side":side_name(side),"slot":slot,"dish_key":key,"card_id":d["id"],"amount":amount,"source":source,"scoped_bonus":g["browse_bonus"][key]})
	return true

func _sale_multiplier(_side:int) -> int:
	return 1

func _recommend(g:Dictionary,side:int,slot:int,amount:int,source:String,allow_rear:bool=false,source_slot:int=-1,source_kind:String="chef",allow_done:bool=false) -> bool:
	if (not _unlocked(g) and not (allow_done and g["status"]=="done_consuming")) or slot<0 or slot>=SLOT_COUNT or (slot>=COLUMNS and not allow_rear):
		return false
	var d:Dictionary=_dishes[side][slot]
	if not _available(d) or not _legal(g,d) or not _target_not_passed(g,slot):
		return false
	var key:=int(d["dish_key"])
	var token:String=str(key)+":"+source
	if g["recommend_sources"].has(token):
		return false
	g["recommend_sources"][token]=true
	var old:=int(g["recommendations"].get(key,0))
	var multiplier:=_sale_multiplier(side)
	var recommend_cap:=Catalog.RECOMMEND_CAP*multiplier
	var total:=mini(recommend_cap,old+amount*multiplier)
	if total<=old:
		return false
	g["recommendations"][key]=total
	var data:Dictionary={"side":side_name(side),"slot":slot,"dish_key":key,"card_id":d["id"],"value":total,"amount":total-old,"source":source,"previous_value":old,"recommend_cap":recommend_cap,"multiplier":multiplier}
	data.merge(_display_source(side,source_slot,source_kind),true)
	_guest_event("recommend",g,data)
	return true

# Add verified identities to the existing public event; retain its old source
# slot field for consumers that only need historical trigger position. A talent
# without a dish origin has no source key/UID, so it cannot masquerade as one.
func _bonus_source(side:int,slot:int,source_slot:int,kind:String) -> Dictionary:
	var true_slot:int=-1 if kind in ["talent","chef"] else source_slot
	var data:Dictionary=_display_source(side,true_slot,kind)
	data["source_slot"]=source_slot
	data["source_uid"]=int(_dishes[side][true_slot].get("uid",-1)) if true_slot>=0 and true_slot<SLOT_COUNT else -1
	data["target_uid"]=int(_dishes[side][slot].get("uid",-1))
	return data

func _bonus(side:int,slot:int,amount:int,source:String,source_slot:int,source_kind:String="dish") -> void:
	var d:Dictionary=_dishes[side][slot]
	if d.is_empty():
		return
	d["battle_bonus"]+=amount
	var data:Dictionary={"source":source,"source_slot":source_slot,"amount":amount,"battle_bonus":d["battle_bonus"]}
	data.merge(_bonus_source(side,slot,source_slot,source_kind),true)
	_dish_event("passive",side,slot,data)

func _promote(side:int,column:int,by_sale:bool=false) -> bool:
	var rear:=COLUMNS+column
	if not Board.is_world_slot_allowed(rear,side) or not _dishes[side][column].is_empty() or not _stocked(_dishes[side][rear]):
		return false
	var d:Dictionary=_dishes[side][rear]
	_dishes[side][rear]={}
	_dishes[side][column]=d
	d["slot"]=column
	var data:Dictionary={"from_slot":rear,"to_slot":column,"by_sale":by_sale}
	if by_sale:
		d["promoted_by_sale"]=true
		# Only actual sale-caused first promotion of an originally rear card.
		# Restoration may produce another rear occupant; it never adds stock.
		if _chef_is(side,"ember","炭团") and int(d["origin_slot"])>=COLUMNS and not bool(d["restored"]) and int(d["bonus_portions"])==0:
			var extra:int=2 if _talents[side].has("长席不歇") else 1
			var attraction_bonus:int=3 if _talents[side].has("长席不歇") else 2
			d["stock"]+=extra
			d["initial_stock"]+=extra
			d["bonus_portions"]=extra
			d["battle_bonus"]+=attraction_bonus
			data.merge({"source":"满锅待客","amount":extra,"base_stock":d["base_stock"],"bonus_portions":extra,"attraction_bonus":attraction_bonus,"battle_bonus":d["battle_bonus"]},true)
	data["card"]=d.duplicate(true)
	_dish_event("promote",side,column,data)
	if by_sale and _talents[side].has("有备无患") and int(d["origin_slot"])>=COLUMNS and not bool(d["restored"]) and not bool(d["rear_promotion_bonus"]):
		d["rear_promotion_bonus"]=true
		_bonus(side,column,2,"有备无患",column,"talent")
	return true

func _shuffle(x:Array) -> void:
	for i in range(x.size()-1,0,-1):
		var j:=_rng.randi_range(0,i)
		var temp=x[i]
		x[i]=x[j]
		x[j]=temp

func _restore_due() -> void:
	var due:Array=[]
	for side in range(2):
		for d in _instances[side].values():
			if int(d["restore_tick"])==_tick:
				due.append({"side":side,"d":d})
	_shuffle(due)
	for entry in due:
		var d:Dictionary=entry["d"]
		var side:=int(entry["side"])
		var column:=int(d["origin_slot"])%COLUMNS
		var slot:=column if _dishes[side][column].is_empty() else column+COLUMNS
		# Single-row corner has only one valid instance. Recovery returns to the
		# now-empty front; never invent a waiting cell, even in release builds.
		if not Board.is_world_slot_allowed(slot,side) or not _dishes[side][slot].is_empty():
			push_error("Restoration has no legal empty cell in its original column")
			d["restore_tick"]=-1
			continue
		d["stock"]=1
		d["restored"]=true
		d["restore_tick"]=-1
		d["slot"]=slot
		_dishes[side][slot]=d
		_dish_event("restore",side,slot,{"card":d.duplicate(true)})

func _spice(d:Dictionary) -> String:
	var real:=String(d.get("equipment",""))
	return real if real!="" else String(d.get("shared_equipment",""))

# Only actual equipment may be a source. The nearest unequipped allied
# recipients are selected by true grid distance; copies never become sources.
func _share_spice(side:int,source:int,target:int) -> void:
	var from_card:Dictionary=_dishes[side][source]
	var to_card:Dictionary=_dishes[side][target]
	to_card["shared_equipment"]=String(from_card["equipment"])
	var data:Dictionary={"source":"连香","source_slot":source,"source_dish_key":from_card["dish_key"],"shared_equipment":to_card["shared_equipment"],"card":to_card.duplicate(true)}
	data.merge(_bonus_source(side,target,source,"equipment"),true)
	_dish_event("spice_shared",side,target,data)

func _opening_spice_sharing() -> void:
	for side in range(2):
		if not _chef_is(side,"plant","藤若"): continue
		var sources:Array[int]=[]
		for i in range(SLOT_COUNT):
			var slot:=Board.world_slot_from_local(i,side)
			var d:Dictionary=_dishes[side][slot]
			if _stocked(d) and String(d.get("equipment",""))!="":
				sources.append(slot)
		# Fair seeded source priority; each recipient may receive at most one
		# shared spice, and is never added to the source list.
		for i in range(sources.size()-1,0,-1):
			var j:=_skill_rng.randi_range(0,i)
			var temp:=sources[i]
			sources[i]=sources[j]
			sources[j]=temp
		for source in sources:
			for repeat in range(2 if _talents[side].has("芳庭") else 1):
				var candidates:Array[int]=[]
				var nearest:int=999
				for local_slot in range(SLOT_COUNT):
					var target:=Board.world_slot_from_local(local_slot,side)
					if target==source or not _stocked(_dishes[side][target]) or not _spice(_dishes[side][target]).is_empty():continue
					var dist:=distance(slot_cell(side,source),slot_cell(side,target))
					if dist<nearest:
						nearest=dist
						candidates.clear()
					if dist==nearest:candidates.append(target)
				if not candidates.is_empty():_share_spice(side,source,candidates[_skill_rng.randi_range(0,candidates.size()-1)])

# Once the deficit first reaches three points, latch for the whole service.
# The bonus is never permanent or applied twice, including restored dishes.
func _refresh_underdog() -> void:
	for side in range(2):
		if _underdog_active[side] or not _talents[side].has("逆风飘香") or _votes[1-side]-_votes[side]<3: continue
		_underdog_active[side]=true
		var amount:int=2
		for d in _instances[side].values():
			d["battle_bonus"]+=amount
			var slot:int=int(d["slot"])
			if slot>=0 and _stocked(d):
				var data:Dictionary={"source":"逆风飘香","source_slot":slot,"amount":amount,"battle_bonus":d["battle_bonus"],"talent_active":true}
				data.merge(_bonus_source(side,slot,slot,"talent"),true)
				_dish_event("passive",side,slot,data)

func _opening_bonuses() -> void:
	for side in range(2):
		for slot in range(SLOT_COUNT):
			var d:Dictionary=_dishes[side][slot]
			if not _stocked(d): continue
			if _spice(d)=="聚香炉": _bonus(side,slot,1,"聚香炉",slot,"equipment")
			if d["id"]=="qingquangeng" and bool(d.get("acid",false)): _bonus(side,slot,_skill_value(d),"qingquangeng",slot)
		if _talents[side].has("邻摊搭手"):
			var pairs:Array[Vector2i]=[]
			for col in range(COLUMNS-1):
				for row in range(2):
					var a:=Board.world_slot_from_local(row*COLUMNS+col,side)
					var b:=Board.world_slot_from_local(row*COLUMNS+col+1,side)
					if _stocked(_dishes[side][a]) and _stocked(_dishes[side][b]) and _dishes[side][a].get("cuisine","")!=_dishes[side][b].get("cuisine",""):
						pairs.append(Vector2i(a,b))
			var hit:Array[int]=[]
			for pair in pairs:
				for slot in [pair.x,pair.y]:
					if slot not in hit:hit.append(slot)
			for slot in hit:_bonus(side,slot,1,"邻摊搭手",slot,"talent")
		for slot in range(SLOT_COUNT):
			var d:Dictionary=_dishes[side][slot]
			if not _stocked(d):continue
			var rule:Dictionary=d.get("skill_rule",{})
			if _talents[side].has("后厨支援") and bool(rule.get("support",false)) and rule.get("trigger","")=="active":_bonus(side,slot,2,"后厨支援",slot,"talent")
			if _talents[side].has("名厨招客") and int(d.get("tier",1))>=3:_bonus(side,slot,1,"名厨招客",slot,"talent")

func _advance_movement() -> void:
	for g in _guests:
		match String(g["status"]):
			"pending":
				if int(g["entry_tick"])==_tick:
					g["status"]="browsing"
					_guest_event("enter",g,{"name":g["name"],"preferred":g["preferred"],"forbidden":g["forbidden"],"max_consumptions":g["max_consumptions"],"consumption_count":0,"buffs":{}})
			"browsing":
				var step:=1 if g["direction"]=="L" else -1
				g["road_index"]=clampi(int(g["road_index"])+step,0,ROAD.size()-1)
				_guest_event("move",g,{"mode":"browse"})

func _nearest_unlocked(side:int,slot:int,radius:int,count:int) -> Array[Dictionary]:
	var origin:=slot_cell(side,slot)
	var candidates:Array[Dictionary]=[]
	for g in _guests:
		if _unlocked(g) and distance(origin,ROAD[int(g["road_index"])])<=radius:
			candidates.append(g)
	candidates.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		var da:=distance(origin,ROAD[int(a["road_index"])])
		var db:=distance(origin,ROAD[int(b["road_index"])])
		if da!=db: return da<db
		return int(a["guest_id"])<int(b["guest_id"]))
	return candidates.slice(0,count)

func _nearest_stocked(side:int,from_slot:int,count:int,radius:int=3,savory:bool=false) -> Array[int]:
	var slots:Array[int]=[]
	var origin:=slot_cell(side,from_slot)
	for slot in range(COLUMNS):
		if slot==from_slot: continue
		var d:Dictionary=_dishes[side][slot]
		if _available(d) and (radius<0 or distance(origin,slot_cell(side,slot))<=radius) and (not savory or not bool(d.get("dessert",false))):
			slots.append(slot)
	slots.sort_custom(func(a:int,b:int)->bool:
		var da:=distance(origin,slot_cell(side,a))
		var db:=distance(origin,slot_cell(side,b))
		return Board.local_slot_from_world(a,side)<Board.local_slot_from_world(b,side) if da==db else da<db)
	return slots.slice(0,count)

func _skill_value(d:Dictionary) -> int:
	return Catalog.skill_stat(d.get("skill_rule",{}),int(d.get("level",1)),"value")

func _skill_radius(d:Dictionary) -> int:
	return Catalog.skill_stat(d.get("skill_rule",{}),int(d.get("level",1)),"radius")

func _skill_limit(d:Dictionary) -> int:
	return Catalog.skill_stat(d.get("skill_rule",{}),int(d.get("level",1)),"limit")

func _skill_bonus(d:Dictionary) -> int:
	return Catalog.skill_stat(d.get("skill_rule",{}),int(d.get("level",1)),"bonus")

func _skill_restock_ticks(d:Dictionary) -> int:
	var rule:Dictionary=d.get("skill_rule",{})
	var lvl:int=int(d.get("level",1))
	var seconds:float=float(rule.get("delay",2))
	if lvl>=12: seconds=float(rule.get("elite_delay",rule.get("high_delay",seconds)))
	elif lvl>=6: seconds=float(rule.get("high_delay",seconds))
	return maxi(1,roundi(seconds*TICKS_PER_SECOND))

func _actives() -> void:
	for side in range(2):
		for local_slot in range(SLOT_COUNT):
			var slot:int=Board.world_slot_from_local(local_slot,side)
			var d:Dictionary=_dishes[side][slot]
			if not _stocked(d) or String(d.get("skill_rule",{}).get("trigger",""))!="active":
				continue
			var id:=String(d["id"])
			var params:Dictionary=d["skill_rule"]
			if slot>=COLUMNS and not bool(params.get("support",false)):
				continue
			var seconds:=int(params["interval"])
			if _talents[side].has("满街飘香"): seconds=maxi(1,seconds-1)
			if bool(d.get("cuixiangjing",false)): seconds=maxi(1,seconds-1)
			if _tick%(seconds*TICKS_PER_SECOND)!=0: continue
			var radius:=_skill_radius(d)
			var key:=String(params.get("buff",""))
			var value:=_skill_value(d)
			var suitable:=_nearest_unlocked(side,slot,radius,_guests.size())
			if id=="luxindadun" and _votes[side]==0: suitable.clear()
			_dish_event("active",side,slot,{"buff":key,"buff_label":_buff_label(key),"value":value,"radius":radius,"targets":suitable.size(),"source":id,"interval":seconds})
			if _talents[side].has("精灵开场") and not bool(d["active_opened"]):
				d["active_opened"]=true
				_bonus(side,slot,2,"精灵开场",slot,"talent")
			for g in suitable:
				if key!="":
					_add_buff(g,key,value,side,slot,id)
				elif id=="luxindadun" and _votes[side]>0:
					_scoped(g,side,slot,value,id,true)
				elif id=="fenglingchuan":
					_recommend(g,side,slot%COLUMNS+(1 if g["direction"]=="L" else -1),value,str(d["dish_key"])+":"+id,false,slot,"dish")
				elif id in ["liuxingtang","xingheyan"]:
					for neighbor in [slot%COLUMNS-1,slot%COLUMNS+1]:
						_recommend(g,side,int(neighbor),value,str(d["dish_key"])+":"+id,false,slot,"dish")

func _browse_dish(g:Dictionary,side:int,slot:int) -> void:
	var d:Dictionary=_dishes[side][slot]
	var visible:=_stocked(d)
	var key:=_target_key(side,slot)
	var candidate:=_available(d) and _legal(g,d)
	var ord:=_ordinal(g,slot)
	if candidate and not g["seen_dishes"].has(key):
		g["seen_dishes"].append(key)
		var prior:=int(d["browse_count"])
		d["browse_count"]+=1
		var id:=String(d["id"])
		var previous_col:=slot+(-1 if g["direction"]=="L" else 1)
		var saw_previous:bool=g["seen_legal"][side].has(previous_col)
		match id:
			"guihuabing":
				if int(g["buffs"].get("dessert",0))==0: _scoped(g,side,slot,_skill_value(d),id)
			"yunzhilao":
				if g["forbidden"]=="dessert": _scoped(g,side,slot,_skill_value(d),id)
			"qionghuashuangsu":
				if int(g["buffs"].get("dessert",0))>0: _scoped(g,side,slot,_skill_value(d),id)
			"yuetanliangfen":
				if not bool(d.get("acid",false)) and prior<_skill_limit(d): _scoped(g,side,slot,_skill_value(d),id)
			"zhimaibao":
				if _votes[side]>0: _scoped(g,side,slot,_skill_value(d),id)
			"lvmaibing":
				_recommend(g,side,slot+(1 if g["direction"]=="L" else -1),_skill_value(d),str(key)+":"+id,false,slot,"dish")
				if _skill_bonus(d)>0: _scoped(g,side,slot,_skill_bonus(d),id+":elite")
			"mulutuan":
				if saw_previous: _scoped(g,side,slot,_skill_value(d),id)
			"yueguikaoyu":
				if ord>=COLUMNS-2: _scoped(g,side,slot,_skill_value(d),id)
		if prior==0:
			if bool(d.get("zhuixiangzi",false)):
				_recommend(g,side,slot+(1 if g["direction"]=="L" else -1),2,str(key)+":zhuixiangzi",false,slot,"seasoning")
			if bool(d.get("houxixingzi",false)) and bool(d["promoted_by_sale"]):
				_recommend(g,side,slot,2,str(key)+":houxixingzi",false,slot,"seasoning")
		if id=="xingxiegao" and int(g["recommendations"].get(key,0))>0:
			_scoped(g,side,slot,_skill_value(d),id)
		if bool(d.get("front_road",d.get("early_route",false))) and ord<2:
			_scoped(g,side,slot,2,"前路")
		match _spice(d):
			"迎宾结":
				if prior==0: _scoped(g,side,slot,2,"迎宾结")
			"导览铃":
				if prior<2: _recommend(g,side,slot+(1 if g["direction"]=="L" else -1),1,str(key)+":导览铃",false,slot,"spice")
			"后味盏":
				if ord>=COLUMNS-2: _scoped(g,side,slot,2,"后味盏")
		g["seen_legal"][side][slot]=key
		if bool(d.get("dessert",false)) and not g["seen_sweets"][side].has(id):
			g["seen_sweets"][side].append(id)
		g["candidates"].append(key)
	_guest_event("browse",g,{"side":side_name(side),"slot":slot,"dish_key":key,"visible":visible,"candidate":candidate,"forbidden":visible and not _legal(g,d),"forbidden_keyword":String(g.get("forbidden","")) if visible and not _legal(g,d) else "","card_id":String(d.get("id","")),"scoped_bonus":int(g["browse_bonus"].get(key,0))})

func _effective(g:Dictionary,key:int) -> int:
	var side:=floori(float(key)/SLOT_COUNT)
	var d:Dictionary=_instances[side].get(key,{})
	var slot:=int(d.get("slot",-1))
	if slot<0 or slot>=COLUMNS or not _available(d) or not _legal(g,d):
		return -1
	var score:=int(d["attraction"])+int(d["battle_bonus"])+int(g["browse_bonus"].get(key,0))+int(g["recommendations"].get(key,0))
	var dessert:=bool(d.get("dessert",false))
	var acid:=bool(d.get("acid",false))
	if dessert:
		score+=(1 if g["preferred"]=="dessert" else 0)+int(g["buffs"].get("dessert",0))
	elif g["preferred"]=="savory": score+=1
	if acid:
		score+=(1 if g["preferred"]=="acid" else 0)+int(g["buffs"].get("acid",0))
	else:
		score+=(1 if g["preferred"]=="plain" else 0)+int(g["buffs"].get("plain",0))
	match String(d["id"]):
		"bingjingpinpan":
			if (acid and int(g["buffs"].get("acid",0))>0) or (not acid and int(g["buffs"].get("plain",0))>0):
				score+=_skill_value(d)
		"yingyuebaiweiguo":
			if int(g["buffs"].get("acid",0))>0 and int(g["buffs"].get("plain",0))>0:
				score+=_skill_value(d)
	match _spice(d):
		"双人筷":
			if int(g["consumption_count"])>=1 and int(g["consumption_count"])<int(g["max_consumptions"]): score+=3
		"素心碟":
			if not dessert and not acid and g["preferred"] in ["savory","plain"]: score+=3
	return score

func _leave(g:Dictionary,reason:String) -> void:
	_guest_event("leave",g,{"reason":reason,"consumption_count":g["consumption_count"]})
	g["status"]="finished"
	g["target_side"]=-1
	g["target_slot"]=-1
	g["buffs"].clear()

func _browse_and_choose() -> void:
	var arrivals:Array=[]
	for g in _guests:
		if not _unlocked(g): continue
		var index:=int(g["road_index"])
		var slot:=BROWSE.find(index)
		if slot>=0 and _ordinal(g,slot)>int(g["last_ordinal"]):
			arrivals.append(g)
		elif (g["direction"]=="L" and index==ROAD.size()-1) or (g["direction"]=="R" and index==0):
			_leave(g,"street_end")
	_shuffle(arrivals)
	for g in arrivals:
		var slot:=BROWSE.find(int(g["road_index"]))
		var ordinal:=_ordinal(g,slot)
		g["requirement"]=maxi(1,int(g["initial_requirement"])-ordinal)
		g["candidates"]=[]
		# Both cards are evaluated before any reservation in this comparison.
		_browse_dish(g,0,slot)
		_browse_dish(g,1,slot)
		var scores:Dictionary={"A":-1,"B":-1}
		for side in range(2):
			var key:=_target_key(side,slot)
			if g["candidates"].has(key):
				scores[side_name(side)]=_effective(g,key)
		var maximum:=maxi(int(scores["A"]),int(scores["B"]))
		g["last_ordinal"]=ordinal
		var tied:Array=[]
		if maximum>=int(g["requirement"]):
			for side in range(2):
				if int(scores[side_name(side)])==maximum: tied.append(side)
		var chosen:int=-1
		if not tied.is_empty(): chosen=int(tied[0] if tied.size()==1 else tied[_rng.randi_range(0,tied.size()-1)])
		_guest_event("compare",g,{"slot":slot,"column":slot,"scores":scores,"decision":"pass" if chosen<0 else ("tie" if tied.size()>1 else "lock"),"chosen_side":"" if chosen<0 else side_name(chosen),"ordinal":ordinal})
		if chosen<0:
			for side in range(2):
				# A blocked/fully reserved empty front can redirect a guest who
				# really passed this column; never steal an already locked guest.
				if not _chef_is(side,"fox","叶巡") or _available(_dishes[side][slot]): continue
				var target:=_next_front(g,side,slot,COLUMNS if _talents[side].has("曲街寻香") else 1)
				if target>=0: _recommend(g,side,target,2,"香径",false,-1,"chef")
			continue
		var d:Dictionary=_dishes[chosen][slot]
		d["reserved"]+=1
		g["target_side"]=chosen
		g["target_slot"]=slot
		g["status"]="eating"
		g["consume_tick"]=_tick+EAT_TICKS
		_guest_event("reserve",g,{"side":side_name(chosen),"slot":slot,"card_id":d["id"],"dish_key":d["dish_key"],"score":maximum,"stock_remaining":d["stock"],"initial_stock":d["initial_stock"],"reserved":d["reserved"],"target_road_index":BROWSE[slot],"eat_ticks":EAT_TICKS})

func _relay_target(side:int,slot:int) -> int:
	var rear:=slot+COLUMNS
	if Board.is_world_slot_allowed(rear,side) and _available(_dishes[side][rear]): return rear
	var candidates:=_nearest_stocked(side,slot,1)
	return -1 if candidates.is_empty() else int(candidates[0])

func _consume_passives(side:int,slot:int,g:Dictionary) -> void:
	var d:Dictionary=_dishes[side][slot]
	var id:=String(d["id"])
	var scale:=_sale_multiplier(side)
	var first:=int(d["consumed_count"])==1
	match id:
		"huagao":
			for guest in _nearest_unlocked(side,slot,_skill_radius(d),int(d["skill_rule"].get("max_targets",1))):
				_add_buff(guest,"dessert",_skill_value(d)*scale,side,slot,id)
		"biyuniang":
			for guest in _nearest_unlocked(side,slot,_skill_radius(d),int(d["skill_rule"].get("max_targets",2))):
				_add_buff(guest,"acid",_skill_value(d)*scale,side,slot,id)
		"milujinggeng","mizhili":
			if id=="milujinggeng" or first:
				for target in _nearest_stocked(side,slot,1,_skill_radius(d),true):
					_bonus(side,target,_skill_value(d)*scale,id,slot)
		"kaozaojianbing":
			for target in _nearest_stocked(side,slot,int(d["skill_rule"]["max_targets"]),_skill_radius(d)):
				_bonus(side,target,_skill_value(d)*scale,id,slot)
		"chilushengyan":
			for target in _nearest_stocked(side,slot,int(d["skill_rule"]["max_targets"]),_skill_radius(d)):
				_bonus(side,target,_skill_value(d)*scale,id,slot)
	if first:
		if bool(d.get("nuanguolu",false)):
			var rear:=slot+COLUMNS
			if Board.is_world_slot_allowed(rear,side) and _available(_dishes[side][rear]):
				_bonus(side,rear,1*scale,"nuanguolu",slot,"seasoning")
				for guest in _nearest_unlocked(side,slot,3,_guests.size()):
					if _recommend(guest,side,rear,1,str(d["dish_key"])+":nuanguolu",true,slot,"seasoning"): break
		if bool(d.get("shunchaoxiang",false)):
			_recommend(g,side,slot+(1 if g["direction"]=="L" else -1),2,str(d["dish_key"])+":shunchaoxiang",false,slot,"seasoning")
		if bool(d.get("tianxiangnianglu",false)) and bool(d.get("dessert",false)):
			for guest in _nearest_unlocked(side,slot,3,2):
				_add_buff(guest,"dessert",2*scale,side,slot,"tianxiangnianglu","seasoning")
		if bool(d.get("suanqingjiaoxiang",false)) and bool(d.get("acid",false)):
			for guest in _nearest_unlocked(side,slot,3,2):
				_add_buff(guest,"plain",2*scale,side,slot,"suanqingjiaoxiang","seasoning")
	if first and bool(d.get("relay",false)):
		var target:=_relay_target(side,slot)
		if target>=0: _bonus(side,target,2*scale,"接力",slot,"seasoning")
	if first and _spice(d)=="回味盘":
		var target:=_relay_target(side,slot)
		if target>=0: _bonus(side,target,2*scale,"回味盘",slot,"equipment")
	if _talents[side].has("后发制人") and _votes[side]==1:
		for target in range(SLOT_COUNT):
			if _available(_dishes[side][target]):_bonus(side,target,1,"后发制人",slot,"talent")
	for local_slot in range(SLOT_COUNT):
		var target_slot:int=Board.world_slot_from_local(local_slot,side)
		var other:Dictionary=_dishes[side][target_slot]
		if target_slot==slot or not _available(other):
			continue
		var other_id:=String(other["id"])
		if target_slot>=COLUMNS and not bool(other.get("skill_rule",{}).get("support",false)):
			continue
		var amount:int=0
		var cap:int=0
		match other_id:
			"baihuapan":
				if bool(d.get("dessert",false)): amount=_skill_value(other);cap=_skill_limit(other)
			"luhuobing":
				amount=_skill_value(other);cap=_skill_limit(other)
			"kaishitang":
				amount=_skill_value(other);cap=_skill_limit(other)
			"jiuzaoyan":
				amount=_skill_value(other);cap=_skill_limit(other)
			"wuquanmian":
				if bool(d.get("acid",false)): amount=_skill_value(other);cap=_skill_limit(other)
			"hongtaodunyang":
				_recommend(g,side,target_slot,_skill_value(other),str(other["dish_key"])+":"+other_id,false,target_slot,"dish")
				if _skill_bonus(other)>0: _scoped(g,side,target_slot,_skill_bonus(other)*scale,other_id+":high")
			"wanluquanxi":
				if int(other["passive_count"])<_skill_limit(other):
					var targets:=_nearest_stocked(side,target_slot,int(other["skill_rule"]["max_targets"]),_skill_radius(other))
					if not targets.is_empty():
						other["passive_count"]+=1
						for target in targets:
							_bonus(side,target,_skill_value(other)*scale,other_id,target_slot)
			"yunqichaxi":
				if bool(d.get("dessert",false)) and int(other["passive_count"])<_skill_limit(other):
					for guest in _nearest_unlocked(side,target_slot,_skill_radius(other),_guests.size()):
						if _scoped(guest,side,target_slot,_skill_value(other)*scale,other_id,true):
							other["passive_count"]+=1
							break
			"qiancengyunta":
				if bool(d.get("dessert",false)) and int(other["passive_count"])<_skill_limit(other):
					var count:int=0
					for guest in _nearest_unlocked(side,target_slot,_skill_radius(other),_guests.size()):
						if guest["seen_sweets"][side].size()>=2 and _scoped(guest,side,target_slot,_skill_value(other)*scale,other_id):
							count+=1
							if count>=int(other["skill_rule"]["max_targets"]): break
					if count>0: other["passive_count"]+=1
			"xunyepinpan":
				if first and absi(target_slot%COLUMNS-slot)<=1 and int(other["passive_count"])<_skill_limit(other):
					var count:int=0
					for guest in _nearest_unlocked(side,target_slot,_skill_radius(other),_guests.size()):
						if _recommend(guest,side,target_slot,_skill_value(other),str(other["dish_key"])+":"+other_id,target_slot==slot+COLUMNS,target_slot,"dish"):
							count+=1
							if count>=int(other["skill_rule"]["max_targets"]): break
					if count>0: other["passive_count"]+=1
		if cap>0 and int(other["passive_count"])<cap:
			other["passive_count"]+=1
			_bonus(side,target_slot,amount*scale,other_id,slot)

func _other_dish_has_sold(side:int,d:Dictionary) -> bool:
	# With multiple portions, counting all side sales would mistake this dish's
	# own earlier servings for the required sale by another real dish.
	for other:Dictionary in _instances[side].values():
		if other["dish_key"]!=d["dish_key"] and int(other["consumed_count"])>0:
			return true
	return false

func _try_restore(side:int,slot:int,d:Dictionary,g:Dictionary) -> void:
	if int(d["stock"])!=0 or bool(d["restored"]) or int(d["restore_tick"])>=0 or _restore_counts[side]>=Catalog.RESTOCK_PER_SIDE:
		return
	var delay:int=0
	var id:=String(d["id"])
	if bool(d.get("restock",false)) or (bool(d.get("slow_restock",d.get("conditional_restock",false))) and _other_dish_has_sold(side,d)):
		delay=2*TICKS_PER_SECOND
	if (id=="shuangzhanhui" and bool(d["promoted_by_sale"])) or (id=="xuxingdun" and int(g["recommendations"].get(d["dish_key"],0))>0):
		var skill_delay:=_skill_restock_ticks(d)
		delay=mini(delay,skill_delay) if delay>0 else skill_delay
	if _spice(d)=="回火架" and _ordinal(g,slot)<2:
		if delay==0: delay=4*TICKS_PER_SECOND
	if delay>0:
		d["restore_tick"]=_tick+delay
		_restore_counts[side]+=1
		_dish_event("restock_scheduled",side,slot,{"restore_tick":d["restore_tick"],"delay_ticks":delay,"restore_count":_restore_counts[side]})

func _consume_arrivals() -> void:
	var arrivals:Array=[]
	for g in _guests:
		if g["status"]=="eating" and int(g["consume_tick"])==_tick:
			arrivals.append(g)
	_shuffle(arrivals)
	for g in arrivals:
		var side:=int(g["target_side"])
		var slot:=int(g["target_slot"])
		var d:Dictionary=_dishes[side][slot]
		assert(_stocked(d) and int(d["reserved"])>0,"Reserved portion vanished")
		d["stock"]-=1
		d["reserved"]-=1
		d["consumed_count"]+=1
		g["consumption_count"]+=1
		_votes[side]+=1
		var cuisine:=String(d.get("cuisine",""))
		if not cuisine.is_empty(): _cuisine_sales[side][cuisine]=int(_cuisine_sales[side].get(cuisine,0))+1
		var has_more:=int(g["consumption_count"])<int(g["max_consumptions"])
		g["status"]="browsing" if has_more else "done_consuming"
		_guest_event("consume",g,{"side":side_name(side),"slot":slot,"card_id":d["id"],"dish_key":d["dish_key"],"stock_remaining":d["stock"],"initial_stock":d["initial_stock"],"reserved":d["reserved"],"dessert":bool(d.get("dessert",false)),"acid":bool(d.get("acid",false)),"cuisine":cuisine,"consumption_count":g["consumption_count"],"votes_by_side":{"A":_votes[0],"B":_votes[1]}})
		_refresh_underdog()
		if _talents[side].has("买一送一"):
			var candidates:Array[int]=[]
			for ts in range(SLOT_COUNT):
				if ts!=slot and _available(_dishes[side][ts]):candidates.append(ts)
			if not candidates.is_empty():
				var target:int=candidates[_skill_rng.randi_range(0,candidates.size()-1)]
				_bonus(side,target,1,"买一送一",slot,"talent")
		if _talents[side].has("续杯邀请"):
			# Full guests may receive the invitation, but remain done_consuming and
			# exit immediately; a recommendation cannot create another portion.
			var target:=_next_front(g,side,slot,COLUMNS,true)
			if target>=0: _recommend(g,side,target,2,"续杯邀请",false,slot,"talent",true)
		_consume_passives(side,slot,g)
		if int(d["stock"])==0:
			_dish_event("sold_out",side,slot)
			_try_restore(side,slot,d,g)
			_dishes[side][slot]={}
			d["slot"]=-1
			_promote(side,slot,true)
		g["target_side"]=-1
		g["target_slot"]=-1
		g["consume_tick"]=-1
		if not has_more: _leave(g,"capacity_reached")

func _all_finished() -> bool:
	for g in _guests:
		if g["status"]!="finished": return false
	return true

## Caller-owned arrays are immutable inputs. Battle talents, chef IDs and round number are locked.
func simulate(side_a:Array,side_b:Array,guest_specs:Array,options:Dictionary={}) -> Dictionary:
	_events=[]
	_guests=[]
	_votes=[0,0]
	_restore_counts=[0,0]
	_cuisine_sales=[{},{}]
	_underdog_active=[false,false]
	_rng.seed=_seed
	_skill_rng.seed=_seed ^ 0x6a1b3c57
	_tick=0
	_pair_id=options.get("match_pair_id","")
	_round_number=int(options.get("round_number",1))
	if side_a.size()!=SLOT_COUNT or side_b.size()!=SLOT_COUNT:
		return {"ok":false,"error":"Each side must have exactly sixteen slots"}
	for side in range(2):
		var slots:Array=side_a if side==0 else side_b
		for index in range(SLOT_COUNT):
			var d:Variant=slots[index]
			if not d is Dictionary or (not d.is_empty() and (not d.has("id") or int(d.get("level",1))<1 or int(d.get("tier",1))<1)):
				return {"ok":false,"error":"Invalid dish snapshot"}
			if not d.is_empty() and not Board.is_world_slot_allowed(index,side):
				return {"ok":false,"error":"Inner-corner rear slot is unavailable"}
	_instances=[{},{}]
	_dishes=[_prepare_dishes(side_a,0),_prepare_dishes(side_b,1)]
	_talents=[options.get("talents_a",[]).duplicate(),options.get("talents_b",[]).duplicate()]
	_chefs=[options.get("chef_a",options.get("chef_id_a","")),options.get("chef_b",options.get("chef_id_b",""))]
	if not _prepare_guests(guest_specs):
		return {"ok":false,"error":"Invalid guest species, direction or entry tick"}
	_opening_spice_sharing()
	for side in range(2):
		for column in range(COLUMNS): _promote(side,column)
	_opening_bonuses()
	while not _all_finished() and _tick<MAX_TICKS:
		_advance_movement()
		_restore_due()
		_actives()
		_browse_and_choose()
		_consume_arrivals()
		_tick+=1
	if not _all_finished():
		return {"ok":false,"error":"Simulation guard exceeded; unresolved guests","events":_events.duplicate(true)}
	var last_tick:=maxi(0,_tick-1)
	_tick=last_tick
	var winner:String="tie" if _votes[0]==_votes[1] else ("A" if _votes[0]>_votes[1] else "B")
	_event("finish",{"winner":winner,"votes_by_side":{"A":_votes[0],"B":_votes[1]}})
	return {"ok":true,"votes_a":_votes[0],"votes_b":_votes[1],"winner":winner,"cuisine_sales_a":_cuisine_sales[0].duplicate(true),"cuisine_sales_b":_cuisine_sales[1].duplicate(true),"events":_events.duplicate(true),"dishes_a":_dishes[0].duplicate(true),"dishes_b":_dishes[1].duplicate(true),"dish_instances_a":_instances[0].values().duplicate(true),"dish_instances_b":_instances[1].values().duplicate(true),"guests":_guests.duplicate(true),"duration_ticks":last_tick}
