extends "res://scripts/gameplay/match_economy.gd"
## Complete local 2/4/6/8-chef match: selection, preparation, all battle pairs, HP and rankings.
const Sim := preload("res://scripts/gameplay/service_simulator.gd")
const AI := preload("res://scripts/gameplay/match_ai.gd")
signal match_finished(champion_seat: int)
signal battle_ready(result: Dictionary)

var seed_value: int
var player_count:int=Catalogue.DEFAULT_PLAYER_COUNT
var test_late_guest_cap:int=0  # Explicit offline comparison only; approved default unchanged.
var damage_step_for_test:int=-1 # Offline balance comparison; ordinary matches use catalogue.
var _rng_match := RandomNumberGenerator.new()
var selection_seconds_left:float=float(Catalogue.SELECTION_SECONDS)
var preparation_seconds_left:float=float(Catalogue.PREP_SECONDS)
var pairings:Array=[]
var battle_results:Array=[]
var champion_seat:int=-1
var error_message:String=""
var votes:int=0
var opponent_votes:int=0
var visible_battle_slots_a:Array=Board.empty_slots()
var visible_battle_slots_b:Array=Board.empty_slots()
var _visual_index:int=0
var _visual_pair_id:int=-1
var _cpu_accumulator:float=0.0
var _last_clock:int=-1
var _last_spectated_pair:int=-1
var last_votes:int:
	get: return int(players[0]["last_votes"]) if not players.is_empty() else 0
var last_opponent_votes:int:
	get: return int(players[0]["last_opponent_votes"]) if not players.is_empty() else 0
var hp:int:
	get: return maxi(0,int(players[0]["hp"])) if not players.is_empty() else 0
var rankings:Array:
	get: return _ranking_records()
var match_pairs:Array:
	get: return pairings
var countdown:float:
	get: return selection_seconds_left if phase==PHASE_SELECTION else preparation_seconds_left

func _init(chosen_seed:int=-1, test_options:Dictionary={},requested_player_count:int=Catalogue.DEFAULT_PLAYER_COUNT) -> void:
	player_count=requested_player_count if requested_player_count in Catalogue.MATCH_PLAYER_COUNTS else Catalogue.DEFAULT_PLAYER_COUNT
	pool_player_count=player_count
	var candidate_step:int=int(test_options.get("damage_step_for_test",-1))
	damage_step_for_test=candidate_step if candidate_step in [2,3,4] else -1
	test_late_guest_cap=7 if int(test_options.get("test_late_guest_cap",0))==7 else 0
	var test_rate:int=int(test_options.get("test_market_seasoning_percent",-1))
	market_seasoning_percent_for_test=test_rate if test_rate in [40,50] else -1
	if chosen_seed<0:
		_rng_match.randomize()
		seed_value=int(_rng_match.randi())
	else:
		seed_value=chosen_seed
	_rng_match.seed=seed_value+271828
	_rng_shop.seed=seed_value+314159
	_rng_spice.seed=seed_value+161803
	_rng_seasoning_targets.seed=seed_value+141421
	banned_cuisine=CUISINES[_rng_match.randi_range(0,CUISINES.size()-1)]
	for seat in range(player_count):
		players.append(_new_player(seat))
	# CPU selections revealed before human enters; duplicates are legal.
	var ids:Array=CHEFS.keys()
	for seat in range(1,players.size()):
		var id:String=ids[_rng_match.randi_range(0,ids.size()-1)]
		players[seat]["chef_id"]=id
		players[seat]["chef_name"]=CHEFS[id]
		players[seat]["chef_confirmed"]=true

func select_chef(chef_id:String,seat:int=0) -> bool:
	if phase!=PHASE_SELECTION or not _valid_seat(seat) or bool(players[seat]["chef_confirmed"]) or not CHEFS.has(chef_id):
		return false
	players[seat]["chef_id"]=chef_id
	players[seat]["chef_name"]=CHEFS[chef_id]
	changed.emit()
	return true

