class_name Goalie
extends RigidBody2D
var counter = 0
const OFFSET: int = 32
@export var ghost: Ghost
@export var home_team: bool
@export var stats: Stats.ClassTypes
@export var jersey_number: int = 0
@export var skater_name: String = ""
@export var max_y: float = 650
@export var min_y: float = 400
var statbook: Stats.StatBlock
var rammed: bool = false
var charging: bool = false
var knocked_over: int = 0
var home_x: float
var anim_state: String = ""
var needs_reset: bool = false
var pulled: bool = false
var extra_attacker: Skater = null
var prev_position: Vector2 = Vector2.ZERO

var bump_timer: float = 0.0
var block_timer: float = 0.0
var butterfly_timer: float = 0.0
var ai_butterfly_cooldown: float = 0.0
var base_linear_damp: float = 7.0

const BUTTERFLY_DURATION: float = 0.55
const BUTTERFLY_SLIDE_SPEED: float = 320.0
const BUTTERFLY_SLIDE_DAMP: float = 2.2
const BUTTERFLY_SLIDE_EST_DIST: float = 105.0

var original_x: float
var bump_offset: Vector2 = Vector2.ZERO
@onready var sprite: Sprite2D = $Sprite

func _reset_butterfly() -> void:
	butterfly_timer = 0.0
	ai_butterfly_cooldown = 0.0
	linear_damp = base_linear_damp

func home() -> void:
	needs_reset = true
	_reset_butterfly()

func get_team_index() -> int:
	return Globals.home_team_index if home_team else Globals.away_team_index

func pull() -> void:
	if pulled: return
	pulled = true

	# Create an extra skater
	var skater_scene = load("res://objects/skaters/skater.tscn")
	extra_attacker = skater_scene.instantiate()
	extra_attacker.home_team = home_team
	extra_attacker.global_position = global_position
	extra_attacker.stats = stats
	# Add the extra attacker to the correct team node
	var manager = get_parent()
	if home_team:
		var team1 = manager.get_node_or_null("Team1")
		if team1:
			team1.call_deferred("add_child", extra_attacker)
	else:
		var team2 = manager.get_node_or_null("Team2")
		if team2:
			team2.call_deferred("add_child", extra_attacker)

	# Transfer control if human player is controlling the goalie
	if ghost:
		var temp_ghost = ghost
		ghost.skater = null
		ghost = null
		temp_ghost.skater = extra_attacker
		extra_attacker.ghost = temp_ghost

	# Disable goalie visually and physically
	_reset_butterfly()
	visible = false
	set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
	set_deferred("freeze", true)

func return_to_net() -> void:
	if not pulled: return
	pulled = false

	# Enable goalie visually and physically
	_reset_butterfly()
	visible = true
	set_deferred("process_mode", Node.PROCESS_MODE_INHERIT)
	set_deferred("freeze", false)
	needs_reset = true

	if extra_attacker:
		# If human is controlling the extra attacker, return control to goalie
		if extra_attacker.ghost:
			var temp_ghost = extra_attacker.ghost
			extra_attacker.ghost.skater = null
			extra_attacker.ghost = null
			temp_ghost.skater = self
			ghost = temp_ghost
		extra_attacker.remove_from_group("skaters")
		extra_attacker.queue_free()
		extra_attacker = null

