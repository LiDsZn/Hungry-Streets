extends RefCounted
## Production CPU pilots use ordinary public transactions, distinct investment
## preferences and actual guest/formation state; never inspect hidden opponent positions.
const Board := preload("res://scripts/gameplay/board_rules.gd")
const Catalogue := preload("res://scripts/gameplay/production_catalog.gd")

static func _count_preference(model, seat:int, card:Dictionary) -> float:
	var score:float=0.0
	for guest in model.guest_specs_for(seat):
		var id:String=String(guest.get("species",guest.get("id","")))
		var preferred:String=String(guest.get("preferred",""))
		var forbidden:String=String(guest.get("forbidden",""))
		if bool(card.get("dessert",false)):
			if preferred=="dessert" or id=="moon_rabbit": score+=0.55
			if forbidden=="dessert" or id=="stone_ape": score-=1.05
		elif preferred in ["savory","non_dessert"] or id=="stone_ape": score+=0.45
		if bool(card.get("acid",false)):
			if preferred=="acid" or id=="spring_spirit": score+=0.6
			if forbidden=="acid" or id=="ember_finch": score-=1.1
		elif preferred in ["plain","clear","no_acid"]: score+=0.4
	return score

static func _preferred_cuisine(model,seat:int) -> String:
	var p:Dictionary=model.players[seat]
	var preferred:String=["镜湖","镜湖","赤炉","星野"][posmod(seat,4)]
	match String(p["chef_id"]):
		"human_female": preferred="镜湖"
		"human_male": preferred="赤炉"
		"fox": preferred="星野"
		"mushroom": preferred="云都"
		"stone": preferred="赤炉"
		"plant": preferred="星野"
		"tide": preferred="镜湖"
		"ember": preferred="云都"
	if preferred==model.banned_cuisine:
		for c in model.CUISINES:
			if c!=model.banned_cuisine: return c
	return preferred

static func _card_score(model,seat:int,card:Dictionary) -> float:
	var p:Dictionary=model.players[seat]
	var count:int=0
	var tastes:int=0
	for c in p["slots"]:
		if c.is_empty(): continue
		if c["cuisine"]==card["cuisine"]: count+=1
		if bool(c.get("dessert",false)): tastes+=1
	var score:float=float(card.get("attraction",1))+0.55*count+_count_preference(model,seat,card)
	score+=1.2*float(Catalogue.dish_portions(int(card.get("level",1)))-1)
	if bool(card.get("awakened",false)):score+=3.0
	if card["cuisine"]==_preferred_cuisine(model,seat): score+=0.9
	if p["chef_id"]=="mushroom" and count==0: score+=3.0
	if bool(card.get("dessert",false)) and tastes>=3: score-=0.8
	if int(card.get("interval",0))>0: score+=0.55
	if card["id"] in ["kaishitang","jiuzaoyan","huachaoyan","liuliyan","biyuniang","yingyuebaiweiguo","wanluquanxi","xuxingdun","hongtaodunyang","wuquanmian","milujinggeng","fenglingchuan","kaozaojianbing"]:
		score+=1.25
	return score

static func _same_slot(p:Dictionary,card:Dictionary) -> int:
	for i in range(Board.SLOT_COUNT):
		if p["slots"][i].get("id","")==card.get("id",""): return i
	return -1

static func _entry_bias(model,seat:int) -> int:
	var left:int=0
	var right:int=0
	for guest in model.guest_specs_for(seat):
		if guest["direction"]=="L": left+=int(guest.get("max_consumptions",1))
		else: right+=int(guest.get("max_consumptions",1))
	return 0 if left>=right else Board.COLUMNS-1