func confirm_chef(seat:int=0) -> bool:
	if phase!=PHASE_SELECTION or not _valid_seat(seat) or bool(players[seat]["chef_confirmed"]):
		return false
	if players[seat]["chef_id"]=="":
		var ids:Array=CHEFS.keys()
		select_chef(ids[_rng_match.randi_range(0,ids.size()-1)],seat)
	players[seat]["chef_confirmed"]=true
	for p in players:
		if not p["chef_confirmed"]:
			changed.emit()
			return true
	_begin_round(true)
	return true

func start_match(chef_id:String="human_female") -> bool:
	if phase!=PHASE_SELECTION or not select_chef(chef_id,0):
		return false
	return confirm_chef(0)

func alive_ids() -> Array:
	var ids:Array=[]
	for p in players:
		if p["alive"]: ids.append(int(p["seat"]))
	return ids

func _new_pair(a:int,b:int,mirror_a:bool,mirror_b:bool,index:int) -> Dictionary:
	var pair_id:int=round_number*10+index
	var guest_seed:int=int(_rng_match.randi())
	var cap_override:int=7 if test_late_guest_cap==7 and round_number>=5 else 0
	return {"pair_id":pair_id,"a":a,"b":b,"a_seat":a,"b_seat":b,
		"mirror_a":mirror_a,"mirror_b":mirror_b,
		"is_mirror":mirror_a or mirror_b,"guest_specs":Sim.make_guest_specs(round_number,guest_seed,cap_override),
		"sim_seed":int(_rng_match.randi())}

func _make_pairings() -> void:
	pairings=[]
	var order:Array=_shuffle_ids(alive_ids(),_rng_match)
	var i:int=0
	while i+1<order.size():
		pairings.append(_new_pair(int(order[i]),int(order[i+1]),false,false,pairings.size()))
		i+=2
	if i<order.size() and order.size()>=3:
		var odd:int=order[i]
		var mirrored:int=order[_rng_match.randi_range(0,i-1)]
		if _rng_match.randi_range(0,1)==0:
			pairings.append(_new_pair(odd,mirrored,false,true,pairings.size()))
		else:
			pairings.append(_new_pair(mirrored,odd,true,false,pairings.size()))

func _primary_pair(seat:int) -> Dictionary:
	for pair in pairings:
		if (int(pair["a"])==seat and not bool(pair["mirror_a"])) or (int(pair["b"])==seat and not bool(pair["mirror_b"])):
			return pair
	return {}

func human_pair() -> Dictionary:
	var pair:Dictionary=_primary_pair(0)
	if pair.is_empty() and not pairings.is_empty():
		pair=pairings[0] # eliminated player may spectate survivor pairing.
	return pair.duplicate(true)

func get_pairing_for(seat:int=0) -> Dictionary:
	return _primary_pair(seat).duplicate(true)

func guest_specs_for(seat:int=0) -> Array:
	var pair:Dictionary=_primary_pair(seat)
	var specs:Array=pair.get("guest_specs",[]).duplicate(true)
	# AI and prep callers see their own persistent lower-bank orientation.
	# Pair payload and simulator timeline always use physical/world direction.
	if int(pair.get("a",-1))==seat and not bool(pair.get("mirror_a",false)):
		for g:Dictionary in specs:
			g["direction"]="R" if str(g.get("direction","L"))=="L" else "L"
	return specs

func preparation_duration_seconds() -> float:
	return float(Catalogue.PREP_SECONDS+Catalogue.PREP_SECONDS_PER_DAY*maxi(0,day-1)+(Catalogue.EARLY_PREP_BONUS_SECONDS if round_number<=3 else 0))

func _begin_round(first:bool) -> void:
	phase=PHASE_PREP
	ready_seconds_left=0.0
	preparation_seconds_left=preparation_duration_seconds()
	_cpu_accumulator=0.0
	_last_clock=-1
	votes=0
	opponent_votes=0
	battle_results=[]
	_visual_pair_id=-1
	_visual_index=0
	for seat in alive_ids():
		_reset_round_economy(int(seat),first)
	# Eliminated seats remain in the public ranking, but must not replay their
	# old result on future meals. Alive seats retain previous-outcome economy
	# information; the current-meal settlement tag is authoritative for UI.
	for p in players:
		if not p["alive"]:
			p["last_damage"]=0
			p["last_outcome"]=""
			p["last_votes"]=0
			p["last_opponent_votes"]=0
	_fill_all_markets()
	for seat in alive_ids():
		_apply_round_start_effects(int(seat))
	_make_pairings()
	_begin_choice_if_needed(0)
	phase_changed.emit(phase)
	changed.emit()
	_flush_growth_events()

