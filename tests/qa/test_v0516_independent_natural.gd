extends SceneTree
# v0.5.16 awakening stock regression: actual natural model, no trait grants or board
# injection. Check invariant ledgers, not v0.5.13 outcome equality.
# Controlled effect checks live separately in test_v0514_balance.gd.
const S=preload("res://scripts/gameplay/match_state.gd")
const C=preload("res://scripts/gameplay/production_catalog.gd")
const Sim=preload("res://scripts/gameplay/service_simulator.gd")
const AI=preload("res://scripts/gameplay/match_ai.gd")
const Board=preload("res://scripts/gameplay/board_rules.gd")
const BASE_CAPS:=[8,7,6,5,4]
var checks:int=0
var fails:Array=[]
var awards:Dictionary={}
var award_rounds:Dictionary={}
var cap_hist:Dictionary={}
var tally:Dictionary={}
var chef_round_exposures:Dictionary={}
var talent_round_exposures:Dictionary={}
var event_source_counts:Dictionary={}
var DAMAGE_STEP:int=3
func _initialize()->void:call_deferred("run")
func ck(ok:bool,msg:String)->void:
	checks+=1
	if not ok and fails.size()<70:
		fails.append(msg);push_error(msg)
func inc(d:Dictionary,k,v:int=1)->void:d[k]=int(d.get(k,0))+v
func _award(e:Dictionary)->void:
	var seat:int=e.seat
	var r:int=e.round
	var name:String=e.name
	ck((r-1)%3==0 and name in C.EQUIPMENT,"real spice award legitimate period/name")
	var key:String="%s/%s"%[seat,r]
	ck(not award_rounds.has(key),"no double award same seat+round")
	award_rounds[key]=true
	if not awards.has(seat):awards[seat]={}
	inc(awards[seat],name)
func cap(tier:int,n:int)->int:return BASE_CAPS[tier-1]+floori(float(n-2)/2.0)*[4,3,2,2,1][tier-1]
func dmg_base(r:int)->int:return 1+floori(float(r-1)/3.0)*DAMAGE_STEP
func sum_values(d:Dictionary)->int:
	var count:=0
	for v in d.values():count+=int(v)
	return count
