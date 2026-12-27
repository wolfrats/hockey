extends Ghost
@export var device_id: int = 0
var skater
var puck: Puck
var power: float = 0
var charge: float = 0.03
var shot_dir: Vector2
var player_index: int = -1

var prev_button_state = {}
var cur_button_state = {}
var _last_health_ratio: float = -1.0
var _circle_fill_mat: ShaderMaterial = null
var _pointer_node: Sprite2D = null
var _angle_node: Line2D = null
var _was_charging_shoot: bool = false

func _ready() -> void:
	_pointer_node = get_node_or_null("Pointer") as Sprite2D
	_angle_node = get_node_or_null("Angle") as Line2D
	if _angle_node != null:
		_angle_node.visible = false
	var cf := get_node_or_null("CircleFill") as Sprite2D
	if cf != null and cf.material != null:
		cf.material = cf.material.duplicate()
		_circle_fill_mat = cf.material as ShaderMaterial

func _update_buttons() -> void:
	if device_id == -1 or device_id == Globals.DEVICE_KEYBOARD_1:
		return
	if device_id == Globals.DEVICE_KEYBOARD_2:
		var kb: Dictionary = Globals.get_keyboard_bindings(device_id)
		for action in Globals.GAMEPAD_ACTIONS:
			if not prev_button_state.has(action):
				prev_button_state[action] = false
				cur_button_state[action] = false
			else:
				prev_button_state[action] = cur_button_state[action]
			var keycode: int = int(kb.get(action, 0))
			cur_button_state[action] = (keycode > 0 and Input.is_physical_key_pressed(keycode as Key))
		return
	if device_id >= 0:
		var jmap: Dictionary = Globals.get_joypad_bindings(device_id)
		for action in Globals.GAMEPAD_ACTIONS:
			if not prev_button_state.has(action):
				prev_button_state[action] = false
				cur_button_state[action] = false
			else:
				prev_button_state[action] = cur_button_state[action]
			cur_button_state[action] = Globals.is_joy_binding_pressed(device_id, jmap.get(action, {}))

func set_color(c: Color) -> void:
	if has_node("Pointer"):
		$Pointer.modulate = c
	if has_node("CircleFill"):
		$CircleFill.modulate = c
	if has_node("Angle"):
		$Angle.default_color = c

func is_action_just_pressed_custom(action: String) -> bool:
	if device_id == Globals.DEVICE_KEYBOARD_1 and Input.is_action_just_pressed(action):
		return true
	if (device_id >= 0 or device_id == Globals.DEVICE_KEYBOARD_2) and cur_button_state.has(action):
		return cur_button_state[action] and not prev_button_state[action]
	return false

func is_action_pressed_custom(action: String) -> bool:
	if device_id == Globals.DEVICE_KEYBOARD_1 and Input.is_action_pressed(action):
		return true
	if (device_id >= 0 or device_id == Globals.DEVICE_KEYBOARD_2) and cur_button_state.has(action):
		return cur_button_state[action]
	return false

func is_action_just_released_custom(action: String) -> bool:
	if device_id == Globals.DEVICE_KEYBOARD_1 and Input.is_action_just_released(action):
		return true
	if (device_id >= 0 or device_id == Globals.DEVICE_KEYBOARD_2) and cur_button_state.has(action):
		return not cur_button_state[action] and prev_button_state[action]
	return false

func get_axis_custom(axis_name: String) -> float:
	var val = 0.0
	if device_id == Globals.DEVICE_KEYBOARD_1:
		if axis_name == "skate_x":
			val = Input.get_axis("skate_left", "skate_right")
		elif axis_name == "skate_y":
			val = Input.get_axis("skate_up", "skate_down")
	elif device_id == Globals.DEVICE_KEYBOARD_2:
		var kb: Dictionary = Globals.get_keyboard_bindings(device_id)
		var neg_act: String = "skate_left" if axis_name == "skate_x" else "skate_up"
		var pos_act: String = "skate_right" if axis_name == "skate_x" else "skate_down"
		var neg_code: int = int(kb.get(neg_act, 0))
		var pos_code: int = int(kb.get(pos_act, 0))
		var neg_down: float = 1.0 if (neg_code > 0 and Input.is_physical_key_pressed(neg_code as Key)) else 0.0
		var pos_down: float = 1.0 if (pos_code > 0 and Input.is_physical_key_pressed(pos_code as Key)) else 0.0
		val = pos_down - neg_down
	elif device_id >= 0:
		var joy_val = 0.0
		if axis_name == "skate_x":
			joy_val = Input.get_joy_axis(device_id, JOY_AXIS_LEFT_X)
		elif axis_name == "skate_y":
			joy_val = Input.get_joy_axis(device_id, JOY_AXIS_LEFT_Y)

		if abs(joy_val) > 0.2:
			val = joy_val
		else:
			var neg_btn: int = JOY_BUTTON_DPAD_LEFT if axis_name == "skate_x" else JOY_BUTTON_DPAD_UP
			var pos_btn: int = JOY_BUTTON_DPAD_RIGHT if axis_name == "skate_x" else JOY_BUTTON_DPAD_DOWN
			var neg_down: float = 1.0 if (not Globals.is_joy_dpad_bound(device_id, neg_btn) and Input.is_joy_button_pressed(device_id, neg_btn as JoyButton)) else 0.0
			var pos_down: float = 1.0 if (not Globals.is_joy_dpad_bound(device_id, pos_btn) and Input.is_joy_button_pressed(device_id, pos_btn as JoyButton)) else 0.0
			val = pos_down - neg_down
	return val