func _all_ready() -> bool:
	for p in players:
		if p["alive"] and not p["confirmed"]:
			return false
	return true

# Human interface: a request starts a countdown without applying any permanent
# opening effects. Cancel is therefore lossless. The lower-level confirm_ready
# remains the true irreversible lock used by timeout and CPU/model callers.
func request_ready()->bool:
	if not _can_prepare(0) or _has_pending_choice(0) or ready_seconds_left>0.0:return false
	ready_seconds_left=minf(Catalogue.READY_GRACE_SECONDS,preparation_seconds_left)
	if ready_seconds_left<=0.0:return confirm_ready(0)
	changed.emit()
	return true

func cancel_ready()->bool:
	if phase!=PHASE_PREP or ready_seconds_left<=0.0 or not _can_prepare(0):return false
	ready_seconds_left=0.0
	changed.emit()
	return true

func confirm_ready(seat:int=0) -> bool:
	if not _can_prepare(seat):
		return false
	if seat==0:ready_seconds_left=0.0
	_lock_economy(seat)
	changed.emit()
	if _all_ready():
		return start_service()
	return true

func cpu_step(seat:int) -> bool:
	if phase!=PHASE_PREP or seat<1 or not _can_prepare(seat):
		return false
	if AI.step(self,seat):
		return true
	confirm_ready(seat)
	return false

func run_cpu_preparations() -> void:
	for _action in range(26):
		if phase!=PHASE_PREP:
			break
		var pending:bool=false
		for seat in range(1,players.size()):
			if phase==PHASE_PREP and _can_prepare(seat):
				pending=true
				cpu_step(seat)
		if not pending:
			break
	# Hard cap on AI decisions, not human preparation or match length.
	for seat in range(1,players.size()):
		if phase==PHASE_PREP and _can_prepare(seat):
			confirm_ready(seat)

# Consumes only time used on the current human mandatory offer, allocating any
# excess to a subsequent offer or ordinary prep. This does not rely on UI
# modal flags, opening/closing menus, or repeatedly asking for an offer.
func _consume_choice_time(delta:float)->float:
	var remaining:float=delta
	while remaining>0.0 and _alive(0) and _has_pending_choice(0):
		_begin_choice_if_needed(0)
		var used:float=minf(remaining,choice_seconds_left)
		choice_seconds_left=maxf(0.0,choice_seconds_left-used)
		remaining=maxf(0.0,remaining-used)
		if choice_seconds_left>0.0:break
		var success:bool=false
		if not players[0]["recruit_offer"].is_empty():
			success=choose_recruit(_best_recruit_index(0),0)
		elif not players[0]["talent_offer"].is_empty():
			success=choose_talent(_best_talent_index(0),0)
		if not success:
			# Should be unreachable: offers already hold real reserved cards or
			# valid talents. Avoid an endlessly stalled prep on corrupted data.
			push_error("Mandatory choice timeout could not resolve")
			break
	if not _has_pending_choice(0):choice_seconds_left=0.0
	return remaining