func _ready() -> void:
	add_to_group("goalies")
	base_linear_damp = linear_damp
	home_x = global_position.x
	prev_position = global_position
	var team_index: int = Globals.home_team_index if home_team else Globals.away_team_index
	if home_team:
		sprite.texture = Globals.home_goalie_textures["Stand"]
		sprite.material = Globals.home_shader_material.duplicate()
	else:
		sprite.texture = Globals.away_goalie_textures["Stand"]
		sprite.material = Globals.away_shader_material.duplicate()
	sprite.flip_h = home_team
	var profile: Dictionary = Globals.get_goalie_profile(team_index)
	jersey_number = Globals.apply_player_profile(sprite.material, profile)
	skater_name = str(profile.get("name", "Goalie #%d" % jersey_number))
	if Stats.TEAMS[team_index].name == "Giants":
		sprite.scale *= 1.8
		$CollisionShape2D.scale *= 1.8

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		return
	var anim_name: String = "Stand"
	var region_x: float = 0.0
	if butterfly_timer > 0.0:
		anim_name = "Block Puck"
		sprite.position = Vector2.ZERO
		if block_timer > 0.0:
			block_timer = maxf(0.0, block_timer - delta)
		if bump_timer > 0.0:
			bump_timer = maxf(0.0, bump_timer - delta)
	elif block_timer > 0:
		block_timer -= delta
		anim_name = "Block Puck"
		sprite.position = Vector2.ZERO
	elif bump_timer > 0:
		bump_timer -= delta
		anim_name = "Bump Player"

		# Bonus: Lerping sprite position based on bump_offset and bump_timer
		var t = bump_timer / 0.5 # assuming bump lasts 0.5 sec max
		if t > 0.5:
			# Moving towards offset
			var p = (1.0 - t) * 2.0
			sprite.position = bump_offset * p
		else:
			# Moving back to zero
			var p = t * 2.0
			sprite.position = bump_offset * p
	elif (global_position - prev_position).length_squared() > 1.0:
		anim_name = "Skate"
		sprite.position = Vector2.ZERO
		region_x = float((int(Globals.ticks / 14.0) % 6) * 192)
	else:
		sprite.position = Vector2.ZERO

	if sprite.region_rect.position.x != region_x:
		sprite.region_rect.position.x = region_x

	var goalie_tex_dict: Dictionary = Globals.home_goalie_textures if home_team else Globals.away_goalie_textures
	if goalie_tex_dict.has(anim_name):
		var target_tex: Texture2D = goalie_tex_dict[anim_name]
		if sprite.texture != target_tex:
			sprite.texture = target_tex
	prev_position = global_position
func _physics_process(delta: float) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		return
	if butterfly_timer > 0.0:
		butterfly_timer = maxf(0.0, butterfly_timer - delta)
		if butterfly_timer <= 0.0:
			linear_damp = base_linear_damp
	elif ai_butterfly_cooldown > 0.0:
		ai_butterfly_cooldown = maxf(0.0, ai_butterfly_cooldown - delta)
	if ghost:
		ghost.handle(delta, self)
	elif butterfly_timer <= 0.0:
		var puck_node: Puck = null
		var best_score: float = INF
		var net_dir_x: float = -1.0 if home_team else 1.0
		for p in get_tree().get_nodes_in_group("pucks"):
			if not (p is Puck) or not p.visible:
				continue
			var d: float = global_position.distance_to(p.global_position)
			var approaching: float = maxf(0.0, p.linear_velocity.x * net_dir_x)
			var score: float = d - approaching * 0.22
			if score < best_score:
				best_score = score
				puck_node = p
		if puck_node:
			var target_y: float = clampf(puck_node.global_position.y + OFFSET, min_y, max_y)
			var difficulty: int = Globals.home_ai_difficulty if home_team else Globals.away_ai_difficulty
			var target_x: float = home_x
			var target_shooter: Skater = null
			if puck_node.posessor and puck_node.posessor is Skater and puck_node.posessor.home_team != home_team:
				target_shooter = puck_node.posessor

			if difficulty == 2 and target_shooter:
				# come out of the net to try to bump skaters away / block more angles
				var dist_to_shooter = global_position.distance_to(target_shooter.global_position)
				if dist_to_shooter < 300:
					target_x = home_x + (target_shooter.global_position.x - home_x) * 0.5
					if dist_to_shooter < 100 and randf() < 0.05:
						# sometimes come out to bump
						target_x = target_shooter.global_position.x
						target_y = target_shooter.global_position.y

			if difficulty >= 1 and puck_node.posessor and puck_node.posessor.charging:
				var shooter = puck_node.posessor
				var aim_dir = Vector2.ZERO
				if shooter.ghost and "shotDir" in shooter.ghost:
					aim_dir = shooter.ghost.shotDir.normalized()
				elif shooter.ai and "shot_aim_dir" in shooter.ai:
					aim_dir = shooter.ai.shot_aim_dir.normalized()
				if aim_dir.length_squared() > 0 and aim_dir.x != 0:
					var dist_x = home_x - shooter.global_position.x
					if (dist_x > 0 and aim_dir.x > 0) or (dist_x < 0 and aim_dir.x < 0):
						var t = dist_x / aim_dir.x
						target_y = clampf(shooter.global_position.y + aim_dir.y * t + OFFSET, min_y, max_y)
			elif difficulty == 2 and target_shooter and target_shooter.linear_velocity.length() > 10:
				# anticipate where the shot will be shot at
				var predict_time = 0.5
				var predicted_pos = target_shooter.global_position + target_shooter.linear_velocity * predict_time
				target_y = clampf(predicted_pos.y + OFFSET, min_y, max_y)

			if _try_ai_butterfly(delta, puck_node, target_shooter, target_x, target_y, difficulty, net_dir_x):
				return

			var diffx = clamp(global_position.x - target_x, -16, 16)
			if abs(diffx) > 4:
				apply_impulse(Vector2.LEFT * diffx)

			var diffy = global_position.y - target_y
			if abs(diffy) > 4:
				apply_impulse(Vector2.UP * diffy)
	#counter += 1

