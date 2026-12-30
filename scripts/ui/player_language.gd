extends RefCounted
## Read-only UI descriptions of actual model fields. Static rule keywords are
## not live dish state; do not infer seasoning from a card's catalog keywords.
const Catalog=preload("res://scripts/gameplay/production_catalog.gd")
const TEMP_FLAGS:=["acid","relay","front_road","slow_restock","restock","zhuixiangzi","nuanguolu","cuixiangjing","shunchaoxiang","tianxiangnianglu","suanqingjiaoxiang","houxixingzi","liuxiangfeng","chenniang"]

static func seasoning_type(card:Dictionary)->String:
	var cuisine:String=str(card.get("cuisine",""))
	return "神奇调料" if cuisine.is_empty() else cuisine+" · 调料"

static func skill_heading(card:Dictionary)->String:
	var rule:Dictionary=card.get("skill_rule",{})
	var level:int=int(card.get("level",1))
	var stage:int=0
	for key:String in ["value","radius","interval","limit","max_targets","bonus"]:
		if level>=6 and Catalog.skill_stat(rule,6,key)!=Catalog.skill_stat(rule,1,key):stage=maxi(stage,6)
		if level>=12 and Catalog.skill_stat(rule,12,key)!=Catalog.skill_stat(rule,6,key):stage=12
	# Recook delay may have fractional steps (2, 1, 0.5 seconds).
	# Do not round these to integer stat values when deciding the label.
	var delay:float=float(rule.get("delay",0.0))
	var high_delay:float=float(rule.get("high_delay",delay))
	var elite_delay:float=float(rule.get("elite_delay",high_delay))
	if level>=6 and not is_equal_approx(high_delay,delay):stage=maxi(stage,6)
	if level>=12 and not is_equal_approx(elite_delay,high_delay):stage=12
	return "技能" if stage==0 else "技能 · %s级强化"%stage

static func has_dish_state(card:Dictionary)->bool:
	if str(card.get("kind",""))!="dish":return false
	for key:String in TEMP_FLAGS:
		if bool(card.get(key,false)):return true
	return false

static func guest_preference(info:Dictionary)->String:
	var species:String=str(info.get("species",info.get("id","")))
	# Use the same production definition as the simulator and encyclopedia.
	# This also upgrades isolated older slice captions without altering rules.
	for entry:Dictionary in Catalog.GUESTS:
		if str(entry.id)==species:return str(entry.preference)
	return legacy_text(str(info.get("preference","")))

static func guest_state_lines(info:Dictionary,lower_side:String="")->Array[String]:
	var result:Array[String]=[]
	var value:Variant=info.get("buffs",{})
	if value is Dictionary:
		var sweet:int=int(value.get("dessert",0))
		var sour:int=int(value.get("acid",0))
		var clean:int=maxi(int(value.get("plain",0)),maxi(int(value.get("mild",0)),int(value.get("clean",0))))
		if sweet>0:result.append("喜甜：双方【甜品】吸引力+%s"%sweet)
		if sour>0:result.append("喜酸：双方【酸味】菜品吸引力+%s"%sour)
		if clean>0:result.append("喜清：双方没有【酸味】的菜品吸引力+%s"%clean)
	for entry:String in ["recommendations","scoped_bonuses"]:
		var targets:Variant=info.get(entry,{})
		if not targets is Dictionary:continue
		var lines:Array[String]=[]
		var keys:Array=targets.keys()
		keys.sort_custom(func(a:Variant,b:Variant):return str(a)<str(b))
		for key:Variant in keys:
			var target:Variant=targets[key]
			if not target is Dictionary:continue
			if not bool(target.get("active",true)):continue
			var amount:int=int(target.get("value",0))
			if amount<=0:continue
			var name_text:String=str(Catalog.CARDS.get(str(target.get("card_id","")),{}).get("name",""))
			if name_text.is_empty():continue
			var side:String=str(target.get("side",""))
			if lower_side in ["A","B"] and side in ["A","B"]:
				name_text=("下方" if side==lower_side else "上方")+name_text
			lines.append("%s +%s"%[name_text,amount])
		if not lines.is_empty():
			result.append(("推荐：菜品吸引力增加\n" if entry=="recommendations" else "额外吸引力\n")+"、".join(lines))
	return result

