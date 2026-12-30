extends RefCounted
## Full offline market & ownership; MatchState owns timing and battle.
signal changed()
signal phase_changed(phase: String)
signal consumed(slot_index: int, votes: int)
signal leveled_up(level: int)
signal player_leveled_up(seat: int, level: int)
signal seasoning_applied(payload:Dictionary)
signal rare_spice_awarded(payload:Dictionary)
signal dish_awakened(payload:Dictionary)
# Local-only, transactional presentation feedback. Never include CPU/private boards.
signal dish_growth_applied(payload:Dictionary)

const Catalogue := preload("res://scripts/gameplay/production_catalog.gd")
const CARDS := Catalogue.CARDS
const GUESTS := Catalogue.GUESTS
const ODDS := Catalogue.ODDS_BY_LEVEL
const XP_THRESHOLDS := Catalogue.XP_THRESHOLDS
const Board := preload("res://scripts/gameplay/board_rules.gd")
const PLACEMENT_LIMITS := Board.PLACEMENT_LIMITS
const DISH_LIMITS := Catalogue.DISH_LIMITS
const SLOT_COUNT := Board.SLOT_COUNT
const MARKET_COUNT := Catalogue.MARKET_COUNT
const HAND_CAPACITY := Catalogue.HAND_CAPACITY
const PHASE_SELECTION := "selection"
const PHASE_PREP := "prep"
const PHASE_SERVICE := "service"
const PHASE_RESULT := "result"
const PHASE_FINISHED := "finished"
const CUISINES := Catalogue.CUISINES
const TALENTS := Catalogue.TALENTS
const EQUIPMENT := Catalogue.EQUIPMENT
const CHEFS := Catalogue.CHEFS

var players: Array = []
var phase: String = PHASE_SELECTION
var round_number: int = 1
var day: int = 1
var meal_name: String = "早餐"
var banned_cuisine: String = ""
var _rng_shop := RandomNumberGenerator.new()
# Rare spice grants use an independent deterministic stream; shop and guest draws do not shift.
var _rng_spice := RandomNumberGenerator.new()
# Target selection is deterministic but independent from market stock, spawns and rare spices.
var _rng_seasoning_targets := RandomNumberGenerator.new()
var _uid: int = 1
var _pending_awaken_events:Array=[]
var _pending_growth_events:Array=[]
var _dispatching_growth_events:bool=false
# Test-only override; normal game always uses the catalogue probability.
var market_seasoning_percent_for_test: int = -1
# Immutable initial seats; used by all draw/stock projections even after elimination.
var pool_player_count:int=Catalogue.DEFAULT_PLAYER_COUNT
# Human-only independent time allowance for the currently outstanding mandatory offer.
var choice_seconds_left:float=0.0
var ready_seconds_left:float=0.0
const TEMPORARY_DISH_FLAGS := ["acid","relay","front_road","slow_restock","restock",
	"zhuixiangzi","nuanguolu","cuixiangjing","shunchaoxiang","tianxiangnianglu","suanqingjiaoxiang","houxixingzi","liuxiangfeng"]

var market: Array:
	get: return players[0]["market"] if not players.is_empty() else []
var hand: Array:
	get: return players[0]["hand"] if not players.is_empty() else []
var slots: Array:
	get: return players[0]["slots"] if not players.is_empty() else []
var own_board_slots: Array:
	get: return slots
var gold: int:
	get: return int(players[0]["gold"]) if not players.is_empty() else 0
var xp: int:
	get: return int(players[0]["xp"]) if not players.is_empty() else 0
var chef_level: int:
	get: return int(players[0]["chef_level"]) if not players.is_empty() else 1
var xp_to_next: int:
	get: return int(players[0]["xp_to_next"]) if not players.is_empty() else 8
var upgrade_cost: int:
	get: return get_upgrade_cost(0)
var talent_offer: Array:
	get: return players[0]["talent_offer"] if not players.is_empty() else []
var talent_pending: int:
	get: return int(players[0]["talent_pending"]) if not players.is_empty() else 0
var placement_limit: int:
	get: return int(players[0]["placement_limit"]) if not players.is_empty() else PLACEMENT_LIMITS[0]
var tier_probabilities: Array:
	get: return players[0]["tier_probabilities"] if not players.is_empty() else [100,0,0,0,0]
var free_refreshes: int:
	get: return int(players[0]["free_refreshes"]) if not players.is_empty() else 0
var talents: Array:
	get: return players[0]["talents"] if not players.is_empty() else []
var equipment_inventory: Array:
	get: return players[0]["equipment_inventory"] if not players.is_empty() else []
# Legacy internal getters remain inert; v0.3.1 has no choice modal.
var equipment_offer: Array:
	get: return []
var recruit_offer: Array:
	get: return players[0]["recruit_offer"] if not players.is_empty() else []
var recruit_offer_kind:String:
	get: return String(players[0]["recruit_offer_kind"]) if not players.is_empty() else ""
var special_refresh_count:int:
	get: return players[0]["special_refresh_vouchers"].size() if not players.is_empty() else 0
var special_refresh_tier:int:
	get: return int(players[0]["special_refresh_vouchers"][0]) if special_refresh_count>0 else 0
var transfer_levels:int:
	get: return int(players[0]["transfer_levels"]) if not players.is_empty() else 0
var last_rare_spice: String:
	get: return String(players[0]["last_rare_spice"]) if not players.is_empty() else ""
var last_rare_spice_round: int:
	get: return int(players[0]["last_rare_spice_round"]) if not players.is_empty() else 0

func _new_player(seat: int) -> Dictionary:
	# Legacy private bookkeeping key names are retained for test/fixture
	# compatibility. The *_paid_* counters below now count eligible events
	# regardless of cost; paid receipts/value are diagnostics only.
	return {
		"seat":seat,"id":seat,"player_id":seat,"name":"玩家" if seat==0 else "电脑 %d"%seat,"is_cpu":seat!=0,
		"chef_id":"","chef_name":"","chef_confirmed":false,
		"hp":Catalogue.STARTING_HP,"gold":Catalogue.STARTING_GOLD,"xp":0,"chef_level":1,"xp_to_next":XP_THRESHOLDS[0],
		"placement_limit":PLACEMENT_LIMITS[0],"tier_probabilities":[100,0,0,0,0],"free_refreshes":1,
		"market":[{},{},{},{}],"hand":[],"slots":Board.empty_slots(),
		"talents":[],"talent_offer":[],"talent_pending":0,"equipment_inventory":[],"equipment_offer":[],"equipment_pending":0,"last_rare_spice":"","last_rare_spice_round":0,
		"reserved_next":[],"reserved_market":[],"recruit_offer":[],"recruit_offer_kind":"",
		"special_refresh_vouchers":[],"transfer_levels":0,"last_cuisine_sales":{},"last_three_cuisine_exclusive":false,"last_locked_gold":0,"paid_used_seasonings":[],"alive":true,"rank":0,"confirmed":false,
		"locked_slots":Board.empty_slots(),"locked_talents":[],"locked_chef_id":"",
		"purchase_count":0,"refund_used":false,"effects_triggered":{},"retention_candidates":{},
		"talent_paid_seasonings":0,
		"talent_xp_spent":0,"talent_xp_awarded":false,
		"seasoning_names":[],"last_seasoning_names":[],"seasoning_limits":{},
		"paid_merge_names":[],"last_paid_merge_names":[],"last_sweet_sales":0,"last_sweet_names":[],
		"last_votes":0,"last_opponent_votes":0,"last_outcome":"","last_damage":0,"last_settled_round":0,"last_round_summary":{},
		"cpu_actions":0,"cpu_positioned":false,"awakening_trimmed":[]
	}

func _valid_seat(seat: int) -> bool:
	return seat>=0 and seat<players.size()

func _alive(seat: int) -> bool:
	return _valid_seat(seat) and bool(players[seat]["alive"])

func _valid_slot(index: int) -> bool:
	return index>=0 and index<SLOT_COUNT

func _valid_local_slot(index:int) -> bool:
	return Board.is_local_slot_allowed(index)

func _valid_market(index: int) -> bool:
	return index>=0 and index<MARKET_COUNT

func _has_pending_choice(seat:int=0)->bool:
	return _valid_seat(seat) and (not players[seat]["recruit_offer"].is_empty() or not players[seat]["talent_offer"].is_empty())

func _begin_choice_if_needed(seat:int)->void:
	if seat!=0:return
	if not _has_pending_choice(0):choice_seconds_left=0.0
	elif choice_seconds_left<=0.0:
		choice_seconds_left=Catalogue.MANDATORY_CHOICE_SECONDS
		ready_seconds_left=0.0

func _can_trade(seat: int) -> bool:
	return _alive(seat) and (phase==PHASE_PREP or phase==PHASE_SERVICE) and not _has_pending_choice(seat) and (seat!=0 or ready_seconds_left<=0.0)

# Preparing includes a mandatory pending selection. Ordinary card operations
# remain locked while the selection is pending; timing and CPU still advance.
func _can_prepare(seat:int) -> bool:
	return _alive(seat) and phase==PHASE_PREP and not bool(players[seat]["confirmed"])

func _can_play(seat: int) -> bool:
	return _can_prepare(seat) and not _has_pending_choice(seat) and (seat!=0 or ready_seconds_left<=0.0)

func _new_card(id: String) -> Dictionary:
	var card: Dictionary=CARDS[id].duplicate(true)
	card["id"]=id
	card["uid"]=_uid
	_uid+=1
	card["level"]=1
	card["attraction"]=Catalogue.dish_attraction(int(card["tier"]),1)
	card["stock"]=Catalogue.dish_portions(1) if card["kind"]=="dish" else 0
	card["copies"]=1 if card["kind"]=="dish" else 0
	if card["kind"]=="dish":
		card["nonpool_copies"]=0
		card["merge_progress"]=0
		card["awakened"]=false
		card["awakening_return_pending"]=false
	card["has_entered"]=false
	for flag in TEMPORARY_DISH_FLAGS: card[flag]=false
	card["chenniang"]=0
	card["battle_bonus"]=0
	card["equipment"]=""
	card["paid_receipts"]=[]
	card["paid_value"]=0
	card["retained_keywords"]=[]
	card["pending_retained_keywords"]=[]
	return card

# Only an actually owned awakened dish qualifies its owner for non-stock
# market offers; a discarded or sold awakened dish cannot grant this benefit.
func _has_awakened_dish(seat:int,id:String)->bool:
	if not _valid_seat(seat):return false
	for collection in [players[seat]["hand"],players[seat]["slots"]]:
		for card:Dictionary in collection:
			if card.get("id","")==id and bool(card.get("awakened",false)):return true
	return false

# Copies is the physical shared-pool ledger. Nonpool copies still represent
# actual purchased cards and add levels/effects when merged, but do not count
# towards the four-physical-card awakening threshold or return to the pool.
func _set_market_pool_exemption(card:Dictionary,exempt:bool)->void:
	if card.get("kind","")!="dish":return
	card["copies"]=0 if exempt else 1
	card["nonpool_copies"]=1 if exempt else 0

func _apply_market_pool_exemption(card:Dictionary,seat:int)->void:
	if card.get("kind","")=="dish" and _has_awakened_dish(seat,String(card["id"])):
		_set_market_pool_exemption(card,true)

# Preserve the established rule that offers already drawn are purchasable.
# If ownership of the awakened dish is lost, however, a zero-copy offer must
# reserve a real copy again or be replaced if none remain.
func _restore_market_reservations(seat:int,id:String)->void:
	if _has_awakened_dish(seat,id):return
	var market:Array=players[seat]["market"]
	for i in range(market.size()):
		var card:Dictionary=market[i]
		if card.get("id","")!=id or int(card.get("nonpool_copies",0))==0:continue
		if remaining_copies(id)>0:
			_set_market_pool_exemption(card,false)
		else:
			market[i]={}
			_refill_market_slot(seat,i)

