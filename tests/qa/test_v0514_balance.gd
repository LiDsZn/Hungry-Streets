extends SceneTree
## v0.5.14 targeted production-rule QA. Setup may fix legal cards/talents/seed; effect
## execution always uses actual runtime transactions or deterministic service events.
const S=preload("res://scripts/gameplay/match_state.gd")
const C=preload("res://scripts/gameplay/production_catalog.gd")
const B=preload("res://scripts/gameplay/board_rules.gd")
const Sim=preload("res://scripts/gameplay/service_simulator.gd")
var checks:int=0
var fails:Array[String]=[]
var coverage:Dictionary={}
func _initialize()->void:call_deferred("run")
func ck(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		fails.append(msg)
		if fails.size()<70:push_error(msg)
func seen(name:String)->void:coverage[name]=int(coverage.get(name,0))+1
func model(chef:String="fox",seed:int=51401):
	var m=S.new(seed,{},2)
	m.banned_cuisine="星野"
	ck(m.start_match(chef),"production match entry "+chef)
	for p:Dictionary in m.players:p.gold=200
	return m
func level(m,p:Dictionary,lvl:int,xp:int=0)->void:
	p.chef_level=lvl;p.xp=xp
	m._refresh_level(p.seat)
func set_talent(m,p:Dictionary,talent:String)->void:
	p.talent_offer=[talent];p.talent_pending=1
	ck(m.choose_talent(0,p.seat),"production choose talent "+talent)
func unlock_exclusive(m,p:Dictionary)->void:
	level(m,p,5);p.xp=p.xp_to_next-1
	m._add_xp(p.seat,1)
	ck(p.chef_level==6 and C.EXCLUSIVE_TALENTS[p.chef_id] in p.talents,"exclusive actual Lv6 unlock")
func fixture_slot(m,id:String,slot:int,lvl:int=1,seat:int=0,extra:Dictionary={})->Dictionary:
	# Use an owned physical card from the real pool; configure the level solely
	# before exercise of the target rule, without injecting fabricated copies.
	ck(B.is_local_slot_allowed(slot),"legal fixture slot")
	ck(m._recruit_exact(seat,id),"real pool recruit "+id)
	var p:Dictionary=m.players[seat]
	var c:Dictionary=p.hand.pop_back()
	c.level=lvl;c.has_entered=true;c.merge(extra,true);p.slots[slot]=c
	return c
func recruit_deploy(m,id:String,slot:int,seat:int=0)->bool:
	return m._recruit_exact(seat,id) and m.deploy_hand(m.players[seat].hand.size()-1,slot,seat)
func use_seasoning(m,id:String,slot:int,seat:int=0)->bool:
	var p:Dictionary=m.players[seat]
	p.hand.append(m._new_card(id))
	return m.use_seasoning(p.hand.size()-1,slot,-1,seat)
func market_offer(m,id:String,seat:int=0)->int:
	# Same true transaction path regardless of paid/free provenance. Reserve in
	# this exact slot only when actual finite dish stock allows it.
	var p:Dictionary=m.players[seat]
	p.market[0]={}
	if C.CARDS[id].kind=="dish":ck(m.remaining_copies(id)>0,"fixture actual market stock")
	p.market[0]=m._new_card(id)
	return int(p.market[0].uid)
func lock_both(m)->bool:
	for p:Dictionary in m.players:
		if p.seat>0 and not p.confirmed:m.confirm_ready(p.seat)
	return m.confirm_ready(0)
func advance_round(m)->bool:
	return lock_both(m) and m.end_service() and (m.next_round() if m.phase!="finished" else false)
func dish(id:String,lvl:int=1,extra:Dictionary={})->Dictionary:
	var c:Dictionary=C.CARDS[id].duplicate(true)
	c.merge({"id":id,"level":lvl,"equipment":"","acid":false},true)
	c.merge(extra,true)
	return c
func guest(dir:String="L",tick:int=0,req:int=1,species:String="moon_rabbit")->Dictionary:
	return {"species":species,"direction":dir,"entry_tick":tick,"initial_requirement":req}
func events(r:Dictionary,kind:String,source:String="")->Array:
	return r.get("events",[]).filter(func(e):return e.type==kind and (source=="" or String(e.get("source","")).contains(source)))
func sim(a:Array,b:Array,g:Array,opts:Dictionary,seed:int=5140)->Dictionary:
	var before:Array=[a.duplicate(true),b.duplicate(true),g.duplicate(true),opts.duplicate(true)]
	var r:Dictionary=Sim.new(seed).simulate(a,b,g,opts)
	ck(r.get("ok",false),"valid deterministic simulator")
	ck(before==[a,b,g,opts],"simulation caller snapshots immutable")
	ck(r==Sim.new(seed).simulate(a,b,g,opts),"simulation repeat seeded")
	var sales:Array=events(r,"consume")
	ck(sales.size()==int(r.votes_a)+int(r.votes_b),"real completed sales equal votes")
	var by_guest:Dictionary={}
	for e:Dictionary in sales:by_guest[e.guest_id]=int(by_guest.get(e.guest_id,0))+1
	for x:Dictionary in r.guests:ck(int(by_guest.get(x.guest_id,0))<=int(x.max_consumptions),"sales within actual guest appetite")
	for e:Dictionary in events(r,"recommend"):
		ck(int(e.value)>int(e.previous_value),"only actual increased recommendation event")
		ck(int(e.value)<=C.RECOMMEND_CAP and int(e.get("recommend_cap",C.RECOMMEND_CAP))==C.RECOMMEND_CAP and int(e.get("multiplier",1))==1,"ordinary recommendation cap2 only; old sale doubling retired")
	return r
func catalog_and_ownership()->void:
	ck(C.CHEFS.size()==8 and C.CHEF_RULES.size()==8 and C.TALENTS.size()==20 and C.TALENT_RULES.size()==28,"complete current 8+20+8 catalogue")
	var ids:Dictionary={}
	for talent:String in C.TALENT_RULES:
		var rule:Dictionary=C.TALENT_RULES[talent]
		ck(rule.name==talent and not String(rule.effect).is_empty() and rule.effect==rule.description,"consistent player-facing talent "+talent)
		ck(String(rule.effect_bbcode).replace("[b]","").replace("[/b]","")==String(rule.effect),"same bbcode effect "+talent)
		ck(not ids.has(rule.id),"unique talent ID")
		ids[rule.id]=true
		ck((talent in C.TALENTS)!=rule.has("exclusive_chef"),"normal vs exclusive unambiguous "+talent)
		if rule.has("exclusive_chef"):ck(C.EXCLUSIVE_TALENTS[rule.exclusive_chef]==talent,"exclusive reverse ownership")
	for chef:String in C.CHEFS:
		var rule:Dictionary=C.CHEF_RULES[chef]
		ck(rule.name==C.CHEFS[chef] and rule.id==chef and rule.effect==rule.description and not String(rule.effect).is_empty(),"consistent chef text "+chef)
		ck(String(rule.effect_bbcode).replace("[b]","").replace("[/b]","")==String(rule.effect),"same chef bbcode")
		var m=model(chef);var p:Dictionary=m.players[0]
		ck(p.chef_level==1 and p.talents.is_empty(),"no premature exclusive "+chef)
		m._add_xp(0,61)
		ck(p.chef_level==6 and p.xp==0 and p.placement_limit==7 and m.get_upgrade_cost()==0 and not m.buy_upgrade(),"true max level and purchase stop "+chef)
		ck(p.talents==[C.EXCLUSIVE_TALENTS[chef]] and p.talent_pending==4,"only rightful exclusive at Lv6 "+chef)
		m._auto_choose_pending(0)
		ck(p.talents.size()==5 and not p.talents.has("留金进修") and not p.talents.has("深夜进修"),"four distinct eligible common Lv6 choices + exclusive")
		for another in C.EXCLUSIVE_TALENTS.values():ck((another in p.talents)==(another==C.EXCLUSIVE_TALENTS[chef]),"no false exclusive "+chef)
func approved_economy()->void:
	var m=model();var p:Dictionary=m.players[0]
	set_talent(m,p,"开门见喜");set_talent(m,p,"小本经营")
	var uid:int=market_offer(m,"suanweifen")
	var old:int=p.gold
	ck(m.market_price(0)==0 and m.market_price(0)==0 and p.gold==old,"free discounted cheap seasoning and pure preview")
	ck(not m.buy_market(0,uid+10000) and p.gold==old,"bad UID doesn't consume first discount")
	ck(m.buy_market(0,uid) and p.gold==old+1,"valid free purchase still qualifies for small business")
	uid=market_offer(m,"suanweifen");old=p.gold
	ck(m.market_price(0)==1 and m.buy_market(0,uid) and p.gold==old-1,"no second purchase or second seasoning bonus")
	m.round_number+=1;m._reset_round_economy(0,false)
	uid=market_offer(m,"luhuobing");old=p.gold
	ck(m.market_price(0)==1 and m.buy_market(0,uid) and p.gold==old-1,"new round dish purchase costs one")
	seen("开门见喜");seen("小本经营")
	m=model();p=m.players[0];set_talent(m,p,"深夜进修")
	p.xp=6;old=p.gold
	ck(m.buy_upgrade() and p.gold==old-1 and p.chef_level==2 and p.xp==0,"no extra XP on immediate upgrade")
	m._auto_choose_pending(0)
	m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.xp==2,"round start base plus one XP")
	m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.xp==4,"XP every successive round")
	level(m,p,6);m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.xp==0,"max level XP talent safe")
	seen("深夜进修")
	m=model();p=m.players[0];set_talent(m,p,"香材有余")
	fixture_slot(m,"luhuobing",0);fixture_slot(m,"zhimaibao",1)
	ck(use_seasoning(m,"xiaohuojinghua",0) and use_seasoning(m,"xiaohuojinghua",1),"two identical uses count")
	old=p.hand.size()
	m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.hand.size()==old+1 and p.hand.back().kind=="seasoning" and p.hand.back().cuisine not in C.CUISINES,"one random available common seasoning")
	old=p.hand.size();m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.hand.size()==old,"no unused prior material reward")
	seen("香材有余")
	m=model();p=m.players[0];set_talent(m,p,"厚积薄发")
	var a=fixture_slot(m,"luhuobing",0);var b=fixture_slot(m,"zhimaibao",1)
	ck(m.confirm_ready() and a.level+b.level==3 and p.locked_slots[0].level+p.locked_slots[1].level==3,"lock one random permanent level at lv1 even two dishes")
	m._lock_economy(0);ck(a.level+b.level==3,"lock reward idempotent")
	seen("厚积薄发")
	m=model();p=m.players[0];set_talent(m,p,"厚积薄发")
	m._lock_economy(0);ck(m.deployed_count()==0,"empty lineup cannot create a dish")
