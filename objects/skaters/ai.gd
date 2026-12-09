extends Ghost
var skater: Skater
var puck: Puck
var power: float = 0
var charge: float = 0.03
var shotDir: Vector2
var dx: float
var dy: float
var is_charging: bool = false
var target_power: float = 0.0
var shot_aim_dir: Vector2 = Vector2.ZERO

static var team_strategies: Dictionary = {}
static var next_strategy_switch: Dictionary = {}

var current_random_spot: Vector2 = Vector2.ZERO
var going_for_puck: bool = false
var going_for_puck_timer: float = 0.0
var anger: float = 0.0
var max_anger: float = 100.0
var is_angry: bool = false
var last_health: float = 0.0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass

func _physics_process(_delta: float) -> void:
	if not skater:
		return
	global_position = global_position.lerp(skater.global_position, 0.1)

func _get_best_target_puck(cur_skater: Skater) -> Puck:
	if cur_skater.puck != null and is_instance_valid(cur_skater.puck):
		return cur_skater.puck
	var pucks = cur_skater.get_tree().get_nodes_in_group("pucks")
	var best_unowned: Puck = null
	var best_unowned_dist: float = INF
	var best_any: Puck = null
	var best_any_dist: float = INF
	for node in pucks:
		if not (node is Puck) or not node.visible:
			continue
		var d: float = cur_skater.global_position.distance_squared_to(node.global_position)
		if d < best_any_dist:
			best_any_dist = d
			best_any = node
		var teammate_has_it: bool = (node.posessor != null and node.posessor is Skater and node.posessor.home_team == cur_skater.home_team)
		if not teammate_has_it and d < best_unowned_dist:
			best_unowned_dist = d
			best_unowned = node
	return best_unowned if best_unowned != null else best_any

func is_delegated_chaser(all_skaters: Array = []) -> bool:
	if not puck:
		return false
	var nodes: Array = all_skaters if not all_skaters.is_empty() else skater.get_tree().get_nodes_in_group("skaters")
	var active_count: int = 0
	for node in nodes:
		if node is Skater and node.home_team == skater.home_team and not node.is_out_of_play():
			active_count += 1
	var allow_all_indices: bool = active_count <= 3 or (Globals.manager != null and (Globals.manager.is_overtime_3v3() or Globals.manager.get_skaters_per_team() <= 3))
	var closest_teammate: Skater = null
	var min_distance: float = INF
	var puck_pos: Vector2 = puck.global_position
	for node in nodes:
		if not (node is Skater) or node.home_team != skater.home_team or node.is_out_of_play():
			continue
		if node.puck != null and node.puck != puck:
			continue
		var idx: int = node.get_index()
		if allow_all_indices or idx == 1 or idx == 2 or idx == 3:
			var distance: float = node.global_position.distance_squared_to(puck_pos)
			if distance < min_distance:
				min_distance = distance
				closest_teammate = node
	return closest_teammate == skater

func get_most_forward_teammate(all_skaters: Array = []) -> Node2D:
	var nodes: Array = all_skaters if not all_skaters.is_empty() else skater.get_tree().get_nodes_in_group("skaters")
	var forward_teammate = null
	var max_forward: float = -INF
	var forward_dir: float = 1.0 if skater.home_team else -1.0
	for node in nodes:
		if node is Skater and node.home_team == skater.home_team and node != skater and not node.is_out_of_play():
			var forward_pos: float = node.global_position.x * forward_dir
			if forward_pos > max_forward:
				max_forward = forward_pos
				forward_teammate = node
	return forward_teammate

func get_opponent_skater_to_ram(all_skaters: Array = []) -> Skater:
	var nodes: Array = all_skaters if not all_skaters.is_empty() else skater.get_tree().get_nodes_in_group("skaters")
	var opp_count: int = 0
	for node in nodes:
		if node is Skater and node.home_team != skater.home_team and not node.is_out_of_play():
			opp_count += 1
	if opp_count <= 0:
		return null
	var target_idx: int = skater.get_index() % opp_count
	var cur_idx: int = 0
	for node in nodes:
		if node is Skater and node.home_team != skater.home_team and not node.is_out_of_play():
			if cur_idx == target_idx:
				return node
			cur_idx += 1
	return null