func _used_copies(id: String) -> int:
	var total: int=0
	for p in players:
		for collection in [p["market"],p["hand"],p["slots"],p["reserved_next"],p["reserved_market"],p["recruit_offer"]]:
			for card in collection:
				if card.get("id","")==id:
					total+=int(card.get("copies",0))
	return total

func dish_capacity(tier:int)->int:
	return Catalogue.dish_capacity(tier,pool_player_count)

func remaining_copies(id: String) -> int:
	if not CARDS.has(id) or CARDS[id]["kind"]!="dish" or CARDS[id]["cuisine"]==banned_cuisine:
		return 0
	return dish_capacity(int(CARDS[id]["tier"]))-_used_copies(id)

func stock_audit() -> Dictionary:
	var result: Dictionary={}
	for id in CARDS:
		var spec: Dictionary=CARDS[id]
		if spec["kind"]=="dish":
			var capacity: int=0 if spec["cuisine"]==banned_cuisine else dish_capacity(int(spec["tier"]))
			var used: int=_used_copies(id)
			result[id]={"capacity":capacity,"used":used,"available":capacity-used}
	return result

# Read-only shared pool projection: every dish, in tier/cuisine order. A
# banned cuisine has no available copies in this match, but retains its
# catalogue capacity for identification. No entity UID, owner, or position
# is disclosed. Market reservations, owned cards and future reservations
# all use the exact same _used_copies authority as drawing.
func public_dish_stock(id:String)->Dictionary:
	if not CARDS.has(id) or CARDS[id]["kind"]!="dish":return {}
	var spec:Dictionary=CARDS[id]
	var tier:int=int(spec["tier"])
	var cuisine:String=String(spec["cuisine"])
	return {"id":id,"name":String(spec["name"]),"tier":tier,"cuisine":cuisine,"available":remaining_copies(id),"capacity":dish_capacity(tier),"banned":cuisine==banned_cuisine}

func public_dish_pool() -> Array:
	var result:Array=[]
	for tier in range(1,DISH_LIMITS.size()+1):
		for cuisine in CUISINES:
			for id in CARDS:
				var spec:Dictionary=CARDS[id]
				if spec["kind"]!="dish" or spec["tier"]!=tier or spec["cuisine"]!=cuisine:
					continue
				result.append(public_dish_stock(String(id)))
	return result

func _weighted(weights: Array) -> int:
	var total: int=0
	for w in weights:
		total+=int(w)
	if total<=0:
		return -1
	var value: int=_rng_shop.randi_range(1,total)
	for i in range(weights.size()):
		value-=int(weights[i])
		if value<=0:
			return i
	return -1

func _roll_dish(seat:int,cuisine_filter:String="",tier_max:int=5,highest:bool=false,exact_tier:int=0) -> Dictionary:
	var tier_ids:Array=[[],[],[],[],[]]
	var weights:Array=[0,0,0,0,0]
	var probs:Array=players[seat]["tier_probabilities"]
	for id in CARDS:
		var spec:Dictionary=CARDS[id]
		if spec["kind"]!="dish" or spec["cuisine"]==banned_cuisine:
			continue
		if cuisine_filter!="" and spec["cuisine"]!=cuisine_filter:
			continue
		var tier_index:int=int(spec["tier"])-1
		if tier_index>=tier_max or (exact_tier>0 and tier_index+1!=exact_tier) or int(probs[tier_index])<=0 or remaining_copies(id)<=0:
			continue
		tier_ids[tier_index].append(id)
		weights[tier_index]=probs[tier_index]
	var chosen:int=-1
	if highest:
		for i in range(4,-1,-1):
			if weights[i]>0:
				chosen=i
				break
	else:
		chosen=_weighted(weights)
	if chosen<0:
		return {}
	var ids:Array=tier_ids[chosen]
	var actual_weights:Array=[]
	for id in ids:
		actual_weights.append(remaining_copies(id))
	var index:int=_weighted(actual_weights)
	return _new_card(ids[index]) if index>=0 else {}

func _seasoning_allowed(spec:Dictionary) -> bool:
	return spec["kind"]=="seasoning" and (String(spec.get("cuisine","")) not in CUISINES or spec["cuisine"]!=banned_cuisine)

func _roll_seasoning(seat:int,exact_tier:int=0) -> Dictionary:
	var chosen:int=exact_tier-1 if exact_tier>0 else _weighted(players[seat]["tier_probabilities"])
	var ids:Array=[]
	for id in CARDS:
		var spec:Dictionary=CARDS[id]
		if _seasoning_allowed(spec) and int(spec["tier"])==chosen+1:
			ids.append(id)
	return _new_card(ids[_rng_shop.randi_range(0,ids.size()-1)]) if not ids.is_empty() else {}

func _grant_generic_seasoning(seat:int,tier_max:int,exclude:String="") -> bool:
	var ids:Array=[]
	for id in CARDS:
		var c:Dictionary=CARDS[id]
		if c["kind"]=="seasoning" and String(c.get("cuisine","")) not in CUISINES and int(c["tier"])<=tier_max and int(players[seat]["tier_probabilities"][int(c["tier"])-1])>0 and id!=exclude:
			ids.append(id)
	if ids.is_empty():
		return false
	players[seat]["hand"].append(_new_card(ids[_rng_shop.randi_range(0,ids.size()-1)]))
	return true

func _refill_market_slot(seat: int,index: int,exact_tier:int=0) -> void:
	# Each slot rolls independently, including immediate purchase replacement.
	# Inventory scarcity can force the other type, without inventing stock or
	# assigning a permanent dish/effect position.
	var percentage:int=Catalogue.MARKET_SEASONING_PERCENT if market_seasoning_percent_for_test<0 else clampi(market_seasoning_percent_for_test,0,100)
	var seasoning_first:bool=_rng_shop.randi_range(1,100)<=percentage
	var card:Dictionary=_roll_seasoning(seat,exact_tier) if seasoning_first else _roll_dish(seat,"",5,false,exact_tier)
	if card.is_empty():
		card=_roll_dish(seat,"",5,false,exact_tier) if seasoning_first else _roll_seasoning(seat,exact_tier)
	# _roll_dish still requires remaining_copies > 0, even for awakened owners.
	_apply_market_pool_exemption(card,seat)
	players[seat]["market"][index]=card

func _shuffle_ids(values:Array,rng:RandomNumberGenerator) -> Array:
	var copy: Array=values.duplicate()
	for i in range(copy.size()-1,0,-1):
		var j: int=rng.randi_range(0,i)
		var item=copy[i]
		copy[i]=copy[j]
		copy[j]=item
	return copy

func _reserved_refresh_slot(seat:int)->int:
	if players[seat]["reserved_market"].is_empty(): return -1
	return _rng_shop.randi_range(0,MARKET_COUNT-1)

func _fill_refresh_slot(seat:int,index:int,reserved_slot:int)->void:
	var p:Dictionary=players[seat]
	if index==reserved_slot and not p["reserved_market"].is_empty():
		p["market"][index]=p["reserved_market"].pop_front()
		_apply_market_pool_exemption(p["market"][index],seat)
	else:
		_refill_market_slot(seat,index)

func _fill_all_markets() -> void:
	var alive_ids: Array=[]
	var reserved_slots:Dictionary={}
	for p in players:
		p["market"]=[{},{},{},{}]
		if p["alive"]:
			alive_ids.append(p["seat"])
	var order: Array=_shuffle_ids(alive_ids,_rng_shop)
	for seat in order:
		reserved_slots[seat]=_reserved_refresh_slot(int(seat))
	for i in range(MARKET_COUNT):
		for seat in order:
			_fill_refresh_slot(int(seat),i,int(reserved_slots[seat]))

func refresh_market(seat: int=0) -> bool:
	if not _can_trade(seat):
		return false
	var p: Dictionary=players[seat]
	if int(p["free_refreshes"])>0:
		p["free_refreshes"]=int(p["free_refreshes"])-1
	elif int(p["gold"])>0:
		p["gold"]=int(p["gold"])-1
	else:
		return false
	p["market"]=[{},{},{},{}]
	var reserved_slot:int=_reserved_refresh_slot(seat)
	for i in range(MARKET_COUNT):
		_fill_refresh_slot(seat,i,reserved_slot)
	changed.emit()
	return true

func refresh_special_market(seat:int=0)->bool:
	if not _can_trade(seat) or players[seat]["special_refresh_vouchers"].is_empty(): return false
	var p:Dictionary=players[seat]
	var tier:int=int(p["special_refresh_vouchers"].pop_front())
	p["market"]=[{},{},{},{}]
	for i in range(MARKET_COUNT): _refill_market_slot(seat,i,tier)
	changed.emit()
	return true

func _grant_special_refresh(seat:int,tier:int)->void:
	var vouchers:Array=players[seat]["special_refresh_vouchers"]
	vouchers.append(tier)

func market_price(index: int,seat: int=0) -> int:
	if not _valid_seat(seat) or not _valid_market(index) or players[seat]["market"][index].is_empty():
		return -1
	var p: Dictionary=players[seat]
	if "开门见喜" in p["talents"] and int(p["purchase_count"])==0:
		return maxi(0,int(p["market"][index]["price"])-int(Catalogue.TALENT_RULES["开门见喜"]["value"]))
	return int(p["market"][index]["price"])

func _can_buy(index: int,expected_uid: int,seat: int) -> bool:
	if not _can_trade(seat) or not _valid_market(index):
		return false
	var card: Dictionary=players[seat]["market"][index]
	var price: int=market_price(index,seat)
	if card.is_empty() or price<0 or int(players[seat]["gold"])<price or (expected_uid>=0 and int(card["uid"])!=expected_uid):return false
	if card.get("kind","")=="dish" and int(card.get("nonpool_copies",0))>0 and not _has_awakened_dish(seat,String(card["id"])):
		return remaining_copies(String(card["id"]))>0
	return true

func _purchase(index: int,seat: int) -> Dictionary:
	var p: Dictionary=players[seat]
	var card: Dictionary=p["market"][index]
	var price: int=market_price(index,seat)
	p["gold"]=int(p["gold"])-price
	p["purchase_count"]=int(p["purchase_count"])+1
	p["market"][index]={}
	if card.get("kind","")=="dish":
		_set_market_pool_exemption(card,_has_awakened_dish(seat,String(card["id"])))
	card["paid_value"]=price
	if card["kind"]=="dish" and price>0:
		card["paid_receipts"]=[round_number]
	elif card["kind"]=="seasoning":
		# A 0-price market transaction is still a purchase. System-awarded
		# seasonings never pass through _purchase and cannot advance this talent.
		if "小本经营" in p["talents"]:
			var rule:Dictionary=Catalogue.TALENT_RULES["小本经营"]
			p["talent_paid_seasonings"]=int(p["talent_paid_seasonings"])+1
			if int(p["talent_paid_seasonings"])==int(rule["trigger_count"]):
				p["gold"]=int(p["gold"])+int(rule["value"])
	return card

func buy_market(index: int,expected_uid: int=-1,seat: int=0) -> bool:
	if not _can_buy(index,expected_uid,seat):
		return false
	players[seat]["hand"].append(_purchase(index,seat))
	_refill_market_slot(seat,index)
	changed.emit()
	return true