func _is_live_play_for_ai() -> bool:
	if Globals.manager == null or Globals.manager.is_practice or Globals.manager.anim_manager == null:
		return true
	var phase: int = Globals.manager.anim_manager.current_phase
	return phase == AnimationManager.Phase.PLAYING or phase == AnimationManager.Phase.SHOOTOUT_ACTIVE

func _start_ai_butterfly(dy: float, slide_target_x: float, difficulty: int) -> bool:
	var dir_y: float = signf(dy)
	if dir_y == 0.0:
		return false
	var slide_vec := Vector2(0.0, dir_y)
	var safe_target_x: float = maxf(home_x, slide_target_x) if home_team else minf(home_x, slide_target_x)
	var x_err: float = safe_target_x - global_position.x
	if absf(x_err) > 12.0:
		var max_x: float = absf(dy) * 0.35
		slide_vec = Vector2(clampf(x_err, -max_x, max_x), dy).normalized()

	var end_y: float = global_position.y + slide_vec.y * BUTTERFLY_SLIDE_EST_DIST
	if end_y < min_y - 15.0 or end_y > max_y + 15.0:
		return false

	do_butterfly(slide_vec, true)
	ai_butterfly_cooldown = 1.05 if difficulty <= 0 else (0.70 if difficulty == 1 else 0.45)
	return true