func advance_lobby_time(delta:float) -> void:
	if delta<=0.0:
		return
	if phase==PHASE_SELECTION:
		selection_seconds_left=maxf(0.0,selection_seconds_left-delta)
		if selection_seconds_left<=0.0:
			confirm_chef(0)
	elif phase==PHASE_SERVICE:
		# Service continues while a talent obtained by a purchase is selected.
		_consume_choice_time(delta)
	elif phase==PHASE_PREP:
		var ordinary_delta:float=_consume_choice_time(delta)
		preparation_seconds_left=maxf(0.0,preparation_seconds_left-ordinary_delta)
		if ready_seconds_left>0.0:
			ready_seconds_left=maxf(0.0,ready_seconds_left-ordinary_delta)
			if ready_seconds_left<=0.0:confirm_ready(0)
		_cpu_accumulator+=delta
		while phase==PHASE_PREP and _cpu_accumulator>=0.5:
			_cpu_accumulator-=0.5
			for seat in range(1,players.size()):
				if phase==PHASE_PREP and _can_prepare(seat):
					cpu_step(seat)
		if phase==PHASE_PREP and preparation_seconds_left<=0.0:
			force_start_service()
	var current:int=ceili(countdown)
	if current!=_last_clock:
		_last_clock=current
		changed.emit()

func force_start_service() -> bool:
	if phase!=PHASE_PREP:
		return false
	run_cpu_preparations()
	if phase==PHASE_SERVICE:
		return true
	ready_seconds_left=0.0
	for seat in alive_ids():
		_lock_economy(int(seat))
	return start_service()

func start_service() -> bool:
	if phase!=PHASE_PREP or not _all_ready():
		return false
	for seat in alive_ids():
		_trim_hand_for_service(int(seat))
	var computed:Array=[]
	for pair in pairings:
		var a:Dictionary=players[pair["a"]]
		var b:Dictionary=players[pair["b"]]
		# Both regular and mirror battles run on independent deep snapshots.
		var world_a:Array=Board.world_slots_from_local(a["locked_slots"],0)
		var world_b:Array=Board.world_slots_from_local(b["locked_slots"],1)
		# Economy provenance is not a battle input. Strip both sides before
		# simulation so initial, promoted, restored and final cards never
		# carry private merge progress, even in observer payloads.
		for cards in [world_a,world_b]:
			for card:Dictionary in cards:_remove_private_card_growth(card)
		var simulator=Sim.new(int(pair["sim_seed"]))
		var result:Dictionary=simulator.simulate(world_a,world_b,pair["guest_specs"],
			{"talents_a":a["locked_talents"],"talents_b":b["locked_talents"],"chef_a":a["locked_chef_id"],"chef_b":b["locked_chef_id"],"round_number":round_number,"match_pair_id":pair["pair_id"]})
		if not bool(result.get("ok",false)):
			error_message=String(result.get("error","战斗模拟失败"))
			push_error(error_message)
			return false
		result["pair"]=pair.duplicate(true)
		result["pair_id"]=pair["pair_id"]
		result["a"]=pair["a"]
		result["b"]=pair["b"]
		result["mirror_a"]=pair["mirror_a"]
		result["mirror_b"]=pair["mirror_b"]
		result["initial_slots_a"]=_initial_visual_slots(world_a,0)
		result["initial_slots_b"]=_initial_visual_slots(world_b,1)
		computed.append(result)
	battle_results=computed
	phase=PHASE_SERVICE
	_init_visual()
	phase_changed.emit(phase)
	battle_ready.emit(human_battle_result())
	changed.emit()
	return true

func _result_for_pair(pair_id:int) -> Dictionary:
	for result in battle_results:
		if int(result["pair_id"])==pair_id:
			return result
	return {}

func human_battle_result() -> Dictionary:
	var pair:Dictionary=human_pair()
	if pair.is_empty(): return {}
	var result:Dictionary=_result_for_pair(int(pair["pair_id"])).duplicate(true)
	if not result.is_empty():
		result["human_side"]="A" if int(pair["a"])==0 and not bool(pair["mirror_a"]) else ("B" if int(pair["b"])==0 and not bool(pair["mirror_b"]) else "A")
	return result

func _initial_visual_slots(source:Array,side:int) -> Array:
	var board:Array=source.duplicate(true)
	for slot in range(board.size()):
		if not board[slot].is_empty():
			board[slot]["dish_key"]=side*SLOT_COUNT+slot
			board[slot]["origin_slot"]=slot
			board[slot]["slot"]=slot
			board[slot]["stock"]=Catalogue.dish_portions(int(board[slot].get("level",1)))
			board[slot]["initial_stock"]=board[slot]["stock"]
			board[slot]["attraction"]=Catalogue.dish_attraction(int(board[slot].get("tier",1)),int(board[slot].get("level",1)))
	return board

