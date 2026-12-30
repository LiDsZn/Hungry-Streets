extends RefCounted
## Read-only presentation adapter for MatchState. No economy/battle/ranking logic.
var _match

func _init(match_state) -> void:
	_match=match_state

func _valid_seat(seat:int) -> bool:
	return _match!=null and seat>=0 and seat<_match.players.size()

func public_player(seat:int,viewer:int=0) -> Dictionary:
	return _match.get_player_public(seat,viewer) if _valid_seat(seat) and _valid_seat(viewer) else {}

func public_players(viewer:int=0) -> Array:
	var result:Array=[]
	if _match==null or not _valid_seat(viewer):
		return result
	for seat in range(_match.players.size()):
		# Always go through the public accessor; never bypass hidden board policy.
		result.append(public_player(seat,viewer))
	return result

func public_dish_pool() -> Array:
	return _match.public_dish_pool() if _match!=null else []

func public_dish_stock(id:String)->Dictionary:
	return _match.public_dish_stock(id) if _match!=null else {}

func pair_for_seat(seat:int=0) -> Dictionary:
	if not _valid_seat(seat):
		return {}
	var pair:Dictionary=_match.get_pairing_for(seat)
	if pair.is_empty():
		# The model's primary pair excludes the extra mirror appearance. A player
		# eliminated in an earlier round may observe the first actual matchup.
		for candidate in _match.pairings:
			if not bool(candidate.get("mirror_a",false)) and not bool(candidate.get("mirror_b",false)):
				pair=candidate.duplicate(true)
				break
	if not pair.is_empty():
		# Random seed is internal; the public, already-generated guest schedule is sufficient.
		pair.erase("sim_seed")
	return pair

func own_side_for_result(result:Dictionary,seat:int=0) -> String:
	var pair:Dictionary=result.get("pair",result)
	if int(pair.get("a",-1))==seat and not bool(pair.get("mirror_a",false)):
		return "A"
	if int(pair.get("b",-1))==seat and not bool(pair.get("mirror_b",false)):
		return "B"
	return "A"

func battle_result_for_seat(seat:int=0) -> Dictionary:
	var pair:Dictionary=pair_for_seat(seat)
	if pair.is_empty():
		return {}
	var pair_id:int=int(pair.get("pair_id",-1))
	for original in _match.battle_results:
		if int(original.get("pair_id",-2))!=pair_id:
			continue
		var result:Dictionary=original.duplicate(true)
		result["pair"]=pair
		result["viewer_seat"]=seat
		result["own_side"]=own_side_for_result(result,seat)
		result["human_side"]=result["own_side"] # Presenter compatibility for orientation.
		result["spectating"]=not ((int(pair.get("a",-1))==seat and not bool(pair.get("mirror_a",false))) or (int(pair.get("b",-1))==seat and not bool(pair.get("mirror_b",false))))
		return result
	return {}

func round_duration_ticks() -> int:
	if _match==null:
		return 0
	var result:int=0
	for battle in _match.battle_results:
		if bool(battle.get("ok",false)):
			result=maxi(result,int(battle.get("duration_ticks",0)))
	return result

func public_board_for_prep(seat:int,viewer:int=0) -> Array:
	var result:Array=[]
	if not _valid_seat(seat) or not _valid_seat(viewer):
		return result
	var player:Dictionary=public_player(seat,viewer)
	# Own board UI uses MatchState.own_board_slots directly; this compact view is
	# intentionally non-positional for every seat, even when called outside prep.
	for source in player.get("board",[]):
		if source.is_empty():
			continue
		var card:Dictionary=source.duplicate(true)
		for key in ["slot","slot_index","position","board_index","cell","x","y","world_position","screen_position","dish_key","origin_slot"]:
			card.erase(key)
		result.append(card)
	result.sort_custom(func(a:Dictionary,b:Dictionary):
		var left:String=String(a.get("id",""))
		var right:String=String(b.get("id",""))
		return left<right if left!=right else int(a.get("uid",0))<int(b.get("uid",0)))
	return result