func approved_chefs()->void:
	var m=model("human_female");var p:Dictionary=m.players[0]
	ck(p.hand.any(func(c):return c.id=="suanweifen"),"flower initial real acid powder")
	var a=fixture_slot(m,"qinglugeng",0);var b=fixture_slot(m,"luhuobing",1)
	ck(use_seasoning(m,"suanweifen",0) and a.level==2 and a.acid,"first targeted acid grows exactly 1 without activating catalyst")
	ck(use_seasoning(m,"xiaohuojinghua",0) and a.level==4,"second targeting gains regular catalyst only")
	unlock_exclusive(m,p)
	ck(use_seasoning(m,"xiaohuojinghua",1) and b.level==3,"Lv6 allows next targeted use this same round, grows 2")
	ck(use_seasoning(m,"qianluxiang",0) and a.level==4,"third targeted use ordinary effect only")
	m.round_number+=1;m._reset_round_economy(0,false)
	ck(a.level==4 and b.level==3 and not a.acid and not a.front_road,"permanent levels remain, temporary flavors expire")
	var old:int=a.level+b.level
	ck(use_seasoning(m,"shiweixiang",-1),"direct use allowed")
	ck(a.level+b.level==old and p.effects_triggered.get("flower_targeted_uses",0)==0,"direct cast no flower slots consumed")
	ck(use_seasoning(m,"qianluxiang",0) and use_seasoning(m,"qianluxiang",1) and a.level+b.level==old+2,"exclusive exactly 2 targeted uses")
	seen("human_female");seen("四季留香")
	m=model("human_female");p=m.players[0]
	a=fixture_slot(m,"luhuobing",0);b=fixture_slot(m,"zhimaibao",1)
	var c=fixture_slot(m,"qinglugeng",2);var d=fixture_slot(m,"guimisu",3)
	ck(use_seasoning(m,"linxichun",0),"multiple affected single target cast")
	ck(a.level==4 and b.level==3 and c.level==4 and d.level==3,"flower adds 1 to original target only")
	m=model("human_male");p=m.players[0];p.xp=6
	ck(m.buy_upgrade() and p.special_refresh_vouchers==[2],"upgrade grants one matching-tier exclusive market")
	m._auto_choose_pending(0);ck(m.refresh_special_market() and p.market.all(func(card):return card.is_empty() or card.tier==2),"exclusive market offers exact tier")
	unlock_exclusive(m,p);m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.special_refresh_vouchers==[5],"Lv6 one exact-tier voucher each round")
	ck(m.refresh_special_market() and m.special_refresh_count==0 and not m.refresh_special_market(),"no second voucher")
	seen("human_male");seen("金榜满街")
	m=model("mushroom");p=m.players[0];unlock_exclusive(m,p)
	p.last_cuisine_sales={"云都":2};p.last_three_cuisine_exclusive=true;old=p.gold
	m._apply_round_start_effects(0);ck(p.gold==old and p.hand.is_empty(),"one cuisine cannot trigger")
	p.last_cuisine_sales={"云都":1,"赤炉":1};p.last_three_cuisine_exclusive=false
	m._apply_round_start_effects(0);ck(p.gold==old+2 and p.hand.is_empty(),"two cuisines pays gold once; late exclusive not retroactive")
	p.last_cuisine_sales={"云都":1,"赤炉":1};p.last_three_cuisine_exclusive=true
	m._apply_round_start_effects(0);ck(p.gold==old+4 and p.hand.size()==1 and p.hand[0].kind=="dish" and p.hand[0].tier==5 and p.hand[0].cuisine!=m.banned_cuisine,"locked exclusive grants 1 legal tier V")
	m._apply_round_start_effects(0);ck(p.gold==old+4 and p.hand.size()==1,"last result consumed exactly once")
	seen("mushroom");seen("三味盛席")
	m=model("stone");p=m.players[0];a=fixture_slot(m,"luhuobing",0,7);b=fixture_slot(m,"zhimaibao",1,5)
	ck(m.sell_slot(0) and p.transfer_levels==3 and m.sell_slot(1) and p.transfer_levels==3,"store maximum single floor 50% not sum")
	ck(recruit_deploy(m,"qinglugeng",0) and p.slots[0].level==4 and p.transfer_levels==0,"new dish inherits and consumes")
	unlock_exclusive(m,p)
	a=fixture_slot(m,"luhuobing",1,9);ck(m.sell_slot(1) and p.transfer_levels==6,"75% from 8 extra levels")
	ck(m._recruit_exact(0,"zhimaibao") and m.sell_hand(p.hand.size()-1) and p.transfer_levels==6,"selling hand does not consume stored transfer")
	ck(recruit_deploy(m,"zhimaibao",1) and p.slots[1].level==7 and p.transfer_levels==0,"exclusive inherited exactly once")
	seen("stone");seen("薪火相传")
