extends SceneTree
const S=preload("res://scripts/gameplay/match_state.gd")
const C=preload("res://scripts/gameplay/production_catalog.gd")
const B=preload("res://scripts/gameplay/board_rules.gd")
const E=preload("res://scripts/ui/encyclopedia_catalog.gd")
const ID:="hongtaodunyang"
var checks:int=0
var fails:Array[String]=[]
func _initialize()->void:call_deferred("run")
func ck(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		fails.append(msg);push_error(msg)
func setup(seat:int=0):
	var m=S.new(51511+seat,{},2)
	m.banned_cuisine="星野"
	ck(m.start_match("fox"),"real match starts")
	for p:Dictionary in m.players:
		ck(p.market.size()==4,"initial market exactly four slots")
		p.gold=500
		p.market=[{},{},{},{}]
		p.hand=[]
		p.slots=B.empty_slots()
		p.reserved_next=[]
		p.reserved_market=[]
		p.recruit_offer=[]
		p.tier_probabilities=[0,0,100,0,0]
	m.market_seasoning_percent_for_test=0
	var p:Dictionary=m.players[seat]
	# Isolate the six-copy tier-III dish using actual physical reservations
	# of the other eligible tier-III cards, not fabricated available counts.
	for id:String in C.CARDS:
		var spec:Dictionary=C.CARDS[id]
		if id!=ID and spec.kind=="dish" and spec.tier==3 and spec.cuisine!=m.banned_cuisine:
			for i in range(m.remaining_copies(id)):
				var added:Dictionary=m._new_card(id)
				m.players[1-seat].reserved_next.append(added)
	ck(m.remaining_copies(ID)==6,"six real initial copies")
	return m
func awaken(m,seat:int,preoffer:bool=false)->Dictionary:
	var p:Dictionary=m.players[seat]
	if preoffer:
		m._refill_market_slot(seat,0,3)
		ck(p.market[0].id==ID and p.market[0].copies==1,"real offer reserves before awakening")
	for i in range(4):
		ck(m._recruit_exact(seat,ID),"acquire actual physical copy")
		ck(m.deploy_hand(p.hand.size()-1,0,seat),"deploy or merge real copy")
		if i<3:ck(not p.slots[0].awakened,"four physical copies needed")
	var c:Dictionary=p.hand.back()
	ck(c.get("awakened",false) and c.copies==4 and c.merge_progress==3,"normal awakening returns same four-card entity")
	ck(m.remaining_copies(ID)==2,"awakening committed four, two real copies remain")
	if preoffer:ck(p.market[0].copies==0 and p.market[0].nonpool_copies==1,"existing same-name reservation released at awakening")
	ck(m.deploy_hand(p.hand.size()-1,0,seat),"redeploy awakened dish")
	return p.slots[0]
func one_seat(seat:int)->void:
	var m=setup(seat);var p:Dictionary=m.players[seat];var other:Dictionary=m.players[1-seat]
	var awake:Dictionary=awaken(m,seat,true);var level:int=awake.level;var uid:int=awake.uid
	# Existing pre-awakening offer is now stock-exempt and pays the normal price.
	var gold:int=p.gold
	ck(m.buy_market(0,int(p.market[0].uid),seat),"buy existing converted offer")
	ck(p.gold==gold-3 and p.hand.back().copies==0 and p.hand.back().nonpool_copies==1,"normal price, nonpool hand card")
	ck(m.remaining_copies(ID)==2,"2/6 stays 2/6 after purchase and refill")
	ck(m.deploy_hand(p.hand.size()-1,0,seat),"virtual card still merges")
	ck(awake.uid==uid and awake.copies==4 and awake.nonpool_copies==1 and awake.level>level,"merge growth while real copies unchanged")
	ck(m.remaining_copies(ID)==2,"2/6 remains after merging")
	# Four real market draws at positive stock do not reserve copies.
	ck(m.refresh_market(seat),"ordinary refresh")
	ck(p.market.size()==4,"ordinary refresh maintains four slots")
	for offer:Dictionary in p.market:ck(offer.id==ID and offer.copies==0,"stock-exempt same-name offer")
	ck(m.remaining_copies(ID)==2,"refresh itself unchanged stock")
	p.special_refresh_vouchers=[3]
	ck(m.refresh_special_market(seat),"special refresh")
	ck(p.market.size()==4,"special refresh maintains four slots")
	ck(not m.buy_market(4,0,seat),"index 4 cannot buy beyond the four offers")
	ck(m.remaining_copies(ID)==2 and p.market[3].copies==0,"special refresh and preview exempt")
	ck(m.deploy_market(3,0,int(p.market[3].uid),seat),"direct market deployment")
	ck(awake.copies==4 and awake.nonpool_copies==2 and m.remaining_copies(ID)==2,"direct merge still uses no stock")
	# Other chef without awakened ownership still reserves physical copies.
	m._refill_market_slot(1-seat,0,3)
	ck(other.market[0].id==ID and other.market[0].copies==1 and m.remaining_copies(ID)==1,"opponent reserves one")
	ck(m.buy_market(0,int(other.market[0].uid),1-seat),"other buys normal offer")
	ck(other.hand.back().copies==1 and other.hand.back().nonpool_copies==0,"opponent pays physical copy")
	ck(m.remaining_copies(ID)==0,"opponent replacement reserves final copy")
	# Earlier valid offers remain purchasable; new roll at 0 cannot return ID.
	ck(m.deploy_market(0,0,int(p.market[0].uid),seat),"previously displayed exempt offer remains valid")
	ck(m.remaining_copies(ID)==0 and awake.nonpool_copies==3,"existing offer uses no copy at zero")
	ck(m._roll_dish(seat,"",5,false,3).is_empty(),"zero stock cannot generate same-name even for awakened owner")
	ck(m.refresh_market(seat),"refresh with all tier III dishes exhausted")
	for card:Dictionary in p.market:ck(card.get("id","")!=ID,"zero cannot roll target")
	# Selling awakened unit adds back exactly four physical copies even after
	# many virtual purchases, not the virtual count.
	p.market=[{},{},{},{}]
	ck(m.sell_slot(0,seat),"sell deployed awakened unit")
	ck(m.remaining_copies(ID)==4,"sale restores only the four physical copies")
	ck(not m._has_awakened_dish(seat,ID),"privilege ends on loss of ownership")
	m._refill_market_slot(seat,0,3)
	ck(p.market[0].id==ID and p.market[0].copies==1 and m.remaining_copies(ID)==3,"later normal offer reserves again")
func stale_offers()->void:
	var m=setup()
	var p:Dictionary=m.players[0]
	awaken(m,0)
	ck(m.refresh_market(0),"make four stock-exempt offers")
	ck(m.remaining_copies(ID)==2,"four market offers consume zero")
	ck(m.sell_slot(0,0),"sell awakened while market still open")
	ck(m.remaining_copies(ID)==2,"remaining four offers re-reserve physical stock after owner loses privilege")
	for offer:Dictionary in p.market:ck(offer.id==ID and offer.copies==1 and offer.nonpool_copies==0,"conversion to physical offer")
	ck(m.buy_market(0,int(p.market[0].uid),0),"purchase normal offer after losing awakening")
	ck(p.hand.back().copies==1,"never retain exemption without awakened owner")
func held_and_discard()->void:
	var m=setup();var p:Dictionary=m.players[0]
	var awake:Dictionary=awaken(m,0)
	ck(m.undeploy_slot(0),"hold awakening in hand")
	m._refill_market_slot(0,0,3)
	ck(p.market[0].copies==0 and m.remaining_copies(ID)==2,"hand ownership qualifies")
	ck(m.buy_market(0,int(p.market[0].uid),0),"purchase while holding awakened dish")
	var virtual:Dictionary=p.hand.back()
	p.market=[{},{},{},{}]
	ck(m.sell_hand(p.hand.size()-1),"sell purchased virtual card")
	ck(m.remaining_copies(ID)==2,"virtual sale returns zero physical copies")
	# Non-market recruitment remains a real physical transaction.
	ck(m._recruit_exact(0,ID),"nonmarket recruit after awakening")
	ck(m.remaining_copies(ID)==1 and p.hand.back().copies==1,"recruit still consumes real stock")
	ck(m.deploy_hand(0,0),"redeploy awakened identity")
	var public=m.get_player_public(0,1)
	ck(not public.board[0].has("copies") and not public.board[0].has("nonpool_copies"),"opponent doesn't receive private physical or virtual progress")
	ck(m.sell_slot(0),"sell awakened dish")
	ck(m.remaining_copies(ID)==5,"four returned, one still owned by hand")
func virtual_does_not_awaken_again()->void:
	var m=setup();var p:Dictionary=m.players[0]
	awaken(m,0)
	m._refill_market_slot(0,0,3)
	ck(m.buy_market(0,int(p.market[0].uid),0),"store virtual copy")
	p.market=[{},{},{},{}]
	ck(m.sell_slot(0),"sell original four physical cards")
	ck(m.remaining_copies(ID)==6,"all six real copies available")
	ck(m.deploy_hand(0,0),"deploy existing virtual copy")
	for i in range(3):
		ck(m._recruit_exact(0,ID),"acquire post-sale physical copy")
		ck(m.deploy_hand(p.hand.size()-1,0),"merge physical copy into virtual")
		ck(not p.slots[0].awakened,"virtual copy cannot substitute for a physical copy in awakening")
	ck(p.slots[0].copies==3 and p.slots[0].nonpool_copies==1,"separate physical and market-exempt counts")
	ck(m._recruit_exact(0,ID) and m.deploy_hand(p.hand.size()-1,0),"fourth real copy merges")
	ck(p.hand.back().awakened and p.hand.back().copies==4 and p.hand.back().nonpool_copies==1,"new awakening requires four real copies")
	m._release_eliminated(0)
	ck(p.market.size()==4,"eliminated market remains four slots")
	ck(m.remaining_copies(ID)==6,"elimination frees physical copies only")

func common_rules()->void:
	var m=S.new(51677,{},2)
	m.banned_cuisine="星野"
	ck(m.start_match("fox"),"normal rules match starts")
	var p:Dictionary=m.players[0]
	p.gold=500
	ck(C.MARKET_COUNT==4 and C.MARKET_SEASONING_PERCENT==40,"four slots preserve 60/40")
	var seen:Array=[{}, {}, {}, {}]
	for _draw in range(100):
		ck(m.refresh_market(0),"normal refresh")
		ck(p.market.size()==4,"normal refresh stays four")
		for i in range(4):
			var c:Dictionary=p.market[i]
			if not c.is_empty():seen[i][C.CARDS[c.id].kind]=true
	for i in range(4):
		ck(seen[i].has("dish") and seen[i].has("seasoning"),"each independent slot can draw either type")
	p.market=[{},{},{},{}]
	p.hand=[]
	p.slots=B.empty_slots()
	ck(m._recruit_exact(0,ID) and m.deploy_hand(p.hand.size()-1,0),"test dish equipped candidate")
	var names:Array=C.EQUIPMENT_RULES.keys()
	var g1:String=names[0]
	var g2:String=names[1]
	p.equipment_inventory=[g1,g1,g2]
	ck(m.equip_from_inventory(0,0),"first spice equips")
	var before:Array=p.equipment_inventory.duplicate()
	ck(not m.can_drop("equipment",0,0),"same-name inventory drop highlight rejected")
	ck(not m.equip_from_inventory(0,0),"same-name duplicate rejected")
	ck(p.equipment_inventory==before and p.slots[0].equipment==g1,"duplicate leaves inventory and slot unchanged")
	ck(m.can_drop("equipment",1,0),"different spice drop highlight allowed")
	ck(m.equip_from_inventory(1,0),"different spice equips")
	ck(p.slots[0].equipment==g2 and p.equipment_inventory.count(g1)==2,"replacing returns original spice")
	ck(m._recruit_exact(0,"luhuobing") and m.deploy_hand(p.hand.size()-1,1),"second dish for spice swap")
	p.equipment_inventory.append(g2)
	ck(m.equip_from_inventory(p.equipment_inventory.size()-1,1),"second dish carries same spice")
	ck(not m.can_drop("equipped",0,1) and not m.move_equipment(0,1),"same-name equipped drop and mutation rejected")
	ck(p.slots[0].equipment==g2 and p.slots[1].equipment==g2,"duplicate movement preserves both")
	ck(m.equip_from_inventory(0,1),"equip different spice on second dish")
	ck(m.can_drop("equipped",0,1) and m.move_equipment(0,1),"different equipped spice swaps")
	ck(p.slots[0].equipment==g1 and p.slots[1].equipment==g2,"swap preserves identities")
	ck(C.HAND_CAPACITY==8 and E.get_entry("rules","hand_capacity").summary.contains("8"),"hand limit is in encyclopedia")
	ck(E.get_entry("rules","rare_spices").summary.contains("同名"),"rare spice duplicate rule is in encyclopedia")
	ck(C.TALENT_RULES["后发制人"].effect=="每回合首份菜品卖出后，所有菜品吸引力+1。","talent wording simplified")
func run()->void:
	one_seat(0);one_seat(1);stale_offers();held_and_discard();virtual_does_not_awaken_again();common_rules()
	print("QA_V0516_MARKET_STOCK ",JSON.stringify({"checks":checks,"fails":fails}))
	quit(0 if fails.is_empty() else 1)