func _refresh_level(seat: int) -> void:
	var p: Dictionary=players[seat]
	var index: int=int(p["chef_level"])-1
	p["xp_to_next"]=XP_THRESHOLDS[index]
	p["placement_limit"]=PLACEMENT_LIMITS[index]
	p["tier_probabilities"]=ODDS[index].duplicate()

func _talent_eligible(p:Dictionary,talent:String) -> bool:
	return talent in TALENTS and talent not in p["talents"] and not (int(p["chef_level"])>=Catalogue.MAX_CHEF_LEVEL and talent in ["深夜进修","留金进修"])

func _ensure_talent_offer(seat:int) -> void:
	var p:Dictionary=players[seat]
	if int(p["talent_pending"])<=0:
		return
	var unowned:Array=[]
	for talent in TALENTS:
		if _talent_eligible(p,talent):
			unowned.append(talent)
	if unowned.is_empty():
		p["talent_pending"]=0
		p["talent_offer"]=[]
		return
	if p["talent_offer"].is_empty():
		p["talent_offer"]=_shuffle_ids(unowned,_rng_shop).slice(0,mini(3,unowned.size()))
		_begin_choice_if_needed(seat)
		return
	# A queued offer may have been created before the final level was reached.
	# Replace only newly invalid candidates; never reroll the valid choices.
	var offer:Array=p["talent_offer"]
	var unused:Array=unowned.filter(func(t): return t not in offer)
	for i in range(offer.size()-1,-1,-1):
		if _talent_eligible(p,String(offer[i])):continue
		if unused.is_empty():
			offer.remove_at(i)
		else:
			var replace_index:int=_rng_shop.randi_range(0,unused.size()-1)
			offer[i]=unused.pop_at(replace_index)
	p["talent_offer"]=offer

func _queue_talent(seat:int) -> void:
	players[seat]["talent_pending"]=int(players[seat]["talent_pending"])+1
	_ensure_talent_offer(seat)

func choose_talent(index:int,seat:int=0) -> bool:
	# Choice is allowed while ordinary trades are deliberately locked.
	if not _alive(seat) or phase not in [PHASE_PREP,PHASE_SERVICE] or not players[seat]["recruit_offer"].is_empty():
		return false
	var p:Dictionary=players[seat]
	if index<0 or index>=p["talent_offer"].size() or int(p["talent_pending"])<=0:
		return false
	var chosen:String=p["talent_offer"][index]
	if not _talent_eligible(p,chosen):
		_ensure_talent_offer(seat)
		changed.emit()
		return false
	p["talents"].append(chosen)
	if chosen=="小本经营":
		p["talent_paid_seasonings"]=0
	p["talent_pending"]=int(p["talent_pending"])-1
	p["talent_offer"]=[]
	if seat==0:choice_seconds_left=0.0
	_ensure_talent_offer(seat)
	_begin_choice_if_needed(seat)
	changed.emit()
	return true

func _best_talent_index(seat:int) -> int:
	var p:Dictionary=players[seat]
	var board:Array=p["slots"]
	var n:int=0
	var actives:int=0
	var supports:int=0
	var high_tier:int=0
	var low_tier:int=0
	var rear:int=0
	var cross:Dictionary={}
	var seasoning_engines:int=0
	var held_seasonings:int=0
	var merge_opportunities:int=0
	var existing:Dictionary={}
	for i in range(SLOT_COUNT):
		var d:Dictionary=board[i]
		if d.is_empty():continue
		n+=1
		existing[d["id"]]=true
		var skill:Dictionary=d.get("skill_rule",{})
		if skill.get("trigger","")=="active":
			actives+=1
			if bool(skill.get("support",false)):supports+=1
		if int(d["tier"])>=3:high_tier+=1
		if int(d["tier"])<=3:low_tier+=1
		if i>=Board.COLUMNS and not board[i-Board.COLUMNS].is_empty():rear+=1
		if i%Board.COLUMNS<Board.COLUMNS-1 and not board[i+1].is_empty() and board[i+1]["cuisine"]!=d["cuisine"]:
			cross[i]=true;cross[i+1]=true
		if d["id"] in ["qinglugeng","wuquanmian","yingyuebaiweiguo","milujinggeng"]:seasoning_engines+=1
	for card:Dictionary in p["hand"]+p["market"]:
		if card.get("kind","")=="seasoning":held_seasonings+=1
		elif existing.has(card.get("id","")):merge_opportunities+=1
	var early:float=clampf(float(8-round_number)/6.0,0.0,1.0)
	var late:float=1.0-early
	var needs_xp:bool=int(p["chef_level"])<Catalogue.MAX_CHEF_LEVEL
	var can_save:bool=n>=3 and int(p["hp"])>8
	# Evaluate only own board and visible resources, not opponents' private
	# markets, hidden positions or any additional random draw.
	var scores:Dictionary={
		"开门见喜":5.1+2.1*early,
		"顺藤摸瓜":4.0+2.5*early,
		"勤俭持家":3.2+1.4*early+minf(2.0,float(merge_opportunities)*0.65),
		"小本经营":3.2+early+minf(1.8,float(seasoning_engines)*0.6),
		"深夜进修":(4.6+1.6*early) if needs_xp else -100.0,
		"买一送一":2.6+minf(3.2,float(maxi(0,n-1))*0.6)+late,
		"满街飘香":1.2+minf(5.5,float(actives)*1.45)+late,
		"邻摊搭手":1.8+minf(4.8,float(cross.size())*0.85)+late,
		"后发制人":2.8+minf(3.8,float(n)*0.55)+late,
		"有备无患":1.4+minf(3.8,float(rear)*1.45)+(1.3 if p["chef_id"]=="ember" else 0.0),
		"以旧换新":3.9+1.2*early+(0.7 if p["chef_id"]=="stone" else 0.0),
		"低阶研习":2.0+minf(3.8,float(low_tier)*0.75)+1.1*early,
		"留金进修":(3.7+1.1*early+(1.1 if can_save else 0.0)) if needs_xp else -100.0,
		"香材有余":3.0+minf(2.5,float(seasoning_engines)*0.6+float(held_seasonings)*0.3)+(0.7 if p["chef_id"]=="human_female" else 0.0),
		"厚积薄发":5.6+0.9*early,
		"后厨支援":1.1+minf(5.3,float(supports)*1.8)+late,
		"名厨招客":1.6+minf(4.5,float(high_tier)*0.85)+late,
		"续杯邀请":3.2+0.4*float(mini(n,5))+late,
		"精灵开场":1.3+minf(5.0,float(actives)*1.5)+late,
		"逆风飘香":3.4+0.6*late+(1.0 if int(p["hp"])<=18 else 0.0)}
	var best:int=0
	var value:float=-999.0
	for i in range(p["talent_offer"].size()):
		var score:float=float(scores.get(p["talent_offer"][i],0.0))
		if score>value:best=i;value=score
	return best

func _add_xp(seat:int,amount:int) -> void:
	var p:Dictionary=players[seat]
	if int(p["chef_level"])>=Catalogue.MAX_CHEF_LEVEL or amount<=0:
		return
	p["xp"]=int(p["xp"])+amount
	while int(p["chef_level"])<Catalogue.MAX_CHEF_LEVEL and int(p["xp"])>=int(p["xp_to_next"]):
		p["xp"]=int(p["xp"])-int(p["xp_to_next"])
		p["chef_level"]=int(p["chef_level"])+1
		_refresh_level(seat)
		if p["chef_id"]=="human_male": _grant_special_refresh(seat,mini(5,int(p["chef_level"])))
		if int(p["chef_level"])==Catalogue.MAX_CHEF_LEVEL:
			var exclusive:String=String(Catalogue.EXCLUSIVE_TALENTS.get(p["chef_id"],""))
			if exclusive!="" and exclusive not in p["talents"]:
				p["talents"].append(exclusive)
			_ensure_talent_offer(seat)
		else: _queue_talent(seat)
		player_leveled_up.emit(seat,int(p["chef_level"]))
		if seat==0:
			leveled_up.emit(int(p["chef_level"]))
	if int(p["chef_level"])==Catalogue.MAX_CHEF_LEVEL:
		p["xp"]=0

func get_upgrade_cost(seat:int=0) -> int:
	if not _valid_seat(seat) or int(players[seat]["chef_level"])>=Catalogue.MAX_CHEF_LEVEL:
		return 0
	return maxi(0,int(players[seat]["xp_to_next"])-int(players[seat]["xp"]))

func buy_upgrade(seat:int=0) -> bool:
	if not _can_trade(seat):
		return false
	var cost:int=get_upgrade_cost(seat)
	var p:Dictionary=players[seat]
	if cost<=0 or int(p["gold"])<cost:
		return false
	p["gold"]=int(p["gold"])-cost
	_add_xp(seat,cost)
	changed.emit()
	return true

# Legacy call shape accepted, but purchase is always the entire remaining
# threshold (one level), never a partial per-coin XP operation.
func buy_xp(amount:int=1,seat:int=0) -> bool:
	return amount>0 and buy_upgrade(seat)

func deployed_count(seat: int=0) -> int:
	if not _valid_seat(seat):
		return 0
	var count: int=0
	for c in players[seat]["slots"]:
		if not c.is_empty():
			count+=1
	return count

func _hand_index(index: int,seat: int) -> bool:
	return _valid_seat(seat) and index>=0 and index<players[seat]["hand"].size()

func _has_real_target(seat:int,cuisine:String,tier_max:int=5) -> bool:
	if cuisine==banned_cuisine or cuisine not in CUISINES:
		return false
	for id in CARDS:
		var c:Dictionary=CARDS[id]
		if c["kind"]=="dish" and c["cuisine"]==cuisine and int(c["tier"])<=tier_max and int(players[seat]["tier_probabilities"][int(c["tier"])-1])>0 and remaining_copies(id)>0:
			return true
	return false

func _eligible_recruits(seat:int,cuisine:String,exact_tier:bool=false)->Array:
	var ids:Array=[]
	var chef_level:int=mini(5,int(players[seat]["chef_level"]))
	if cuisine==banned_cuisine or cuisine not in CUISINES: return ids
	for id in CARDS:
		var card:Dictionary=CARDS[id]
		if card["kind"]!="dish" or card["cuisine"]!=cuisine or remaining_copies(id)<=0: continue
		var tier:int=int(card["tier"])
		if tier==chef_level if exact_tier else tier<=chef_level: ids.append(id)
	return ids

func _prepare_recruit_offer(seat:int)->bool:
	var ids:Array=_eligible_recruits(seat,"赤炉")
	if ids.is_empty() or not players[seat]["recruit_offer"].is_empty(): return false
	ids=_shuffle_ids(ids,_rng_seasoning_targets)
	for i in range(mini(3,ids.size())):
		players[seat]["recruit_offer"].append(_new_card(ids[i]))
	players[seat]["recruit_offer_kind"]="red_recruit"
	_begin_choice_if_needed(seat)
	return true

func _grant_three_cuisine_reward(seat:int)->int:
	# Actual owned stock is decremented between draws. No mandatory offer,
	# no new physical copies, and no fallback to a lower tier if exhausted.
	var granted:int=0
	for _draw in range(1):
		var dish:Dictionary=_roll_dish(seat,"",5,false,5)
		if dish.is_empty():break
		players[seat]["hand"].append(dish)
		granted+=1
	return granted

func choose_recruit(index:int,seat:int=0)->bool:
	if not _can_prepare(seat): return false
	var p:Dictionary=players[seat]
	var offer:Array=p["recruit_offer"]
	if index<0 or index>=offer.size(): return false
	# Move the selected physical card, never duplicate; other reserved cards
	# immediately cease to count against the shared pool.
	var chosen:Dictionary=offer[index]
	p["recruit_offer"]=[]
	p["recruit_offer_kind"]=""
	p["hand"].append(chosen)
	if seat==0:choice_seconds_left=0.0
	_begin_choice_if_needed(seat)
	changed.emit()
	return true