func _init_visual() -> void:
	var result:Dictionary=human_battle_result()
	_visual_pair_id=int(result.get("pair_id",-1))
	_visual_index=0
	visible_battle_slots_a=result.get("initial_slots_a",Board.empty_slots()).duplicate(true)
	visible_battle_slots_b=result.get("initial_slots_b",Board.empty_slots()).duplicate(true)
	votes=0
	opponent_votes=0

func apply_battle_tick(tick:int) -> bool:
	# Optional presentation bridge to score/stock-at-current-tick. Permanent
	# ownership is unaffected; settlement always uses authoritative simulation.
	if phase!=PHASE_SERVICE or _visual_pair_id<0:
		return false
	var result:Dictionary=_result_for_pair(_visual_pair_id)
	var events:Array=result.get("events",[])
	var pair:Dictionary=result.get("pair",{})
	var own_side:String="B" if int(pair.get("b",-1))==0 and not bool(pair.get("mirror_b",false)) else "A"
	var did_change:bool=false
	while _visual_index<events.size() and int(events[_visual_index]["tick"])<=tick:
		var event:Dictionary=events[_visual_index]
		_visual_index+=1
		var kind:String=String(event.get("type",""))
		if kind in ["consume","restore","sold_out","promote","passive","spice_shared"]:
			var side:String=String(event.get("side",""))
			var board:Array=visible_battle_slots_a if side=="A" else visible_battle_slots_b
			var slot_index:int=int(event.get("slot_index",event.get("slot",-1)))
			if Board.is_world_slot_allowed(slot_index,0 if side=="A" else 1):
				match kind:
					"consume":
						if not board[slot_index].is_empty():
							board[slot_index]["stock"]=int(event.get("stock_remaining",0))
					"sold_out":
						board[slot_index]={}
					"promote":
						var from_slot:int=int(event.get("from_slot",-1))
						if Board.is_world_slot_allowed(from_slot,0 if side=="A" else 1):
							# Same instance changes physical position; prep ownership remains immutable.
							board[slot_index]=event.get("card",board[from_slot]).duplicate(true)
							board[from_slot]={}
					"restore":
						board[slot_index]=event.get("card",{}).duplicate(true)
					"spice_shared":
						if not board[slot_index].is_empty():board[slot_index]["shared_equipment"]=event.get("shared_equipment","")
					"passive":
						if not board[slot_index].is_empty():
							board[slot_index]["battle_bonus"]=int(event.get("battle_bonus",0))
			if kind=="consume":
				votes=int(event.get("votes_a",0)) if own_side=="A" else int(event.get("votes_b",0))
				opponent_votes=int(event.get("votes_b",0)) if own_side=="A" else int(event.get("votes_a",0))
				if side==own_side:
					consumed.emit(Board.local_slot_from_world(slot_index,0 if side=="A" else 1),votes)
			did_change=true
	if did_change:
		changed.emit()
	return true

func _record_consumption_history(seat:int,result:Dictionary,side:String) -> void:
	var p:Dictionary=players[seat]
	var names:Array=[]
	var count:int=0
	for e in result.get("events",[]):
		if e.get("type","")!="consume" or e.get("side","")!=side: continue
		var id:String=String(e.get("card_id",""))
		if CARDS.has(id) and bool(CARDS[id].get("dessert",false)):
			count+=1
			if id not in names: names.append(id)
	p["last_sweet_sales"]=count
	p["last_sweet_names"]=names
	p["last_cuisine_sales"]=result.get("cuisine_sales_a" if side=="A" else "cuisine_sales_b",{}).duplicate()
	# Exclusive reward requires prior locked talent, not an upgrade during this battle.
	p["last_three_cuisine_exclusive"]="三味盛席" in p["locked_talents"]

func base_damage_for_round(which_round:int=-1)->int:
	return Catalogue.base_damage(round_number if which_round<0 else which_round,Catalogue.BASE_DAMAGE_STEP if damage_step_for_test<0 else damage_step_for_test)