static func _empty_slot(model,seat:int,card:Dictionary) -> int:
	var p:Dictionary=model.players[seat]
	var board:Array=p["slots"]
	var entry:int=_entry_bias(model,seat)
	var best:int=-1
	var best_score:float=-999.0
	for i in range(Board.SLOT_COUNT):
		if not Board.is_local_slot_allowed(i) or not board[i].is_empty(): continue
		var col:int=i%Board.COLUMNS
		var rear:bool=i>=Board.COLUMNS
		var paired:Dictionary=board[col+Board.COLUMNS] if not rear else board[col]
		# Keep all early cards visible. Only specific queue/support builds may
		# spend a population slot behind a real front dish.
		var is_support:bool=card["id"] in ["huachaoyan","liuliyan","yuluzhenglu","fenglingchuan","liuxingtang","xingheyan","xunyepinpan","luhuobing","kaishitang","wuquanmian","yunqichaxi","luxindadun","jiuzaoyan"]
		var front_count:int=0
		for front in range(Board.COLUMNS):
			if not board[front].is_empty():front_count+=1
		var reserve_ok:bool=front_count>=3 and not paired.is_empty() and Catalogue.dish_portions(int(paired.get("level",1)))<=2 and (p["chef_id"]=="ember" or "有备无患" in p["talents"])
		if rear and (paired.is_empty() or (card["id"]!="shuangzhanhui" and not (is_support and model.round_number>=3) and not reserve_ok)):continue
		var score:float=3.0 if not rear else 0.5
		var strength:float=float(card.get("attraction",1))
		if not rear:
			score+=0.17*(Board.COLUMNS-1-absi(col-entry))*minf(strength,4.0)
		if card["id"] in ["liuxingtang","xingheyan"]: score-=absf(float(col)-3.5)*0.4
		if card["cuisine"]=="星野":
			for j in range(Board.SLOT_COUNT):
				if not board[j].is_empty() and model._are_neighbors(i,j): score+=0.85
		if rear and not paired.is_empty():
			if reserve_ok and Catalogue.dish_portions(int(card["level"]))<=2:
				score+=(4.5 if p["chef_id"]=="ember" else 2.6)
				if col in [0,1,6,7]:score+=1.0
			if card["id"]=="shuangzhanhui": score+=5.0
			elif is_support:
				score+=0.35*float(paired.get("attraction",1))+0.8
				# Large existing stock delays backline promotion; prioritize
				# unconditional active support instead of a slow queue.
				if Catalogue.dish_portions(int(paired.get("level",1)))>=2 and card.get("skill_rule",{}).get("trigger","")!="active":score-=1.5
		if score>best_score:
			best_score=score
			best=i
	return best

