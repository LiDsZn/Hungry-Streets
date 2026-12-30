extends SceneTree
## Independent v0.5.14 interaction/economy spot checks. Production model methods
## are used for actual purchasing/deployment/seasoning; only randomness/funds
## are controlled in the clearly identified fixture setup.
const S=preload("res://scripts/gameplay/match_state.gd")
const C=preload("res://scripts/gameplay/production_catalog.gd")
var checks:int=0
var fails:Array[String]=[]
func _initialize():call_deferred("run")
func ck(assertion:bool,msg:String):
	checks+=1
	if not assertion:fails.append(msg);push_error(msg)
func newmodel(chef:String,seed:int):
	var m=S.new(seed,{},2)
	ck(m.start_match(chef),"normal model entry "+chef)
	return m
func one_dish(m):
	var p:Dictionary=m.players[0]
	for k:String in C.CARDS:
		var d:Dictionary=C.CARDS[k]
		if d.kind=="dish" and d.tier==1 and d.cuisine!=m.banned_cuisine:
			if m._recruit_exact(0,k):
				ck(m.deploy_hand(p.hand.size()-1,0),"real recruit and deploy "+k)
				return p.slots[0]
	return {}
func reserve(m,id:String,index:int=0)->int:
	var p:Dictionary=m.players[0]
	p.market[index]=m._new_card(id)
	return int(p.market[index].uid)
func buy(m,id:String)->bool:
	return m.buy_market(0,reserve(m,id))
func use(m,id:String,slot:int=0)->bool:
	if not buy(m,id):return false
	return m.use_seasoning(m.players[0].hand.size()-1,slot)
func round_advance(m)->bool:
	for p:Dictionary in m.players:
		if not p.confirmed:m.confirm_ready(p.seat)
	return m.phase=="service" and m.end_service() and m.next_round()
func choose(m,t:String):
	var p:Dictionary=m.players[0]
	p.talent_pending=1;p.talent_offer=[t]
	ck(m.choose_talent(0),"production selection "+t)
func flower():
	var m=newmodel("human_female",1432)
	var p:Dictionary=m.players[0]
	ck(p.hand.any(func(c):return c.id=="suanweifen"),"flower actual starting free acid")
	var dish:Dictionary=one_dish(m)
	if dish.is_empty():ck(false,"physical target exists");return
	p.gold=100
	var initial:int=dish.level
	var acid:int=p.hand.find_custom(func(c):return c.id=="suanweifen")
	ck(acid>=0 and not m.use_seasoning(acid,9),"rejected blocked slot does not spend flower trigger")
	ck(m.use_seasoning(acid,0) and dish.level==initial+1 and dish.acid,"starting free spice counts for flower first use")
	var before:int=dish.level
	ck(use(m,"xiaohuojinghua") and dish.level==before+1,"second spice gives only own growth before Lv6")
	# Force amount, not ownership, then use production upgrade/exclusive mechanics.
	m._add_xp(0,100)
	m._auto_choose_pending(0)
	ck("四季留香" in p.talents,"automatic flower eligible exclusive on Lv6")
	before=dish.level
	ck(use(m,"xiaohuojinghua") and dish.level>=before+2,"exclusive second trigger on same turn no duplicate sources")
func prices():
	var m=newmodel("fox",1437)
	var p:Dictionary=m.players[0]
	choose(m,"开门见喜");choose(m,"小本经营")
	p.gold=0
	var uid:int=reserve(m,"suanweifen")
	ck(m.market_price(0)==0,"low price floors at zero")
	ck(not m.buy_market(0,uid+777777) and p.purchase_count==0 and p.gold==0,"UID rejection consumes neither money nor discount")
	ck(m.buy_market(0,uid) and p.gold==1 and p.purchase_count==1,"free first market purchase still earns 小本经营")
	uid=reserve(m,"suanweifen")
	ck(m.market_price(0)==1 and m.buy_market(0,uid) and p.gold==0 and p.purchase_count==2,"second ordinary purchase no free discount or repeated rebate")
	var before:int=p.purchase_count
	uid=reserve(m,"tongweixunxiang")
	ck(not m.buy_market(0,uid) and before==p.purchase_count,"insufficient funds keeps actual purchase count")
func sale_and_study():
	var m=newmodel("fox",1439)
	var p:Dictionary=m.players[0]
	choose(m,"以旧换新");choose(m,"留金进修")
	var d:Dictionary=one_dish(m)
	if d.is_empty():ck(false,"sale test target exists");return
	p.gold=10
	ck(m.sell_slot(0) and p.gold==13,"first sale of any tier is worth 3, not restricted to high tiers")
	var other:Dictionary=one_dish(m)
	if other.is_empty():ck(false,"second sale target exists");return
	ck(m.sell_slot(0) and p.gold==14,"second sale in same round has ordinary price")
	p.gold=3
	var xp:int=p.xp
	ck(m.confirm_ready(0) and p.xp==xp+2,"exactly 3 gold at preparation lock grants 2 XP")
	var m2=newmodel("fox",1440)
	var p2:Dictionary=m2.players[0]
	choose(m2,"留金进修")
	p2.gold=2;xp=p2.xp
	ck(m2.confirm_ready(0) and p2.xp==xp,"only 2 gold does not grant experience")
func run():
	flower();prices();sale_and_study()
	print("V0514_INDEPENDENT_ECONOMY_SPOT "+JSON.stringify({"checks":checks,"failures":fails}))
	quit(0 if fails.is_empty() else 1)