func retained_economy()->void:
	var m=model();var p:Dictionary=m.players[0]
	var old:int=p.free_refreshes
	set_talent(m,p,"顺藤摸瓜")
	ck(p.free_refreshes==old,"refresh not immediately granted")
	p.last_outcome="tie";m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.free_refreshes==4,"refresh +2 plus normal and draw bonus")
	p.last_outcome="win";m.round_number+=1;m._reset_round_economy(0,false)
	ck(p.free_refreshes==3,"winning round normal +2")
	seen("顺藤摸瓜")
	m=model();p=m.players[0];level(m,p,5);set_talent(m,p,"勤俭持家");set_talent(m,p,"低阶研习")
	ck(recruit_deploy(m,"kaishitang",0),"tier III deploy")
	old=p.gold
	ck(recruit_deploy(m,"kaishitang",0) and p.slots[0].level==3 and p.gold==old+2,"real free recruit merge still gets talent bonuses")
	ck(recruit_deploy(m,"kaishitang",0) and p.slots[0].level==5 and p.gold==old+2,"second merge permanent +1 but no extra gold")
	ck(recruit_deploy(m,"luxindadun",1) and recruit_deploy(m,"luxindadun",1) and p.slots[1].level==2,"tier IV not low tier")
	seen("勤俭持家");seen("低阶研习")