func _calc_avoidance(cur_pos: Vector2, dir: Vector2, obs_pos: Vector2, obs_radius: float) -> Vector2:
	var diff: Vector2 = obs_pos - cur_pos
	var dist_sq: float = diff.length_squared()
	if dist_sq >= obs_radius * obs_radius or dist_sq <= 0.0:
		return Vector2.ZERO
	var d: float = sqrt(dist_sq)
	var to_obs: Vector2 = diff / d
	if dir.dot(to_obs) <= 0.3:
		return Vector2.ZERO
	var repulse: Vector2 = -to_obs
	var tangent := Vector2(-to_obs.y, to_obs.x)
	if dir.dot(tangent) < 0.0:
		tangent = -tangent
	var weight: float = 1.0 - (d / obs_radius)
	return (repulse * 0.5 + tangent * 1.5) * weight

func get_opponent_to_ram() -> Vector2:
	var opponent = get_opponent_skater_to_ram()
	if opponent:
		return opponent.global_position

	# Fallback if no matching opponent is found
	var defend_x = 301.0 if skater.home_team else 1710.0
	return Vector2(defend_x, 509)

func get_preferred_spot(attack: bool, index: int, attack_x: float, defend_x: float, forward_dir: float) -> Vector2:
	var base_x = attack_x if attack else defend_x
	var dir = -forward_dir if attack else forward_dir
	match index:
		0:
			return Vector2(base_x + dir * 200, 509)
		1:
			return Vector2(base_x + dir * 300, 509 - 150)
		2:
			return Vector2(base_x + dir * 300, 509 + 150)
		3:
			return Vector2(base_x + dir * 400, 509 - 250)
		4:
			return Vector2(base_x + dir * 400, 509 + 250)
		_:
			return Vector2(base_x + dir * 200, 509)