func audit(m)->void:
	var used:Dictionary={}
	var uids:Dictionary={}
	for p:Dictionary in m.players:
		ck(p.market.size()==4,"exactly four independent market cells: seat %s round %s"%[p.seat,m.round_number]);inc(tally,"four_slot_audits")
		var actual_spice:Dictionary={}
		var equipped:=0
		var deployed:=0
		for gear in p.equipment_inventory:inc(actual_spice,String(gear))
		for place in ["market","hand","slots","reserved_next","reserved_market","recruit_offer"]:
			for c:Dictionary in p[place]:
				if c.is_empty():continue
				ck(p.alive,"dead seat releases all active inventory")
				ck(not uids.has(c.uid),"unique current physical card uid")
				uids[c.uid]=true
				ck(c.cuisine!=m.banned_cuisine,"banned cards absent")
				if c.kind=="dish":
					var virtual:int=int(c.get("nonpool_copies",0))
					ck(c.level>=int(c.copies)+virtual and c.copies>=0 and virtual>=0 and int(c.copies)+virtual>=1,"physical and nonpool copy ledger")
					if virtual>0:inc(tally,"nonpool_copy_audits")
					if place=="market" and virtual>0:ck(c.copies==0 and virtual==1 and m._has_awakened_dish(p.seat,c.id),"market exemption only for awakened owner")
					inc(used,c.id,int(c.copies))
					ck(int(c.merge_progress)==clampi(int(c.copies)-1,0,3) and bool(c.awakened)==(int(c.copies)>=4),"true copies determine awakening")
					if bool(c.get("awakening_return_pending",false)):ck(place=="hand" and c.awakened,"pending awakened card remains in hand")
				if place=="slots":deployed+=1
				var sp:String=str(c.get("equipment",""))
				if sp!="":
					inc(actual_spice,sp)
					if place=="slots":equipped+=1
		if p.alive:
			ck(actual_spice==awards.get(p.seat,{}),"exact actual rare-spice inventory equals per-name awards n%s R%s seat%s: %s != %s"%[m.player_count,m.round_number,p.seat,actual_spice,awards.get(p.seat,{})])
			ck(sum_values(actual_spice)==floori(float(m.round_number-1)/3.0)+1,"only one actual spice per three rounds")
			if m.round_number==5:
				ck(equipped<=2,"R5 at most two REAL attached spices")
				tally["r5_max_real_equipped"]=maxi(int(tally.get("r5_max_real_equipped",0)),equipped)
				inc(tally,"r5_seat_audits")
		else:ck(actual_spice.is_empty(),"eliminated seat releases gear")
		ck(deployed<=p.placement_limit and p.slots[9].is_empty() and p.slots[10].is_empty(),"legal cells and pop capacity")
		ck(p.gold>=0 and p.chef_level<=6,"no negative budget or overlevel")
		ck(p.placement_limit==[4,4,5,5,6,7][p.chef_level-1],"actual chef pop")
		ck((C.EXCLUSIVE_TALENTS[p.chef_id] in p.talents)==(p.chef_level==6),"exclusive iff chef 6")
		var uniq:Dictionary={}
		for t in p.talents:
			ck(not uniq.has(t) and (t in C.TALENTS or t==C.EXCLUSIVE_TALENTS[p.chef_id]),"talent unique and permitted");uniq[t]=true
	var rows:Array=m.public_dish_pool()
	ck(rows.size()==40,"actual 40-dish public pool")
	var stock:Dictionary=m.stock_audit()
	var seen:Dictionary={}
	var caps:Array=[]
	for row:Dictionary in rows:
		var spec:Dictionary=C.CARDS[row.id]
		var max_cap:int=cap(spec.tier,m.player_count)
		var banned:bool=spec.cuisine==m.banned_cuisine
		var expected:int=0 if banned else max_cap-int(used.get(row.id,0))
		ck(not seen.has(row.id) and row.keys().size()==7 and not row.has("owner") and not row.has("uid"),"pool aggregate no private data")
		seen[row.id]=true
		ck(spec.kind=="dish" and row.tier==spec.tier and row.capacity==max_cap and row.banned==banned,"size-scaled capacity metadata")
		ck(expected>=0 and row.available==expected and m.remaining_copies(row.id)==expected,"independent counts across market/hand/board/reservations")
		ck(int(stock[row.id].available)==expected and int(stock[row.id].used)==int(used.get(row.id,0)),"stock audit matches independent inventory")
		if not banned and caps.size()<row.tier:caps.append(max_cap)
	cap_hist[str(m.player_count)]=caps
	ck(caps.size()==5 and caps[0]>caps[1] and caps[1]>caps[2] and caps[2]>caps[3] and caps[3]>caps[4] and caps[4]>0,"strict tier scarcity")
func guest_check(specs:Array)->void:
	ck(specs.size()==2,"R1 exactly two genuine visitors")
	if specs.size()!=2:return
	var dir:Dictionary={};var species:Dictionary={};var enter_ticks:Dictionary={}
	for g:Dictionary in specs:
		dir[g.direction]=true;species[g.species]=true;enter_ticks[g.entry_tick]=true
		ck(int(g.max_consumptions)==1 and g.requirement==1,"R1 individual one serving threshold one")
	ck(dir.has("L") and dir.has("R") and species.size()==2 and enter_ticks.size()==1,"different street endpoints")