func retained_service()->void:
	var a:=B.empty_slots();var b:=B.empty_slots()
	a[0]=dish("huachaoyan",12);a[1]=dish("qinglugeng",12)
	var g:Array=[guest("L",0,30),guest("R",70,30)]
	var r:=sim(a,b,g,{"talents_a":["满街飘香","精灵开场"]})
	var casts:Array=events(r,"active","huachaoyan")
	ck(not casts.is_empty(),"actual active skills cast")
	for e in casts:ck(e.interval==maxi(1,int(C.CARDS.huachaoyan.skill_rule.interval)-1),"cast cooldown one sec faster")
	var fired:Array=events(r,"passive","精灵开场")
	var cast_keys:Dictionary={};var bonus_keys:Dictionary={}
	for e in events(r,"active"):cast_keys[e.dish_key]=true
	for e in fired:
		ck(e.amount==2 and not bonus_keys.has(e.dish_key),"each actor only gets one +2")
		bonus_keys[e.dish_key]=true
	ck(bonus_keys==cast_keys and bonus_keys.size()>0,"all actually casting dishes receive first active bonus")
	seen("满街飘香");seen("精灵开场")
	a=B.empty_slots();a[0]=dish("luhuobing",18);a[1]=dish("qinglugeng");g=[guest("L",0),guest("L",50),guest("L",100)]
	r=sim(a,b,g,{"talents_a":["续杯邀请"]})
	var recs:Array=events(r,"recommend","续杯邀请")
	ck(recs.size()==3 and r.votes_a==3,"invitation one legal recommendation per actual sold portion")
	for e in recs:ck(e.value==2 and e.slot==1,"nearest future recommendation +2")
	seen("续杯邀请")