func _physics_process(_delta: float) -> void:
	_update_buttons()
	var hide_indicator = false
	var allow_swap = true
	if Globals.manager and Globals.manager.anim_manager:
		var phase = Globals.manager.anim_manager.current_phase
		if phase == AnimationManager.Phase.POST_PERIOD_SKATE_OUT \
				or phase == AnimationManager.Phase.POST_PERIOD_WAIT \
				or phase == AnimationManager.Phase.INTERMISSION_MITES \
				or phase == AnimationManager.Phase.PRE_PERIOD_SKATE \
				or phase == AnimationManager.Phase.PRE_PERIOD_LERP \
				or phase == AnimationManager.Phase.SHOOTOUT_SETUP \
				or phase == AnimationManager.Phase.SHOOTOUT_RESULT:
			hide_indicator = true
		if phase == AnimationManager.Phase.FIGHT \
				or phase == AnimationManager.Phase.REPLAY \
				or phase == AnimationManager.Phase.INTERMISSION_MITES \
				or phase == AnimationManager.Phase.SHOOTOUT_SETUP \
				or phase == AnimationManager.Phase.SHOOTOUT_ACTIVE \
				or phase == AnimationManager.Phase.SHOOTOUT_RESULT:
			allow_swap = false
	if hide_indicator:
		visible = false
	else:
		visible = (skater != null)
	if not skater:
		reset_charge_state()
		return
	if not _can_aim_skater(skater):
		reset_charge_state()
		if "charging" in skater:
			skater.charging = false
	global_position = skater.global_position#global_position.lerp(skater.global_position, 0.1)
	if _circle_fill_mat != null:
		var health_ratio: float = 1.0
		if "health" in skater and "statbook" in skater and skater.statbook and skater.statbook.max_health > 0:
			health_ratio = clampf(skater.health / skater.statbook.max_health, 0.0, 1.0)
		if not is_equal_approx(health_ratio, _last_health_ratio):
			_last_health_ratio = health_ratio
			_circle_fill_mat.set_shader_parameter("health", health_ratio)
	_update_pointer()
	if allow_swap and is_action_just_pressed_custom("swap"):
		var team_node = "Team1" if skater.home_team else "Team2"
		var siblings = Globals.manager.get_node(team_node).get_children()
		if Globals.allow_goalie_control and Globals.manager != null:
			var g: Goalie = Globals.manager.get_team_goalie(skater.home_team)
			if g != null and not g.pulled and not siblings.has(g):
				siblings.append(g)

		var num_siblings = siblings.size()
		var current_idx = siblings.find(skater)

		for i in range(1, num_siblings):
			var idx = (current_idx + i) % num_siblings
			var newskater = siblings[idx]
			if newskater is Skater and newskater.is_out_of_play():
				continue
			if ("ghost" in newskater) and newskater.ghost == null:
				skater.release_grab()
				if "sprinting" in skater:
					skater.sprinting = false
				if "charging" in skater:
					skater.charging = false
				skater.ghost = null
				newskater.ghost = self
				skater = newskater
				_was_charging_shoot = false
				power = 0
				if _angle_node != null:
					_angle_node.visible = false
				return

func get_best_pass_target(cur_skater, input_dir: Vector2) -> Node2D:
	var nodes = get_tree().get_nodes_in_group("skaters")
	var best_teammate = null
	var min_angle: float = INF

	if input_dir.length_squared() < 0.01:
		input_dir = cur_skater.facing_dir
	input_dir = input_dir.normalized()

	for node in nodes:
		if node is Skater and node.home_team == cur_skater.home_team and node != cur_skater and not node.is_out_of_play():
			var to_node = (node.global_position - cur_skater.global_position).normalized()
			var angle = abs(input_dir.angle_to(to_node))
			if angle < min_angle:
				min_angle = angle
				best_teammate = node
	return best_teammate

