extends RefCounted
## ENC-01 read-only catalogue, based on actual approved data.
const RULE_DATA = preload("res://scripts/gameplay/production_catalog.gd")
const CATEGORIES := [
	{"id":"rules","name":"玩法规则"}, {"id":"chef","name":"厨师"}, {"id":"guest","name":"食客"},
	{"id":"dish","name":"菜品"}, {"id":"seasoning","name":"调料"}, {"id":"talent","name":"天赋"}, {"id":"equipment","name":"稀有香料"}
]
const RULES := [
	{"id":"immediate","name":"美食街对决","asset_path":"res://assets/board/street.png","summary":"每回合，厨师两两对决，在美食街两侧争夺食客。","details":["备战后自动营业，食客沿街寻找心仪的菜品。第1回合两位食客分别从两端入场，初始心动要求均为1，每位最多吃1份。","每到一列，食客优先选择吸引力最高、达到心动要求又符合口味的菜品；两道菜同分时随机选择。每吃一份菜，厨师获得1点人气。菜品售罄才离开摊位。"],"rule_ref":"MATCH、SERV、SETTLE"},
	{"id":"damage","name":"人气与胜负","asset_path":"res://assets/board/street.png","summary":"本回合人气更高的一方获胜，败方扣血。","details":["每回合人气从0开始。败方扣血 = 双方人气差 + 基础扣血；平局双方不扣血，下回合各额外获得1次免费刷新；败方下回合也额外获得1次免费刷新。第1–3回合基础扣1点，之后每3回合增加3点（1、4、7、10……）。","例如：第4回合，人气2:5，败方扣7点生命（人气差3 + 基础4）。"],"rule_ref":"SETTLE-001、SETTLE-002"},
	{"id":"ranking","name":"淘汰与排名","asset_path":"res://assets/board/street.png","summary":"生命归零即淘汰，最后存活的厨师夺冠。","details":["每位厨师开局拥有36点生命。越早淘汰，名次越低。若同一回合淘汰，结算后生命更高者排名在前，其次比较本回合开始时的生命，仍相同则随机决定。"],"rule_ref":"SETTLE-003、SETTLE-005"},
	{"id":"awakening","name":"菜品觉醒","asset_path":"res://assets/board/street.png","summary":"四张同名菜品合成后觉醒，卡牌效果获得强化。","details":["同一道菜与3张同名菜品合成后觉醒，强化卡牌效果并回到手牌，保留原等级和稀有香料。","仅提升等级不会推进觉醒。再次上阵可触发强化后的上阵效果。","持有已觉醒菜品时，购买同名菜品不消耗库存；库存为0时无法刷新到该菜品。"],"rule_ref":"CARD"},
	{"id":"guest_states","name":"食客状态","asset_path":"res://assets/board/street.png","summary":"喜甜、喜酸、喜清会改变食客对双方菜品的吸引力。","details":["喜甜：双方【甜品】对该食客的吸引力增加。","喜酸：双方带【酸味】的菜品对该食客的吸引力增加。","喜清：双方不带【酸味】的菜品对该食客的吸引力增加，包含不带酸味的甜品。","例如，喜甜+2使双方甜品对该食客的吸引力+2。"],"rule_ref":"SERV-003"},
	{"id":"hand_capacity","name":"手牌","asset_path":"res://assets/board/street.png","summary":"手牌上限8张。","details":["手牌可以暂时超出上限，出餐时清理多出的牌。稀有香料不占手牌上限。"],"rule_ref":"CARD"},
	{"id":"rare_spices","name":"稀有香料","asset_path":"res://assets/board/street.png","summary":"每道菜品最多装备1件稀有香料，同名香料不能重复装备。","details":["更换稀有香料时，原香料回到库存。藤若的连香只为未装备且未收到共享的菜品共享效果，共享效果不叠加。"],"rule_ref":"EQUIP"}
]
const CHEF_ASSETS := {
	"human_female":{"file":"Chef_Human_Female","species":"人类","appearance":"紫发髻、紫花围裙、金色行徽。"},
	"human_male":{"file":"Chef_Human_Male","species":"人类","appearance":"蓬松短发与头带、麦包纹围裙。"},
	"fox":{"file":"Chef_Fox","species":"狐族","appearance":"橙色狐耳尾、绿色叶纹围裙。"},
	"mushroom":{"file":"Chef_Mushroom","species":"蘑菇族","appearance":"橙白斑点菌帽、蘑菇纹围裙。"},
	"stone":{"file":"Chef_Stone","species":"石灵","appearance":""},
	"plant":{"file":"Chef_Plant","species":"藤灵","appearance":""},
	"tide":{"file":"Chef_Tide","species":"水灵","appearance":""},
	"ember":{"file":"Chef_Ember","species":"火灵","appearance":""}
}
const GUEST_ASSETS := {
	"moon_rabbit":"res://assets/guests/Guest_MoonRabbit.png","spring_spirit":"res://assets/guests/Guest_SpringSpirit.png",
	"ember_finch":"res://assets/guests/Guest_EmberFinch.png","stone_ape":"res://assets/guests/Guest_StoneApe.png",
	"moss_spirit":"res://assets/guests/Guest_MossSpirit.png","sand_otter":"res://assets/guests/Guest_SandOtter.png"
}
const VERSION := "Bible v0.4.1"