func approved_economy_two()->void:
	var m=model();var p:Dictionary=m.players[0];set_talent(m,p,"以旧换新")
	var d=fixture_slot(m,"luhuobing",0);var old:int=p.gold
	ck(m.sale_price(d)==3 and m.sale_price(d)==3 and p.gold==old,"first sale preview is pure and total3")
	ck(m.sell_slot(0) and p.gold==old+3,"actual first sale on board gets 3")
	ck(m._recruit_exact(0,"zhimaibao"),"actual owned hand card")
	ck(m.sale_price(p.hand.back())==1 and m.sell_hand(p.hand.size()-1) and p.gold==old+4,"following sale exactly1")
	m.round_number+=1;m._reset_round_economy(0,false)
	ck(m._recruit_exact(0,"zhimaibao"),"real hand for reset")
	old=p.gold
	ck(m.sale_price(p.hand.back())==3 and m.sell_hand(p.hand.size()-1) and p.gold==old+3,"next round fresh first hand sale")
	seen("以旧换新")
	m=model();p=m.players[0];set_talent(m,p,"以旧换新")
	for i in range(4):ck(recruit_deploy(m,"luhuobing",0),"four physical cards to awakening")
	old=p.gold
	ck(p.hand.back().awakened and p.hand.back().awakening_return_pending and not m.sell_hand(p.hand.size()-1) and p.gold==old,"protected awakening sale rejected without bonus")
	for id in ["qinglugeng","zhimaibao","guimisu","kaishitang","luxindadun","huagao","qionghuashuangsu","yuetanliangfen","luhuobing"]:ck(m._recruit_exact(0,id),"true stock overflow fixture")
	m._trim_hand_for_service(0)
	ck(p.gold==old and not p.effects_triggered.get("old_trade_used",false),"overflow discards don't count as sale")
	var uid:int=market_offer(m,"qinglugeng");old=p.gold
	ck(m.sell_market(0,uid) and p.gold==old,"direct buy-and-sell pays3 then returns3 exactly once")
	m=model();p=m.players[0];set_talent(m,p,"留金进修")
	fixture_slot(m,"luhuobing",0);p.gold=2
	m._lock_economy(0);ck(p.xp==0,"2 gold not enough for savings study")
	m=model();p=m.players[0];set_talent(m,p,"留金进修")
	fixture_slot(m,"luhuobing",0);p.gold=3;p.xp=6
	ck(m.confirm_ready() and p.gold==3 and p.chef_level==2 and p.xp==1 and p.locked_talents==["留金进修"],"3 gold grants immediate2 XP without spending or retroactively changing snapshot")
	m._lock_economy(0);ck(p.xp==1,"already locked can't grant XP twice")
	m=model();p=m.players[0];set_talent(m,p,"留金进修");level(m,p,6);p.gold=20
	m._lock_economy(0);ck(p.xp==0 and p.chef_level==6,"max level safely ignores owned savings")
	seen("留金进修")