func _try_ai_butterfly(
	delta: float,
	puck_node: Puck,
	target_shooter: Skater,
	target_x: float,
	target_y: float,
	difficulty: int,
	net_dir_x: float
) -> bool:
	if pulled or butterfly_timer > 0.0 or ai_butterfly_cooldown > 0.0:
		return false
	if not _is_live_play_for_ai():
		return false

	var dx_to_goalie: float = (global_position.x - puck_node.global_position.x) * net_dir_x
	if dx_to_goalie <= 15.0:
		return false

	var pad_half_h: float = 47.0
	var col_shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col_shape != null:
		pad_half_h = 47.0 * maxf(0.5, col_shape.scale.y / 4.0)

	var shot_react_rate: float = 6.5 if difficulty <= 0 else (16.0 if difficulty == 1 else 36.0)
	var pass_react_rate: float = 4.0 if difficulty <= 0 else (11.0 if difficulty == 1 else 22.0)
	var deke_react_rate: float = 2.0 if difficulty <= 0 else (7.0 if difficulty == 1 else 14.0)

	if puck_node.posessor == null:
		var vx_toward: float = puck_node.linear_velocity.x * net_dir_x
		# Incoming shot aimed toward an open part of the net
		if vx_toward >= 180.0 and dx_to_goalie <= 680.0:
			var t_arrive: float = dx_to_goalie / vx_toward
			if t_arrive >= 0.04 and t_arrive <= 0.62:
				var intercept_y: float = puck_node.global_position.y + puck_node.linear_velocity.y * t_arrive + OFFSET
				if intercept_y >= min_y - 20.0 and intercept_y <= max_y + 20.0:
					var clamped_y: float = clampf(intercept_y, min_y + 10.0, max_y - 10.0)
					var dy: float = clamped_y - global_position.y
					var abs_dy: float = absf(dy)
					var min_gap: float = maxf(38.0, pad_half_h * 0.85)
					var required_speed: float = abs_dy / maxf(t_arrive, 0.08)
					if abs_dy >= min_gap and required_speed >= 120.0:
						if randf() < 1.0 - exp(-shot_react_rate * delta):
							return _start_ai_butterfly(dy, home_x, difficulty)

		# Fast opposing cross-crease pass or lateral rebound in the slot
		if puck_node.last_possessor != "" and puck_node.possessor_team != home_team:
			if dx_to_goalie <= 420.0 and vx_toward > -220.0 and absf(puck_node.linear_velocity.y) >= 220.0:
				var future_y: float = clampf(puck_node.global_position.y + puck_node.linear_velocity.y * 0.30 + OFFSET, min_y + 15.0, max_y - 15.0)
				var dy: float = future_y - global_position.y
				var min_pass_gap: float = maxf(68.0, pad_half_h * 1.4)
				if absf(dy) >= min_pass_gap and dy * puck_node.linear_velocity.y > 0.0:
					if randf() < 1.0 - exp(-pass_react_rate * delta):
						return _start_ai_butterfly(dy, home_x, difficulty)
	elif target_shooter != null and dx_to_goalie <= 340.0:
		# Close-in breakaway or shootout lateral deke across the crease
		if dx_to_goalie <= 220.0 and target_shooter.global_position.y >= min_y - 80.0 and target_shooter.global_position.y <= max_y + 80.0:
			var shooter_vy: float = target_shooter.linear_velocity.y
			if absf(shooter_vy) >= 165.0:
				var future_y: float = clampf(target_shooter.global_position.y + shooter_vy * 0.32 + OFFSET, min_y + 15.0, max_y - 15.0)
				var dy: float = future_y - global_position.y
				var min_deke_gap: float = maxf(72.0, pad_half_h * 1.5)
				if absf(dy) >= min_deke_gap and dy * shooter_vy > 0.0:
					if randf() < 1.0 - exp(-deke_react_rate * delta):
						return _start_ai_butterfly(dy, home_x, difficulty)

		# Rapid crease recovery if caught far out of position against a close puck carrier
		var recover_dy: float = target_y - global_position.y
		var min_recover_gap: float = maxf(95.0, pad_half_h * 2.0)
		if absf(recover_dy) >= min_recover_gap:
			if randf() < 1.0 - exp(-pass_react_rate * delta):
				return _start_ai_butterfly(recover_dy, target_x, difficulty)

	return false

func do_butterfly(input_dir: Vector2 = Vector2.ZERO, prefer_input_dir: bool = false) -> void:
	if pulled or butterfly_timer > 0.0:
		return
	var slide_dir: Vector2 = Vector2.ZERO
	if prefer_input_dir and input_dir.length_squared() > 0.01:
		slide_dir = input_dir.normalized()
	elif linear_velocity.length_squared() > 25.0:
		slide_dir = linear_velocity.normalized()
	elif input_dir.length_squared() > 0.01:
		slide_dir = input_dir.normalized()

	butterfly_timer = BUTTERFLY_DURATION
	linear_damp = BUTTERFLY_SLIDE_DAMP
	if slide_dir.length_squared() > 0.0:
		if prefer_input_dir:
			var target_speed: float = maxf(BUTTERFLY_SLIDE_SPEED, linear_velocity.dot(slide_dir))
			var desired_vel: Vector2 = slide_dir * target_speed
			apply_impulse((desired_vel - linear_velocity) * mass)
		else:
			var current_along: float = linear_velocity.dot(slide_dir)
			var needed_speed: float = maxf(0.0, BUTTERFLY_SLIDE_SPEED - current_along)
			apply_impulse(slide_dir * needed_speed * mass)