static func _seasoning_plan(model,seat:int,card:Dictionary) -> Dictionary:
	if card.get("kind","")!="seasoning": return {}
	var id:String=String(card["id"])
	if model._seasoning_is_direct(card):
		if not model._seasoning_target_ok(card,-1,-1,seat): return {}
		var score:float=3.0+0.4*float(model.round_number) if id=="shiweixiang" else (4.5 if id=="yinzaotanfen" else 0.0)
		# Weight the expected result, not a secretly selected best pair.
		if id in ["baihuami","baiweijiaomu"]:
			var pairs:Array=model._eligible_direct_pairs(card,seat)
			for pair in pairs:
				for slot in pair:
					var target:Dictionary=model.players[seat]["slots"][slot]
					score+=_card_score(model,seat,target)*0.55/float(pairs.size())
		for engine in model.players[seat]["slots"]:
			if engine.get("id","") in ["wuquanmian","yingyuebaiweiguo"]: score+=1.0
			if engine.get("id","")=="yingyuebaiweiguo" and int(card["tier"])>=2: score+=1.2
		return {"slot":-1,"secondary":-1,"score":score}
	if id in ["tongxizhaomuxiang","zhenyaoyaoyanxiang"]:
		var roster:Array=model.players[seat]["slots"]
		var best_slot:int=-1
		var best_value:int=-1
		for i in range(Board.SLOT_COUNT):
			if not model._seasoning_target_ok(card,i,-1,seat): continue
			var cuisine:String=String(roster[i]["cuisine"])
			var score:int=1 if cuisine==_preferred_cuisine(model,seat) else 0
			for dish in roster:
				if dish.get("cuisine","")==cuisine: score+=2
			if score>best_value:
				best_slot=i
				best_value=score
		return {"slot":best_slot,"secondary":-1,"score":4.0} if best_slot>=0 else {}
	var p:Dictionary=model.players[seat]
	var best:Dictionary={}
	var value:float=-999.0
	for slot in range(Board.SLOT_COUNT):
		if not model._seasoning_target_ok(card,slot,-1,seat): continue
		var target:Dictionary=p["slots"][slot]
		var score:float=_card_score(model,seat,target)
		var secondary:int=-1
		match id:
			"suanweifen","jingquanzhu":
				var changed:Dictionary=target.duplicate()
				changed["acid"]=true
				var benefit:float=_count_preference(model,seat,changed)-_count_preference(model,seat,target)
				var flower:bool=p["chef_id"]=="human_female" and int(p["effects_triggered"].get("flower_targeted_uses",0))<(2 if "四季留香" in p["talents"] else 1)
				var source:bool=false
				for c in p["slots"]:
					if c.get("buff","")=="acid": source=true
				if not source and benefit<0: continue
				if benefit<=0 and not source and id=="suanweifen" and not flower: continue
				score+=benefit*2.0+(1.0 if target["id"]=="qingquangeng" else 0.0)
			"xiaohuojinghua","luxinnongsuoye","xingmianjiaomu":
				var amount:int=2 if id=="luxinnongsuoye" else 1
				if target["id"]=="qinglugeng":
					amount+=int(target["effect_rule"]["value"])
					score+=3.5
				var before_stock:int=Catalogue.dish_portions(int(target["level"]))
				var after_stock:int=Catalogue.dish_portions(int(target["level"])+amount)
				score+=float(after_stock-before_stock)*3.0

			"liuxiangfeng":
				var eligible:bool=false
				for held in p["hand"]:
					if held.get("kind","")=="seasoning" and int(held["tier"])<=2 and String(held.get("cuisine","")) not in Catalogue.CUISINES and held["id"] not in ["tongweixunxiang","shiweixiang"] and model._seasoning_target_ok(held,slot,-1,seat):
						eligible=true
						break
				if not eligible:continue
				score+=4.0
			"linxichun":
				for n in model._nearest_friendly_slots(slot,seat):score+=1.0+0.35*_card_score(model,seat,p["slots"][n])
			"cuixiangjing":
				score+=3.5 if int(target.get("interval",0))>=2 else 0.0
			"chenniang":
				score+=maxf(0.0,5.0-float(model.round_number)*0.5)
				if model.round_number>=10:score-=4.0
			"zhuixiangzi","shunchaoxiang":
				if slot>=Board.COLUMNS:score-=2.5
				var has_next:bool=false
				for next in [slot-1,slot+1]:
					if model._valid_local_slot(next) and abs((next%Board.COLUMNS)-(slot%Board.COLUMNS))==1 and not p["slots"][next].is_empty():has_next=true
				if not has_next:score-=4.0
				elif id=="shunchaoxiang":score+=float(model.guest_specs_for(seat).filter(func(g):return int(g.get("max_consumptions",1))>1).size())
				else:score+=2.0
			"nuanguolu":
				score+=2.5
			"houxixingzi":
				score+=2.5-0.75*float(Catalogue.dish_portions(int(p["slots"][slot-Board.COLUMNS]["level"]))-1)
			"tianxiangnianglu","suanqingjiaoxiang":
				var sweet:bool=id=="tianxiangnianglu"
				for friendly in p["slots"]:
					if not friendly.is_empty() and (bool(friendly.get("dessert",false)) if sweet else not bool(friendly.get("acid",false))):score+=0.6
			"tongweixunxiang","chiluhuozhong":
				score+=2.0 if target["id"] in ["luhuobing","zhimaibao"] else 0.0
			"jielixiangcao":
				if slot<Board.COLUMNS and not p["slots"][slot+Board.COLUMNS].is_empty(): score+=2.5
			"qianluxiang":
				if slot%Board.COLUMNS in [0,1,6,7]: score+=2.0
			"zaibeicanxiang","huanhuohuiguoxiang":
				if slot<Board.COLUMNS and p["slots"][slot+Board.COLUMNS].is_empty(): score+=2.0
			"xingxiehuiguoxiang":
				var targets:Array=model._secondary_targets(card,slot,seat)
				if targets.is_empty(): continue
				for candidate in targets:
					score+=0.5*_card_score(model,seat,p["slots"][candidate])/float(targets.size())
		# Every legal seasoning can now trigger real growth engines; the
		# value should reflect the number of listeners, including a finite
		# tier-descending bonus from 映月百味锅.
		for engine in p["slots"]:
			if engine.get("id","") in ["wuquanmian","yingyuebaiweiguo"]:score+=1.0
			if engine.get("id","")=="yingyuebaiweiguo" and int(card["tier"])>=2:score+=1.2
			if engine.get("id","")=="milujinggeng" and bool(target.get("dessert",false)):score+=0.8
		if score>value:
			value=score
			best={"slot":slot,"secondary":secondary,"score":score}
	return best