func result_ledger(m,res:Dictionary)->Dictionary:
	var votes:Dictionary={"A":0,"B":0}
	var sales:Dictionary={"A":{},"B":{}}
	var stock:Dictionary={}
	var reserved:Dictionary={}
	var promotion_bonus:Dictionary={}
	var initial_count:int=0
	for s in [0,1]:
		var arr:Array=res.initial_slots_a if s==0 else res.initial_slots_b
		for i in range(16):
			var c:Dictionary=arr[i]
			if c.is_empty():continue
			ck(i not in ([13,14] if s==0 else [9,10]),"actual world initial dish cannot occupy inner bend")
			var seat:int=res.a if s==0 else res.b
			var local:int=(8 if i>=8 else 0)+7-i%8 if s==0 else i
			ck(m.players[seat].locked_slots[local].get("uid",-1)==c.uid,"world locked slot identity rotation")
			var key:int=16*s+i
			initial_count+=1
			ck(int(c.attraction)==[1,3,5,8,11][int(c.tier)-1]+int(c.level)-1,"base attraction unchanged")
			stock[key]=1+floori(float(int(c.level))/6.0)
			reserved[key]=0
			ck(int(c.stock)==stock[key],"base servings unchanged")
	for e:Dictionary in res.events:
		var kind:String=e.type
		if e.has("source"):
			var source:String=String(e.source)
			if source in C.TALENT_RULES or source in C.CHEF_RULES.values().map(func(x):return x.skill_name):
				inc(event_source_counts,source)
		if e.has("side") and int(e.get("slot",-1))>=0:
			var i:int=int(e.slot)
			ck(i<16 and i not in ([13,14] if e.side=="A" else [9,10]),"actual service event legal cell")
			if kind=="promote" and e.has("from_slot"):ck(i<8 and int(e.from_slot)==i+8 and int(e.from_slot) not in ([13,14] if e.side=="A" else [9,10]),"real same-column legal rear promotion")
		if e.has("source_side") and int(e.get("source_slot",-1))>=0:ck(int(e.source_slot) not in ([13,14] if e.source_side=="A" else [9,10]),"real legal source cell")
		if kind=="spice_shared":inc(tally,"temporary_shared_events")
		if kind=="recommend":
			ck(int(e.value)<=C.RECOMMEND_CAP and int(e.get("multiplier",1))==1 and int(e.get("recommend_cap",C.RECOMMEND_CAP))==C.RECOMMEND_CAP,"natural recommendation cannot exceed normal cap")
		if kind not in ["reserve","consume","restore","sold_out","promote"]:continue
		var key:int=int(e.get("dish_key",-1))
		ck(stock.has(key),"event UID is locked dish")
		if not stock.has(key):continue
		match kind:
			"reserve":
				ck(stock[key]-reserved[key]>0,"genuine stock reservation")
				reserved[key]+=1
			"consume":
				ck(reserved[key]>0 and stock[key]>0,"valid one serving sale")
				reserved[key]-=1;stock[key]-=1
				inc(votes,e.side);inc(sales[e.side],e.card_id)
				ck(e.stock_remaining==stock[key],"real stock decrement")
			"restore":
				ck(stock[key]==0 and reserved[key]==0,"restock only sold out")
				stock[key]=1
			"sold_out":ck(stock[key]==0 and reserved[key]==0,"sold out correct")
			"promote":
				if e.get("source","")=="满锅待客":
					var seat:int=res.a if e.side=="A" else res.b
					var elite:bool="长席不歇" in m.players[seat].locked_talents
					ck(not promotion_bonus.has(key) and e.by_sale and int(e.amount)==(2 if elite else 1) and int(e.attraction_bonus)==(3 if elite else 2),"real ember stock and attraction promotion exactly once")
					ck(e.card.stock==e.stock_remaining and e.card.battle_bonus==e.battle_bonus,"promotion event card snapshot complete")
					stock[key]+=int(e.amount);promotion_bonus[key]=true
				ck(stock[key]>0 and e.stock_remaining==stock[key],"promoted stock exact")
	ck(votes.A==res.votes_a and votes.B==res.votes_b,"actual consumption = popularity")
	for k in reserved:ck(reserved[k]==0,"all reservations resolved")
	if m.round_number==1:
		guest_check(res.pair.guest_specs)
		ck(votes.A+votes.B<=2,"R1 one serving per visitor")
		inc(tally,"r1_pairs")
		inc(tally,"r1_sales",votes.A+votes.B)
		if votes.A==votes.B:inc(tally,"r1_ties")
		else:inc(tally,"r1_non_ties")
	var expected:Dictionary={}
	for row in [[res.a,res.b,res.mirror_a,"A","B"],[res.b,res.a,res.mirror_b,"B","A"]]:
		if row[2]:continue
		var own:int=votes[row[3]];var other:int=votes[row[4]]
		var diff:int=maxi(0,other-own)
		var damage:int=0 if diff==0 else dmg_base(m.round_number)+diff
		expected[row[0]]={"hp":int(m.players[row[0]].hp)-damage,"damage":damage,"own":own,"other":other,"base":dmg_base(m.round_number),"diff":diff,"sales":sales[row[3]],"opp_sales":sales[row[4]],"opp":row[1]}
	return expected