func _best_recruit_index(seat:int)->int:
	var p:Dictionary=players[seat]
	var best:int=0
	var score:float=-1.0
	for i in range(p["recruit_offer"].size()):
		var card:Dictionary=p["recruit_offer"][i]
		var value:float=float(card["tier"])
		if p["slots"].any(func(d):return d.get("id","")==card["id"]): value+=4.0
		if value>score:score=value;best=i
	return best

func _are_neighbors(a:int,b:int) -> bool:
	if a==b: return false
	var ca:int=a%Board.COLUMNS
	var cb:int=b%Board.COLUMNS
	return ca==cb or (floori(float(a)/Board.COLUMNS)==floori(float(b)/Board.COLUMNS) and absi(ca-cb)==1)

func _friendly_from(board:Array,exclude:int,cuisine:String="",desserts:bool=false,neighbor:bool=false,also_exclude:int=-1) -> Array:
	var items:Array=[]
	for i in range(SLOT_COUNT):
		var c:Dictionary=board[i]
		if i==exclude or i==also_exclude or c.is_empty(): continue
		if cuisine!="" and c["cuisine"]!=cuisine: continue
		if desserts and not bool(c["dessert"]): continue
		if neighbor and not _are_neighbors(exclude,i): continue
		items.append(i)
	items.sort_custom(func(a:int,b:int):
		var la:int=int(board[a]["level"])
		var lb:int=int(board[b]["level"])
		if la!=lb: return la<lb
		var ca:int=a%Board.COLUMNS
		var cb:int=b%Board.COLUMNS
		return ca<cb if ca!=cb else a<b)
	return items

func _friendly(seat:int,exclude:int,cuisine:String="",desserts:bool=false,neighbor:bool=false,also_exclude:int=-1) -> Array:
	return _friendly_from(players[seat]["slots"],exclude,cuisine,desserts,neighbor,also_exclude)

# Effects with explicit random recipients sample without replacement after
# validation. Eligibility checks never consume RNG.
func _random_slots(slots:Array,count:int=1)->Array:
	return _shuffle_ids(slots,_rng_seasoning_targets).slice(0,mini(count,slots.size()))

func _nearest_friendly_slots(slot:int,seat:int,count:int=3)->Array:
	var items:Array=_friendly(seat,slot)
	# Logical grid Manhattan distance avoids a visually curved road changing
	# a gameplay interaction. Equal distances use local slot order.
	items.sort_custom(func(a:int,b:int):
		var da:int=absi(a%Board.COLUMNS-slot%Board.COLUMNS)+absi(floori(float(a)/Board.COLUMNS)-floori(float(slot)/Board.COLUMNS))
		var db:int=absi(b%Board.COLUMNS-slot%Board.COLUMNS)+absi(floori(float(b)/Board.COLUMNS)-floori(float(slot)/Board.COLUMNS))
		return da<db if da!=db else a<b)
	return items.slice(0,mini(count,items.size()))

func _can_place(card:Dictionary,index:int,seat:int,allow_seasoning:bool) -> bool:
	if not _can_play(seat) or card.is_empty(): return false
	if card["kind"]=="seasoning":
		return allow_seasoning and _seasoning_target_ok(card,index,-1,seat)
	if card["kind"]!="dish" or not _valid_local_slot(index): return false
	var target:Dictionary=players[seat]["slots"][index]
	if not target.is_empty(): return target["id"]==card["id"]
	# A grown same-name entity in hand can receive real copies at any legal empty anchor, even at full population.
	if _merge_target(card,seat)<0 and _hand_merge_candidate(card,seat)>=0:return true
	if deployed_count(seat)>=int(players[seat]["placement_limit"]): return false
	for existing in players[seat]["slots"]:
		if existing.get("id","")==card["id"]: return false
	return true

func can_deploy_hand(hand_index:int,slot_index:int,seat:int=0) -> bool:
	return _hand_index(hand_index,seat) and _can_place(players[seat]["hand"][hand_index],slot_index,seat,true)

func can_deploy_market(market_index:int,slot_index:int,seat:int=0) -> bool:
	return _can_buy(market_index,-1,seat) and _can_place(players[seat]["market"][market_index],slot_index,seat,true)

# UI may snap a dish to a legal matching slot even when population is full.
# Invalid physical drop regions remain the UI's responsibility.
func _merge_target(card:Dictionary,seat:int) -> int:
	if card.get("kind","")!="dish" or not _can_play(seat): return -1
	for i in range(SLOT_COUNT):
		if players[seat]["slots"][i].get("id","")==card["id"] and _can_place(card,i,seat,false): return i
	return -1

# Preserve one grown identity per same-name chase. Fresh unplayed copies
# remain independent cards until the player explicitly deploys/merges one.
func _identity_priority(card:Dictionary)->int:
	if bool(card.get("awakened",false)):return 100001 if bool(card.get("awakening_return_pending",false)) else 100000
	return int(card.get("copies",1))*100+(1 if bool(card.get("has_entered",false)) else 0)

func _hand_merge_candidate(card:Dictionary,seat:int)->int:
	if card.get("kind","")!="dish" or not _can_play(seat):return -1
	var best:int=-1
	var priority:int=_identity_priority(card)
	for i in range(players[seat]["hand"].size()):
		var target:Dictionary=players[seat]["hand"][i]
		if target.get("id","")!=card["id"] or target.get("uid",-1)==card.get("uid",-1):continue
		if int(target.get("copies",1))<=1 and not bool(target.get("has_entered",false)) and not bool(target.get("awakened",false)):continue
		var candidate:int=_identity_priority(target)
		if candidate>priority:
			best=i
			priority=candidate
	return best

func _merge_preview(card:Dictionary,seat:int)->Dictionary:
	var index:int=_merge_target(card,seat)
	var hand_index:int=-1
	var target:Dictionary={}
	if index>=0:target=players[seat]["slots"][index]
	elif _can_play(seat):
		hand_index=_hand_merge_candidate(card,seat)
		if hand_index>=0:target=players[seat]["hand"][hand_index]
	if target.is_empty():return {}
	return {"slot":index,"target_hand_index":hand_index,"target_uid":target["uid"],"merge_progress":int(target.get("merge_progress",0)),"awakened":bool(target.get("awakened",false)),"will_awaken":not bool(target.get("awakened",false)) and not bool(card.get("awakened",false)) and int(target.get("copies",1))+int(card.get("copies",1))>=4}

func hand_merge_preview(hand_index:int,seat:int=0)->Dictionary:
	return _merge_preview(players[seat]["hand"][hand_index],seat) if _hand_index(hand_index,seat) else {}

func market_merge_preview(market_index:int,seat:int=0)->Dictionary:
	return _merge_preview(players[seat]["market"][market_index],seat) if _can_buy(market_index,-1,seat) else {}

func hand_merge_target(hand_index:int,seat:int=0) -> int:
	return _merge_target(players[seat]["hand"][hand_index],seat) if _hand_index(hand_index,seat) else -1

func market_merge_target(market_index:int,seat:int=0) -> int:
	return _merge_target(players[seat]["market"][market_index],seat) if _can_buy(market_index,-1,seat) else -1

func _add_level(card:Dictionary,amount:int) -> void:
	card["level"]=int(card["level"])+amount
	card["attraction"]=Catalogue.dish_attraction(int(card["tier"]),int(card["level"]))
	card["stock"]=Catalogue.dish_portions(int(card["level"]))

# Direct level-granting seasonings invoke the catalyst, not unrelated
# triggered card effects or the delayed reward of 晨酿.
func _growth_slot_for(seat:int,uid:int)->int:
	if uid<0:return -1
	var board:Array=players[seat]["slots"]
	for i in range(board.size()):
		if int(board[i].get("uid",-1))==uid:return i
	return -1

# Queue scalar identities and exact deltas immediately at the authoritative
# mutation; UI receives them only after the transaction commits. No reroll,
# inferred neighbor, card dictionary or opponent-private coordinate is exposed.
func _record_growth(seat:int,target:Dictionary,before:int,after:int,source:Dictionary={},source_kind:String="dish",source_id:String="",effect_kind:String="level",keyword:String="")->void:
	if seat!=0 or after<=before:return
	var target_uid:int=int(target.get("uid",-1))
	if target_uid<0:return
	var source_uid:int=int(source.get("uid",-1)) if source_kind=="dish" else -1
	var payload:Dictionary={"seat":seat,"round":round_number,"source_uid":source_uid,"target_uid":target_uid,"source_kind":source_kind,"source_id":String(source.get("id",source_id)),"source_slot":_growth_slot_for(seat,source_uid),"target_slot":_growth_slot_for(seat,target_uid),"effect_kind":effect_kind,"amount":after-before,"before_value":before,"after_value":after,"before_level":before if effect_kind=="level" else int(target["level"]),"after_level":after if effect_kind=="level" else int(target["level"])}
	if keyword!="":payload["keyword"]=keyword
	_pending_growth_events.append(payload)

func _add_level_feedback(seat:int,target:Dictionary,amount:int,source:Dictionary={},source_kind:String="dish",source_id:String="")->void:
	var before:int=int(target["level"])
	_add_level(target,amount)
	_record_growth(seat,target,before,int(target["level"]),source,source_kind,source_id)

func _flush_growth_events()->void:
	# Clear before any subscriber runs, so rendering never replays a pending batch.
	if _dispatching_growth_events:return
	_dispatching_growth_events=true
	while not _pending_growth_events.is_empty():
		var batch:Array=_pending_growth_events.duplicate(true)
		_pending_growth_events.clear()
		for payload:Dictionary in batch:dish_growth_applied.emit(payload)
	_dispatching_growth_events=false

func _seasoning_gain(card:Dictionary,amount:int,seat:int,seasoning_id:String)->void:
	var before:int=int(card["level"])
	var extra:int=int(card["effect_rule"]["value"]) if card["id"]=="qinglugeng" else 0
	# Preserve the existing single mutation. Attribute the base and catalyst
	# shares separately, without running another effect or changing the result.
	_add_level(card,amount+extra)
	_record_growth(seat,card,before,before+amount,{},"seasoning",seasoning_id)
	if extra>0:_record_growth(seat,card,before+amount,int(card["level"]),card)

func _three_neighbors(slot:int,seat:int)->bool:
	var column:int=slot%Board.COLUMNS
	var board:Array=players[seat]["slots"]
	return column>0 and column<Board.COLUMNS-1 and _valid_local_slot(slot-1) and _valid_local_slot(slot+1) and not board[slot-1].is_empty() and not board[slot+1].is_empty()

func _has_column_pair(slot:int,seat:int)->bool:
	var partner:int=slot+Board.COLUMNS if slot<Board.COLUMNS else slot-Board.COLUMNS
	return _valid_local_slot(partner) and not players[seat]["slots"][partner].is_empty()

func _pair_ok(card:Dictionary,a:int,b:int,seat:int) -> bool:
	if a==b or not _valid_local_slot(a) or not _valid_local_slot(b): return false
	var slots:Array=players[seat]["slots"]
	var one:Dictionary=slots[a]
	var two:Dictionary=slots[b]
	if one.is_empty() or two.is_empty() or one["id"]==two["id"]: return false
	match String(card["id"]):
		"baihuami":
			return bool(one["dessert"]) and bool(two["dessert"]) and one["cuisine"]=="云都" and two["cuisine"]=="云都"
		"xingxiehuiguoxiang":
			return _are_neighbors(a,b) and (one["cuisine"]=="星野" or two["cuisine"]=="星野") and not bool(one.get("restock",false)) and not bool(two.get("restock",false))
		"baiweijiaomu": return one["cuisine"]!=two["cuisine"]
	return false