static func _equip_score(model,seat:int,card:Dictionary,slot:int,name:String) -> float:
	var score:float=_card_score(model,seat,card)
	if model.players[seat]["chef_id"]=="plant":
		var recipients:int=0
		for i in range(Board.SLOT_COUNT):
			var nearby:Dictionary=model.players[seat]["slots"][i]
			if i!=slot and not nearby.is_empty() and String(nearby.get("equipment",""))=="":recipients+=1
		if recipients>0:score+=1.6
		if recipients>=2 and "芳庭" in model.players[seat]["talents"]:score+=1.0
	var col:int=slot%Board.COLUMNS
	if card["cuisine"]=="星野":
		score+=3.0
		if card["id"] in ["lvmaibing","fenglingchuan","shuangzhanhui"]:score+=1.5
	if slot>=Board.COLUMNS and name not in ["回味盘"]: score-=2.0
	match name:
		"导览铃","迎宾结","回火架":
			if col in [0,1,6,7]: score+=2.5
		"后味盏":
			if col in [0,1,6,7]: score+=1.7
		"素心碟":
			if bool(card.get("dessert",false)) or bool(card.get("acid",false)): score-=8.0
		"回味盘":
			if slot<Board.COLUMNS and not model.players[seat]["slots"][slot+Board.COLUMNS].is_empty(): score+=2.0
	return score