func last_round_summary(seat:int=0)->Dictionary:
	return players[seat].get("last_round_summary",{}).duplicate(true) if _valid_seat(seat) else {}

func _record_round_summary(seat:int,result:Dictionary,side:String)->void:
	var p:Dictionary=players[seat]
	var own_sales:Dictionary={}
	var opponent_sales:Dictionary={}
	for e in result.get("events",[]):
		if e.get("type","")!="consume":continue
		var id:String=String(e.get("card_id",""))
		if not CARDS.has(id):continue
		var sales:Dictionary=own_sales if e.get("side","")==side else opponent_sales
		sales[id]=int(sales.get(id,0))+1
	var other_seat:int=int(result["b"] if side=="A" else result["a"])
	p["last_round_summary"]={"round":round_number,"opponent_seat":other_seat,"opponent_name":players[other_seat]["name"],"own_popularity":int(p["last_votes"]),"opponent_popularity":int(p["last_opponent_votes"]),"base_damage":base_damage_for_round(),"popularity_difference":maxi(0,int(p["last_opponent_votes"])-int(p["last_votes"])),"damage":int(p["last_damage"]),"own_sales":own_sales,"opponent_sales":opponent_sales}

func _apply_score(seat:int,own:int,other:int) -> void:
	var p:Dictionary=players[seat]
	p["last_settled_round"]=round_number
	p["last_votes"]=own
	p["last_opponent_votes"]=other
	p["last_damage"]=0
	if own>other:
		p["last_outcome"]="win"
	elif own==other:
		p["last_outcome"]="tie"
	else:
		p["last_outcome"]="loss"
		var damage:int=other-own+base_damage_for_round()
		p["last_damage"]=damage
		p["hp"]=int(p["hp"])-damage

func end_service() -> bool:
	if phase!=PHASE_SERVICE or battle_results.is_empty():
		return false
	var before_ids:Array=alive_ids()
	var before_hp:Dictionary={}
	for seat in before_ids:
		before_hp[seat]=players[seat]["hp"]
	for result in battle_results:
		if not result["mirror_a"]:
			_record_consumption_history(int(result["a"]),result,"A")
			_apply_score(int(result["a"]),int(result["votes_a"]),int(result["votes_b"]))
			_record_round_summary(int(result["a"]),result,"A")
		if not result["mirror_b"]:
			_record_consumption_history(int(result["b"]),result,"B")
			_apply_score(int(result["b"]),int(result["votes_b"]),int(result["votes_a"]))
			_record_round_summary(int(result["b"]),result,"B")
	for seat in before_ids:
		_clear_temporary(int(seat))
	var eliminated:Array=[]
	for seat in before_ids:
		if int(players[seat]["hp"])<=0:
			eliminated.append(seat)
	# Simultaneous elimination: lower actual post-damage HP ranks lower; then start
	# HP; then fair seeded tie draw, never iteration position.
	var tie_keys:Dictionary={}
	for seat in eliminated:
		tie_keys[seat]=_rng_match.randi()
	eliminated.sort_custom(func(a:int,b:int):
		if int(players[a]["hp"])!=int(players[b]["hp"]): return int(players[a]["hp"])<int(players[b]["hp"])
		if int(before_hp[a])!=int(before_hp[b]): return int(before_hp[a])<int(before_hp[b])
		return int(tie_keys[a])<int(tie_keys[b]))
	var place:int=before_ids.size()
	for seat in eliminated:
		players[seat]["alive"]=false
		players[seat]["rank"]=place
		place-=1
		_release_eliminated(int(seat))
	var survivors:Array=alive_ids()
	if survivors.size()==1:
		champion_seat=int(survivors[0])
		players[champion_seat]["rank"]=1
		phase=PHASE_FINISHED
		phase_changed.emit(phase)
		match_finished.emit(champion_seat)
	else:
		phase=PHASE_RESULT
		phase_changed.emit(phase)
	changed.emit()
	return true