static func portion_growth_text() -> String:
	var step: int = RULE_DATA.PORTION_STEP_LEVEL
	return "每达到%d级、%d级、%d级……基础份量增加1份。" % [step,2*step,3*step]

static func portion_examples_text() -> String:
	var step: int = RULE_DATA.PORTION_STEP_LEVEL
	var examples: Array[String] = []
	for level: int in [1,step,2*step,3*step]:
		examples.append("%d级%d份" % [level,RULE_DATA.dish_portions(level)])
	return "、".join(examples)+"。"

static func categories() -> Array:
	return CATEGORIES.duplicate(true)

static func _augment(source: Dictionary, category: String, rule: String, status: String) -> Dictionary:
	var e: Dictionary = source.duplicate(true)
	e["category"] = category
	e["rule_ref"] = e.get("rule_ref",rule)
	e["content_version"] = VERSION
	e["availability"] = status
	return e

static func entries(category: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match category:
		"rules":
			for source: Dictionary in RULES:
				var e: Dictionary = _augment(source,category,"GDD 1.5","implemented")
				if e.id == "immediate":
					e.details.append(portion_growth_text()+"\n"+portion_examples_text())
				result.append(e)
		"chef":
			for id:String in RULE_DATA.CHEF_RULES:
				var e:Dictionary=_augment(RULE_DATA.CHEF_RULES[id],category,"DEF-002, DEF-008","implemented")
				var art:Dictionary=CHEF_ASSETS[id]
				e["asset_path"]="res://assets/chefs/"+str(art.file)+".png"
				e["species"]=art.species
				e["appearance"]=art.appearance
				var exclusive_name:String=str(RULE_DATA.EXCLUSIVE_TALENTS.get(id,""))
				e["exclusive_talent"]=RULE_DATA.TALENT_RULES.get(exclusive_name,{}).duplicate(true)
				e["type"]="厨师被动 · "+str(e.get("skill_name",""))
				result.append(e)
		"guest":
			for source: Dictionary in RULE_DATA.GUESTS:
				var e: Dictionary = _augment(source,category,"DEF-005, SERV-001, SERV-003","implemented")
				e["asset_path"] = GUEST_ASSETS.get(source.id,"")
				result.append(e)
		"dish", "seasoning":
			for raw_id: String in RULE_DATA.CARDS:
				var source: Dictionary = RULE_DATA.CARDS[raw_id]
				if source.get("kind") != category:
					continue
				var e: Dictionary = _augment(source,category,"CARD-005","implemented")
				e["id"] = raw_id
				e["base_attraction"] = RULE_DATA.dish_attraction(int(source.get("tier",1)),1) if category == "dish" else 0
				e["sell_price"] = 1 if category == "dish" else 0
				e["asset_path"] = "res://assets/dishes/%s.png" % raw_id
				result.append(e)
			result.sort_custom(_card_sort)
		"talent":
			var names:Array=RULE_DATA.TALENTS.duplicate()
			for talent_name:Variant in RULE_DATA.EXCLUSIVE_TALENTS.values():names.append(str(talent_name))
			for name_text:String in names:
				var e:Dictionary=_augment(RULE_DATA.TALENT_RULES[name_text],category,"TAL-001","implemented")
				for chef_id:String in RULE_DATA.EXCLUSIVE_TALENTS:
					if RULE_DATA.EXCLUSIVE_TALENTS[chef_id]==name_text:
						e["exclusive_chef"]=str(RULE_DATA.CHEF_RULES[chef_id].name)
				e.erase("type")
				e["asset_path"]="res://assets/talents/%s.png"%e.id
				result.append(e)
		"equipment":
			for name_text:String in RULE_DATA.EQUIPMENT:
				var e:Dictionary=_augment(RULE_DATA.EQUIPMENT_RULES[name_text],category,"TAL-001","implemented")
				e.erase("type")
				e["model_key"]=name_text
				e["asset_path"]="res://assets/equipment/%s.png"%e.id
				result.append(e)
	return result

static func _card_sort(a: Dictionary,b: Dictionary) -> bool:
	if int(a.tier)!=int(b.tier):
		return int(a.tier)<int(b.tier)
	var order := ["云都","镜湖","赤炉","星野"]
	var ai:int=order.find(a.get("cuisine",""))
	var bi:int=order.find(b.get("cuisine",""))
	return ai<bi if ai!=bi else str(a.id)<str(b.id)

static func get_entry(category: String,id: String) -> Dictionary:
	for e: Dictionary in entries(category):
		if e.id == id:
			return e
	return {}

static func get_filtered(category: String,query: String="",cuisine: String="",tier: int=0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var q: String = query.strip_edges().to_lower()
	for e: Dictionary in entries(category):
		if cuisine=="通用":
			if not str(e.get("cuisine","")).is_empty():continue
		elif not cuisine.is_empty() and e.get("cuisine","")!=cuisine:
			continue
		if tier>0 and int(e.get("tier",0))!=tier:
			continue
		var fields: Array[String] = []
		for key: String in ["id","name","summary","details","species","appearance","preference","effect","awakened_effect","skill","skill_name","type","cuisine","exclusive_chef","exclusive_talent"]:
			fields.append(str(e.get(key,"")))
		if bool(e.get("dessert",false)):
			fields.append("甜品")
		if not q.is_empty() and not " ".join(fields).to_lower().contains(q):
			continue
		result.append(e)
	return result

static func resolve_art(entry: Dictionary) -> String:
	var path: String = str(entry.get("asset_path",""))
	if not path.is_empty() and ResourceLoader.exists(path):
		return path
	var kind: String = str(entry.get("category",""))
	var fallbacks := {"chef":"res://assets/ui/placeholder_talent.svg","dish":"res://assets/ui/placeholder_dish.svg","seasoning":"res://assets/ui/placeholder_seasoning.svg","talent":"res://assets/ui/placeholder_talent.svg","equipment":"res://assets/ui/placeholder_equipment.svg"}
	var fallback: String = str(fallbacks.get(kind,""))
	if not fallback.is_empty() and ResourceLoader.exists(fallback):
		return fallback
	match kind:
		"talent": return "res://assets/ui/bell.svg"
		"equipment": return "res://assets/ui/slot.svg"
		_: return "res://assets/ui/placeholder_dish.svg"