func impulse(dx: float, dy: float) -> void:
	if butterfly_timer > 0.0:
		return
	var impulse_vec = Vector2(dx, dy) * 30.0

	if impulse_vec.length() > 0:
		counter += 1
	apply_impulse(impulse_vec)

func do_check() -> void:
	pass

func do_grab(_is_just_pressed: bool = true) -> void:
	pass

func release_grab() -> void:
	pass

var puck = null

func shoot(dir: Vector2, power: float, inaccuracy_modifier: float = 1) -> void:
	if puck:
		var snap = statbook.snap_power + ((1 - statbook.snap_power) * power)
		var vec = dir.normalized() * 200 * snap * statbook.shot_power
		var vec2 = vec.rotated(inaccuracy_modifier * statbook.shot_variance * (1 - (2*randf())))
		puck.shoot(name, vec2, power >= 0.98)

		var camera = get_viewport().get_camera_2d()
		if camera:
			var shake_amount = 2.0 + (power * 8.0)
			var shake_tween = create_tween()
			var r = shake_amount
			shake_tween.tween_property(camera, "offset", \
				Vector2(randf_range(-r, r), randf_range(-r, r)), 0.05)
			var r2 = shake_amount/2.0
			shake_tween.tween_property(camera, "offset", \
				Vector2(randf_range(-r2, r2), randf_range(-r2, r2)), 0.05)
			shake_tween.tween_property(camera, "offset", Vector2.ZERO, 0.05)

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0
		return
	if needs_reset:
		var trans = state.get_transform()
		trans.origin = Vector2(home_x, (min_y + max_y) / 2.0)
		state.set_transform(trans)
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0
		_reset_butterfly()
		needs_reset = false
		return

	for i in range(state.get_contact_count()):
		# Get the impulse vector for this specific contact point
		var myimpulse: Vector2 = state.get_contact_local_velocity_at_position(i)
		var collider = state.get_contact_collider_object(i)
		if "mass" in collider:
			myimpulse *= 1 + (collider.mass - mass)
		var impulse_strength: float = myimpulse.length()

		if collider is Puck:
			block_timer = 0.5
			if not collider.shot_on_goal_counted and collider.last_possessor != "":
				if not Globals.shot_stats.has(collider.last_possessor):
					Globals.shot_stats[collider.last_possessor] = 0
				Globals.shot_stats[collider.last_possessor] += 1
				if not collider.last_possessor_info.is_empty():
					var info: Dictionary = collider.last_possessor_info
					Globals.record_skater_stat(
						int(info.get("team_index", -1)),
						bool(info.get("home_team", false)),
						int(info.get("number", 0)),
						str(info.get("name", "")),
						"shots",
						1
					)
				var is_live_play: bool = Globals.manager == null or (not Globals.manager.is_practice and (Globals.manager.anim_manager == null or Globals.manager.anim_manager.current_phase == AnimationManager.Phase.PLAYING))
				if is_live_play and collider.possessor_team != home_team:
					Globals.record_skater_stat(
						get_team_index(),
						home_team,
						jersey_number,
						skater_name,
						"saves",
						1
					)
				collider.shot_on_goal_counted = true
			if Globals.manager != null and Globals.manager.has_method("on_shootout_goalie_touch"):
				Globals.manager.on_shootout_goalie_touch(self)
		elif collider is Skater:
			#if impulse_strength > 10.0:
			bump_timer = 0.5
			bump_offset = myimpulse.normalized() * 10.0

		if impulse_strength > 150.0:
			# drop the puck
			rammed = true