func get_pass_direction(shooter: Skater, teammate: Skater) -> Vector2:
	const PASS_POWER = 0.5
	var target_offset = Vector2(6, 30)
	var to_target = teammate.global_position + target_offset - shooter.global_position
	var target_velocity = teammate.linear_velocity
	var speed = 200.0 * (shooter.statbook.snap_power + (1.0 - shooter.statbook.snap_power) * PASS_POWER) * shooter.statbook.shot_power

	# Solve for the time when a puck traveling at `speed` can meet the moving teammate.
	var a = target_velocity.length_squared() - speed * speed
	var b = 2.0 * to_target.dot(target_velocity)
	var c = to_target.length_squared()
	var intercept_time = to_target.length() / max(speed, 1.0)
	var predicted_target = to_target + (target_velocity * intercept_time / 20.0)
	return predicted_target.normalized()

func _get_default_shot_dir(cur_skater) -> Vector2:
	if cur_skater != null:
		if "facing_dir" in cur_skater and cur_skater.facing_dir is Vector2 and cur_skater.facing_dir.length_squared() > 0.0001:
			return cur_skater.facing_dir.normalized()
		if "linear_velocity" in cur_skater and cur_skater.linear_velocity is Vector2 and cur_skater.linear_velocity.length_squared() > 1.0:
			return cur_skater.linear_velocity.normalized()
		if "home_team" in cur_skater:
			return Vector2.RIGHT if cur_skater.home_team else Vector2.LEFT
	return Vector2.RIGHT

func _can_aim_skater(cur_skater) -> bool:
	if cur_skater == null:
		return false
	if Globals.manager != null:
		if Globals.manager.is_replay:
			return false
		if Globals.manager.anim_manager != null:
			var phase = Globals.manager.anim_manager.current_phase
			if phase != AnimationManager.Phase.PLAYING and phase != AnimationManager.Phase.SHOOTOUT_ACTIVE:
				return false
	if cur_skater is Skater and cur_skater.anim_state != "":
		return false
	return true

func reset_charge_state() -> void:
	power = 0.0
	charge = 0.03
	_was_charging_shoot = false
	if _angle_node != null:
		_angle_node.visible = false