func _secondary_targets(card:Dictionary,slot_index:int,seat:int) -> Array:
	var result:Array=[]
	for i in range(SLOT_COUNT):
		if _pair_ok(card,slot_index,i,seat): result.append(i)
	var board:Array=players[seat]["slots"]
	result.sort_custom(func(a:int,b:int):
		var la:int=int(board[a]["level"])
		var lb:int=int(board[b]["level"])
		if la!=lb: return la<lb
		var ca:int=a%Board.COLUMNS
		var cb:int=b%Board.COLUMNS
		return ca<cb if ca!=cb else a<b)
	return result

# Direct cards sample unordered eligible pairs (no manual second selection).
func _eligible_direct_pairs(card:Dictionary,seat:int) -> Array:
	var pairs:Array=[]
	for a in range(SLOT_COUNT):
		for b in range(a+1,SLOT_COUNT):
			if _pair_ok(card,a,b,seat): pairs.append([a,b])
	return pairs

func _seasoning_is_direct(card:Dictionary) -> bool:
	return card.get("kind","")=="seasoning" and card.get("target_mode","")=="direct"

func seasoning_is_direct(hand_index:int,seat:int=0) -> bool:
	return _hand_index(hand_index,seat) and _seasoning_is_direct(players[seat]["hand"][hand_index])

# The retired second-target entry point can never offer a manual target.
func seasoning_secondary_targets(_hand_index:int,_slot_index:int,_seat:int=0) -> Array:
	return []

func _seasoning_target_ok(card:Dictionary,slot_index:int,secondary:int,seat:int) -> bool:
	if not _valid_seat(seat) or secondary!=-1 or card.get("kind","")!="seasoning" or not _seasoning_allowed(card): return false
	var p:Dictionary=players[seat]
	if _seasoning_is_direct(card):
		if slot_index!=-1: return false
		match String(card["id"]):
			"shiweixiang": return not p["seasoning_limits"].has(card["id"])
			"baihuami","baiweijiaomu": return not _eligible_direct_pairs(card,seat).is_empty()
			"yinzaotanfen": return p["recruit_offer"].is_empty() and not _eligible_recruits(seat,"赤炉").is_empty()
		return false
	if not _valid_local_slot(slot_index): return false
	var target:Dictionary=p["slots"][slot_index]
	if target.is_empty(): return false
	match String(card["id"]):
		"suanweifen": return not bool(target.get("acid",false))
		"tongweixunxiang": return int(target["tier"])==1 and remaining_copies(String(target["id"]))>0
		"xiaohuojinghua": return int(target["tier"])<=2
		"jielixiangcao": return not bool(target.get("relay",false))
		"tongxizhaomuxiang": return _has_real_target(seat,String(target["cuisine"]))
		"zhenyaoyaoyanxiang": return not _eligible_recruits(seat,String(target["cuisine"]),true).is_empty()
		"qianluxiang": return not bool(target.get("front_road",false))
		"luxinnongsuoye": return true
		"huanhuohuiguoxiang": return not bool(target.get("slow_restock",false))
		"zaibeicanxiang": return not bool(target.get("restock",false))
		"jingquanzhu": return target["cuisine"]=="镜湖" and not bool(target.get("acid",false))
		"chiluhuozhong": return target["cuisine"]=="赤炉" and int(target["tier"])<=4 and remaining_copies(String(target["id"]))>0
		"xingxiehuiguoxiang": return not _secondary_targets(card,slot_index,seat).is_empty()
		"xingmianjiaomu": return int(target["level"])==1
		"zhuixiangzi","shunchaoxiang": return not bool(target.get(card["id"],false))
		"nuanguolu": return slot_index<Board.COLUMNS and _has_column_pair(slot_index,seat) and not bool(target.get(card["id"],false))
		"liuxiangfeng": return not bool(target.get("liuxiangfeng",false))
		"linxichun": return true
		"cuixiangjing": return target.get("skill_rule",{}).get("trigger","")=="active" and not bool(target.get(card["id"],false))
		"chenniang": return int(target.get("chenniang",0))==0
		"tianxiangnianglu": return target["cuisine"]=="云都" and bool(target["dessert"]) and not bool(target.get(card["id"],false))
		"suanqingjiaoxiang": return target["cuisine"]=="镜湖" and bool(target.get("acid",false)) and not bool(target.get(card["id"],false))
		"houxixingzi": return target["cuisine"]=="星野" and slot_index>=Board.COLUMNS and _has_column_pair(slot_index,seat) and not bool(target.get(card["id"],false))
	return false

func can_use_seasoning(hand_index:int,slot_index:int,secondary_slot:int=-1,seat:int=0) -> bool:
	return _can_play(seat) and _hand_index(hand_index,seat) and _seasoning_target_ok(players[seat]["hand"][hand_index],slot_index,secondary_slot,seat)

func can_move_dish(from_slot:int,to_slot:int,seat:int=0) -> bool:
	return _can_play(seat) and _valid_local_slot(from_slot) and _valid_local_slot(to_slot) and not players[seat]["slots"][from_slot].is_empty()

func can_drop(source_kind:String,source_index:int,target_slot:int,seat:int=0,secondary_slot:int=-1) -> bool:
	match source_kind:
		"hand":
			if not _hand_index(source_index,seat): return false
			if players[seat]["hand"][source_index]["kind"]=="seasoning":
				return can_use_seasoning(source_index,target_slot,secondary_slot,seat)
			return can_deploy_hand(source_index,target_slot,seat)
		"market": return can_deploy_market(source_index,target_slot,seat)
		"slot","board": return can_move_dish(source_index,target_slot,seat)
		"equipment","gear":
			return _can_play(seat) and _valid_local_slot(target_slot) and not players[seat]["slots"][target_slot].is_empty() and source_index>=0 and source_index<players[seat]["equipment_inventory"].size() and String(players[seat]["slots"][target_slot].get("equipment",""))!=String(players[seat]["equipment_inventory"][source_index])
		"equipped":
			return _can_play(seat) and _valid_local_slot(source_index) and _valid_local_slot(target_slot) and source_index!=target_slot and not players[seat]["slots"][target_slot].is_empty() and String(players[seat]["slots"][source_index].get("equipment",""))!="" and String(players[seat]["slots"][target_slot].get("equipment",""))!=String(players[seat]["slots"][source_index].get("equipment",""))
	return false

func _recruit(seat:int,cuisine:String,reserve_next:bool=false,tier_max:int=5,highest:bool=false) -> bool:
	var card:Dictionary=_roll_dish(seat,cuisine,tier_max,highest)
	if card.is_empty(): return false
	players[seat]["reserved_next" if reserve_next else "hand"].append(card)
	return true

func _recruit_exact_tier(seat:int,cuisine:String)->bool:
	var ids:Array=_eligible_recruits(seat,cuisine,true)
	if ids.is_empty(): return false
	var weights:Array=[]
	for id in ids: weights.append(remaining_copies(id))
	return _recruit_exact(seat,ids[_weighted(weights)])

func _recruit_exact(seat:int,id:String) -> bool:
	if remaining_copies(id)<=0: return false
	players[seat]["hand"].append(_new_card(id))
	return true

func _grant_lower_tier_seasoning(seat:int,tier:int)->void:
	var ids:Array=[]
	for candidate in CARDS:
		var card:Dictionary=CARDS[candidate]
		if card["kind"]=="seasoning" and String(card.get("cuisine","")) not in CUISINES and int(card["tier"])==tier:
			ids.append(candidate)
	if not ids.is_empty():
		players[seat]["hand"].append(_new_card(ids[_rng_shop.randi_range(0,ids.size()-1)]))

func _after_seasoning(seat:int,id:String,targets:Array) -> void:
	var p:Dictionary=players[seat]
	var board:Array=p["slots"]
	var seasoning:Dictionary=CARDS[id]
	if id not in p["seasoning_names"]: p["seasoning_names"].append(id)
	# A marked, eligible use pays out one real card in the next meal.
	if String(seasoning.get("cuisine","")) not in CUISINES and int(seasoning["tier"])<=2 and id not in ["tongweixunxiang","shiweixiang","liuxiangfeng"]:
		for target in targets:
			if bool(target.get("liuxiangfeng",false)):
				target["liuxiangfeng"]=false
				p["reserved_next"].append(_new_card(id))
	for slot in range(SLOT_COUNT):
		var ally:Dictionary=board[slot]
		if ally.is_empty(): continue
		match String(ally["id"]):
			"milujinggeng":
				var desserts:Array=targets.filter(func(d):return bool(d.get("dessert",false)))
				if not desserts.is_empty(): _add_level_feedback(seat,_random_slots(desserts)[0],int(ally["effect_rule"]["value"]),ally)
			"wuquanmian","yingyuebaiweiguo":
				var friends:Array=_random_slots(_friendly(seat,slot,"镜湖"))
				var rule:Dictionary=ally["effect_rule"]
				var growth:int=int(rule["value"])
				if rule.has("high_tier_min") and int(seasoning["tier"])>=int(rule["high_tier_min"]):growth=int(rule["high_tier_value"])
				if not friends.is_empty(): _add_level_feedback(seat,board[friends[0]],growth,ally)
				# Rewards descend one rarity each time, terminating naturally.
				if ally["id"]=="yingyuebaiweiguo" and int(seasoning["tier"])>=2:
					_grant_lower_tier_seasoning(seat,int(seasoning["tier"])-1)

func _emit_seasoning(seat:int,id:String,primary:int=-1,secondary:int=-1,affected:Array=[],direct:bool=false) -> void:
	var board:Array=players[seat]["slots"]
	var target:Dictionary=board[primary] if _valid_local_slot(primary) else {}
	var other:Dictionary=board[secondary] if _valid_local_slot(secondary) else {}
	var effects:Array=[]
	if affected.is_empty(): affected=[primary,secondary]
	for slot in affected:
		if _valid_local_slot(int(slot)) and not board[int(slot)].is_empty():
			var card:Dictionary=board[int(slot)]
			effects.append({"slot":int(slot),"target_uid":card["uid"],"card":card.duplicate(true)})
	seasoning_applied.emit({"seat":seat,"card_id":id,"direct":direct,"feedback":"免费刷新+2" if id=="shiweixiang" else ("选择1道赤炉菜品" if id=="yinzaotanfen" else ""),"target_slot":primary,"slot":primary,"target_uid":target.get("uid",-1),"target_card_id":target.get("id",""),"secondary_slot":secondary,"secondary_uid":other.get("uid",-1),"effects":effects})