func service_talents_two()->void:
	var a:=B.empty_slots();var b:=B.empty_slots()
	a[0]=dish("luhuobing",18);a[1]=dish("qinglugeng",1)
	var g:Array=[guest("L",0),guest("L",50),guest("L",100)]
	var r:=sim(a,b,g,{"talents_a":["买一送一","续杯邀请"]})
	var sale_bonuses:Array=events(r,"passive","买一送一")
	ck(sale_bonuses.size()==3 and r.votes_a==3,"three real sales grant three distinct random bonuses")
	for e in sale_bonuses:ck(e.slot==1 and e.amount==1,"other dish attraction +1 only")
	for e in events(r,"recommend","续杯邀请"):ck(e.value==2,"no old doubled recommendation")
	seen("买一送一")
	a=B.empty_slots();a[0]=dish("luhuobing",18)
	r=sim(a,b,[guest("L",0)],{"talents_a":["买一送一"]})
	ck(events(r,"passive","买一送一").is_empty(),"no other receiver means no fake trigger")
	a=B.empty_slots()
	a[0]=dish("luhuobing");a[1]=dish("huagao");a[2]=dish("luhuobing");a[3]=dish("huagao");a[8]=dish("huagao")
	r=sim(a,b,[],{"talents_a":["邻摊搭手"]})
	var seen_slots:Dictionary={}
	for e in events(r,"passive","邻摊搭手"):
		ck(e.amount==1 and not seen_slots.has(e.slot),"one adjacent bonus per dish, not per neighbor")
		seen_slots[e.slot]=true
	ck(seen_slots.size()==4 and seen_slots.has(0) and seen_slots.has(3) and not seen_slots.has(8),"same-row cross cuisine only")
	seen("邻摊搭手")
	a=B.empty_slots();a[0]=dish("luhuobing",18);a[1]=dish("qinglugeng");a[7]=dish("zhimaibao");a[8]=dish("guimisu")
	r=sim(a,b,[guest("L",0),guest("L",50)],{"talents_a":["后发制人"]})
	var boosts:Array=events(r,"passive","后发制人")
	seen_slots={}
	for e in boosts:
		ck(e.amount==1 and not seen_slots.has(e.slot),"first sale once per ready dish")
		seen_slots[e.slot]=true
	ck(seen_slots.size()==4 and seen_slots.has(0) and seen_slots.has(8),"all still available dishes, original still has servings and rear included")
	seen("后发制人")
	a=B.empty_slots();a[0]=dish("xuxingdun");a[8]=dish("luhuobing",1,{"restock":true})
	g=[]
	for i in range(7):g.append(guest("L",i*30))
	r=sim(a,b,g,{"talents_a":["有备无患"]})
	boosts=events(r,"passive","有备无患")
	ck(boosts.size()==1 and boosts[0].amount==2 and boosts[0].slot==0,"first real rear promotion adds +2 once")
	ck(events(r,"promote").any(func(e):return e.by_sale and e.from_slot==8),"real rear promotion occurred")
	a[0]={};r=sim(a,b,g,{"talents_a":["有备无患"]})
	ck(events(r,"passive","有备无患").is_empty(),"opening empty column promotion not sale-triggered")
	seen("有备无患")
	a=B.empty_slots();a[0]=dish("luhuobing");a[3]=dish("huachaoyan");a[4]=dish("kaishitang");a[8]=dish("huachaoyan")
	r=sim(a,b,[],{"talents_a":["后厨支援","名厨招客"]})
	var support:Array=events(r,"passive","后厨支援")
	var tier:Array=events(r,"passive","名厨招客")
	var expected_support:Dictionary={};var expected_tier:Dictionary={}
	for card in a:
		if card.is_empty():continue
		if card.skill_rule.get("trigger","")=="active" and card.skill_rule.get("support",false):expected_support[card.id]=int(expected_support.get(card.id,0))+1
		if int(card.tier)>=3:expected_tier[card.id]=int(expected_tier.get(card.id,0))+1
	var support_total:int=0;var tier_total:int=0
	for count in expected_support.values():support_total+=int(count)
	for count in expected_tier.values():tier_total+=int(count)
	ck(support_total>=2 and tier_total>=1 and support.size()==support_total and tier.size()==tier_total,"support both rows, high-tier prefix actual card classes")
	for e in support:ck(e.amount==2 and e.card_id in expected_support,"real support +2 attraction")
	for e in tier:ck(e.amount==1 and e.card_id in expected_tier,"real high tier +1 attraction")
	seen("后厨支援");seen("名厨招客")
	a=B.empty_slots();b=B.empty_slots();a[0]=dish("luhuobing",12);b[7]=dish("luhuobing",12)
	g=[]
	for i in range(6):g.append(guest("R" if i<3 else "L",i*50))
	r=sim(a,b,g,{"talents_a":["逆风飘香"]})
	boosts=events(r,"passive","逆风飘香")
	ck(r.votes_a==3 and r.votes_b==3 and boosts.size()==1 and boosts[0].amount==2,"behind3 triggers once and remains after comeback")
	var first_three:Array=g.slice(0,2)
	r=sim(a,b,first_three,{"talents_a":["逆风飘香"]})
	ck(events(r,"passive","逆风飘香").is_empty(),"behind2 not enough")
	seen("逆风飘香")