static func dish_state_lines(card:Dictionary)->Array[String]:
	var result:Array[String]=[]
	if bool(card.get("acid",false)):result.append("【酸味】喜欢酸味的食客更容易心动，忌酸的食客不会购买。")
	if bool(card.get("relay",false)):
		var rule:Dictionary=Catalog.CARDS["jielixiangcao"].effect_rule
		result.append("【接力】首次卖出时，同列后排菜品吸引力+%s；没有后排菜品时，改为%s格内最近的己方供餐菜品。"%[rule.value,rule.radius])
	if bool(card.get("front_road",false)):
		var rule:Dictionary=Catalog.CARDS["qianluxiang"].effect_rule
		result.append("【前路】食客从入口经过前%s列，首次看到这道菜时，吸引力+%s。"%[rule.node_max,rule.value])
	if bool(card.get("slow_restock",false)):
		var rule:Dictionary=Catalog.CARDS["huanhuohuiguoxiang"].effect_rule
		result.append("【缓火回锅】首次售罄时，若己方已有其他菜品卖出，%s秒后重新供餐1份（受再备餐上限限制）。"%rule.delay)
	if bool(card.get("restock",false)):
		var rule:Dictionary=Catalog.CARDS["zaibeicanxiang"].effect_rule
		result.append("【再备餐】首次售罄后%s秒重新供餐1份（受再备餐上限限制）。"%rule.delay)
	if bool(card.get("zhuixiangzi",false)):result.append("【紫霞香果】首次被浏览时，向食客推荐下一列己方菜品+2。")
	if bool(card.get("nuanguolu",false)):result.append("【琥珀姜露】首次卖出后，同列后菜吸引力+1，并向3格内最近食客推荐后菜+1。")
	if bool(card.get("cuixiangjing",false)):result.append("【玫晶糖】主动技能冷却-1秒（最短1秒）。")
	if bool(card.get("shunchaoxiang",false)):result.append("【海藻晶盐】首次卖出后，向还能点餐的食客推荐下一列己方菜品+2。")
	if bool(card.get("tianxiangnianglu",false)):result.append("【甜香酿露】首次卖出后，3格内最近2位食客获得喜甜+2。")
	if bool(card.get("suanqingjiaoxiang",false)):result.append("【青柠薄荷】首次卖出后，3格内最近2位食客获得喜清+2。")
	if bool(card.get("houxixingzi",false)):result.append("【蓝星香果】递补后，向首位到访食客推荐自己+2。")
	if bool(card.get("liuxiangfeng",false)):result.append("【风露香叶】下次使用1–2阶通用调料后，下回合再获一张（招募类及月芽香草除外）。")
	if int(card.get("chenniang",0))>0:result.append("【晨酿】还将在此后%s回合各提升1级。"%int(card.chenniang))
	return result

static func legacy_text(source:String)->String:
	# Legacy vertical-slice definitions remain internal and unchanged. Translate
	# only their visible historical captions; the production catalog uses the
	# full explicit Chinese rules.
	var s:=source
	s=s.replace("已有甜品Buff","已获得喜甜加成")
	s=s.replace("食客获得甜品Buff","食客受到双方甜品的吸引力")
	s=s.replace("食客获得酸味Buff","食客受到双方带【酸味】菜品的吸引力")
	s=s.replace("范围3格，甜品Buff","范围3格内食客受到双方甜品的吸引力")
	s=s.replace("范围2格，酸味Buff","范围2格内食客受到双方带【酸味】菜品的吸引力")
	s=s.replace("范围3格，酸味Buff","范围3格内食客受到双方带【酸味】菜品的吸引力")
	return s