func use_seasoning(hand_index:int,slot_index:int,secondary_slot:int=-1,seat:int=0,refill_market_index:int=-1) -> bool:
	if not can_use_seasoning(hand_index,slot_index,secondary_slot,seat): return false
	var p:Dictionary=players[seat]
	var card:Dictionary=p["hand"][hand_index]
	var id:String=card["id"]
	var direct:bool=_seasoning_is_direct(card)
	var target:Dictionary={}
	var secondary:Dictionary={}
	var affected:Array=[]
	if direct:
		if id in ["baihuami","baiweijiaomu"]:
			var pairs:Array=_eligible_direct_pairs(card,seat)
			affected=pairs[_rng_seasoning_targets.randi_range(0,pairs.size()-1)]
			target=p["slots"][affected[0]]
			secondary=p["slots"][affected[1]]
	else:
		target=p["slots"][slot_index]
		affected.append(slot_index)
		if id=="xingxiehuiguoxiang":
			var neighbors:Array=_secondary_targets(card,slot_index,seat)
			secondary_slot=int(neighbors[_rng_seasoning_targets.randi_range(0,neighbors.size()-1)])
			secondary=p["slots"][secondary_slot]
			affected.append(secondary_slot)
	match id:
		"suanweifen": target["acid"]=true
		"tongxizhaomuxiang":
			if not _recruit(seat,String(target["cuisine"])): return false
		"zhenyaoyaoyanxiang":
			if not _recruit_exact_tier(seat,String(target["cuisine"])): return false
		"tongweixunxiang","chiluhuozhong":
			if not _recruit_exact(seat,String(target["id"])): return false
			if id=="chiluhuozhong": _seasoning_gain(target,1,seat,id)
		"xiaohuojinghua","luxinnongsuoye": _seasoning_gain(target,1 if id=="xiaohuojinghua" else 2,seat,id)
		"jielixiangcao": target["relay"]=true
		"qianluxiang": target["front_road"]=true
		"huanhuohuiguoxiang": target["slow_restock"]=true
		"zaibeicanxiang": target["restock"]=true
		"jingquanzhu":
			target["acid"]=true
			target["battle_bonus"]=int(target.get("battle_bonus",0))+1
		"baihuami","baiweijiaomu":
			_seasoning_gain(target,1,seat,id)
			_seasoning_gain(secondary,1,seat,id)
		"xingxiehuiguoxiang":
			target["restock"]=true
			secondary["restock"]=true
		"xingmianjiaomu": _seasoning_gain(target,1,seat,id)
		"shiweixiang":
			p["seasoning_limits"][id]=true
			p["free_refreshes"]=int(p["free_refreshes"])+int(card["effect_rule"]["value"])
		"zhuixiangzi","nuanguolu","liuxiangfeng","cuixiangjing","shunchaoxiang","tianxiangnianglu","suanqingjiaoxiang","houxixingzi": target[id]=true
		"linxichun":
			affected.append_array(_nearest_friendly_slots(slot_index,seat))
			for slot in affected: _seasoning_gain(p["slots"][slot],2,seat,id)
		"chenniang": target["chenniang"]=3
		"yinzaotanfen":
			if not _prepare_recruit_offer(seat): return false
		_: return false
	# A successful targeted use adds permanent growth to the original target,
	# independently of the card's own growth and without retriggering card effects.
	if p["chef_id"]=="human_female" and not direct:
		var used:int=int(p["effects_triggered"].get("flower_targeted_uses",0))
		var limit:int=2 if "四季留香" in p["talents"] else 1
		if used<limit:
			p["effects_triggered"]["flower_targeted_uses"]=used+1
			_add_level_feedback(seat,target,1,{},"chef","余香")
	if "香材有余" in p["talents"]:
		p["paid_used_seasonings"].append(id)
	p["hand"].remove_at(hand_index)
	var targets:Array=[]
	for slot in affected: targets.append(p["slots"][slot])
	_after_seasoning(seat,id,targets)
	# Direct market use completes the slot refill before any presentation
	# notification. The triggering seasoning is never left in the hand.
	if refill_market_index>=0:_refill_market_slot(seat,refill_market_index)
	_emit_seasoning(seat,id,slot_index,secondary_slot,affected,direct)
	changed.emit()
	_flush_growth_events()
	return true

func _merge(incoming:Dictionary,target_index:int,seat:int) -> void:
	var board:Array=players[seat]["slots"]
	var target:Dictionary=board[target_index]
	# Defensive migration/fixture edge: retain the existing awakened identity
	# if a previously awakened card was picked up while a fresh same-name was already deployed.
	if bool(incoming.get("awakened",false)) and (not bool(target.get("awakened",false)) or bool(incoming.get("awakening_return_pending",false))):
		# Keep the protected identity (and its attached spice), even if a
		# same-name board card exists after a migrated/fixture state.
		board[target_index]=incoming
		var returning:bool=bool(incoming.get("awakening_return_pending",false))
		incoming["awakening_return_pending"]=false
		_merge_into(target,incoming,target_index,seat)
		if returning:_apply_enter(incoming,target_index,seat)
	else:_merge_into(incoming,target,target_index,seat)

func _merge_into(incoming:Dictionary,target:Dictionary,target_index:int,seat:int)->void:
	var p:Dictionary=players[seat]
	var board:Array=p["slots"]
	var target_rule:Dictionary=target["effect_rule"]
	# All dish composition effects trigger on actual same-name merges,
	# including obtained/recruited/free-purchased copies. Price provenance
	# is preserved for diagnostics only and cannot gate a talent.
	_add_level_feedback(seat,target,int(incoming["level"]),{},"merge",String(incoming["id"]))
	target["copies"]=int(target["copies"])+int(incoming["copies"])
	target["nonpool_copies"]=int(target.get("nonpool_copies",0))+int(incoming.get("nonpool_copies",0))
	target["paid_value"]=int(target.get("paid_value",0))+int(incoming.get("paid_value",0))
	# All physical copies remain committed; diagnostic receipt history is
	# retained without limiting any gain or subtracting a talent reward.
	target["paid_receipts"].append_array(incoming.get("paid_receipts",[]))
	for field in ["retained_keywords","pending_retained_keywords"]:
		for key in incoming.get(field,[]):
			if key not in target[field]:target[field].append(key)
	# Candidate identity follows the merged physical card, including awakening.
	var candidates:Dictionary=p["retention_candidates"]
	var incoming_uid:int=int(incoming["uid"])
	var target_uid:int=int(target["uid"])
	if candidates.has(incoming_uid):
		if not candidates.has(target_uid):candidates[target_uid]=candidates[incoming_uid]
		candidates.erase(incoming_uid)
	if "低阶研习" in p["talents"]:
		var low_rule:Dictionary=Catalogue.TALENT_RULES["低阶研习"]
		if int(target["tier"])<=int(low_rule["tier_max"]):_add_level_feedback(seat,target,int(low_rule["value"]),{},"chef","低阶研习")
	for flag in TEMPORARY_DISH_FLAGS:
		target[flag]=bool(target.get(flag,false)) or bool(incoming.get(flag,false))
	target["chenniang"]=maxi(int(target.get("chenniang",0)),int(incoming.get("chenniang",0)))
	target["battle_bonus"]=maxi(int(target.get("battle_bonus",0)),int(incoming.get("battle_bonus",0)))
	if String(incoming.get("equipment",""))!="":
		if String(target.get("equipment",""))=="": target["equipment"]=incoming["equipment"]
		else: p["equipment_inventory"].append(incoming["equipment"])
	match String(target["id"]):
		"xuelugao","luhuobing": _add_level_feedback(seat,target,int(target_rule["value"]),target)
		"zhimaibao": p["free_refreshes"]=int(p["free_refreshes"])+int(target_rule["value"])
		"mizhili": p["gold"]=int(p["gold"])+int(target_rule["value"])
		"huagao":
			var allies:Array=_random_slots(_friendly(seat,target_index,"云都"))
			if not allies.is_empty(): _add_level_feedback(seat,board[allies[0]],int(target_rule["value"]),target)
	if target["cuisine"]=="赤炉":
		if target["id"] not in p["paid_merge_names"]: p["paid_merge_names"].append(target["id"])
		# Each deployed engine resolves exactly once, including the merging
		# target itself. A target held in hand can resolve its own merge event,
		# but other hand cards never become deployed effect listeners.
		var listeners:Array=board.duplicate()
		if target_index<0:listeners.append(target)
		for ally:Dictionary in listeners:
			if ally.is_empty(): continue
			var rule:Dictionary=ally["effect_rule"]
			match String(ally["id"]):
				"kaozaojianbing": _add_level_feedback(seat,ally,int(rule["value"]),ally)
				"hongtaodunyang":
					_add_level_feedback(seat,target,int(rule["value"]),ally)
					if rule.has("self_value"):_add_level_feedback(seat,ally,int(rule["self_value"]),ally)
				"jiuzaoyan":
					for _count in range(int(rule["count"])):_recruit(seat,"赤炉")
					if rule["op"]=="recruit_and_level":_add_level_feedback(seat,target,int(rule["value"]),ally)
				"wanluquanxi":
					for j in _random_slots(_friendly(seat,target_index,"赤炉"),int(rule["max_targets"])): _add_level_feedback(seat,board[j],int(rule["value"]),ally)
					if rule.has("self_value"):_add_level_feedback(seat,ally,int(rule["self_value"]),ally)
	if "勤俭持家" in p["talents"] and not p["refund_used"]:
		p["refund_used"]=true
		p["gold"]=int(p["gold"])+int(Catalogue.TALENT_RULES["勤俭持家"]["value"])
	target["merge_progress"]=clampi(int(target["copies"])-1,0,3)
	# Commit the entire triggering merge using the prior effect values before
	# activating the awake effect. No effect is retroactively replayed.
	if not bool(target.get("awakened",false)) and int(target["copies"])>=4:
		_activate_awakening(target,target_index,seat)

func _activate_awakening(target:Dictionary,from_slot:int,seat:int)->void:
	var p:Dictionary=players[seat]
	target["awakened"]=true
	target["merge_progress"]=3
	target["effect"]=target["awakened_effect"]
	target["effect_bbcode"]=target["awakened_effect_bbcode"]
	target["effect_rule"]=target["awakened_effect_rule"].duplicate(true)
	target["has_entered"]=false
	target["awakening_return_round"]=round_number
	target["awakening_return_pending"]=true
	# The rare spice is stored on this same dictionary/UID. Never transfer it
	# to inventory while returning the card for its mandatory re-entry.
	if from_slot>=0:
		p["slots"][from_slot]={}
		p["hand"].append(target)
	# Same-name offers that were physically reserved before this awakening are
	# immediately released; future purchases of them require no pool copies.
	for offer:Dictionary in p["market"]:
		if offer.get("id","")==target["id"]:_set_market_pool_exemption(offer,true)
	# If the target was already held, update that same dictionary in-place.
	_pending_awaken_events.append({"seat":seat,"uid":target["uid"],"card_id":target["id"],"card":target.duplicate(true),"from_slot":from_slot,"round":round_number})

func _flush_awakening_events()->void:
	# Public actions call this after any market refill and after all stock
	# transitions are committed, avoiding observable halfway transactions.
	var events:Array=_pending_awaken_events.duplicate(true)
	_pending_awaken_events.clear()
	for payload:Dictionary in events:
		var held:Array=players[int(payload["seat"])]["hand"]
		payload["hand_index"]=-1
		for i in range(held.size()):
			if held[i].get("uid",-1)==payload["uid"]:
				payload["hand_index"]=i
				break
		dish_awakened.emit(payload)

func _apply_enter(card:Dictionary,index:int,seat:int) -> void:
	if bool(card["has_entered"]): return
	card["has_entered"]=true
	var p:Dictionary=players[seat]
	var board:Array=p["slots"]
	var sweets:Array=_friendly(seat,index,"",true)
	var rule:Dictionary=card["effect_rule"]
	match String(card["id"]):
		"guimisu":
			if not sweets.is_empty(): _add_level_feedback(seat,card,int(rule["value"]),card)
		"guihuabing":
			if sweets.is_empty(): _add_level_feedback(seat,card,int(rule["value"]),card)
		"qionghuashuangsu":
			if not sweets.is_empty(): _add_level_feedback(seat,board[_random_slots(sweets)[0]],int(rule["value"]),card)
		"yuetanliangfen":
			if p["hand"].any(func(c):return c.get("kind","")=="seasoning"): p["free_refreshes"]=int(p["free_refreshes"])+int(rule["value"])
		"qingquangeng":
			if not _friendly(seat,index,"镜湖").is_empty(): _add_level_feedback(seat,card,int(rule["value"]),card)
		"yuluzhenglu":
			for _count in range(int(rule["count"])):p["hand"].append(_new_card("suanweifen"))