static func step(model,seat:int) -> bool:
	var p:Dictionary=model.players[seat]
	if not model._can_prepare(seat): return false
	if not p["recruit_offer"].is_empty(): return model.choose_recruit(model._best_recruit_index(seat),seat)
	if not p["talent_offer"].is_empty(): return model.choose_talent(model._best_talent_index(seat),seat)
	if not model._can_play(seat): return false
	# Awakening deliberately returns the original dish. Prioritize playing it
	# back before the normal action budget, so the CPU does not forget it.
	if model.deployed_count(seat)<int(p["placement_limit"]):
		for i in range(p["hand"].size()):
			var recovered:Dictionary=p["hand"][i]
			if not bool(recovered.get("awakened",false)):continue
			var slot:int=_same_slot(p,recovered)
			if slot<0:slot=_empty_slot(model,seat,recovered)
			if slot>=0 and model.can_deploy_hand(i,slot,seat):return model.deploy_hand(i,slot,seat)
	p["cpu_actions"]=int(p["cpu_actions"])+1
	if int(p["cpu_actions"])>24: return false
	var round_number:int=model.round_number
	var n:int=model.deployed_count(seat)
	var budget:int=int(p["gold"])
	var need:int=model.get_upgrade_cost(seat)
	# The progression pilot may buy level II immediately, preserving the
	# deliberate choice of sacrificing first-meal purchases for talent/odds.
	if round_number==1 and seat==1 and n==0 and int(p["chef_level"])==1 and need>0 and budget>=need:
		return model.buy_upgrade(seat)
	if not p["equipment_inventory"].is_empty():
		var best_slot:int=-1
		var best_value:float=-999.0
		var gear:String=p["equipment_inventory"][0]
		for i in range(Board.SLOT_COUNT):
			var d:Dictionary=p["slots"][i]
			if not d.is_empty() and String(d.get("equipment",""))=="":
				var score:float=_equip_score(model,seat,d,i,gear)
				if score>best_value:
					best_value=score
					best_slot=i
		if best_slot>=0: return model.equip_from_inventory(0,best_slot,seat)
	# Owned cards first. Apply a valid seal before its planned next
	# seasoning; generated recruit cards merge using the same validators.
	for i in range(p["hand"].size()):
		if p["hand"][i].get("id","")=="liuxiangfeng":
			var seal:Dictionary=_seasoning_plan(model,seat,p["hand"][i])
			if seal.has("slot"):return model.use_seasoning(i,int(seal["slot"]),int(seal["secondary"]),seat)
	for i in range(p["hand"].size()):
		var c:Dictionary=p["hand"][i]
		if c["kind"]=="dish":
			var target:int=_same_slot(p,c)
			if target<0 and n<int(p["placement_limit"]): target=_empty_slot(model,seat,c)
			if target>=0 and model.can_deploy_hand(i,target,seat): return model.deploy_hand(i,target,seat)
		else:
			var plan:Dictionary=_seasoning_plan(model,seat,c)
			if plan.has("slot"): return model.use_seasoning(i,int(plan["slot"]),int(plan["secondary"]),seat)
	# Early-economy pilot and other CPUs choose atomic upgrades only when the
	# complete amount is available, otherwise preserve it for the next meal.
	if need>0 and round_number>=2 and n>=mini(int(p["placement_limit"]),2):
		var reserve:int=0 if seat==1 or p["chef_id"]=="human_male" else 3
		if int(p["chef_level"])==5 and p["hp"]>12:reserve=0
		if budget>=need+reserve and (round_number>=int(p["chef_level"])+1 or int(p["chef_level"])<3):
			return model.buy_upgrade(seat)
	if int(p["chef_level"])==5 and round_number>=7 and n>=5 and int(p["hp"])>=14 and need>budget and budget>=maxi(4,need-13):
		var developed:int=0
		for d in p["slots"]:
			if int(d.get("level",0))>=6:developed+=1
		if developed>=2 and p["special_refresh_vouchers"].is_empty():return false
	if not p["special_refresh_vouchers"].is_empty() and budget>=3 and int(p["cpu_actions"])<=20:return model.refresh_special_market(seat)
	if not p["reserved_market"].is_empty() and (int(p["free_refreshes"])>0 or budget>=4):
		return model.refresh_market(seat)
	if "留金进修" in p["talents"] and need>0 and n>=4 and int(p["hp"])>8:
		budget=maxi(0,budget-3)
	var selected_market:int=-1
	var selected_target:int=-1
	var best:float=-999.0
	var red_engine:int=0
	for d in p["slots"]:
		if d.get("id","") in ["kaozaojianbing","kaishitang","hongtaodunyang","jiuzaoyan","wanluquanxi"]: red_engine+=1
	for i in range(p["market"].size()):
		var c:Dictionary=p["market"][i]
		if c.get("kind","")!="dish" or model.market_price(i,seat)>budget: continue
		var target:int=_same_slot(p,c)
		var value:float=_card_score(model,seat,c)
		if target>=0:
			value+=1.8 if n>=int(p["placement_limit"]) else -0.9
			if c["cuisine"]=="赤炉": value+=0.9+float(red_engine)*0.7
			if c["id"]=="luhuobing": value+=1.5
			var current:Dictionary=p["slots"][target]
			if not bool(current.get("awakened",false)):
				value+=1.5*float(int(current.get("merge_progress",0)))
		elif n<int(p["placement_limit"]):
			target=_empty_slot(model,seat,c)
			value+=3.0
		if target>=0 and model.can_deploy_market(i,target,seat) and value>best:
			best=value
			selected_market=i
			selected_target=target
	var selected_effect:int=-1
	var best_effect:float=-999.0
	for i in range(p["market"].size()):
		var effect:Dictionary=p["market"][i]
		if effect.get("kind","")!="seasoning":continue
		var plan:Dictionary=_seasoning_plan(model,seat,effect)
		var effect_price:int=model.market_price(i,seat)
		if plan.is_empty() or effect_price<0 or effect_price>budget or (n<2 and effect["id"] not in ["tongxizhaomuxiang","zhenyaoyaoyanxiang","shiweixiang","yinzaotanfen"]):continue
		var effect_value:float=float(plan.get("score",0))*0.65+2.0
		if p["chef_id"]=="human_female" and not model._seasoning_is_direct(effect) and int(p["effects_triggered"].get("flower_targeted_uses",0))<(2 if "四季留香" in p["talents"] else 1):effect_value+=1.8
		if effect["id"] in ["xiaohuojinghua","tongweixunxiang","chiluhuozhong","xingmianjiaomu","baiweijiaomu","linxichun"]: effect_value+=1.8
		effect_value-=0.3*float(effect_price)
		if effect_price==0: effect_value+=3.0
		if effect_value>best_effect:
			selected_effect=i
			best_effect=effect_value
	if selected_effect>=0 and (selected_market<0 or (n>=2 and best_effect>best+1.0)):
		return model.buy_market(selected_effect,-1,seat)
	if selected_market>=0: return model.deploy_market(selected_market,selected_target,-1,seat)
	# Swap a stale weak dish for a clearly stronger new choice; preserve
	# engines with a useful economy value in _card_score.
	if n>=int(p["placement_limit"]) and n>0 and budget>=3:
		var weak:int=-1
		var weak_score:float=999.0
		for i in range(Board.SLOT_COUNT):
			var d:Dictionary=p["slots"][i]
			if not d.is_empty() and _card_score(model,seat,d)<weak_score:
				weak_score=_card_score(model,seat,d)
				weak=i
		for i in range(p["market"].size()):
			var d:Dictionary=p["market"][i]
			if d.get("kind","")=="dish" and _same_slot(p,d)<0 and _card_score(model,seat,d)>weak_score+2.0:
				return model.sell_slot(weak,seat)
	if int(p["free_refreshes"])>0 and int(p["cpu_actions"])<=20: return model.refresh_market(seat)
	if budget>=4 and int(p["cpu_actions"])<=14: return model.refresh_market(seat)
	if need>0 and n>=2 and budget>=need and round_number>=2 and int(p["hp"])>=5: return model.buy_upgrade(seat)
	# Finish with one spatial adjustment in the direction forecast: a strong
	# card at likely entrance or a complementary adjacent specialist.
	if not bool(p["cpu_positioned"]):
		p["cpu_positioned"]=true
		if (p["chef_id"]=="ember" or "有备无患" in p["talents"]) and model.round_number>=3:
			var front_count:int=0
			var rear_count:int=0
			for i in range(Board.COLUMNS):
				if not p["slots"][i].is_empty():front_count+=1
				if not p["slots"][i+Board.COLUMNS].is_empty():rear_count+=1
			# Keep at least three front dishes and do not hide a developed
			# multiple-serving carry. A single practical queue is sufficient.
			if front_count>=4 and rear_count==0:
				var source:int=-1
				var source_score:float=-999.0
				var near_entry:int=_entry_bias(model,seat)
				for i in range(Board.COLUMNS):
					var d:Dictionary=p["slots"][i]
					if d.is_empty() or Catalogue.dish_portions(int(d["level"]))>2 or not p["slots"][i+Board.COLUMNS].is_empty():continue
					var skill:Dictionary=d.get("skill_rule",{})
					var score:float=0.7*float(absi(i-near_entry))-(0.28*float(d["level"])+float(d["tier"]))+(2.0 if bool(skill.get("support",false)) else 0.0)
					if score>source_score:source_score=score;source=i
				var rear_target:int=-1
				var target_score:float=-999.0
				for i in range(Board.COLUMNS):
					var d:Dictionary=p["slots"][i]
					if i==source or d.is_empty() or not Board.is_local_slot_allowed(i+Board.COLUMNS) or not p["slots"][i+Board.COLUMNS].is_empty():continue
					var portions:int=Catalogue.dish_portions(int(d["level"]))
					if portions>2:continue
					var score:float=float(d["attraction"])-2.0*float(portions)-0.4*float(absi(i-near_entry))
					if score>target_score:target_score=score;rear_target=i+Board.COLUMNS
				if source>=0 and rear_target>=0:return model.move_dish(source,rear_target,seat)
		var near:int=_entry_bias(model,seat)
		if p["chef_id"]=="fox":near=1 if near==0 else Board.COLUMNS-2
		var target:Dictionary=p["slots"][near]
		var strongest:int=-1
		var strongest_score:float=-999.0
		for i in range(Board.COLUMNS):
			var d:Dictionary=p["slots"][i]
			if i!=near and not d.is_empty() and _card_score(model,seat,d)>strongest_score:
				strongest=i
				strongest_score=_card_score(model,seat,d)
		if strongest>=0 and (target.is_empty() or strongest_score>_card_score(model,seat,target)+1.5):
			# Avoid breaking an existing reserve/support pair or neighbor engine.
			if p["slots"][strongest+Board.COLUMNS].is_empty() and p["slots"][near+Board.COLUMNS].is_empty() and p["slots"][strongest]["cuisine"]!="星野":
				return model.move_dish(strongest,near,seat)
	return false
