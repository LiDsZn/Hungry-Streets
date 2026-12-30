extends RefCounted
## VS01 v0.1.1：单食客切片的纯状态机（与表现层分离）。
## 升本和市场保留真实品阶/库存；完整多人/天赋/装备/高阶跨回合连锁仍属后续里程碑。
signal changed()
signal phase_changed(phase: String)
signal consumed(slot_index: int, votes: int)
signal leveled_up(level: int)

const SLOT_COUNT := 5
const HAND_CAPACITY := 8
const DISH_LIMIT_T1 := 18
const DISH_LIMITS := [18,15,12,8,5]
const STARTING_GOLD := 8
const MAX_CHEF_LEVEL := 5
const XP_THRESHOLDS := [8,12,16,20,0]
const PLACEMENT_LIMITS := [2,3,4,4,4]
const ODDS_BY_LEVEL := [[100,0,0,0,0],[75,25,0,0,0],[45,35,20,0,0],[25,35,30,10,0],[10,25,35,20,10]]
const PHASE_PREP := "prep"
const PHASE_SERVICE := "service"
const PHASE_RESULT := "result"
const A_CELLS := [Vector2i(3,5), Vector2i(5,4), Vector2i(7,3), Vector2i(9,2), Vector2i(11,1)]
const B_CELLS := [Vector2i(3,7), Vector2i(5,6), Vector2i(7,5), Vector2i(9,4), Vector2i(11,3)]
const GUESTS := [
	{"id":"moon_rabbit","name":"月兔","preference":"甜品偏好：吸引力+1","preferred":"dessert","forbidden":"","max_consumptions":1},
	{"id":"spring_spirit","name":"泉灵","preference":"酸味偏好：吸引力+1","preferred":"acid","forbidden":"","max_consumptions":1},
	{"id":"ember_finch","name":"焰雀","preference":"厌酸：不消费酸味菜品","preferred":"","forbidden":"acid","max_consumptions":1},
	{"id":"stone_ape","name":"岩猿","preference":"厌甜品：不消费甜品","preferred":"","forbidden":"dessert","max_consumptions":2}
]
const CARDS := {
	"guimisu": {
		"name": "桂蜜酥",
		"kind": "dish",
		"tier": 1,
		"price": 3,
		"cuisine": "云都",
		"dessert": true,
		"effect": "登场：有另一道甜品在场时，自身+1级",
		"skill": "主动 吆喝：每3秒，范围2格内食客获得甜品Buff+1；Lv.3起+2",
		"interval": 3,
		"radius": 2,
		"buff": "dessert",
		"base": 1,
		"high": 2
	},
	"huagao": {
		"name": "花糕",
		"kind": "dish",
		"tier": 2,
		"price": 3,
		"cuisine": "云都",
		"dessert": true,
		"effect": "合成：另一道云都菜+1级",
		"skill": "被动：被消费后，范围2格内最近一位未锁定食客获得甜品Buff+1；Lv.3起+2",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"qionghuashuangsu": {
		"name": "琼花双酥",
		"kind": "dish",
		"tier": 3,
		"price": 3,
		"cuisine": "云都",
		"dessert": true,
		"effect": "登场：另一道甜品+1级",
		"skill": "被动：食客首次浏览本菜前已有甜品Buff时，本菜对其吸引力+1；Lv.3起+2",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"baihuapan": {
		"name": "百花盘",
		"kind": "dish",
		"tier": 4,
		"price": 3,
		"cuisine": "云都",
		"dessert": false,
		"effect": "整备：场上有友方甜品，自身+1级",
		"skill": "被动：另一道友方甜品被消费后，自身吸引力+1，本回合最多2次",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"huachaoyan": {
		"name": "花朝宴",
		"kind": "dish",
		"tier": 5,
		"price": 3,
		"cuisine": "云都",
		"dessert": true,
		"effect": "整备：最多两道其他云都菜各+1级",
		"skill": "主动 百花吆喝：每2秒，范围3格，甜品Buff+2；Lv.3起+3",
		"interval": 2,
		"radius": 3,
		"buff": "dessert",
		"base": 2,
		"high": 3
	},
	"qinglugeng": {
		"name": "清露羹",
		"kind": "dish",
		"tier": 1,
		"price": 3,
		"cuisine": "镜湖",
		"dessert": false,
		"effect": "使用提升本菜等级的效果牌时，额外+1级",
		"skill": "主动 引味：每3秒，范围2格，酸味Buff+1；Lv.3起+2",
		"interval": 3,
		"radius": 2,
		"buff": "acid",
		"base": 1,
		"high": 2
	},
	"qingquangeng": {
		"name": "清泉羹",
		"kind": "dish",
		"tier": 2,
		"price": 3,
		"cuisine": "镜湖",
		"dessert": false,
		"effect": "登场：若场上另一道镜湖菜存在，自身+1级",
		"skill": "被动：本菜本轮具有【酸味】时，自身吸引力+1",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"xuelugao": {
		"name": "雪露糕",
		"kind": "dish",
		"tier": 3,
		"price": 3,
		"cuisine": "镜湖",
		"dessert": true,
		"effect": "合成：自身额外+1级",
		"skill": "主动 远香：每3秒，范围3格，酸味Buff+1；Lv.3起+2",
		"interval": 3,
		"radius": 3,
		"buff": "acid",
		"base": 1,
		"high": 2
	},
	"biyuniang": {
		"name": "碧玉酿",
		"kind": "dish",
		"tier": 4,
		"price": 3,
		"cuisine": "镜湖",
		"dessert": false,
		"effect": "整备：有另一道镜湖菜在场，获得1金币",
		"skill": "被动：消费后，范围3格内最近最多2位未锁定食客获得酸味Buff+2；Lv.3起+3",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"liuliyan": {
		"name": "琉璃宴",
		"kind": "dish",
		"tier": 5,
		"price": 3,
		"cuisine": "镜湖",
		"dessert": false,
		"effect": "整备：从剩余真实牌池招募一张当前厨师等级可刷出的镜湖菜",
		"skill": "主动 琉璃雾：每2秒，范围3格，酸味Buff+2；Lv.3起+3",
		"interval": 2,
		"radius": 3,
		"buff": "acid",
		"base": 2,
		"high": 3
	},
	"luhuobing": {
		"name": "炉火薄饼",
		"kind": "dish",
		"tier": 1,
		"price": 3,
		"cuisine": "赤炉",
		"dessert": false,
		"effect": "付费合成：自身额外+1级",
		"skill": "被动：另一道友方菜被消费后，自身吸引力+1，本回合一次",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"kaozaojianbing": {
		"name": "开灶煎饼",
		"kind": "dish",
		"tier": 2,
		"price": 3,
		"cuisine": "赤炉",
		"dessert": false,
		"effect": "其他赤炉菜付费合成时自身+1级",
		"skill": "被动：自身被消费后，最近一道仍可供餐的友方菜吸引力+1",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"kaishitang": {
		"name": "开市汤",
		"kind": "dish",
		"tier": 3,
		"price": 3,
		"cuisine": "赤炉",
		"dessert": false,
		"effect": "其他赤炉菜付费合成时，从真实池预约一张当前可刷出的赤炉菜，下回合领取",
		"skill": "被动：另一道友方菜被消费后，自身吸引力+1，本回合最多2次",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"chilushengyan": {
		"name": "赤炉盛宴",
		"kind": "dish",
		"tier": 4,
		"price": 3,
		"cuisine": "赤炉",
		"dessert": false,
		"effect": "整备：另一道赤炉菜+1级",
		"skill": "被动：被消费后，最近两道仍可供餐的友方菜各+1吸引力",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"jiuzaoyan": {
		"name": "九灶宴",
		"kind": "dish",
		"tier": 5,
		"price": 3,
		"cuisine": "赤炉",
		"dessert": false,
		"effect": "其他赤炉菜付费合成时，从真实牌池立即招募一张合法赤炉菜",
		"skill": "被动：另一道友方菜被消费后，自身吸引力+2，本回合最多2次",
		"interval": 0,
		"radius": 0,
		"buff": "",
		"base": 0,
		"high": 0
	},
	"suanweifen": {
		"name": "酸味粉",
		"kind": "seasoning",
		"tier": 1,
		"price": 1,
		"cuisine": "",
		"dessert": false,
		"effect": "本回合指定菜品获得【酸味】",
		"skill": ""
	},
	"xiaohuojinghua": {
		"name": "小火精华",
		"kind": "seasoning",
		"tier": 2,
		"price": 3,
		"cuisine": "",
		"dessert": false,
		"effect": "指定一至二阶菜品，永久等级+1",
		"skill": ""
	},
	"tongxizhaomuxiang": {
		"name": "同系招募香",
		"kind": "seasoning",
		"tier": 3,
		"price": 4,
		"cuisine": "",
		"dessert": false,
		"effect": "指定一个未禁用菜系，获得从当前可刷出的真实池抽取的该系菜品1张",
		"skill": ""
	},
	"luxinnongsuoye": {
		"name": "炉心浓缩液",
		"kind": "seasoning",
		"tier": 4,
		"price": 5,
		"cuisine": "",
		"dessert": false,
		"effect": "指定一道菜，永久等级+2",
		"skill": ""
	},
	"zaibeicanxiang": {
		"name": "再备餐香",
		"kind": "seasoning",
		"tier": 5,
		"price": 5,
		"cuisine": "",
		"dessert": false,
		"effect": "本回合指定菜品获得【再备餐】：首次被消费后2秒恢复1份，限一次",
		"skill": ""
	}
}

var market: Array = [{}, {}, {}, {}, {}]
var hand: Array = []
var slots: Array = [{}, {}, {}, {}, {}]
var phase: String = PHASE_PREP
var round_number: int = 1
var day: int = 1
var meal_name: String = "早餐"
var gold: int = STARTING_GOLD
var chef_level: int = 1
var xp: int = 0
var xp_to_next: int = 8
var placement_limit: int = 2
var tier_probabilities: Array = [100,0,0,0,0]
var free_refreshes: int = 1
var banned_cuisine: String = "赤炉"
var votes: int = 0
var last_votes: int = 0

var guest_id: String
var guest_name: String
var guest_preference: String
var guest_preferred: String
var guest_forbidden: String
var guest_max_consumptions: int = 1
var guest_consumption_count: int = 0
var guest_buffs: Dictionary = {}
var visited_slots: Array[int] = []
var candidate_slots: Array[int] = []
var chosen_slot: int = -2  # -2 undecided, -1 no candidate or done, 0..4 reserved
var guest_consumed: bool = false  # True as soon as one actual consumption happens.
var _current_target_consumed: bool = false
var _next_uid: int = 1
var _rng := RandomNumberGenerator.new()
# Market purchases/refreshes must not change the current battle's random tie-breaking.
var _guest_rng := RandomNumberGenerator.new()
var _enter_triggered: Dictionary = {}
var _merge_triggered: Dictionary = {}
var _prep_triggered: Dictionary = {}
var _active_ticks: Dictionary = {}
var _browse_bonus: Dictionary = {}

func _init(seed_value: int = -1) -> void:
	if seed_value < 0:
		_rng.randomize()
		_guest_rng.randomize()
	else:
		_rng.seed = seed_value
		_guest_rng.seed = seed_value + 104729
	_select_guest()
	_fill_market()

func _select_guest() -> void:
	var spec: Dictionary = GUESTS[_guest_rng.randi_range(0, GUESTS.size()-1)]
	guest_id = spec["id"]
	guest_name = spec["name"]
	guest_preference = spec["preference"]
	guest_preferred = spec["preferred"]
	guest_forbidden = spec["forbidden"]
	guest_max_consumptions = int(spec["max_consumptions"])

func _new_card(id: String) -> Dictionary:
	var card: Dictionary = CARDS[id].duplicate(true)
	card["id"] = id
	card["uid"] = _next_uid
	_next_uid += 1
	card["level"] = 1
	card["attraction"] = int(card["tier"])
	card["stock"] = 1 if card["kind"] == "dish" else 0
	card["copies"] = 1 if card["kind"] == "dish" else 0
	card["has_entered"] = false
	card["acid"] = false
	card["battle_bonus"] = 0
	card["battle_bonus_count"] = 0
	card["restock"] = false
	return card

func _is_slot(index: int) -> bool:
	return index >= 0 and index < SLOT_COUNT

func _is_market(index: int) -> bool:
	return index >= 0 and index < market.size()

func _is_hand(index: int) -> bool:
	return index >= 0 and index < hand.size()

func _can_trade() -> bool:
	return phase == PHASE_PREP or phase == PHASE_SERVICE

func _used_copies(id: String) -> int:
	var count: int = 0
	for collection in [slots, hand, market]:
		for value in collection:
			var card: Dictionary = value
			if card.get("id", "") == id:
				count += int(card.get("copies", 0))
	return count

func _remaining_copies(id: String) -> int:
	var spec: Dictionary = CARDS[id]
	return maxi(0, int(DISH_LIMITS[int(spec["tier"])-1]) - _used_copies(id))

func _weighted_index(weights: Array) -> int:
	var total: int = 0
	for value in weights:
		total += int(value)
	if total <= 0:
		return -1
	var pick: int = _rng.randi_range(1, total)
	for i in range(weights.size()):
		pick -= int(weights[i])
		if pick <= 0:
			return i
	return -1

func _roll_dish(cuisine_filter: String = "") -> Dictionary:
	# Tier weights are renormalized over available tiers; actual physical copies
	# weight selection within a tier. Market reservation participates in availability.
	var ids_by_tier: Array = [[],[],[],[],[]]
	var tier_weights: Array = [0,0,0,0,0]
	for id in CARDS:
		var spec: Dictionary = CARDS[id]
		if spec["kind"] != "dish" or spec["cuisine"] == banned_cuisine:
			continue
		if cuisine_filter != "" and spec["cuisine"] != cuisine_filter:
			continue
		var tier_index: int = int(spec["tier"]) - 1
		if int(tier_probabilities[tier_index]) <= 0 or _remaining_copies(id) <= 0:
			continue
		ids_by_tier[tier_index].append(id)
		tier_weights[tier_index] = tier_probabilities[tier_index]
	var tier_index: int = _weighted_index(tier_weights)
	if tier_index < 0:
		return {}
	var ids: Array = ids_by_tier[tier_index]
	var copy_weights: Array = []
	for id in ids:
		copy_weights.append(_remaining_copies(id))
	var selected_index: int = _weighted_index(copy_weights)
	return _new_card(ids[selected_index]) if selected_index >= 0 else {}

func _roll_seasoning() -> Dictionary:
	var tier_index: int = _weighted_index(tier_probabilities)
	if tier_index < 0:
		return {}
	for id in CARDS:
		var spec: Dictionary = CARDS[id]
		if spec["kind"] == "seasoning" and int(spec["tier"]) == tier_index + 1:
			return _new_card(id)
	return {}

func _refill_slot(index: int) -> void:
	# Caller first transfers the bought entity to hand/board; no duped inventory.
	market[index] = _roll_dish() if index < 4 else _roll_seasoning()

func _fill_market() -> void:
	market = [{}, {}, {}, {}, {}] # All unsold reservations released together.
	for i in range(5):
		_refill_slot(i)

func refresh_market() -> bool:
	if not _can_trade() or (free_refreshes <= 0 and gold < 1):
		return false
	if free_refreshes > 0:
		free_refreshes -= 1
	else:
		gold -= 1
	_fill_market()
	changed.emit()
	return true

func _refresh_level_config() -> void:
	xp_to_next = int(XP_THRESHOLDS[chef_level-1])
	placement_limit = int(PLACEMENT_LIMITS[chef_level-1])
	tier_probabilities = ODDS_BY_LEVEL[chef_level-1].duplicate()

func _add_xp(amount: int) -> void:
	if chef_level >= MAX_CHEF_LEVEL:
		return
	xp += amount
	while chef_level < MAX_CHEF_LEVEL and xp >= xp_to_next:
		xp -= xp_to_next
		chef_level += 1
		_refresh_level_config()
		leveled_up.emit(chef_level)
	if chef_level >= MAX_CHEF_LEVEL:
		xp = 0

func _xp_remaining_to_max() -> int:
	var total: int = -xp
	for level_index in range(chef_level-1, MAX_CHEF_LEVEL-1):
		total += int(XP_THRESHOLDS[level_index])
	return maxi(0,total)

func buy_xp(amount: int = 1) -> bool:
	if not _can_trade() or amount <= 0 or chef_level >= MAX_CHEF_LEVEL:
		return false
	# A batch purchase cannot spend more than needed to reach maximum level.
	var actual: int = mini(amount, _xp_remaining_to_max())
	if actual <= 0 or gold < actual:
		return false
	gold -= actual
	_add_xp(actual)
	changed.emit()
	return true

func _can_buy(index: int, expected_uid: int = -1) -> bool:
	return _can_trade() and _is_market(index) and not market[index].is_empty() and gold >= int(market[index]["price"]) and (expected_uid < 0 or int(market[index]["uid"]) == expected_uid)

func _purchase(index: int) -> Dictionary:
	var card: Dictionary = market[index]
	gold -= int(card["price"])
	market[index] = {}
	return card

func buy_market(index: int, expected_uid: int = -1) -> bool:
	if not _can_buy(index, expected_uid):
		return false
	hand.append(_purchase(index))
	# Refill only after entity transfer, so reserved + held can never exceed stock.
	_refill_slot(index)
	changed.emit()
	return true

func _deployed_count() -> int:
	var total: int = 0
	for card in slots:
		if not card.is_empty():
			total += 1
	return total

func _can_place(card: Dictionary, slot_index: int, allow_seasoning: bool) -> bool:
	if phase != PHASE_PREP or not _is_slot(slot_index) or card.is_empty():
		return false
	var target: Dictionary = slots[slot_index]
	if card["kind"] == "seasoning":
		if not allow_seasoning or target.is_empty():
			return false
		match card["id"]:
			"suanweifen","luxinnongsuoye","zaibeicanxiang":
				return true
			"xiaohuojinghua":
				return int(target["tier"]) <= 2
			"tongxizhaomuxiang":
				# Choosing faction has its own API; dragging onto a dish of that faction
				# is a permitted convenience shortcut.
				return _has_available_dish(String(target["cuisine"]))
		return false
	if card["kind"] != "dish":
		return false
	if not target.is_empty():
		return target["id"] == card["id"]
	if _deployed_count() >= placement_limit:
		return false
	for deployed in slots:
		if deployed.get("id", "") == card["id"]:
			return false
	return true

func _has_available_dish(cuisine: String) -> bool:
	if cuisine == banned_cuisine:
		return false
	for id in CARDS:
		var spec: Dictionary = CARDS[id]
		if spec["kind"] == "dish" and spec["cuisine"] == cuisine and int(tier_probabilities[int(spec["tier"])-1]) > 0 and _remaining_copies(id) > 0:
			return true
	return false

func _update_attraction(card: Dictionary) -> void:
	card["attraction"] = int(card["tier"]) + int(card["level"]) - 1

func _add_level(card: Dictionary, amount: int) -> void:
	card["level"] = int(card["level"]) + amount
	_update_attraction(card)

func _friendly_slots(exclude: int, cuisine: String = "", desserts_only: bool = false) -> Array[int]:
	var result: Array[int] = []
	for i in range(SLOT_COUNT):
		if i == exclude or slots[i].is_empty():
			continue
		if cuisine != "" and slots[i]["cuisine"] != cuisine:
			continue
		if desserts_only and not slots[i]["dessert"]:
			continue
		result.append(i)
	result.sort_custom(func(a: int, b: int): return int(slots[a]["level"]) < int(slots[b]["level"]) or (int(slots[a]["level"]) == int(slots[b]["level"]) and a < b))
	return result

func _apply_level_seasoning(target: Dictionary, amount: int) -> void:
	_add_level(target, amount + (1 if target["id"] == "qinglugeng" else 0))

func use_recruit_seasoning(hand_index: int, cuisine: String) -> bool:
	if phase != PHASE_PREP or not _is_hand(hand_index) or hand[hand_index]["id"] != "tongxizhaomuxiang" or not _has_available_dish(cuisine):
		return false
	var recruit: Dictionary = _roll_dish(cuisine)
	if recruit.is_empty():
		return false
	hand.remove_at(hand_index)
	hand.append(recruit)
	changed.emit()
	return true

func _place(card: Dictionary, slot_index: int) -> void:
	var target: Dictionary = slots[slot_index]
	if card["kind"] == "seasoning":
		match card["id"]:
			"suanweifen":
				target["acid"] = true
			"xiaohuojinghua":
				_apply_level_seasoning(target,1)
			"luxinnongsuoye":
				_apply_level_seasoning(target,2)
			"zaibeicanxiang":
				target["restock"] = true
			"tongxizhaomuxiang":
				var recruit: Dictionary = _roll_dish(String(target["cuisine"]))
				if not recruit.is_empty():
					hand.append(recruit)
		return
	if not target.is_empty():
		target["level"] = int(target["level"]) + int(card["level"])
		target["copies"] = int(target["copies"]) + int(card["copies"])
		target["acid"] = bool(target["acid"]) or bool(card["acid"])
		target["restock"] = bool(target["restock"]) or bool(card["restock"])
		_update_attraction(target)
		if not _merge_triggered.has(target["id"]):
			_merge_triggered[target["id"]] = true
			if target["id"] == "xuelugao":
				_add_level(target,1)
			elif target["id"] == "huagao":
				var others: Array[int] = _friendly_slots(slot_index,"云都")
				if not others.is_empty():
					_add_level(slots[others[0]],1)
		return
	slots[slot_index] = card
	if not bool(card["has_entered"]):
		card["has_entered"] = true
		if not _enter_triggered.has(card["id"]):
			_enter_triggered[card["id"]] = true
			var desserts: Array[int] = _friendly_slots(slot_index,"",true)
			match card["id"]:
				"guimisu":
					if not desserts.is_empty():
						_add_level(card,1)
				"qionghuashuangsu":
					if not desserts.is_empty():
						_add_level(slots[desserts[0]],1)
				"qingquangeng":
					if not _friendly_slots(slot_index,"镜湖").is_empty():
						_add_level(card,1)

func deploy_hand(hand_index: int, slot_index: int) -> bool:
	if not _is_hand(hand_index):
		return false
	var card: Dictionary = hand[hand_index]
	if not _can_place(card, slot_index, true):
		return false
	hand.remove_at(hand_index)
	_place(card, slot_index)
	changed.emit()
	return true

func deploy_market(market_index: int, slot_index: int, expected_uid: int = -1) -> bool:
	if not _can_buy(market_index, expected_uid) or not _can_place(market[market_index], slot_index, false):
		return false
	_place(_purchase(market_index), slot_index)
	_refill_slot(market_index)
	changed.emit()
	return true

func move_dish(from_slot: int, to_slot: int) -> bool:
	if phase != PHASE_PREP or not _is_slot(from_slot) or not _is_slot(to_slot) or slots[from_slot].is_empty():
		return false
	if from_slot == to_slot:
		return true
	var moving: Dictionary = slots[from_slot]
	slots[from_slot] = slots[to_slot]
	slots[to_slot] = moving
	changed.emit()
	return true

func undeploy_slot(index: int) -> bool:
	if phase != PHASE_PREP or not _is_slot(index) or slots[index].is_empty():
		return false
	hand.append(slots[index])
	slots[index] = {}
	changed.emit()
	return true

func sell_hand(index: int) -> bool:
	if not _can_trade() or not _is_hand(index):
		return false
	if hand[index]["kind"] == "dish":
		gold += 1
	hand.remove_at(index)
	changed.emit()
	return true

func sell_slot(index: int) -> bool:
	if phase != PHASE_PREP or not _is_slot(index) or slots[index].is_empty():
		return false
	gold += 1
	slots[index] = {}
	changed.emit()
	return true

func start_service() -> bool:
	if phase != PHASE_PREP:
		return false
	# Keep the oldest eight held cards only at the lock boundary. Any purchases
	# during service may overflow temporarily until NEXT service lock.
	if hand.size() > HAND_CAPACITY:
		hand.resize(HAND_CAPACITY)
	for card in slots:
		if not card.is_empty():
			card["stock"] = 1
			card["battle_bonus"] = 0
			card["battle_bonus_count"] = 0
	visited_slots.clear()
	candidate_slots.clear()
	guest_buffs.clear()
	_browse_bonus.clear()
	_active_ticks.clear()
	chosen_slot = -2
	guest_consumed = false
	guest_consumption_count = 0
	_current_target_consumed = false
	votes = 0
	phase = PHASE_SERVICE
	phase_changed.emit(phase)
	changed.emit()
	return true

func _give_buff(key: String, magnitude: int) -> void:
	guest_buffs[key] = maxi(int(guest_buffs.get(key,0)),magnitude)

func apply_timed_active(tick: int, road_cell: Vector2i, side: String = "B") -> void:
	# Do not change current locked consumption, even if player trades/levels up.
	if phase != PHASE_SERVICE or (chosen_slot >= 0 and not _current_target_consumed) or chosen_slot == -1 or tick < 0 or _active_ticks.has(tick) or guest_consumption_count >= guest_max_consumptions:
		return
	_active_ticks[tick] = true
	var cells: Array = A_CELLS if side == "A" else B_CELLS
	for i in range(SLOT_COUNT):
		var dish: Dictionary = slots[i]
		if dish.is_empty() or int(dish["stock"]) <= 0:
			continue
		var interval: int = int(dish.get("interval",0))
		if interval <= 0 or tick % (interval*2) != 0:
			continue
		var cell: Vector2i = cells[i]
		var distance: int = absi(cell.x-road_cell.x) + absi(cell.y-road_cell.y)
		if distance > int(dish.get("radius",0)):
			continue
		_give_buff(String(dish["buff"]),int(dish["high"]) if int(dish["level"]) >= 3 else int(dish["base"]))

func _is_legal_dish(card: Dictionary) -> bool:
	if card.is_empty() or int(card["stock"]) <= 0:
		return false
	if guest_forbidden == "dessert" and bool(card["dessert"]):
		return false
	if guest_forbidden == "acid" and bool(card.get("acid",false)):
		return false
	return true

func browse_slot(slot_index: int) -> void:
	if phase != PHASE_SERVICE or chosen_slot != -2 or not _is_slot(slot_index) or visited_slots.has(slot_index):
		return
	visited_slots.append(slot_index)
	var card: Dictionary = slots[slot_index]
	if _is_legal_dish(card):
		candidate_slots.append(slot_index)
		if card["id"] == "qionghuashuangsu" and int(guest_buffs.get("dessert",0)) > 0:
			_browse_bonus[slot_index] = 2 if int(card["level"]) >= 3 else 1

func _effective_attraction(card: Dictionary, slot_index: int = -1) -> int:
	if not _is_legal_dish(card):
		return -1
	var score: int = int(card["attraction"]) + int(card.get("battle_bonus",0)) + int(_browse_bonus.get(slot_index,0))
	if bool(card["dessert"]):
		score += (1 if guest_preferred == "dessert" else 0) + int(guest_buffs.get("dessert",0))
	if bool(card.get("acid", false)):
		score += (1 if guest_preferred == "acid" else 0) + int(guest_buffs.get("acid",0))
		if card["id"] == "qingquangeng":
			score += 1
	return score

func effective_attraction(slot_index: int) -> int:
	if not _is_slot(slot_index):
		return -1
	return _effective_attraction(slots[slot_index],slot_index)

func choose_target() -> int:
	if phase != PHASE_SERVICE:
		return -1
	if chosen_slot == -1:
		return -1
	if chosen_slot >= 0:
		if not _current_target_consumed:
			return chosen_slot
		if guest_consumption_count >= guest_max_consumptions:
			chosen_slot = -1
			return -1
		chosen_slot = -2
		_current_target_consumed = false
	if visited_slots.size() != SLOT_COUNT:
		return -1
	var best_score: int = -1
	var tied: Array[int] = []
	for index in candidate_slots:
		var score: int = _effective_attraction(slots[index],index)
		if score < 0:
			continue
		if score > best_score:
			tied = [index]
			best_score = score
		elif score == best_score:
			tied.append(index)
	chosen_slot = tied[_guest_rng.randi_range(0, tied.size()-1)] if not tied.is_empty() else -1
	return chosen_slot

func _consume_passives(index: int) -> void:
	var target: Dictionary = slots[index]
	# The lone guest becomes eligible for a new decision after actual consumption
	# only when it has remaining purchases; same event cannot alter prior vote.
	if guest_consumption_count < guest_max_consumptions:
		if target["id"] == "huagao":
			_give_buff("dessert", 2 if int(target["level"]) >= 3 else 1)
		elif target["id"] == "biyuniang":
			_give_buff("acid",3 if int(target["level"]) >= 3 else 2)
	for i in range(SLOT_COUNT):
		var card: Dictionary = slots[i]
		if i != index and not card.is_empty() and int(card["stock"]) > 0 and card["id"] == "baihuapan" and bool(target["dessert"]) and int(card["battle_bonus_count"]) < 2:
			card["battle_bonus"] = int(card["battle_bonus"]) + 1
			card["battle_bonus_count"] = int(card["battle_bonus_count"]) + 1

func consume_target(slot_index: int) -> bool:
	if phase != PHASE_SERVICE or _current_target_consumed or guest_consumption_count >= guest_max_consumptions or not _is_slot(slot_index) or slot_index != chosen_slot:
		return false
	var target: Dictionary = slots[slot_index]
	if not _is_legal_dish(target):
		return false
	target["stock"] = int(target["stock"]) - 1
	guest_consumed = true
	_current_target_consumed = true
	guest_consumption_count += 1
	votes += 1
	_consume_passives(slot_index)
	consumed.emit(slot_index, votes)
	changed.emit()
	return true

func end_service() -> bool:
	# If a guest has another purchase to make, it must make a new selection;
	# -1 is an explicit no-candidate result, and max actual consumptions ends it.
	if phase != PHASE_SERVICE or chosen_slot == -2 or (chosen_slot >= 0 and (not _current_target_consumed or guest_consumption_count < guest_max_consumptions)):
		return false
	last_votes = votes
	phase = PHASE_RESULT
	phase_changed.emit(phase)
	changed.emit()
	return true

func _round_start_effects() -> void:
	for i in range(SLOT_COUNT):
		var dish: Dictionary = slots[i]
		if dish.is_empty() or _prep_triggered.has(dish["id"]):
			continue
		_prep_triggered[dish["id"]] = true
		match dish["id"]:
			"baihuapan":
				if not _friendly_slots(i,"",true).is_empty():
					_add_level(dish,1)
			"huachaoyan":
				var allies: Array[int] = _friendly_slots(i,"云都")
				for j in range(mini(allies.size(),2)):
					_add_level(slots[allies[j]],1)
			"biyuniang":
				if not _friendly_slots(i,"镜湖").is_empty():
					gold += 1
			"liuliyan":
				var card: Dictionary = _roll_dish("镜湖")
				if not card.is_empty():
					hand.append(card)

func next_round() -> bool:
	if phase != PHASE_RESULT:
		return false
	round_number += 1
	day = int((round_number-1)/3.0)+1
	meal_name = ["早餐","午餐","晚餐"][(round_number-1)%3]
	_add_xp(1)
	gold += 9 if round_number == 2 else (11 if round_number == 3 else 13)
	free_refreshes = 1
	votes = 0
	guest_buffs.clear()
	_enter_triggered.clear()
	_merge_triggered.clear()
	_prep_triggered.clear()
	for collection in [slots,hand]:
		for card in collection:
			if not card.is_empty():
				card["acid"] = false
				card["restock"] = false
				card["battle_bonus"] = 0
				card["battle_bonus_count"] = 0
				if card["kind"] == "dish":
					card["stock"] = 1
	_fill_market()
	_round_start_effects()
	_select_guest()
	guest_consumption_count = 0
	guest_consumed = false
	chosen_slot = -2
	_current_target_consumed = false
	phase = PHASE_PREP
	phase_changed.emit(phase)
	changed.emit()
	return true