func _place(card:Dictionary,index:int,seat:int) -> void:
	var board:Array=players[seat]["slots"]
	if not board[index].is_empty(): _merge(card,index,seat)
	else:
		var hand_target:int=_hand_merge_candidate(card,seat)
		if hand_target>=0:
			_merge_into(card,players[seat]["hand"][hand_target],-1,seat)
			return
		board[index]=card
		card["awakening_return_pending"]=false
		var p:Dictionary=players[seat]
		# Awakening grants a renewed card-effect entry but not a newly acquired identity for the chef passive.
		if not bool(card.get("has_entered",false)) and not bool(card.get("awakened",false)) and p["chef_id"]=="stone" and int(p["transfer_levels"])>0:
			_add_level_feedback(seat,card,int(p["transfer_levels"]),{},"chef","传炉")
			p["transfer_levels"]=0
		_apply_enter(card,index,seat)

func deploy_hand(hand_index:int,slot_index:int,seat:int=0) -> bool:
	if not can_deploy_hand(hand_index,slot_index,seat): return false
	var card:Dictionary=players[seat]["hand"][hand_index]
	if card["kind"]=="seasoning":
		return use_seasoning(hand_index,slot_index,-1,seat)
	players[seat]["hand"].remove_at(hand_index)
	_place(card,slot_index,seat)
	_flush_awakening_events()
	changed.emit()
	_flush_growth_events()
	return true

func deploy_market(market_index: int,slot_index: int,expected_uid: int=-1,seat: int=0) -> bool:
	if not _can_buy(market_index,expected_uid,seat) or not _can_place(players[seat]["market"][market_index],slot_index,seat,true):
		return false
	var p:Dictionary=players[seat]
	if p["market"][market_index]["kind"]=="seasoning":
		# Prevalidated result is one indivisible transaction, including the
		# actual payment (including zero-price purchases), triggers, effect, and refill.
		var before:Dictionary=p.duplicate(true)
		var shop_rng:int=_rng_shop.state
		var target_rng:int=_rng_seasoning_targets.state
		var uid_before:int=_uid
		p["hand"].append(_purchase(market_index,seat))
		if use_seasoning(p["hand"].size()-1,slot_index,-1,seat,market_index):return true
		# Defensive rollback on an unexpected validator/application mismatch.
		players[seat]=before
		_rng_shop.state=shop_rng
		_rng_seasoning_targets.state=target_rng
		_uid=uid_before
		return false
	_place(_purchase(market_index,seat),slot_index,seat)
	_refill_market_slot(seat,market_index)
	_flush_awakening_events()
	changed.emit()
	_flush_growth_events()
	return true

func move_dish(from_slot: int,to_slot: int,seat: int=0) -> bool:
	if not can_move_dish(from_slot,to_slot,seat):
		return false
	var board: Array=players[seat]["slots"]
	if from_slot!=to_slot:
		var moving: Dictionary=board[from_slot]
		board[from_slot]=board[to_slot]
		board[to_slot]=moving
		changed.emit()
	return true

func undeploy_slot(index: int,seat: int=0) -> bool:
	if not _can_play(seat) or not _valid_local_slot(index) or players[seat]["slots"][index].is_empty():
		return false
	var p: Dictionary=players[seat]
	p["hand"].append(p["slots"][index])
	p["slots"][index]={}
	changed.emit()
	return true

func _return_equipment(card:Dictionary,seat:int) -> void:
	var gear: String=String(card.get("equipment",""))
	if gear!="":
		players[seat]["equipment_inventory"].append(gear)
		card["equipment"]=""

func _dish_sell_gold(card:Dictionary,p:Dictionary)->int:
	# Read-only price preview. Only an actual voluntary sale spends the bonus.
	var bonus:int=int(Catalogue.TALENT_RULES["以旧换新"]["value"]) if "以旧换新" in p["talents"] and not bool(p["effects_triggered"].get("old_trade_used",false)) else 0
	return int(card["sell_price"])+bonus

# Player UI and AI may quote a sale without changing its one-per-round state.
func sale_price(card:Dictionary,seat:int=0)->int:
	if not _valid_seat(seat) or card.get("kind","")!="dish":return 0
	return _dish_sell_gold(card,players[seat])

func _apply_sale_gold(card:Dictionary,p:Dictionary)->void:
	p["gold"]=int(p["gold"])+_dish_sell_gold(card,p)
	if "以旧换新" in p["talents"]:p["effects_triggered"]["old_trade_used"]=true

func is_awakening_return_in_hand(index:int,seat:int=0)->bool:
	return _hand_index(index,seat) and bool(players[seat]["hand"][index].get("awakening_return_pending",false))

func sell_hand(index: int,seat: int=0) -> bool:
	if not _can_trade(seat) or not _hand_index(index,seat) or is_awakening_return_in_hand(index,seat):
		return false
	var p: Dictionary=players[seat]
	var card: Dictionary=p["hand"][index]
	if card["kind"]=="dish":
		_apply_sale_gold(card,p)
		_return_equipment(card,seat)
	p["hand"].remove_at(index)
	if bool(card.get("awakened",false)):_restore_market_reservations(seat,String(card["id"]))
	changed.emit()
	return true

func sell_slot(index: int,seat: int=0) -> bool:
	if not _can_play(seat) or not _valid_local_slot(index) or players[seat]["slots"][index].is_empty():
		return false
	var p: Dictionary=players[seat]
	var card:Dictionary=p["slots"][index]
	if p["chef_id"]=="stone":
		var ratio:float=0.75 if "薪火相传" in p["talents"] else 0.5
		p["transfer_levels"]=maxi(int(p["transfer_levels"]),floori(float(int(card["level"])-1)*ratio))
	_return_equipment(card,seat)
	_apply_sale_gold(card,p)
	p["slots"][index]={}
	if bool(card.get("awakened",false)):_restore_market_reservations(seat,String(card["id"]))
	changed.emit()
	return true

func sell_market(index: int,expected_uid: int=-1,seat: int=0) -> bool:
	if not _can_play(seat) or not _can_buy(index,expected_uid,seat):
		return false
	var card: Dictionary=_purchase(index,seat)
	if card["kind"]=="dish":
		_apply_sale_gold(card,players[seat])
	_refill_market_slot(seat,index)
	changed.emit()
	return true

func _schedule_equipment(seat:int) -> void:
	# Approved breakfast rule: independent uniform draw with replacement.
	# Inventory/attached copies never affect probabilities. No human decision.
	if not _alive(seat) or (round_number-1)%3!=0: return
	var p:Dictionary=players[seat]
	if int(p["last_rare_spice_round"])==round_number: return
	var name:String=EQUIPMENT[_rng_spice.randi_range(0,EQUIPMENT.size()-1)]
	p["equipment_inventory"].append(name)
	p["equipment_offer"]=[]
	p["equipment_pending"]=0
	p["last_rare_spice"]=name
	p["last_rare_spice_round"]=round_number
	rare_spice_awarded.emit({"seat":seat,"round":round_number,"name":name,"spice_id":name,"equipment_id":name})

# Compatibility only. No obsolete offer or choice can be produced.
func choose_equipment(_index:int,_seat:int=0) -> bool:
	return false

func _auto_choose_pending(seat:int) -> void:
	var p:Dictionary=players[seat]
	if not p["recruit_offer"].is_empty(): choose_recruit(_best_recruit_index(seat),seat)
	_ensure_talent_offer(seat)
	while not p["talent_offer"].is_empty():
		if not choose_talent(_best_talent_index(seat),seat): break

func equip_from_inventory(equipment_index: int,slot_index: int,seat: int=0) -> bool:
	if not _can_play(seat) or not _valid_local_slot(slot_index):
		return false
	var p: Dictionary=players[seat]
	if p["slots"][slot_index].is_empty() or equipment_index<0 or equipment_index>=p["equipment_inventory"].size():
		return false
	var gear: String=p["equipment_inventory"][equipment_index]
	if String(p["slots"][slot_index].get("equipment",""))==gear:
		return false
	p["equipment_inventory"].remove_at(equipment_index)
	_return_equipment(p["slots"][slot_index],seat)
	p["slots"][slot_index]["equipment"]=gear
	changed.emit()
	return true

func move_equipment(from_slot: int,to_slot: int,seat: int=0) -> bool:
	if not _can_play(seat) or not _valid_local_slot(from_slot) or not _valid_local_slot(to_slot) or from_slot==to_slot:
		return false
	var board: Array=players[seat]["slots"]
	if board[from_slot].is_empty() or board[to_slot].is_empty() or String(board[from_slot].get("equipment",""))=="":
		return false
	var old: String=board[from_slot]["equipment"]
	if String(board[to_slot].get("equipment",""))==old:
		return false
	board[from_slot]["equipment"]=board[to_slot]["equipment"]
	board[to_slot]["equipment"]=old
	changed.emit()
	return true

func unequip(slot_index: int,seat: int=0) -> bool:
	if not _can_play(seat) or not _valid_local_slot(slot_index):
		return false
	var card: Dictionary=players[seat]["slots"][slot_index]
	if card.is_empty() or String(card.get("equipment",""))=="":
		return false
	_return_equipment(card,seat)
	changed.emit()
	return true

func _apply_open_effects(seat:int) -> void:
	var p:Dictionary=players[seat]
	# All card effects use one locked snapshot; no row/column prerequisites.
	# The simulator still handles original spatial skill rules independently.
	var board:Array=p["slots"]
	var snapshot:Array=board.duplicate(true)
	var stars:Array=[]
	var spiced:Array=[]
	for i in range(SLOT_COUNT):
		var c:Dictionary=snapshot[i]
		if c.get("cuisine","")!="星野":continue
		stars.append(i)
		if String(c.get("equipment",""))!="":spiced.append(i)
	var plan:Array=[]
	for i in stars:
		var c:Dictionary=snapshot[i]
		var rule:Dictionary=c["effect_rule"]
		var others:Array=stars.filter(func(j):return j!=i)
		var spiced_others:Array=spiced.filter(func(j):return j!=i)
		match String(c["id"]):
			"lvmaibing":
				if i in spiced:plan.append({"source":i,"slot":i,"bonus":int(rule["value"])})
			"mulutuan":
				for j in _random_slots(others,int(rule["max_targets"])):plan.append({"source":i,"slot":j,"bonus":int(rule["value"])})
			"fenglingchuan","shuangzhanhui":
				if i in spiced:
					plan.append({"source":i,"slot":i,"flag":rule["keyword"]})
					if rule.has("battle_bonus"):plan.append({"source":i,"slot":i,"bonus":int(rule["battle_bonus"])})
			"xingxiegao":
				if stars.size()>=int(rule["min_count"]):plan.append({"source":i,"slot":i,"level":int(rule["value"])})
			"liuxingtang":
				for j in _random_slots(spiced_others,int(rule["max_targets"])):plan.append({"source":i,"slot":j,"bonus":int(rule["value"])})
			"yueguikaoyu":
				if spiced.size()>=int(rule["min_count"]):plan.append({"source":i,"slot":i,"level":int(rule["value"])})
			"xunyepinpan":
				for j in _random_slots(spiced_others,int(rule["max_targets"])):plan.append({"source":i,"slot":j,"level":int(rule["value"])})
			"xingheyan":
				if spiced.size()>=int(rule["min_count"]):
					for j in spiced:plan.append({"source":i,"slot":j,"bonus":int(rule["value"])})
			"xuxingdun":
				if spiced.size()>=int(rule["min_count"]):
					plan.append({"source":i,"slot":i,"level":int(rule["self_value"])})
					for j in _random_slots(spiced_others,int(rule["max_targets"])):plan.append({"source":i,"slot":j,"level":int(rule["value"])})
	for action in plan:
		var c:Dictionary=board[action["slot"]]
		var source:Dictionary=board[int(action["source"])]
		if action.has("level"): _add_level_feedback(seat,c,int(action["level"]),source)
		if action.has("bonus"):
			var before:int=int(c.get("battle_bonus",0))
			c["battle_bonus"]=before+int(action["bonus"])
			_record_growth(seat,c,before,int(c["battle_bonus"]),source,"dish","","attraction")
		if action.has("flag"):
			var key:String=String(action["flag"])
			var before:int=1 if bool(c.get(key,false)) else 0
			c[key]=true
			_record_growth(seat,c,before,1,source,"dish","","keyword",key)
	if "厚积薄发" in p["talents"]:
		var dishes:Array=[]
		for i in range(SLOT_COUNT):
			if not snapshot[i].is_empty():dishes.append(i)
		for i in _random_slots(dishes,1):_add_level_feedback(seat,board[i],1,{},"chef","厚积薄发")