func summaries(m,expected:Dictionary,r:int)->void:
	for seat in expected:
		var p:Dictionary=m.players[seat]
		var e:Dictionary=expected[seat]
		ck(p.hp==e.hp and p.last_damage==e.damage and p.last_votes==e.own and p.last_opponent_votes==e.other,"exact HP, scoreboard, step damage R%s seat%s"%[r,seat])
		if r==1:
			ck(e.damage<=3,"R1 maximum damage 3")
			if e.damage>0:inc(tally,"r1_lost_seats")
		if m.has_method("last_round_summary"):
			var s:Dictionary=m.last_round_summary(seat)
			ck(s.get("round")==r and s.get("opponent_seat")==e.opp and s.get("own_popularity")==e.own and s.get("opponent_popularity")==e.other,"summary genuine same seat+pair")
			ck(s.get("damage")==e.damage and s.get("own_sales")==e.sales and s.get("opponent_sales")==e.opp_sales,"summary uses actual dish-ID sales")
			ck(sum_values(s.get("own_sales",{}))==e.own and sum_values(s.get("opponent_sales",{}))==e.other,"summary sales equal scoreboard")
			ck(not s.has("hand") and not s.has("market") and not s.has("slots"),"summary contains no private hand/market/positions")
		else:ck(false,"public optional summary method must exist")
func run()->void:
	var seeds:int=int(OS.get_environment("HS_QA_SEEDS"))
	if seeds<=0:seeds=16
	for i in range(128):guest_check(Sim.make_guest_specs(1,1900+i))
	var totals:Dictionary={}
	var complete:int=0
	var rank_sum:Dictionary={}
	for n in [2,4,6,8]:
		var rounds:Array=[]
		for k in range(seeds):
			awards={};award_rounds={}
			var m=S.new(923710+k,{},n)
			m.rare_spice_awarded.connect(_award)
			var id:String=C.CHEFS.keys()[k%8]
			ck(m.start_match(id),"real natural match start")
			for r in range(1,51):
				if m.phase=="finished":break
				ck(m.phase=="prep" and m.round_number==r,"natural prep progression")
				var expected_time:float=60.0 if r<=3 else 45.0+10.0*floorf(float(r-1)/3.0)
				ck(is_equal_approx(m.preparation_duration_seconds(),expected_time),"actual prep duration R%s"%r)
				audit(m)
				for a in range(30):
					if not m.players[0].alive or not AI.step(m,0):break
				m.run_cpu_preparations()
				if m.phase=="prep":m.confirm_ready(0)
				ck(m.phase=="service","natural service starts")
				if m.phase!="service":break
				audit(m)
				for p:Dictionary in m.players:
					if not p.alive:continue
					inc(chef_round_exposures,p.chef_id)
					for t in p.locked_talents:inc(talent_round_exposures,t)
				var expected:Dictionary={}
				var total_real:=0
				for res:Dictionary in m.battle_results:
					var ex:Dictionary=result_ledger(m,res)
					for seat in ex:
						ck(not expected.has(seat),"one real opponent per seat");expected[seat]=ex[seat]
					total_real+=ex.size()
				ck(total_real==m.alive_ids().size(),"every surviving seat one real result")
				ck(m.end_service(),"real settlement")
				summaries(m,expected,r)
				audit(m)
				if m.phase=="finished":break
				ck(m.next_round(),"real next round")
				for p:Dictionary in m.players:
					if not p.alive:continue
					var base:int=1+(1 if p.last_outcome in ["loss","tie"] else 0)
					ck(p.free_refreshes>=base,"at least normal win/loss/tie refresh granted")
					inc(tally,"refresh_"+str(p.last_outcome))
			ck(m.phase=="finished" and m.alive_ids().size()==1,"unique natural champion by 50 rounds")
			if m.phase=="finished":
				complete+=1;rounds.append(m.round_number)
				for q in m.rankings:ck(q.rank>=1 and q.rank<=n,"legitimate final rank")
				inc(rank_sum,n,int(m.players[0].rank))
			print("V0516_GAME ",JSON.stringify({"size":n,"seed":k,"round":m.round_number,"complete":m.phase=="finished","champion":m.champion_seat,"r1_guests":2}))
		totals[str(n)]=rounds
	print("QA_V0516_NATURAL ", JSON.stringify({"games":complete,"checks":checks,"fails":fails,"rounds":totals,"capacity":cap_hist,"tally":tally,"hero_rank_sum":rank_sum,"base_step":DAMAGE_STEP,"chef_round_exposures":chef_round_exposures,"talent_round_exposures":talent_round_exposures,"event_sources":event_source_counts}))
	quit(0 if fails.is_empty() else 1)