func handle(_delta: float, cur_skater) -> void:
	if skater != null and cur_skater != skater:
		return
	self.skater = cur_skater
	if cur_skater is Skater and (cur_skater.anim_state == "fighting" or cur_skater.anim_state == "fight_spectate"):
		$Angle.visible = false
		power = 0
		_was_charging_shoot = false
		return
	var dx = get_axis_custom("skate_x")
	var dy = get_axis_custom("skate_y")

	if is_action_just_pressed_custom("check"):
		cur_skater.do_check()

	if is_action_pressed_custom("grab"):
		cur_skater.do_grab(is_action_just_pressed_custom("grab"))
	if is_action_just_released_custom("grab"):
		if cur_skater.has_method("release_grab"):
			cur_skater.release_grab()

	if "sprinting" in cur_skater:
		cur_skater.sprinting = is_action_pressed_custom("sprint")
	elif is_action_just_pressed_custom("sprint") and cur_skater.has_method("do_butterfly"):
		cur_skater.do_butterfly(Vector2(dx, dy))

	if is_action_just_pressed_custom("pass") and cur_skater.puck:
		var input_dir = Vector2(dx, dy)
		var teammate = get_best_pass_target(cur_skater, input_dir)
		if teammate:
			cur_skater.passPuck(get_pass_direction(cur_skater, teammate), 0.5)


	if is_action_just_released_custom("pass") and not cur_skater.puck:
		var nodes = get_tree().get_nodes_in_group("skaters")
		for node in nodes:
			var is_teammate = node is Skater and node.home_team == cur_skater.home_team
			if is_teammate and node.puck and node.ghost == null:
				var dir = ((cur_skater.global_position + Vector2(6, 30)) - node.global_position).normalized()
				node.shoot(dir, 0.5, 0)
				break
	if not _can_aim_skater(cur_skater):
		cur_skater.impulse(dx, dy)
		reset_charge_state()
		if "charging" in cur_skater:
			cur_skater.charging = false
		return
	var input_vec := Vector2(dx, dy)
	var has_aim_input: bool = input_vec.length_squared() > 0.0001
	var shoot_just_pressed: bool = is_action_just_pressed_custom("shoot")
	if shoot_just_pressed:
		shot_dir = input_vec.normalized() if has_aim_input else _get_default_shot_dir(cur_skater)
	if not is_action_pressed_custom("shoot"):
		#if ((dx != 0) or (dy != 0)): cur_skater.counter += 1
		cur_skater.impulse(dx, dy)
		charge = 0.03
		#power = 0
		$Angle.visible = false
		cur_skater.charging = false
		_was_charging_shoot = false
	else:
		if not _was_charging_shoot or shot_dir.length_squared() < 0.0001:
			if not shoot_just_pressed:
				shot_dir = input_vec.normalized() if has_aim_input else _get_default_shot_dir(cur_skater)
		elif has_aim_input:
			var target_dir := input_vec.normalized()
			shot_dir = Vector2.from_angle(lerp_angle(shot_dir.angle(), target_dir.angle(), 0.12))
		else:
			shot_dir = shot_dir.normalized()
		_was_charging_shoot = true
		if "facing_dir" in cur_skater and shot_dir.length_squared() > 0.0001:
			cur_skater.facing_dir = shot_dir
		$Angle.visible = true
		power += charge
		if power > 1:
			power = 1
			#charge = -charge
		elif power < 0:
			power = 0
			charge = -charge
		if power < 0.33:
			$Angle.default_color = Color(0.2, 0.8, 0.2, 1.0)
		elif power < 0.66:
			$Angle.default_color = Color(0.8, 0.8, 0.2, 1.0)
		elif power >= 0.98 and Globals.max_power_tail_style == Globals.MaxPowerTailStyle.FLAME:
			var pulse: float = 0.5 + 0.5 * sin(float(Globals.ticks) * 0.45)
			$Angle.default_color = Color(1.0, 0.32, 0.04, 1.0).lerp(Color(1.0, 0.88, 0.16, 1.0), pulse)
		elif power >= 0.98 and Globals.max_power_tail_style == Globals.MaxPowerTailStyle.RAINBOW:
			$Angle.default_color = Color.from_hsv(fposmod(float(Globals.ticks) * 0.035, 1.0), 0.92, 1.0, 1.0)
		elif power >= 0.98 and Globals.max_power_tail_style == Globals.MaxPowerTailStyle.LIGHTNING:
			var zap: float = 1.0 if ((Globals.ticks >> 1) % 3 == 0) else (0.35 + 0.45 * sin(float(Globals.ticks) * 0.75))
			$Angle.default_color = Color(0.14, 0.62, 1.0, 1.0).lerp(Color(0.90, 0.98, 1.0, 1.0), clampf(zap, 0.0, 1.0))
		elif power >= 0.98 and Globals.max_power_tail_style == Globals.MaxPowerTailStyle.FROST:
			var chill: float = 0.5 + 0.5 * sin(float(Globals.ticks) * 0.35)
			$Angle.default_color = Color(0.14, 0.58, 0.95, 1.0).lerp(Color(0.84, 0.97, 1.0, 1.0), chill)
		elif power >= 0.98 and Globals.max_power_tail_style == Globals.MaxPowerTailStyle.GALAXY:
			var shimmer: float = 0.5 + 0.5 * sin(float(Globals.ticks) * 0.40)
			$Angle.default_color = Color(0.76, 0.22, 1.0, 1.0).lerp(Color(1.0, 0.88, 0.44, 1.0), shimmer)
		else:
			$Angle.default_color = Color(0.8, 0.2, 0.2, 1.0)
		cur_skater.charging = true
		$Angle.set_point_position(1, shot_dir * (power * 64.0 + 16.0))
	if is_action_just_released_custom("shoot"):
		if shot_dir.length_squared() < 0.0001:
			shot_dir = _get_default_shot_dir(cur_skater)
		if cur_skater.puck:
			cur_skater.shoot(shot_dir, power)
		power = 0
		_was_charging_shoot = false



func _update_pointer() -> void:
	if _pointer_node == null:
		return
	var pointer = _pointer_node
	var viewport = get_viewport()
	var canvas_transform = viewport.get_canvas_transform()
	var screen_pos = canvas_transform * global_position
	var viewport_rect = viewport.get_visible_rect()

	var margin = 40.0
	var bounds = viewport_rect.grow(-margin)

	if bounds.has_point(screen_pos):
		pointer.visible = false
	else:
		pointer.visible = true

		var clamped_pos = screen_pos
		clamped_pos.x = clamp(screen_pos.x, bounds.position.x, bounds.end.x)
		clamped_pos.y = clamp(screen_pos.y, bounds.position.y, bounds.end.y)

		pointer.global_position = canvas_transform.affine_inverse() * clamped_pos

		var point_dir = (screen_pos - clamped_pos).normalized()
		if point_dir.length_squared() > 0:
			pointer.global_rotation = point_dir.angle() + PI/2