func _lock_economy(seat:int) -> void:
	var p:Dictionary=players[seat]
	if p["confirmed"]: return
	_auto_choose_pending(seat)
	_apply_open_effects(seat)
	for card in p["slots"]:
		if not card.is_empty(): card["stock"]=Catalogue.dish_portions(int(card["level"]))
	p["confirmed"]=true
	p["locked_slots"]=p["slots"].duplicate(true)
	p["locked_talents"]=p["talents"].duplicate(true)
	p["locked_chef_id"]=p["chef_id"]
	p["last_locked_gold"]=int(p["gold"]) if "留金进修" in p["talents"] else 0
	# Immediate XP reward follows the committed lock. A newly unlocked
	# talent is offered normally, but cannot mutate the locked battle.
	if p["last_locked_gold"]>=3:_add_xp(seat,int(Catalogue.TALENT_RULES["留金进修"]["value"]))
	_flush_growth_events()

# Read-only, original hand indices in the exact discard order. The UI uses
# this for owner-only overflow warnings; no card is dropped before service.
# Retain the existing pending / same-round awakening protection including the
# deterministic latest-first fallback when protected cards alone exceed capacity.
func hand_service_overflow_indices(seat:int=0)->Array[int]:
	# During service/result the next trim occurs in the next round. A card
	# protected only by the current round's historical return marker is then
	# ordinary; a genuinely pending awakened return stays protected.
	return _service_overflow_indices(seat,round_number+1 if phase in [PHASE_SERVICE,PHASE_RESULT] else round_number)

func _service_overflow_indices(seat:int,service_round:int)->Array[int]:
	var indices:Array[int]=[]
	if not _valid_seat(seat):return indices
	var held:Array=players[seat]["hand"]
	var excess:int=maxi(0,held.size()-HAND_CAPACITY)
	if excess<=0:return indices
	var protected:Array[int]=[]
	for i in range(held.size()-1,-1,-1):
		if is_awakening_return_in_hand(i,seat) or int(held[i].get("awakening_return_round",0))==service_round:
			protected.append(i)
		else:
			indices.append(i)
			if indices.size()==excess:return indices
	for i:int in protected:
		indices.append(i)
		if indices.size()==excess:break
	return indices

func _trim_hand_for_service(seat: int) -> void:
	var p: Dictionary=players[seat]
	# The same projection drives warnings and actual disposal. Each returned
	# index refers to the original hand, so adjust for already removed earlier
	# indices while preserving the old precise disposal / equipment order.
	var removed:Array[int]=[]
	for original:int in _service_overflow_indices(seat,round_number):
		var discard:int=original
		for prior:int in removed:
			if prior<original:discard-=1
		var dropped:Dictionary=p["hand"].pop_at(discard)
		removed.append(original)
		if bool(dropped.get("awakened",false)):
			p["awakening_trimmed"].append({"uid":dropped["uid"],"card_id":dropped["id"],"round":round_number,"copies":dropped["copies"]})
		_return_equipment(dropped,seat)
		if bool(dropped.get("awakened",false)):_restore_market_reservations(seat,String(dropped["id"]))

func _clear_temporary(seat:int) -> void:
	var p:Dictionary=players[seat]
	for collection in [p["slots"],p["hand"]]:
		for c in collection:
			if c.is_empty(): continue
			for flag in TEMPORARY_DISH_FLAGS:
				c[flag]=false
			c["battle_bonus"]=0
			c["retained_keywords"]=[]

func _reset_round_economy(seat:int,first_round:bool) -> void:
	var p:Dictionary=players[seat]
	p["confirmed"]=false
	# Outstanding choices acquired in service are resolved at the new meal
	# boundary; this does not alter the previous battle snapshot.
	if not first_round:
		# Human decision time not yet spent in service carries into preparation;
		# CPU choices are synchronous and do not use the human grace window.
		if seat!=0:_auto_choose_pending(seat)
		p["last_seasoning_names"]=p["seasoning_names"].duplicate()
		p["last_paid_merge_names"]=p["paid_merge_names"].duplicate()
	p["locked_slots"]=Board.empty_slots()
	p["locked_talents"]=[]
	p["locked_chef_id"]=""
	p["purchase_count"]=0
	p["refund_used"]=false
	p["talent_paid_seasonings"]=0
	p["talent_xp_spent"]=0
	p["talent_xp_awarded"]=false
	p["retention_candidates"]={}
	p["seasoning_names"]=[]
	p["seasoning_limits"]={}
	p["paid_merge_names"]=[]
	p["effects_triggered"]={}
	p["cpu_actions"]=0
	p["cpu_positioned"]=false
	p["awakening_trimmed"]=[]
	p["free_refreshes"]=1+(1 if p["last_outcome"] in ["loss","tie"] else 0)+(2 if "顺藤摸瓜" in p["talents"] else 0)
	p["special_refresh_vouchers"]=[]
	if not first_round and "金榜满街" in p["talents"]:
		_grant_special_refresh(seat,mini(5,int(p["chef_level"])))
	if not first_round:
		p["gold"]=int(p["gold"])+int(Catalogue.GOLD_BY_ROUND[mini(round_number-1,Catalogue.GOLD_BY_ROUND.size()-1)])
		_add_xp(seat,1+int(Catalogue.TALENT_RULES["深夜进修"]["value"]) if "深夜进修" in p["talents"] else 1)
		if "香材有余" in p["talents"]:
			var material_rule:Dictionary=Catalogue.TALENT_RULES["香材有余"]
			if p["paid_used_seasonings"].size()>=int(material_rule["use_count"]):_grant_generic_seasoning(seat,mini(5,int(p["chef_level"])))
	p["paid_used_seasonings"]=[]
	_clear_temporary(seat)
	for collection in [p["slots"],p["hand"]]:
		for c in collection:
			if c.get("kind","")=="dish":
				if not first_round:
					c["retained_keywords"]=c.get("pending_retained_keywords",[]).duplicate()
					for key in c["retained_keywords"]:c[key]=true
					c["pending_retained_keywords"]=[]
				if not first_round and int(c.get("chenniang",0))>0:
					_add_level_feedback(seat,c,1,{},"seasoning","chenniang")
					c["chenniang"]=int(c["chenniang"])-1
				c["stock"]=Catalogue.dish_portions(int(c["level"]))
	for card in p["reserved_next"]: p["hand"].append(card)
	p["reserved_next"]=[]
	if first_round and p["chef_id"]=="human_female":p["hand"].append(_new_card("suanweifen"))
	if (round_number-1)%3==0: _schedule_equipment(seat)
	_begin_choice_if_needed(seat)

func _apply_round_start_effects(seat:int) -> void:
	var p:Dictionary=players[seat]
	if p["chef_id"]=="mushroom" and p["last_cuisine_sales"].size()>=2:
		p["gold"]=int(p["gold"])+2
		if p["last_three_cuisine_exclusive"]:_grant_three_cuisine_reward(seat)
	p["last_cuisine_sales"]={}
	var snapshot:Array=p["slots"].duplicate(true)
	var plan:Array=[]
	# Select every deterministic growth target from the same opening snapshot;
	# later effects do not change another effect's chosen recipient.
	for i in range(SLOT_COUNT):
		var c:Dictionary=snapshot[i]
		if c.is_empty(): continue
		var id:String=c["id"]
		var rule:Dictionary=c["effect_rule"]
		var amount:int=int(rule.get("value",1))
		var count:int=int(rule.get("count",1))
		var targets:int=int(rule.get("max_targets",1))
		match id:
			"baihuapan":
				if not _friendly_from(snapshot,i,"",true).is_empty(): plan.append({"source":i,"level":i,"amount":amount})
			"huachaoyan","chilushengyan":
				var group:String="云都" if id=="huachaoyan" else "赤炉"
				for j in _random_slots(_friendly_from(snapshot,i,group),targets):plan.append({"source":i,"level":j,"amount":amount})
			"yunzhilao":
				if int(p["last_sweet_sales"])>=int(rule["min_count"]): plan.append({"gold":amount})
			"yunqichaxi":
				if p["last_sweet_names"].size()>=int(rule["min_count"]): plan.append({"recruit":"云都","max":int(p["chef_level"]),"count":count})
			"qiancengyunta":
				if p["last_sweet_names"].size()>=int(rule["min_count"]):
					plan.append({"recruit":"云都","max":int(p["chef_level"]),"count":count})
					for j in _random_slots(_friendly_from(snapshot,i,"云都"),targets):plan.append({"source":i,"level":j,"amount":amount})
			"biyuniang":
				if not _friendly_from(snapshot,i,"镜湖").is_empty(): plan.append({"gold":amount})
			"bingjingpinpan":
				if p["last_seasoning_names"].size()>=int(rule["min_count"]): plan.append({"seasoning":int(p["chef_level"]),"count":count})
			"liuliyan":plan.append({"recruit":"镜湖","max":int(p["chef_level"]),"count":count})
			"kaishitang":
				if not p["last_paid_merge_names"].is_empty():
					plan.append({"recruit":"赤炉","max":int(p["chef_level"]),"count":count})
					if rule["op"]=="recruit_and_level":plan.append({"source":i,"level":i,"amount":amount})
			"luxindadun":
				if p["last_paid_merge_names"].size()>=int(rule["min_count"]): plan.append({"gold":amount})
	for action in plan:
		if action.has("level"): _add_level_feedback(seat,p["slots"][action["level"]],int(action["amount"]),p["slots"][action["source"]])
		elif action.has("gold"): p["gold"]=int(p["gold"])+int(action["gold"])
		elif action.has("recruit"):
			for _count in range(int(action["count"])):_recruit(seat,String(action["recruit"]),false,int(action["max"]))
		elif action.has("seasoning"):
			for _count in range(int(action["count"])):_grant_generic_seasoning(seat,int(action["seasoning"]))

func _release_eliminated(seat: int) -> void:
	var p: Dictionary=players[seat]
	p["slots"]=Board.empty_slots()
	p["market"]=[{},{},{},{}]
	p["hand"]=[]
	p["reserved_next"]=[]
	p["reserved_market"]=[]
	p["recruit_offer"]=[]
	p["recruit_offer_kind"]=""
	p["special_refresh_vouchers"]=[]
	p["transfer_levels"]=0
	p["equipment_inventory"]=[]
	p["equipment_offer"]=[]
	p["equipment_pending"]=0
	p["talent_pending"]=0
	p["talent_offer"]=[]
	p["locked_slots"]=Board.empty_slots()
	p["locked_talents"]=[]