func handle(_delta: float, curSkater) -> void:
	self.skater = curSkater

	# Dedicated Shootout AI: skate in on the goalie and rip a corner shot
	if Globals.manager != null and Globals.manager.anim_manager != null \
			and Globals.manager.anim_manager.current_phase == AnimationManager.Phase.SHOOTOUT_ACTIVE:
		if curSkater != Globals.manager.shootout_shooter:
			skater.impulse(0.0, 0.0)
			return
		var so_attack_x: float = 1710.0 if skater.home_team else 301.0
		puck = _get_best_target_puck(curSkater)
		var so_has_puck: bool = (puck != null and puck.posessor == curSkater)
		if so_has_puck:
			if is_charging:
				power += charge * 1.4
				curSkater.charging = true
				if power >= target_power:
					curSkater.shoot(shot_aim_dir, power, 0.35)
					power = 0.0
					is_charging = false
					curSkater.charging = false
			elif abs(curSkater.global_position.x - so_attack_x) < 340.0:
				var target_y: float = 472.0 if randf() < 0.5 else 546.0
				var opp_goalie: Goalie = Globals.manager.get_team_goalie(not curSkater.home_team)
				if opp_goalie != null:
					target_y = 468.0 if opp_goalie.global_position.y > 509.0 else 550.0
				shot_aim_dir = Vector2(so_attack_x - curSkater.global_position.x, target_y - curSkater.global_position.y).normalized()
				target_power = randf_range(0.7, 0.95)
				is_charging = true
				power = 0.0
			else:
				var deke_y: float = 509.0 + sin(float(Globals.ticks) * 0.08) * 90.0
				var dir_in: Vector2 = (Vector2(so_attack_x, deke_y) - curSkater.global_position).normalized()
				skater.impulse(dir_in.x, dir_in.y)
		else:
			is_charging = false
			curSkater.charging = false
			skater.impulse(0.0, 0.0)
		return

	if not team_strategies.has(skater.home_team):
		team_strategies[skater.home_team] = 4
		next_strategy_switch[skater.home_team] = Globals.ticks + randi_range(600, 1200)

	if Globals.ticks >= next_strategy_switch[skater.home_team]:
		team_strategies[skater.home_team] = randi_range(1, 4)
		next_strategy_switch[skater.home_team] = Globals.ticks + randi_range(600, 1200)

	var difficulty = Globals.home_ai_difficulty if skater.home_team else Globals.away_ai_difficulty
	var current_strategy = team_strategies[skater.home_team]

	if difficulty == 1:
		current_strategy = 2
	elif difficulty == 2:
		current_strategy = 5

	if last_health == 0.0:
		last_health = curSkater.health

	if curSkater.health < last_health:
		var anger_mult = 10.0 if difficulty >= 1 else 3.0
		anger += (last_health - curSkater.health) * anger_mult
	last_health = curSkater.health

	anger = max(0.0, anger - _delta * 10.0)

	if anger >= max_anger:
		is_angry = true
	if anger <= 0.0:
		is_angry = false

	var forward_dir = 1.0 if skater.home_team else -1.0
	var defend_x = 301.0 if skater.home_team else 1710.0
	var attack_x = 1710.0 if skater.home_team else 301.0

	puck = _get_best_target_puck(curSkater)
	var has_puck = (puck != null and puck.posessor == curSkater)

	var target_pos = curSkater.global_position
	var index = curSkater.get_index()

	var team_has_puck = false
	var other_team_has_puck = false
	if puck and puck.posessor and puck.posessor is Skater:
		if puck.posessor.home_team == curSkater.home_team:
			team_has_puck = true
		else:
			other_team_has_puck = true

	var all_skaters: Array = curSkater.get_tree().get_nodes_in_group("skaters")
	var cur_pos: Vector2 = curSkater.global_position
	var angry_target: Skater = null
	if is_angry:
		var min_dist: float = INF
		for s in all_skaters:
			if s is Skater and s.home_team != curSkater.home_team and not s.is_out_of_play():
				var d: float = cur_pos.distance_squared_to(s.global_position)
				if d < min_dist:
					min_dist = d
					angry_target = s

	if angry_target:
		target_pos = angry_target.global_position
		if cur_pos.distance_squared_to(target_pos) < 3600.0:
			if curSkater.spring.node_b.is_empty() and randf() < 0.3:
				curSkater.do_grab(true)
			else:
				curSkater.do_check()
			anger = 0.0
			is_angry = false
	elif has_puck:
		var target_distance = 500 if difficulty >= 1 else 300
		if difficulty == 2:
			target_distance = 650 # Take shots from fairly far away

		if is_charging:
			power += charge
			curSkater.charging = true
			if power >= target_power:
				var inaccuracy = 0.0 if difficulty >= 1 else 1.0
				curSkater.shoot(shot_aim_dir, power, inaccuracy)
				power = 0
				is_charging = false
				curSkater.charging = false
		elif abs(cur_pos.x - attack_x) < target_distance:
			var teammate: Node2D = get_most_forward_teammate(all_skaters)
			var has_teammate: bool = teammate != null
			var allow_shoot: bool = (not has_teammate) or (index != 0) or (Globals.manager != null and Globals.manager.get_skaters_per_team() <= 3)
			if allow_shoot and (not has_teammate or randf() > 0.05):
				var target_y = 509.0
				var target_goalie: Goalie = Globals.manager.get_team_goalie(not curSkater.home_team) if Globals.manager != null else null

				if target_goalie:
					var top_post = 458.0
					var bottom_post = 560.0
					var goalie_y = target_goalie.global_position.y
					var top_gap = goalie_y - top_post
					var bottom_gap = bottom_post - goalie_y

					if top_gap > bottom_gap:
						target_y = top_post + (top_gap / 4.0)
					else:
						target_y = bottom_post - (bottom_gap / 4.0)

				shot_aim_dir = Vector2(attack_x - cur_pos.x, target_y - cur_pos.y).normalized()
				target_power = 1.0
				is_charging = true
				power = 0.0
			else:
				if teammate:
					shot_aim_dir = (teammate.global_position - cur_pos).normalized()
					target_power = 0.4
					is_charging = true
					power = 0.0
				else:
					shot_aim_dir = Vector2(forward_dir, 0)
					target_power = 1.0
					is_charging = true
					power = 0.0
		elif difficulty == 2 and randf() < 0.05: # pass frequently while moving up the rink
			var teammate = get_most_forward_teammate(all_skaters)
			if teammate and teammate.global_position.x * forward_dir > cur_pos.x * forward_dir:
				shot_aim_dir = (teammate.global_position - cur_pos).normalized()
				target_power = 0.6
				is_charging = true
				power = 0.0
			else:
				target_pos = Vector2(attack_x, cur_pos.y)
		else:
			target_pos = Vector2(attack_x, cur_pos.y)
	else:
		if is_charging:
			is_charging = false
			power = 0.0
			curSkater.charging = false

		match current_strategy:
			1:
				if is_delegated_chaser(all_skaters):
					target_pos = puck.global_position if puck else cur_pos
				else:
					if current_random_spot == Vector2.ZERO or cur_pos.distance_squared_to(current_random_spot) < 2500.0:
						current_random_spot = Vector2(
							randf_range(min(attack_x, defend_x), max(attack_x, defend_x)),
							randf_range(100, 900)
						)
					target_pos = current_random_spot
			2:
				if is_delegated_chaser(all_skaters):
					target_pos = puck.global_position if puck else cur_pos
					if difficulty >= 1 and other_team_has_puck and cur_pos.distance_squared_to(target_pos) < 3600.0:
						if randf() < 0.005 * difficulty:
							if curSkater.spring.node_b.is_empty() and randf() < 0.3:
								curSkater.do_grab(true)
							else:
								curSkater.do_check()
				else:
					var opponent = get_opponent_skater_to_ram(all_skaters)
					if opponent:
						target_pos = opponent.global_position
						if difficulty >= 1 and cur_pos.distance_squared_to(target_pos) < 3600.0:
							if randf() < 0.005 * difficulty:
								if curSkater.spring.node_b.is_empty() and randf() < 0.3:
									curSkater.do_grab(true)
								else:
									curSkater.do_check()
					else:
						target_pos = Vector2(defend_x, 509)
			3:
				going_for_puck_timer -= _delta
				if going_for_puck_timer <= 0:
					going_for_puck_timer = randf_range(0.5, 2.0)
					going_for_puck = randf() < 0.3
				if going_for_puck and puck:
					target_pos = puck.global_position
				else:
					target_pos = cur_pos # Stand still
			5: # Extra Hard strategy
				if is_delegated_chaser(all_skaters):
					target_pos = puck.global_position if puck else cur_pos
					# always chase the puck. They should try bumping the skater with the puck to take it.
					# They should try to take the puck back in the other half of the rink, playing aggressively.
					if cur_pos.distance_squared_to(target_pos) < 6400.0:
						if randf() < 0.01 * difficulty:
							if curSkater.spring.node_b.is_empty() and randf() < 0.3:
								curSkater.do_grab(true)
							else:
								curSkater.do_check()
				else:
					if team_has_puck:
						# One skater should get to a spot of a likely rebound too, and shoot if they get the puck etc.
						if index == 1:
							# Go to rebound spot
							target_pos = Vector2(attack_x - forward_dir * 150, 509 + randf_range(-100, 100))
						else:
							target_pos = get_preferred_spot(team_has_puck, index, attack_x, defend_x, forward_dir)
					else:
						# play aggressively in the other half of the rink
						var opponent = get_opponent_skater_to_ram(all_skaters)
						if opponent and (opponent.global_position.x - 1005.5) * forward_dir > 0: # If in opponent's half
							target_pos = opponent.global_position
							if cur_pos.distance_squared_to(target_pos) < 6400.0:
								if randf() < 0.005 * difficulty:
									if curSkater.spring.node_b.is_empty() and randf() < 0.3:
										curSkater.do_grab(true)
									else:
										curSkater.do_check()
						else:
							target_pos = get_preferred_spot(team_has_puck, index, attack_x, defend_x, forward_dir)
			_:
				if not team_has_puck and is_delegated_chaser(all_skaters) and not other_team_has_puck:
					target_pos = puck.global_position if puck else cur_pos
				else:
					target_pos = get_preferred_spot(team_has_puck, index, attack_x, defend_x, forward_dir)

	if not curSkater.spring.node_b.is_empty() and randf() < 0.02:
		curSkater.release_grab()

	var to_target: Vector2 = target_pos - cur_pos
	var dist_sq: float = to_target.length_squared()
	if dist_sq > 100.0:
		var dir: Vector2 = to_target / sqrt(dist_sq)

		if difficulty >= 1:
			var avoidance := Vector2.ZERO
			avoidance += _calc_avoidance(cur_pos, dir, Vector2(301.0, 509.0), 120.0)
			avoidance += _calc_avoidance(cur_pos, dir, Vector2(1710.0, 509.0), 120.0)

			for s in all_skaters:
				if s != curSkater and s.is_inside_tree() and not (s is Skater and s.is_out_of_play()):
					var s_pos: Vector2 = s.global_position
					if target_pos.distance_squared_to(s_pos) > 1600.0:
						avoidance += _calc_avoidance(cur_pos, dir, s_pos, 80.0)

			if Globals.manager != null:
				for g in Globals.manager.goalies:
					if is_instance_valid(g) and g.is_inside_tree():
						var g_pos: Vector2 = g.global_position
						if target_pos.distance_squared_to(g_pos) > 1600.0:
							avoidance += _calc_avoidance(cur_pos, dir, g_pos, 80.0)

			if avoidance != Vector2.ZERO:
				dir = (dir + avoidance).normalized()

		dx = dir.x
		dy = dir.y
	else:
		dx = 0
		dy = 0

	skater.impulse(dx, dy)