func next_round() -> bool:
	if phase!=PHASE_RESULT:
		return false
	round_number+=1
	day=int((round_number-1)/3.0)+1
	meal_name=["早餐","午餐","晚餐"][(round_number-1)%3]
	_begin_round(false)
	return true

func _ranking_records() -> Array:
	var rows:Array=[]
	for p in players:
		rows.append({"seat":p["seat"],"id":p["seat"],"name":p["name"],"chef_id":p["chef_id"],"chef_name":p["chef_name"],"rank":p["rank"],"alive":p["alive"],"hp":maxi(0,int(p["hp"]))})
	rows.sort_custom(func(a:Dictionary,b:Dictionary):
		var a_rank:int=int(a["rank"]) if int(a["rank"])>0 else 0
		var b_rank:int=int(b["rank"]) if int(b["rank"])>0 else 0
		if a_rank!=b_rank: return a_rank<b_rank
		return int(a["hp"])>int(b["hp"]) if int(a["hp"])!=int(b["hp"]) else int(a["seat"])<int(b["seat"]))
	return rows

func _remove_private_card_growth(card:Dictionary)->void:
	for key:String in ["merge_progress","copies","nonpool_copies","paid_value","paid_receipts","awakening_return_round","awakening_return_pending","has_entered"]:
		card.erase(key)

func get_player_public(player_id:int,viewer_id:int=0) -> Dictionary:
	if not _valid_seat(player_id):
		return {}
	var p:Dictionary=players[player_id].duplicate(true)
	p["hp"]=maxi(0,int(p["hp"]))
	# A viewer gets public stats and a hand count, never another seat's private cards.
	p["hand_count"]=p["hand"].size()
	p.erase("locked_slots")
	p.erase("locked_talents")
	p.erase("locked_chef_id")
	p["upgrade_cost"]=get_upgrade_cost(player_id)
	if player_id!=viewer_id:
		for card:Dictionary in p["slots"]:_remove_private_card_growth(card)
	p.erase("cpu_actions")
	p.erase("cpu_positioned")
	p.erase("effects_triggered")
	if player_id!=viewer_id and (phase==PHASE_PREP or phase==PHASE_SELECTION):
		var ordered:Array=[]
		for card in p["slots"]:
			if not card.is_empty():
				var safe_card:Dictionary=card.duplicate(true)
				for k in ["slot","slot_index","position","board_index","cell","x","y","world_position","screen_position","dish_key","origin_slot"]:
					safe_card.erase(k)
				ordered.append(safe_card)
		ordered.sort_custom(func(a:Dictionary,b:Dictionary):
			return String(a["id"])<String(b["id"]) if a["id"]!=b["id"] else int(a["uid"])<int(b["uid"]))
		p.erase("slots")
		p["board"]=ordered
		p["positions_hidden"]=true
	else:
		p["board"]=p["slots"].duplicate(true)
		p["positions_hidden"]=false
	if player_id!=viewer_id:
		# Explicit whitelist: unseen hands, market offers, pending choices,
		# reservations and card-effect bookkeeping are always private.
		var visible_fields:Array[String]=["seat","id","player_id","name","is_cpu","chef_id","chef_name","chef_confirmed","hp","gold","xp","chef_level","xp_to_next","upgrade_cost","placement_limit","tier_probabilities","free_refreshes","hand_count","talents","alive","rank","confirmed","board","positions_hidden","last_votes","last_opponent_votes","last_outcome","last_damage","last_settled_round"]
		var public:Dictionary={}
		for key:String in visible_fields:
			if p.has(key):public[key]=p[key]
		return public
	return p

func public_player(seat:int,viewer_id:int=0) -> Dictionary:
	return get_player_public(seat,viewer_id)

func opponent_board_for_viewer(viewer_id:int=0) -> Array:
	var pair:Dictionary=_primary_pair(viewer_id)
	if pair.is_empty():
		pair=human_pair()
	if pair.is_empty():
		return []
	var opponent:int=int(pair["b"]) if int(pair["a"])==viewer_id else int(pair["a"])
	var public:Dictionary=get_player_public(opponent,viewer_id)
	return public.get("board",[])