func service_chefs_two()->void:
	for side in range(2):
		for dir in ["L","R"]:
			var a:=B.empty_slots();var b:=B.empty_slots();var own:Array=a if side==0 else b;var other:Array=b if side==0 else a
			var slot:int=4 if dir=="L" else 3
			var opt:Dictionary={"chef_a" if side==0 else "chef_b":"fox"}
			own[slot]=dish("luhuobing")
			var r:=sim(a,b,[guest(dir,0,30)],opt)
			var recs:Array=events(r,"recommend","香径")
			ck(recs.size()==1 and recs[0].road_index==Sim.BROWSE[slot-1 if dir=="L" else slot+1] and recs[0].slot==slot and recs[0].value==2,"fox base next column only")
			opt["talents_a" if side==0 else "talents_b"]=["曲街寻香"]
			r=sim(a,b,[guest(dir,0,30)],opt);recs=events(r,"recommend","香径")
			ck(recs.size()==1 and recs[0].road_index==Sim.BROWSE[0 if dir=="L" else 7] and recs[0].value==2,"fox elite earliest empty column and unlimited distance, still +2")
			own[slot]=dish("guimisu")
			ck(events(sim(a,b,[guest(dir,0,30,"stone_ape")],opt),"recommend","香径").is_empty(),"no illegal taboo recommendation")
			other[0 if dir=="L" else 7]=dish("luhuobing",12)
			ck(events(sim(a,b,[guest(dir,0,1)],opt),"recommend","香径").is_empty(),"no recommendation after enemy locks guest")
	seen("fox");seen("曲街寻香")
	for side in range(2):
		var a:=B.empty_slots();var b:=B.empty_slots();var own:Array=a if side==0 else b
		var source:int=B.world_slot_from_local(0,side);var near:int=B.world_slot_from_local(1,side);var far:int=B.world_slot_from_local(3,side)
		own[source]=dish("luhuobing",6,{"equipment":"聚香炉"});own[near]=dish("zhimaibao");own[far]=dish("qinglugeng");own[B.world_slot_from_local(7,side)]=dish("luhuobing")
		var opt:Dictionary={"chef_a" if side==0 else "chef_b":"plant"}
		var r:=sim(a,b,[],opt);var shares:Array=events(r,"spice_shared","连香")
		ck(shares.size()==1 and shares[0].source_slot==source and shares[0].slot==near,"ordinary first nearest same-row when no paired rear")
		opt["talents_a" if side==0 else "talents_b"]=["芳庭"]
		r=sim(a,b,[],opt);shares=events(r,"spice_shared","连香")
		ck(shares.size()==2 and shares[0].slot==near and shares[1].slot==far,"elite two nearest distinct legal recipients")
		for e in shares:ck(e.source_slot==source and e.card.equipment=="" and e.card.shared_equipment=="聚香炉","only real source; virtual spice not real")
		own[near].equipment="迎宾结";r=sim(a,b,[],opt);shares=events(r,"spice_shared","连香")
		var recipients:Dictionary={}
		for e in shares:
			ck(e.slot not in [near,source] and not recipients.has(e.slot),"never share over real equipment or an earlier virtual share")
			recipients[e.slot]=true
		ck(recipients.size()==2,"two sources compete for two real free receivers")
	seen("plant");seen("芳庭")
	for side in range(2):
		for mode in ["own","enemy","enemy_elite"]:
			var a:=B.empty_slots();var b:=B.empty_slots();var own:Array=a if side==0 else b;var enemy:Array=b if side==0 else a
			var src:Array=own if mode=="own" else enemy
			src[1]=dish("guimisu");own[4]=dish("luhuobing")
			var opt:Dictionary={"chef_a" if side==0 else "chef_b":"tide"}
			if mode=="enemy_elite":opt["talents_a" if side==0 else "talents_b"]=["万人传唱"]
			var r:=sim(a,b,[guest("L",0,30)],opt)
			var buffs:Array=events(r,"buff");var recs:Array=events(r,"recommend","闻香识味")
			ck(buffs.size()==1,"real increased preference once")
			ck(recs.size()==(0 if mode=="enemy" else 1),"own skill and elite enemy actual preference source")
			if not recs.is_empty():ck(recs[0].slot==4 and recs[0].tick==buffs[0].tick and recs[0].value==2,"recommend non-dessert from dessert buff, removed taste matching")
			own[4]=dish("huagao")
			ck(events(sim(a,b,[guest("L",0,30,"stone_ape")],opt),"recommend","闻香识味").is_empty(),"still no taboo target")
	seen("tide");seen("万人传唱")
	for side in range(2):
		for lvl in [1,6]:
			var a:=B.empty_slots();var b:=B.empty_slots();var own:Array=a if side==0 else b
			own[0]=dish("xuxingdun",1,{"restock":true});own[8]=dish("luhuobing",lvl,{"restock":true})
			var opt:Dictionary={"chef_a" if side==0 else "chef_b":"ember"}
			var g:Array=[]
			for i in range(8):g.append(guest("L",i*30))
			for elite in [false,true]:
				if elite:opt["talents_a" if side==0 else "talents_b"]=["长席不歇"]
				var r:=sim(a,b,g,opt);var promos:Array=events(r,"promote","满锅待客")
				var amount:int=2 if elite else 1
				var attraction_bonus:int=3 if elite else 2
				ck(promos.size()==1 and promos[0].amount==amount and promos[0].stock_remaining==C.dish_portions(lvl)+amount and promos[0].bonus_portions==amount and promos[0].attraction_bonus==attraction_bonus and promos[0].card.battle_bonus==promos[0].battle_bonus,"ember real promotion +1/+2 stock & +2/+3 attraction, even base1, never repeat restore")
			opt["talents_a" if side==0 else "talents_b"]=["长席不歇","有备无患"]
			var stacked:=sim(a,b,g,opt)
			var promos:Array=events(stacked,"promote","满锅待客");var buffs:Array=events(stacked,"passive","有备无患")
			ck(promos.size()==1 and promos[0].amount==2 and promos[0].attraction_bonus==3 and buffs.size()==1 and buffs[0].amount==2,"chef +2 stock/+3 attraction and rear talent +2 attraction stack without extra stock")
			own[0]={};var r:=sim(a,b,g,opt)
			ck(events(r,"promote","满锅待客").is_empty(),"no opening promotion bonus")
	seen("ember");seen("长席不歇")
func run()->void:
	catalog_and_ownership()
	approved_economy();approved_chefs()
	retained_economy();retained_service();approved_economy_two()
	service_talents_two();service_chefs_two()
	for name in C.TALENT_RULES:ck(coverage.has(name),"independent effect coverage "+name)
	for id in C.CHEF_RULES:ck(coverage.has(id),"independent effect coverage "+id)
	print("QA_V0514_BALANCE ",JSON.stringify({"checks":checks,"fails":fails,"effect_coverage":coverage}))
	quit(0 if fails.is_empty() else 1)
