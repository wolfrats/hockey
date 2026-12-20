class_name PuckTrail extends Node2D

@export var min_speed: float = 480.0
@export var full_speed: float = 1150.0
@export var max_length: float = 560.0
@export var base_width: float = 14.0
@export var head_color: Color = Color(0.10, 0.36, 0.74, 0.85)
@export var mid_color: Color = Color(0.24, 0.66, 0.92, 0.58)
@export var tail_color: Color = Color(0.45, 0.86, 1.0, 0.0)

var base_head_color: Color = head_color
var base_mid_color: Color = mid_color
var base_tail_color: Color = tail_color

@export_range(0.05, 0.95) var mid_stop: float = 0.5

const TELEPORT_DISTANCE: float = 150.0
const BOUNCE_ANGLE_RAD: float = 0.06 # ~3.4 degrees
const COLLINEAR_DOT_THRESHOLD: float = 0.9992 # ~2.3 degrees
const MIN_POINT_SPACING: float = 0.5
const MAX_TRAIL_PARTICLES: int = 32

const RAINBOW_BANDS: Array[Color] = [
	Color(0.96, 0.14, 0.16, 1.0), # Red
	Color(1.00, 0.50, 0.06, 1.0), # Orange
	Color(0.98, 0.84, 0.08, 1.0), # Yellow
	Color(0.14, 0.80, 0.26, 1.0), # Green
	Color(0.10, 0.52, 0.98, 1.0), # Blue
	Color(0.60, 0.18, 0.96, 1.0), # Violet
]

const GALAXY_STAR_COLORS: Array[Color] = [
	Color(1.00, 0.94, 0.62, 1.0), # Starlight Gold
	Color(0.96, 0.42, 0.98, 1.0), # Nebula Magenta
	Color(0.45, 0.92, 1.00, 1.0), # Cosmic Cyan
	Color(0.95, 0.94, 1.00, 1.0), # Star White
]

var tail_style: int = Globals.MaxPowerTailStyle.OFF

var _points: Array[Vector2] = []
var _current_length: float = 0.0
var _current_alpha: float = 0.0
var _prev_pos: Vector2 = Vector2.ZERO
var _prev_vel: Vector2 = Vector2.ZERO
var _has_prev: bool = false
var _was_replay: bool = false
var _was_possessed: bool = false
var _is_retracting: bool = false
var _anim_time: float = 0.0
var _particle_spawn_accum: float = 0.0
var _particles: Array[Dictionary] = []
var _tri_pts: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _tri_cols: PackedColorArray = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])


func _ready() -> void:
	top_level = true
	z_index = -1
	z_as_relative = false
	global_position = Vector2.ZERO
	global_rotation = 0.0
	global_scale = Vector2.ONE


func set_tail_style(style: int) -> void:
	var clamped: int = clampi(style, Globals.MaxPowerTailStyle.OFF, Globals.MAX_POWER_TAIL_LABELS.size() - 1)
	if tail_style != clamped:
		tail_style = clamped
		queue_redraw()


func get_tail_style() -> int:
	return tail_style


func clear() -> void:
	_points.clear()
	_particles.clear()
	_current_length = 0.0
	_current_alpha = 0.0
	_has_prev = false
	_prev_vel = Vector2.ZERO
	_is_retracting = false
	_particle_spawn_accum = 0.0
	tail_style = Globals.MaxPowerTailStyle.OFF
	queue_redraw()


func _clear_ribbon() -> void:
	_points.clear()
	_current_length = 0.0
	_current_alpha = 0.0
	_is_retracting = false
	_particle_spawn_accum = 0.0
	tail_style = Globals.MaxPowerTailStyle.OFF
	queue_redraw()


func start_from_shot(launch_pos: Vector2, launch_vel: Vector2) -> void:
	var speed := launch_vel.length()
	if speed <= min_speed:
		clear()
		return

	_points.clear()
	_points.append(launch_pos)
	_prev_pos = launch_pos
	_prev_vel = launch_vel
	_has_prev = true
	_was_possessed = false
	_is_retracting = false
	_particle_spawn_accum = 0.0
	_current_length = _compute_target_length(speed)
	_current_alpha = _compute_target_alpha(speed)
	queue_redraw()


func step_physics(delta: float, curr_pos: Vector2, vel: Vector2, is_possessed: bool, is_replay: bool, is_puck_visible: bool, is_resetting: bool) -> void:
	if not is_puck_visible or is_resetting:
		if not _points.is_empty() or _has_prev or not _particles.is_empty():
			clear()
		return

	if is_replay != _was_replay:
		_was_replay = is_replay
		clear()
		_prev_pos = curr_pos
		_has_prev = true
		return

	var particles_updated: bool = _step_particles(delta)
	if not _points.is_empty() or not _particles.is_empty():
		_anim_time += delta

	if not _has_prev:
		_prev_pos = curr_pos
		_prev_vel = vel
		_has_prev = true
		if particles_updated:
			queue_redraw()
		return

	var step_vec := curr_pos - _prev_pos
	var step_dist := step_vec.length()
	if step_dist > TELEPORT_DISTANCE:
		clear()
		_prev_pos = curr_pos
		_prev_vel = vel
		_has_prev = true
		return

	var eff_vel := (step_vec / maxf(delta, 0.0001)) if is_replay else vel
	var speed := eff_vel.length()

	if is_possessed:
		if not _was_possessed and _points.size() >= 2:
			_is_retracting = true
		_was_possessed = true
		_prev_pos = curr_pos
		_prev_vel = Vector2.ZERO
		if _points.size() >= 2:
			_retract_trail(delta, 2400.0, 8.0)
		elif not _points.is_empty():
			_clear_ribbon()
		elif particles_updated:
			queue_redraw()
		return

	_was_possessed = false

	if speed > min_speed:
		_is_retracting = false
		var target_length := _compute_target_length(speed)
		var target_alpha := _compute_target_alpha(speed)

		if target_length >= _current_length:
			_current_length = target_length
		else:
			_current_length = move_toward(_current_length, target_length, maxf(speed * 1.5, 900.0) * delta)

		if target_alpha >= _current_alpha:
			_current_alpha = move_toward(_current_alpha, target_alpha, 10.0 * delta)
		else:
			_current_alpha = move_toward(_current_alpha, target_alpha, 4.0 * delta)

		if _points.is_empty():
			_points.append(curr_pos)
			if step_dist > MIN_POINT_SPACING:
				_points.append(_prev_pos)
		else:
			var prev_speed := _prev_vel.length()
			var bounced := false
			var bounce_pt := Vector2.ZERO
			if prev_speed > 50.0 and speed > 50.0:
				var d1 := _prev_vel / prev_speed
				var d2 := eff_vel / speed
				if absf(d1.angle_to(d2)) > BOUNCE_ANGLE_RAD:
					bounced = true
					bounce_pt = _compute_bounce_point(_prev_pos, curr_pos, d1, d2, prev_speed, speed, delta)

			if bounced:
				_push_bounce_vertex(bounce_pt, curr_pos)
			else:
				_advance_head(curr_pos)

		_trim_to_length(_current_length)
		if tail_style != Globals.MaxPowerTailStyle.OFF:
			_spawn_style_particles(delta, curr_pos, eff_vel / speed, speed)
		queue_redraw()
	else:
		if _points.size() >= 2 and _current_alpha > 0.005 and _current_length > 1.0:
			if step_dist > 0.25 and not _is_retracting:
				_advance_head(curr_pos)
			_retract_trail(delta, maxf(speed * 1.6, 1100.0), 5.5)
		elif not _points.is_empty():
			_clear_ribbon()
		elif particles_updated:
			queue_redraw()

	_prev_pos = curr_pos
	_prev_vel = eff_vel


func _step_particles(delta: float) -> bool:
	if _particles.is_empty():
		return false
	var write_idx: int = 0
	for i in range(_particles.size()):
		var p: Dictionary = _particles[i]
		var age: float = float(p["age"]) + delta
		var lifetime: float = float(p["lifetime"])
		if age >= lifetime:
			continue
		var vel: Vector2 = p["vel"]
		var drag: float = 0.93
		match int(p["style"]):
			Globals.MaxPowerTailStyle.FLAME:
				drag = 0.90
			Globals.MaxPowerTailStyle.LIGHTNING:
				drag = 0.85
			Globals.MaxPowerTailStyle.FROST:
				drag = 0.94
			Globals.MaxPowerTailStyle.GALAXY:
				drag = 0.95
		vel *= pow(drag, delta * 60.0)
		p["vel"] = vel
		p["pos"] = (p["pos"] as Vector2) + vel * delta
		p["age"] = age
		_particles[write_idx] = p
		write_idx += 1
	_particles.resize(write_idx)
	return true


func _spawn_style_particles(delta: float, head_pos: Vector2, move_dir: Vector2, speed: float) -> void:
	var spawn_rate: float = 40.0
	match tail_style:
		Globals.MaxPowerTailStyle.FLAME:
			spawn_rate = 54.0
		Globals.MaxPowerTailStyle.LIGHTNING:
			spawn_rate = 48.0
		Globals.MaxPowerTailStyle.FROST:
			spawn_rate = 44.0
		Globals.MaxPowerTailStyle.GALAXY:
			spawn_rate = 42.0
	_particle_spawn_accum += delta * spawn_rate
	var norm := Vector2(-move_dir.y, move_dir.x)
	var speed_scale: float = clampf(speed / maxf(full_speed, 1.0), 0.5, 1.5)
	while _particle_spawn_accum >= 1.0:
		_particle_spawn_accum -= 1.0
		if _particles.size() >= MAX_TRAIL_PARTICLES:
			_particles.remove_at(0)
		if tail_style == Globals.MaxPowerTailStyle.FLAME:
			var back_offset: float = randf_range(2.0, 26.0)
			var side_offset: float = randf_range(-base_width * 0.65, base_width * 0.65)
			var drift_side: float = (side_offset * 3.2) + randf_range(-42.0, 42.0)
			var drift_back: float = randf_range(55.0, 145.0) * speed_scale
			_particles.append({
				"pos": head_pos - move_dir * back_offset + norm * side_offset,
				"vel": -move_dir * drift_back + norm * drift_side + Vector2(0.0, randf_range(-28.0, -6.0)),
				"age": 0.0,
				"lifetime": randf_range(0.16, 0.36),
				"size": randf_range(3.0, 6.2),
				"style": Globals.MaxPowerTailStyle.FLAME,
				"hue": randf(),
				"phase": randf_range(0.0, TAU),
			})
		elif tail_style == Globals.MaxPowerTailStyle.RAINBOW:
			var back_offset: float = randf_range(4.0, 34.0)
			var side_offset: float = randf_range(-base_width * 0.85, base_width * 0.85)
			var band_idx: int = clampi(int(((side_offset / maxf(base_width * 1.7, 1.0)) + 0.5) * float(RAINBOW_BANDS.size())), 0, RAINBOW_BANDS.size() - 1)
			_particles.append({
				"pos": head_pos - move_dir * back_offset + norm * side_offset,
				"vel": -move_dir * randf_range(30.0, 95.0) * speed_scale + norm * randf_range(-34.0, 34.0),
				"age": 0.0,
				"lifetime": randf_range(0.22, 0.44),
				"size": randf_range(3.5, 6.8),
				"style": Globals.MaxPowerTailStyle.RAINBOW,
				"band": band_idx,
				"phase": randf_range(0.0, TAU),
			})
		elif tail_style == Globals.MaxPowerTailStyle.LIGHTNING:
			var back_offset: float = randf_range(2.0, 36.0)
			var side_offset: float = randf_range(-base_width * 0.95, base_width * 0.95)
			var snap_side: float = (signf(side_offset) if absf(side_offset) > 0.5 else (1.0 if randf() < 0.5 else -1.0)) * randf_range(75.0, 185.0)
			var snap_back: float = randf_range(40.0, 140.0) * speed_scale
			_particles.append({
				"pos": head_pos - move_dir * back_offset + norm * side_offset,
				"vel": -move_dir * snap_back + norm * snap_side,
				"age": 0.0,
				"lifetime": randf_range(0.10, 0.24),
				"size": randf_range(6.0, 13.0),
				"style": Globals.MaxPowerTailStyle.LIGHTNING,
				"kink": 1.0 if randf() < 0.5 else -1.0,
				"phase": randf_range(0.0, TAU),
			})
		elif tail_style == Globals.MaxPowerTailStyle.FROST:
			var back_offset: float = randf_range(3.0, 38.0)
			var side_offset: float = randf_range(-base_width * 0.90, base_width * 0.90)
			var drift_side: float = (side_offset * 1.8) + randf_range(-36.0, 36.0)
			var drift_back: float = randf_range(25.0, 88.0) * speed_scale
			_particles.append({
				"pos": head_pos - move_dir * back_offset + norm * side_offset,
				"vel": -move_dir * drift_back + norm * drift_side,
				"age": 0.0,
				"lifetime": randf_range(0.24, 0.48),
				"size": randf_range(3.8, 7.2),
				"style": Globals.MaxPowerTailStyle.FROST,
				"is_snowflake": randf() < 0.55,
				"spin": randf_range(-3.6, 3.6),
				"phase": randf_range(0.0, TAU),
			})
		elif tail_style == Globals.MaxPowerTailStyle.GALAXY:
			var back_offset: float = randf_range(4.0, 42.0)
			var side_offset: float = randf_range(-base_width * 1.05, base_width * 1.05)
			var drift_side: float = (side_offset * 1.2) + randf_range(-28.0, 28.0)
			var drift_back: float = randf_range(18.0, 74.0) * speed_scale
			_particles.append({
				"pos": head_pos - move_dir * back_offset + norm * side_offset,
				"vel": -move_dir * drift_back + norm * drift_side,
				"age": 0.0,
				"lifetime": randf_range(0.26, 0.52),
				"size": randf_range(3.2, 6.6),
				"style": Globals.MaxPowerTailStyle.GALAXY,
				"color_idx": randi() % GALAXY_STAR_COLORS.size(),
				"phase": randf_range(0.0, TAU),
			})


func _compute_target_length(speed: float) -> float:
	var speed_range := maxf(full_speed - min_speed, 1.0)
	var speed_t := maxf((speed - min_speed) / speed_range, 0.0)
	var len_factor := pow(minf(speed_t, 1.0), 0.85) + maxf(speed_t - 1.0, 0.0) * 0.5
	var style_boost: float = 1.12 if tail_style != Globals.MaxPowerTailStyle.OFF else 1.0
	return max_length * minf(len_factor, 1.18) * style_boost


func _compute_target_alpha(speed: float) -> float:
	var speed_range := maxf(full_speed - min_speed, 1.0)
	var speed_t := maxf((speed - min_speed) / speed_range, 0.0)
	return clampf(speed_t / 0.25, 0.0, 1.0)


func _compute_bounce_point(prev_pos: Vector2, curr_pos: Vector2, d1: Vector2, d2: Vector2, prev_speed: float, curr_speed: float, delta: float) -> Vector2:
	var delta_p := curr_pos - prev_pos
	var cross := d1.cross(d2)
	var max_step := maxf(prev_speed, curr_speed) * delta * 1.5 + 4.0

	if absf(cross) > 0.08:
		var t := delta_p.cross(d2) / cross
		var s := -delta_p.cross(d1) / cross
		if t >= -2.0 and s >= -2.0 and t <= max_step and s <= max_step:
			return prev_pos + d1 * maxf(t, 0.0)
	elif d1.dot(d2) < -0.9:
		var denom := maxf(delta * (prev_speed + curr_speed), 0.001)
		var f := clampf((delta_p.dot(d1) + delta * curr_speed) / denom, 0.0, 1.0)
		return prev_pos + d1 * (f * delta * prev_speed)

	return prev_pos.lerp(curr_pos, 0.5)


func _push_bounce_vertex(bounce_pt: Vector2, curr_pos: Vector2) -> void:
	if _points.is_empty():
		_points.append(curr_pos)
		if bounce_pt.distance_to(curr_pos) > MIN_POINT_SPACING:
			_points.append(bounce_pt)
		return

	if _points.size() >= 2:
		var seg_vec := _points[0] - _points[1]
		var seg_len := seg_vec.length()
		if seg_len > MIN_POINT_SPACING:
			var seg_dir := seg_vec / seg_len
			var to_bounce := bounce_pt - _points[1]
			var forward := to_bounce.dot(seg_dir)
			var perp := absf(to_bounce.cross(seg_dir))
			if forward >= seg_len - 2.0 and perp < 3.0:
				_points[0] = bounce_pt
			elif bounce_pt.distance_to(_points[0]) > MIN_POINT_SPACING:
				_points.insert(0, bounce_pt)
		elif bounce_pt.distance_to(_points[0]) > MIN_POINT_SPACING:
			_points.insert(0, bounce_pt)
	elif bounce_pt.distance_to(_points[0]) > MIN_POINT_SPACING:
		_points.insert(0, bounce_pt)

	if curr_pos.distance_to(_points[0]) > MIN_POINT_SPACING:
		_points.insert(0, curr_pos)


func _advance_head(curr_pos: Vector2) -> void:
	if _points.is_empty():
		_points.append(curr_pos)
		return

	var move_vec := curr_pos - _points[0]
	var move_dist := move_vec.length()
	if move_dist <= MIN_POINT_SPACING:
		return

	if _points.size() == 1:
		_points.insert(0, curr_pos)
		return

	var prev_seg := _points[0] - _points[1]
	var prev_len := prev_seg.length()
	if prev_len > MIN_POINT_SPACING:
		var prev_dir := prev_seg / prev_len
		var new_dir := move_vec / move_dist
		if prev_dir.dot(new_dir) > COLLINEAR_DOT_THRESHOLD:
			_points[0] = curr_pos
			return

	_points.insert(0, curr_pos)


func _trim_to_length(max_len: float) -> void:
	if _points.size() < 2 or max_len <= 0.0:
		return

	var acc: float = 0.0
	for i in range(_points.size() - 1):
		var seg_len := _points[i].distance_to(_points[i + 1])
		if acc + seg_len >= max_len:
			var remain := max_len - acc
			var t := remain / maxf(seg_len, 0.0001)
			_points[i + 1] = _points[i].lerp(_points[i + 1], t)
			_points.resize(i + 2)
			return
		acc += seg_len


func _retract_trail(delta: float, retract_speed: float, fade_rate: float) -> void:
	_current_length = maxf(_current_length - retract_speed * delta, 0.0)
	_current_alpha = maxf(_current_alpha - fade_rate * delta, 0.0)
	if _current_length <= 1.0 or _current_alpha <= 0.005 or _points.size() < 2:
		_clear_ribbon()
		return
	_trim_to_length(_current_length)
	queue_redraw()


func _sample_color(t: float) -> Color:
	var c: Color
	if t <= mid_stop:
		c = head_color.lerp(mid_color, t / maxf(mid_stop, 0.001))
	else:
		c = mid_color.lerp(tail_color, (t - mid_stop) / maxf(1.0 - mid_stop, 0.001))
	c.a *= _current_alpha
	return c


func _draw_tri(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	if absf((b - a).cross(c - a)) < 0.01:
		return
	_tri_pts[0] = a
	_tri_pts[1] = b
	_tri_pts[2] = c
	_tri_cols[0] = ca
	_tri_cols[1] = cb
	_tri_cols[2] = cc
	draw_polygon(_tri_pts, _tri_cols)


func _draw_quad_pair(sl: Vector2, sr: Vector2, el: Vector2, er: Vector2, cs: Color, ce: Color) -> void:
	var a1 := (sr - sl).cross(er - sl)
	var a2 := (er - sl).cross(el - sl)
	var b1 := (sr - sl).cross(el - sl)
	var b2 := (er - sr).cross(el - sr)
	if minf(b1, b2) > minf(a1, a2):
		_draw_tri(sl, sr, el, cs, cs, ce)
		_draw_tri(sr, er, el, cs, ce, ce)
	else:
		_draw_tri(sl, sr, er, cs, cs, ce)
		_draw_tri(sl, er, el, cs, ce, ce)


func _draw_radial_glow(center: Vector2, radius: float, center_col: Color, rim_col: Color, segments: int = 12) -> void:
	if radius <= 0.5 or center_col.a <= 0.004:
		return
	for k in range(segments):
		var a0: float = TAU * float(k) / float(segments)
		var a1: float = TAU * float(k + 1) / float(segments)
		var p0 := center + Vector2(cos(a0), sin(a0)) * radius
		var p1 := center + Vector2(cos(a1), sin(a1)) * radius
		_draw_tri(center, p0, p1, center_col, rim_col, rim_col)


func _draw_sparkle_star(center: Vector2, radius: float, col: Color, angle: float = 0.0) -> void:
	if radius <= 0.5 or col.a <= 0.005:
		return
	var inner_r: float = radius * 0.28
	var tip_col := col
	tip_col.a *= 0.85
	var core_col := col.lightened(0.45)
	core_col.a = col.a
	for k in range(4):
		var a_tip: float = angle + float(k) * (PI * 0.5)
		var a_prev: float = a_tip - PI * 0.25
		var a_next: float = a_tip + PI * 0.25
		var p_tip := center + Vector2(cos(a_tip), sin(a_tip)) * radius
		var p_prev := center + Vector2(cos(a_prev), sin(a_prev)) * inner_r
		var p_next := center + Vector2(cos(a_next), sin(a_next)) * inner_r
		_draw_tri(center, p_prev, p_tip, core_col, col, tip_col)
		_draw_tri(center, p_tip, p_next, core_col, tip_col, col)


func _hash_signed(seed_val: float) -> float:
	return fposmod(sin(seed_val) * 43758.5453, 1.0) * 2.0 - 1.0


func _draw_tapered_stroke(pts: Array[Vector2], hws: Array[float], cols: Array[Color]) -> void:
	var n: int = pts.size()
	if n < 2:
		return
	var seg_norms: Array[Vector2] = []
	seg_norms.resize(n - 1)
	for i in range(n - 1):
		var v: Vector2 = pts[i + 1] - pts[i]
		var l: float = v.length()
		var d: Vector2 = (v / l) if l > 0.001 else Vector2.RIGHT
		seg_norms[i] = Vector2(-d.y, d.x)

	var v_l: Array[Vector2] = []
	var v_r: Array[Vector2] = []
	v_l.resize(n)
	v_r.resize(n)
	for i in range(n):
		var nm: Vector2
		if i == 0:
			nm = seg_norms[0]
		elif i == n - 1:
			nm = seg_norms[n - 2]
		else:
			var avg: Vector2 = seg_norms[i - 1] + seg_norms[i]
			var avg_len: float = avg.length()
			if avg_len > 0.2:
				nm = avg / avg_len
				var miter_scale: float = minf(1.0 / maxf(nm.dot(seg_norms[i]), 0.45), 1.6)
				nm *= miter_scale
			else:
				nm = seg_norms[i]
		v_l[i] = pts[i] + nm * hws[i]
		v_r[i] = pts[i] - nm * hws[i]

	for i in range(n - 1):
		if hws[i + 1] <= 0.05:
			_draw_tri(v_l[i], v_r[i], pts[i + 1], cols[i], cols[i], cols[i + 1])
		else:
			_draw_quad_pair(v_l[i], v_r[i], v_l[i + 1], v_r[i + 1], cols[i], cols[i + 1])


func _draw_ice_crystal(center: Vector2, radius: float, col: Color, angle: float, is_snowflake: bool) -> void:
	if radius <= 0.5 or col.a <= 0.005:
		return
	var core_col: Color = Color(0.96, 0.99, 1.0, col.a)
	var edge_col: Color = col
	if is_snowflake:
		var inner_r: float = radius * 0.28
		var step: float = TAU / 6.0
		for k in range(6):
			var a_tip: float = angle + float(k) * step
			var a_prev: float = a_tip - step * 0.5
			var a_next: float = a_tip + step * 0.5
			var p_tip := center + Vector2(cos(a_tip), sin(a_tip)) * radius
			var p_prev := center + Vector2(cos(a_prev), sin(a_prev)) * inner_r
			var p_next := center + Vector2(cos(a_next), sin(a_next)) * inner_r
			_draw_tri(center, p_prev, p_tip, core_col, edge_col, edge_col)
			_draw_tri(center, p_tip, p_next, core_col, edge_col, edge_col.darkened(0.18))
	else:
		var dir := Vector2(cos(angle), sin(angle))
		var perp := Vector2(-dir.y, dir.x)
		var p_f := center + dir * (radius * 1.45)
		var p_b := center - dir * (radius * 1.25)
		var p_l := center + perp * (radius * 0.52)
		var p_r := center - perp * (radius * 0.52)
		var shade := edge_col.darkened(0.24)
		shade.a = col.a * 0.92
		_draw_tri(center, p_f, p_l, core_col, core_col, edge_col)
		_draw_tri(center, p_l, p_b, core_col, edge_col, shade)
		_draw_tri(center, p_b, p_r, core_col, shade, shade)
		_draw_tri(center, p_r, p_f, core_col, edge_col, core_col)


func _draw_spark_bolt(center: Vector2, dir: Vector2, length: float, col: Color, kink: float) -> void:
	if length <= 1.0 or col.a <= 0.005:
		return
	var perp := Vector2(-dir.y, dir.x)
	var p0 := center - dir * (length * 0.55)
	var p1 := center + perp * (length * 0.24 * kink)
	var p2 := center + dir * (length * 0.55)
	var tip_col := Color(col.r, col.g, col.b, col.a * 0.20)
	var hot_col := Color(0.95, 0.99, 1.0, col.a)
	var pts: Array[Vector2] = [p0, p1, p2]
	var hws: Array[float] = [0.25, clampf(length * 0.14, 0.9, 1.9), 0.25]
	var cols: Array[Color] = [tip_col, hot_col, tip_col]
	_draw_tapered_stroke(pts, hws, cols)


func reset_color() -> void:
	tail_color = base_tail_color
	mid_color = base_mid_color
	head_color = base_head_color
	tail_style = Globals.MaxPowerTailStyle.OFF


func set_hue(h: float) -> void:
	tail_color = base_tail_color
	mid_color = base_mid_color
	head_color = base_head_color
	tail_color.h = fposmod(h * 1.5, 1.0)
	mid_color.h = fposmod(h * 1.2, 1.0)
	head_color.h = fposmod(h, 1.0)
	mid_color.v = minf(mid_color.v + 0.1, 1.0)
	head_color.v = minf(head_color.v + 0.1, 1.0)


func _subdivide_polyline(clean_pts: Array[Vector2], raw_total: float, target_step: float, max_verts: int = 36, max_dist_frac: float = 1.0) -> Dictionary:
	var max_dist: float = raw_total * clampf(max_dist_frac, 0.05, 1.0)
	var step_size: float = maxf(target_step, max_dist / float(maxi(max_verts - 1, 2)))
	var pts: Array[Vector2] = [clean_pts[0]]
	var dists: Array[float] = [0.0]
	var is_corner: Array[bool] = [true]
	var acc: float = 0.0

	for i in range(clean_pts.size() - 1):
		var p0 := clean_pts[i]
		var p1 := clean_pts[i + 1]
		var seg_len := p0.distance_to(p1)
		if seg_len <= 0.001:
			continue
		var clipped_end: bool = false
		var eff_len: float = seg_len
		var eff_p1: Vector2 = p1
		if acc + seg_len >= max_dist:
			eff_len = maxf(max_dist - acc, 0.0)
			if eff_len <= 0.001:
				break
			eff_p1 = p0.lerp(p1, eff_len / seg_len)
			clipped_end = true

		var sub_count: int = maxi(1, int(ceil(eff_len / step_size)))
		for s in range(1, sub_count + 1):
			var frac: float = float(s) / float(sub_count)
			pts.append(p0.lerp(eff_p1, frac))
			dists.append(acc + eff_len * frac)
			is_corner.append(s == sub_count)
		acc += eff_len
		if clipped_end:
			break

	return {"pts": pts, "dists": dists, "is_corner": is_corner}


func _build_ribbon_geometry(pts: Array[Vector2], hws_l: Array[float], hws_r: Array[float]) -> Dictionary:
	var n := pts.size()
	var dirs: Array[Vector2] = []
	var norms: Array[Vector2] = []
	var lens: Array[float] = []
	dirs.resize(n - 1)
	norms.resize(n - 1)
	lens.resize(n - 1)

	for i in range(n - 1):
		var v := pts[i + 1] - pts[i]
		var l := v.length()
		var d := v / maxf(l, 0.0001)
		dirs[i] = d
		norms[i] = Vector2(-d.y, d.x)
		lens[i] = l

	var seg_s_l: Array[Vector2] = []
	var seg_s_r: Array[Vector2] = []
	var seg_e_l: Array[Vector2] = []
	var seg_e_r: Array[Vector2] = []
	seg_s_l.resize(n - 1)
	seg_s_r.resize(n - 1)
	seg_e_l.resize(n - 1)
	seg_e_r.resize(n - 1)

	var corner_tris: Array[Dictionary] = []
	var hairpin_arcs: Array[Dictionary] = []

	# Head base (wide end behind the puck)
	seg_s_l[0] = pts[0] + norms[0] * hws_l[0]
	seg_s_r[0] = pts[0] - norms[0] * hws_r[0]

	# Tail tip (sharp triangular point)
	seg_e_l[n - 2] = pts[n - 1]
	seg_e_r[n - 2] = pts[n - 1]

	for i in range(1, n - 1):
		var d_in := dirs[i - 1]
		var d_out := dirs[i]
		var n_in := norms[i - 1]
		var n_out := norms[i]
		var hw_l := hws_l[i]
		var hw_r := hws_r[i]
		var dot_val := d_in.dot(d_out)
		var cross_val := d_in.cross(d_out)

		if dot_val > 0.9995:
			var l_pt := pts[i] + n_out * hw_l
			var r_pt := pts[i] - n_out * hw_r
			seg_e_l[i - 1] = l_pt
			seg_e_r[i - 1] = r_pt
			seg_s_l[i] = l_pt
			seg_s_r[i] = r_pt
		elif dot_val < -0.75:
			var hw := (hw_l + hw_r) * 0.5
			seg_e_l[i - 1] = pts[i] + n_in * hw
			seg_e_r[i - 1] = pts[i] - n_in * hw
			seg_s_l[i] = pts[i] + n_out * hw
			seg_s_r[i] = pts[i] - n_out * hw

			var outer_in := -n_in if cross_val >= 0.0 else n_in
			var outer_out := -n_out if cross_val >= 0.0 else n_out
			var a0 := outer_in.angle()
			var a1 := outer_out.angle()
			var da := angle_difference(a0, a1)
			if absf(da) < 0.001:
				da = PI if cross_val >= 0.0 else -PI
			var mid_angle := a0 + da * 0.5
			if Vector2(cos(mid_angle), sin(mid_angle)).dot(d_in) < 0.0:
				da = (da - TAU) if da > 0.0 else (da + TAU)
			hairpin_arcs.append({
				"idx": i,
				"center": pts[i],
				"a0": a0,
				"da": da,
				"hw": hw,
				"outer_is_right": cross_val >= 0.0,
			})
		else:
			var hw := (hw_l + hw_r) * 0.5
			var bis := (n_in + n_out).normalized()
			var cos_half := maxf(bis.dot(n_in), 0.2)
			var miter_len := hw / cos_half
			var proj := absf((bis * miter_len).dot(d_in))
			var max_proj := minf(lens[i - 1], lens[i]) * 0.9
			var inner_len := miter_len
			if proj > max_proj and proj > 0.0001:
				inner_len = miter_len * (max_proj / proj)

			if cross_val > 0.0:
				var inner_pt := pts[i] + bis * inner_len
				seg_e_l[i - 1] = inner_pt
				seg_s_l[i] = inner_pt
				if miter_len <= hw * 2.0:
					var outer_pt := pts[i] - bis * miter_len
					seg_e_r[i - 1] = outer_pt
					seg_s_r[i] = outer_pt
				else:
					var o1 := pts[i] - n_in * hw
					var o2 := pts[i] - n_out * hw
					seg_e_r[i - 1] = o1
					seg_s_r[i] = o2
					corner_tris.append({"idx": i, "a": inner_pt, "b": o1, "c": o2, "outer_is_right": true})
			else:
				var inner_pt := pts[i] - bis * inner_len
				seg_e_r[i - 1] = inner_pt
				seg_s_r[i] = inner_pt
				if miter_len <= hw * 2.0:
					var outer_pt := pts[i] + bis * miter_len
					seg_e_l[i - 1] = outer_pt
					seg_s_l[i] = outer_pt
				else:
					var o1 := pts[i] + n_in * hw
					var o2 := pts[i] + n_out * hw
					seg_e_l[i - 1] = o1
					seg_s_l[i] = o2
					corner_tris.append({"idx": i, "a": inner_pt, "b": o1, "c": o2, "outer_is_right": false})

	return {
		"dirs": dirs,
		"norms": norms,
		"seg_s_l": seg_s_l,
		"seg_s_r": seg_s_r,
		"seg_e_l": seg_e_l,
		"seg_e_r": seg_e_r,
		"corner_tris": corner_tris,
		"hairpin_arcs": hairpin_arcs,
	}


func _sample_flame_color(t: float, c0: Color, c1: Color, c2: Color, c3: Color) -> Color:
	var c: Color
	if t < 0.35:
		c = c0.lerp(c1, t / 0.35)
	elif t < 0.72:
		c = c1.lerp(c2, (t - 0.35) / 0.37)
	else:
		c = c2.lerp(c3, (t - 0.72) / 0.28)
	c.a *= _current_alpha
	return c


func _draw_flame_layer(
	clean_pts: Array[Vector2],
	raw_total: float,
	width_mult: float,
	length_frac: float,
	taper_exp: float,
	wave_amp: float,
	wave_freq: float,
	wave_speed: float,
	sway_amp: float,
	phase_offset: float,
	c0: Color,
	c1: Color,
	c2: Color,
	c3: Color
) -> void:
	var sub := _subdivide_polyline(clean_pts, raw_total, 20.0, 32, length_frac)
	var pts: Array[Vector2] = sub["pts"]
	var dists: Array[float] = sub["dists"]
	var is_corner: Array[bool] = sub["is_corner"]
	var n := pts.size()
	if n < 2:
		return
	var total: float = dists[n - 1]
	if total < 1.0:
		return

	# Subtle lateral flame sway on non-corner interior points so the fire licks dynamically
	if sway_amp > 0.001:
		var swayed_pts: Array[Vector2] = pts.duplicate()
		for i in range(1, n - 1):
			if is_corner[i]:
				continue
			var seg_dir: Vector2 = (pts[i + 1] - pts[i - 1]).normalized()
			var seg_norm := Vector2(-seg_dir.y, seg_dir.x)
			var t: float = dists[i] / total
			var env: float = sin(t * PI) * (0.35 + 0.65 * t)
			var sway: float = sin(dists[i] * 0.036 - _anim_time * (wave_speed * 0.72) + phase_offset) * sway_amp * env
			swayed_pts[i] = pts[i] + seg_norm * sway
		pts = swayed_pts

	var base_hw: float = base_width * 0.5 * width_mult
	var hws_l: Array[float] = []
	var hws_r: Array[float] = []
	var cols: Array[Color] = []
	hws_l.resize(n)
	hws_r.resize(n)
	cols.resize(n)

	for i in range(n):
		var t: float = dists[i] / total
		var d: float = dists[i]
		var base_taper: float = pow(maxf(1.0 - t, 0.0), taper_exp)
		var env: float = sin(clampf(t, 0.0, 1.0) * PI)
		var w1_l: float = sin(d * wave_freq - _anim_time * wave_speed + phase_offset)
		var w2_l: float = sin(d * wave_freq * 2.05 - _anim_time * (wave_speed * 1.47) + phase_offset + 1.4)
		var w1_r: float = sin(d * (wave_freq * 1.07) - _anim_time * (wave_speed * 0.93) + phase_offset + 2.5)
		var w2_r: float = sin(d * (wave_freq * 1.92) - _anim_time * (wave_speed * 1.38) + phase_offset + 4.1)

		var mod_l: float = 1.0 + wave_amp * env * (0.62 * w1_l + 0.38 * w2_l)
		var mod_r: float = 1.0 + wave_amp * env * (0.62 * w1_r + 0.38 * w2_r)
		if i == 0:
			var head_pulse: float = 1.0 + 0.09 * sin(_anim_time * 30.0 + phase_offset)
			hws_l[i] = base_hw * head_pulse
			hws_r[i] = base_hw * head_pulse
		else:
			hws_l[i] = maxf(base_hw * base_taper * mod_l, 0.0)
			hws_r[i] = maxf(base_hw * base_taper * mod_r, 0.0)
		cols[i] = _sample_flame_color(t, c0, c1, c2, c3)

	var geom := _build_ribbon_geometry(pts, hws_l, hws_r)
	var seg_s_l: Array[Vector2] = geom["seg_s_l"]
	var seg_s_r: Array[Vector2] = geom["seg_s_r"]
	var seg_e_l: Array[Vector2] = geom["seg_e_l"]
	var seg_e_r: Array[Vector2] = geom["seg_e_r"]

	for arc in geom["hairpin_arcs"]:
		var col: Color = cols[int(arc["idx"])]
		var center: Vector2 = arc["center"]
		var a0: float = float(arc["a0"])
		var da: float = float(arc["da"])
		var hw: float = float(arc["hw"])
		var steps := 5
		for k in range(steps):
			var t0 := a0 + da * (float(k) / float(steps))
			var t1 := a0 + da * (float(k + 1) / float(steps))
			var p_a := center + Vector2(cos(t0), sin(t0)) * hw
			var p_b := center + Vector2(cos(t1), sin(t1)) * hw
			_draw_tri(center, p_a, p_b, col, col, col)

	for ct in geom["corner_tris"]:
		var col: Color = cols[int(ct["idx"])]
		_draw_tri(ct["a"], ct["b"], ct["c"], col, col, col)

	for i in range(n - 1):
		var cs := cols[i]
		var ce := cols[i + 1]
		if i == n - 2:
			_draw_tri(seg_s_l[i], seg_s_r[i], seg_e_l[i], cs, cs, ce)
		else:
			_draw_quad_pair(seg_s_l[i], seg_s_r[i], seg_e_l[i], seg_e_r[i], cs, ce)


func _draw_flame_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	# Soft outer heat aura around the puck head
	var head_dir := (clean_pts[1] - clean_pts[0]).normalized()
	var head_center := clean_pts[0] + head_dir * 2.5
	var pulse: float = 1.0 + 0.12 * sin(_anim_time * 34.0)
	_draw_radial_glow(
		head_center,
		base_width * 1.15 * pulse,
		Color(1.0, 0.36, 0.02, 0.42 * _current_alpha),
		Color(0.95, 0.12, 0.0, 0.0),
		12
	)

	# Layer 0: Wide soft outer heat halo
	_draw_flame_layer(
		clean_pts, raw_total,
		1.95, 1.0, 0.80, 0.24, 0.042, 22.0, 2.2, 0.0,
		Color(1.0, 0.28, 0.02, 0.34),
		Color(0.92, 0.10, 0.01, 0.22),
		Color(0.68, 0.03, 0.0, 0.10),
		Color(0.40, 0.01, 0.0, 0.0)
	)

	# Layer 1: Main roaring red-orange flame body
	_draw_flame_layer(
		clean_pts, raw_total,
		1.50, 1.0, 0.72, 0.38, 0.056, 28.0, 3.6, 0.7,
		Color(1.0, 0.36, 0.02, 0.94),
		Color(0.95, 0.15, 0.01, 0.84),
		Color(0.72, 0.04, 0.01, 0.44),
		Color(0.38, 0.01, 0.0, 0.0)
	)

	# Layer 2: Mid blazing orange-gold flame tongue
	_draw_flame_layer(
		clean_pts, raw_total,
		1.00, 0.80, 0.76, 0.34, 0.068, 34.0, 2.6, 2.1,
		Color(1.0, 0.76, 0.08, 0.96),
		Color(1.0, 0.46, 0.02, 0.84),
		Color(0.96, 0.16, 0.01, 0.45),
		Color(0.85, 0.06, 0.0, 0.0)
	)

	# Layer 3: White-hot golden inner core
	_draw_flame_layer(
		clean_pts, raw_total,
		0.52, 0.50, 0.82, 0.24, 0.085, 40.0, 1.4, 3.8,
		Color(1.0, 0.99, 0.78, 0.98),
		Color(1.0, 0.90, 0.28, 0.86),
		Color(1.0, 0.62, 0.06, 0.44),
		Color(1.0, 0.36, 0.02, 0.0)
	)

	# Blazing head flame core hugging the puck
	_draw_radial_glow(
		clean_pts[0] + head_dir * 1.5,
		base_width * 0.56 * pulse,
		Color(1.0, 0.97, 0.68, 0.90 * _current_alpha),
		Color(1.0, 0.42, 0.02, 0.0),
		10
	)


func _sample_rainbow_band_color(band_idx: int, dist: float, t: float) -> Color:
	var base_c: Color = RAINBOW_BANDS[band_idx]
	var shimmer: float = 0.10 * sin(dist * 0.045 - _anim_time * 18.0 + float(band_idx) * 0.65)
	var c := base_c.lightened(maxf(shimmer, 0.0)) if shimmer >= 0.0 else base_c.darkened(-shimmer * 0.45)
	c.a = _current_alpha * 0.94 * pow(maxf(1.0 - t, 0.0), 0.58)
	return c


func _draw_rainbow_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	var sub := _subdivide_polyline(clean_pts, raw_total, 26.0, 34, 1.0)
	var pts: Array[Vector2] = sub["pts"]
	var dists: Array[float] = sub["dists"]
	var is_corner: Array[bool] = sub["is_corner"]
	var n := pts.size()
	if n < 2:
		return
	var total: float = dists[n - 1]
	if total < 1.0:
		return

	# Subtle flowing wave along non-corner interior points
	var waved_pts: Array[Vector2] = pts.duplicate()
	for i in range(1, n - 1):
		if is_corner[i]:
			continue
		var seg_dir: Vector2 = (pts[i + 1] - pts[i - 1]).normalized()
		var seg_norm := Vector2(-seg_dir.y, seg_dir.x)
		var t: float = dists[i] / total
		var wave: float = sin(dists[i] * 0.030 - _anim_time * 16.0) * 2.2 * sin(t * PI)
		waved_pts[i] = pts[i] + seg_norm * wave
	pts = waved_pts

	var base_hw: float = base_width * 0.5 * 1.45
	var hws: Array[float] = []
	hws.resize(n)
	for i in range(n):
		var t: float = dists[i] / total
		hws[i] = base_hw * pow(maxf(1.0 - t, 0.0), 0.78)

	var geom := _build_ribbon_geometry(pts, hws, hws)
	var seg_s_l: Array[Vector2] = geom["seg_s_l"]
	var seg_s_r: Array[Vector2] = geom["seg_s_r"]
	var seg_e_l: Array[Vector2] = geom["seg_e_l"]
	var seg_e_r: Array[Vector2] = geom["seg_e_r"]

	var band_count: int = RAINBOW_BANDS.size()

	# Prismatic head glow hugging the puck
	var head_dir := (pts[1] - pts[0]).normalized()
	var head_hue: float = fposmod(_anim_time * 1.6, 1.0)
	var head_glow_col := Color.from_hsv(head_hue, 0.75, 1.0, 0.45 * _current_alpha)
	_draw_radial_glow(pts[0] + head_dir * 2.0, base_width * 1.05, head_glow_col, Color(head_glow_col.r, head_glow_col.g, head_glow_col.b, 0.0), 12)

	# Draw hairpin bounce arcs with rainbow bands
	for arc in geom["hairpin_arcs"]:
		var idx: int = int(arc["idx"])
		var t: float = dists[idx] / total
		var center: Vector2 = arc["center"]
		var a0: float = float(arc["a0"])
		var da: float = float(arc["da"])
		var hw: float = float(arc["hw"])
		var outer_is_right: bool = bool(arc["outer_is_right"])
		var steps := 5
		for k in range(steps):
			var ang0 := a0 + da * (float(k) / float(steps))
			var ang1 := a0 + da * (float(k + 1) / float(steps))
			var dir0 := Vector2(cos(ang0), sin(ang0))
			var dir1 := Vector2(cos(ang1), sin(ang1))
			# Half the bands sit on the outer side of the ribbon centerline
			var half_bands: int = band_count >> 1
			for hb in range(half_bands):
				var r0: float = hw * (float(hb) / float(half_bands))
				var r1: float = hw * (float(hb + 1) / float(half_bands))
				var b_idx: int = (half_bands + hb) if outer_is_right else (half_bands - 1 - hb)
				var b_col: Color = _sample_rainbow_band_color(b_idx, dists[idx], t)
				if hb == 0:
					_draw_tri(center, center + dir0 * r1, center + dir1 * r1, b_col, b_col, b_col)
				else:
					_draw_quad_pair(
						center + dir0 * r0, center + dir0 * r1,
						center + dir1 * r0, center + dir1 * r1,
						b_col, b_col
					)

	# Draw sharp miter bevel corners with rainbow stripes
	for ct in geom["corner_tris"]:
		var idx: int = int(ct["idx"])
		var t: float = dists[idx] / total
		var a: Vector2 = ct["a"]
		var b_pt: Vector2 = ct["b"]
		var c_pt: Vector2 = ct["c"]
		var outer_is_right: bool = bool(ct["outer_is_right"])
		for b in range(band_count):
			var u0: float = float(b) / float(band_count)
			var u1: float = float(b + 1) / float(band_count)
			var b_idx: int = b if outer_is_right else (band_count - 1 - b)
			var b_col: Color = _sample_rainbow_band_color(b_idx, dists[idx], t)
			if b == 0:
				_draw_tri(a, a.lerp(b_pt, u1), a.lerp(c_pt, u1), b_col, b_col, b_col)
			else:
				_draw_quad_pair(
					a.lerp(b_pt, u0), a.lerp(b_pt, u1),
					a.lerp(c_pt, u0), a.lerp(c_pt, u1),
					b_col, b_col
				)

	# Draw 6 parallel rainbow bands from head to tail
	for i in range(n - 1):
		var sl := seg_s_l[i]
		var sr := seg_s_r[i]
		var el := seg_e_l[i]
		var er := seg_e_r[i]
		var t0: float = dists[i] / total
		var t1: float = dists[i + 1] / total
		var is_last: bool = (i == n - 2)

		for b in range(band_count):
			var u0: float = float(b) / float(band_count)
			var u1: float = float(b + 1) / float(band_count)
			var b_sl := sl.lerp(sr, u0)
			var b_sr := sl.lerp(sr, u1)
			var cs := _sample_rainbow_band_color(b, dists[i], t0)
			var ce := _sample_rainbow_band_color(b, dists[i + 1], t1)
			if is_last:
				_draw_tri(b_sl, b_sr, el, cs, cs, ce)
			else:
				var b_el := el.lerp(er, u0)
				var b_er := el.lerp(er, u1)
				_draw_quad_pair(b_sl, b_sr, b_el, b_er, cs, ce)


func _draw_lightning_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	var head_dir := (clean_pts[1] - clean_pts[0]).normalized()
	var head_center := clean_pts[0] + head_dir * 2.0
	var zap_pulse: float = 1.0 + 0.16 * sin(_anim_time * 48.0)

	# Outer electric plasma halo around puck head
	_draw_radial_glow(
		head_center,
		base_width * 1.20 * zap_pulse,
		Color(0.14, 0.54, 1.0, 0.48 * _current_alpha),
		Color(0.06, 0.22, 0.90, 0.0),
		12
	)

	# Layer 0: Deep electric-blue plasma corridor (high contrast against white ice)
	_draw_flame_layer(
		clean_pts, raw_total,
		1.65, 1.0, 0.78, 0.22, 0.064, 32.0, 1.6, 0.0,
		Color(0.12, 0.42, 1.0, 0.46),
		Color(0.08, 0.24, 0.88, 0.32),
		Color(0.05, 0.12, 0.58, 0.14),
		Color(0.02, 0.06, 0.35, 0.0)
	)

	# Layer 1: Inner electric-cyan plasma sheath
	_draw_flame_layer(
		clean_pts, raw_total,
		0.84, 0.88, 0.82, 0.30, 0.082, 42.0, 1.2, 1.9,
		Color(0.55, 0.94, 1.0, 0.78),
		Color(0.18, 0.64, 1.0, 0.56),
		Color(0.08, 0.30, 0.92, 0.22),
		Color(0.04, 0.14, 0.65, 0.0)
	)

	# Crackling jagged lightning arcs along the trajectory
	var sub := _subdivide_polyline(clean_pts, raw_total, 18.0, 34, 1.0)
	var pts: Array[Vector2] = sub["pts"]
	var dists: Array[float] = sub["dists"]
	var is_corner: Array[bool] = sub["is_corner"]
	var n: int = pts.size()
	if n >= 2:
		var total: float = maxf(dists[n - 1], 1.0)
		var step_tick: int = int(floor(_anim_time * 26.0))

		# Precompute per-vertex normals for lateral bolt zig-zag
		var norms: Array[Vector2] = []
		norms.resize(n)
		for i in range(n):
			var d: Vector2
			if i == 0:
				d = (pts[1] - pts[0]).normalized()
			elif i == n - 1:
				d = (pts[n - 1] - pts[n - 2]).normalized()
			else:
				d = (pts[i + 1] - pts[i - 1]).normalized()
			norms[i] = Vector2(-d.y, d.x)

		# Secondary electric blue-cyan bolt (wider zig-zag, drawn behind primary)
		for b in [1, 0]:
			var bolt_pts: Array[Vector2] = []
			var bolt_hws: Array[float] = []
			var bolt_cols: Array[Color] = []
			bolt_pts.resize(n)
			bolt_hws.resize(n)
			bolt_cols.resize(n)

			var amp_scale: float = 0.88 if b == 0 else 1.28
			var base_stroke: float = 2.6 if b == 0 else 1.85
			for i in range(n):
				var t: float = dists[i] / total
				var fade: float = pow(maxf(1.0 - t, 0.0), 0.55)
				var jitter: float = 0.0
				if i > 0 and i < n - 1:
					var h: float = _hash_signed(float(i) * 12.9898 + float(step_tick) * 7.233 + float(b) * 31.7)
					var env: float = sin(t * PI) * (0.45 + 0.55 * (1.0 - t))
					var corner_damp: float = 0.25 if is_corner[i] else 1.0
					jitter = h * base_width * amp_scale * env * corner_damp
				bolt_pts[i] = pts[i] + norms[i] * jitter
				bolt_hws[i] = base_stroke * (0.20 + 0.80 * fade) if i < n - 1 else 0.0
				var c: Color
				if b == 0:
					c = Color(0.97, 0.99, 1.0, 0.98).lerp(Color(0.38, 0.86, 1.0, 0.88), minf(t * 1.35, 1.0))
				else:
					c = Color(0.50, 0.90, 1.0, 0.86).lerp(Color(0.16, 0.44, 1.0, 0.72), minf(t * 1.2, 1.0))
				c.a *= _current_alpha * fade
				bolt_cols[i] = c

			_draw_tapered_stroke(bolt_pts, bolt_hws, bolt_cols)

			# Small branching lightning forks off primary bolt
			if b == 0 and n >= 5:
				for i in range(2, n - 2):
					var branch_roll: float = _hash_signed(float(i) * 19.31 + float(step_tick) * 5.71)
					if absf(branch_roll) < 0.62:
						continue
					var t: float = dists[i] / total
					if t > 0.82:
						continue
					var fade: float = pow(maxf(1.0 - t, 0.0), 0.6) * _current_alpha
					var seg_dir: Vector2 = (pts[i + 1] - pts[i]).normalized()
					var side: float = 1.0 if branch_roll > 0.0 else -1.0
					var fork_dir: Vector2 = (seg_dir * 0.65 + norms[i] * (side * 0.76)).normalized()
					var fork_perp := Vector2(-fork_dir.y, fork_dir.x)
					var fork_len: float = base_width * (1.15 + 0.75 * absf(branch_roll)) * (1.0 - t * 0.55)
					var fp0: Vector2 = bolt_pts[i]
					var fp1: Vector2 = fp0 + fork_dir * (fork_len * 0.52) + fork_perp * (side * fork_len * 0.18)
					var fp2: Vector2 = fp0 + fork_dir * fork_len - fork_perp * (side * fork_len * 0.10)
					var f_pts: Array[Vector2] = [fp0, fp1, fp2]
					var f_hws: Array[float] = [1.5, 0.9, 0.0]
					var f_cols: Array[Color] = [
						Color(0.92, 0.98, 1.0, 0.92 * fade),
						Color(0.38, 0.84, 1.0, 0.68 * fade),
						Color(0.14, 0.52, 1.0, 0.0),
					]
					_draw_tapered_stroke(f_pts, f_hws, f_cols)

	# Intense electric white-cyan head arc core
	_draw_radial_glow(
		clean_pts[0] + head_dir * 1.5,
		base_width * 0.54 * zap_pulse,
		Color(0.96, 0.99, 1.0, 0.94 * _current_alpha),
		Color(0.24, 0.74, 1.0, 0.0),
		10
	)


func _draw_frost_layer(
	clean_pts: Array[Vector2],
	raw_total: float,
	width_mult: float,
	length_frac: float,
	taper_exp: float,
	spike_amp: float,
	spike_freq: float,
	phase_offset: float,
	c0: Color,
	c1: Color,
	c2: Color,
	c3: Color
) -> void:
	var sub := _subdivide_polyline(clean_pts, raw_total, 16.0, 36, length_frac)
	var pts: Array[Vector2] = sub["pts"]
	var dists: Array[float] = sub["dists"]
	var n: int = pts.size()
	if n < 2:
		return
	var total: float = dists[n - 1]
	if total < 1.0:
		return

	var base_hw: float = base_width * 0.5 * width_mult
	var hws_l: Array[float] = []
	var hws_r: Array[float] = []
	var cols: Array[Color] = []
	hws_l.resize(n)
	hws_r.resize(n)
	cols.resize(n)

	for i in range(n):
		var t: float = dists[i] / total
		var d: float = dists[i]
		var base_taper: float = pow(maxf(1.0 - t, 0.0), taper_exp)
		var env: float = sin(clampf(t, 0.0, 1.0) * PI)
		# Crisp sawtooth/crystalline icicle facets (sharp ridges instead of soft waves)
		var phase_l: float = fposmod(d * spike_freq - _anim_time * 3.5 + phase_offset, 2.0)
		var phase_r: float = fposmod(d * (spike_freq * 1.13) - _anim_time * 3.1 + phase_offset + 0.9, 2.0)
		var tri_l: float = (1.0 - absf(phase_l - 1.0)) * 2.0 - 1.0
		var tri_r: float = (1.0 - absf(phase_r - 1.0)) * 2.0 - 1.0
		# Sharpen peaks into crisp crystal spikes
		var spike_l: float = signf(tri_l) * pow(absf(tri_l), 0.70)
		var spike_r: float = signf(tri_r) * pow(absf(tri_r), 0.70)

		if i == 0:
			hws_l[i] = base_hw
			hws_r[i] = base_hw
		else:
			hws_l[i] = maxf(base_hw * base_taper * (1.0 + spike_amp * env * spike_l), 0.0)
			hws_r[i] = maxf(base_hw * base_taper * (1.0 + spike_amp * env * spike_r), 0.0)
		cols[i] = _sample_flame_color(t, c0, c1, c2, c3)

	var geom := _build_ribbon_geometry(pts, hws_l, hws_r)
	var seg_s_l: Array[Vector2] = geom["seg_s_l"]
	var seg_s_r: Array[Vector2] = geom["seg_s_r"]
	var seg_e_l: Array[Vector2] = geom["seg_e_l"]
	var seg_e_r: Array[Vector2] = geom["seg_e_r"]

	for arc in geom["hairpin_arcs"]:
		var col: Color = cols[int(arc["idx"])]
		var center: Vector2 = arc["center"]
		var a0: float = float(arc["a0"])
		var da: float = float(arc["da"])
		var hw: float = float(arc["hw"])
		var steps := 5
		for k in range(steps):
			var t0 := a0 + da * (float(k) / float(steps))
			var t1 := a0 + da * (float(k + 1) / float(steps))
			var p_a := center + Vector2(cos(t0), sin(t0)) * hw
			var p_b := center + Vector2(cos(t1), sin(t1)) * hw
			_draw_tri(center, p_a, p_b, col, col, col)

	for ct in geom["corner_tris"]:
		var col: Color = cols[int(ct["idx"])]
		_draw_tri(ct["a"], ct["b"], ct["c"], col, col, col)

	for i in range(n - 1):
		var cs := cols[i]
		var ce := cols[i + 1]
		if i == n - 2:
			_draw_tri(seg_s_l[i], seg_s_r[i], seg_e_l[i], cs, cs, ce)
		else:
			_draw_quad_pair(seg_s_l[i], seg_s_r[i], seg_e_l[i], seg_e_r[i], cs, ce)


func _draw_frost_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	var head_dir := (clean_pts[1] - clean_pts[0]).normalized()
	var head_center := clean_pts[0] + head_dir * 2.0

	# Arctic glacier mist aura around puck head
	_draw_radial_glow(
		head_center,
		base_width * 1.15,
		Color(0.08, 0.48, 0.86, 0.44 * _current_alpha),
		Color(0.18, 0.72, 0.98, 0.0),
		12
	)

	# Layer 0: Deep glacier-blue frost shadow (strong contrast on white ice)
	_draw_frost_layer(
		clean_pts, raw_total,
		1.78, 1.0, 0.78, 0.34, 0.044, 0.0,
		Color(0.05, 0.30, 0.66, 0.56),
		Color(0.08, 0.42, 0.78, 0.40),
		Color(0.14, 0.56, 0.88, 0.18),
		Color(0.22, 0.70, 0.96, 0.0)
	)

	# Layer 1: Faceted ice-crystal body with jagged icicle edges
	_draw_frost_layer(
		clean_pts, raw_total,
		1.28, 0.96, 0.74, 0.54, 0.062, 0.8,
		Color(0.32, 0.80, 1.0, 0.92),
		Color(0.14, 0.56, 0.90, 0.82),
		Color(0.07, 0.34, 0.74, 0.44),
		Color(0.04, 0.20, 0.54, 0.0)
	)

	# Layer 2: Razor-sharp frozen white-cyan inner crystal core
	_draw_frost_layer(
		clean_pts, raw_total,
		0.56, 0.72, 0.82, 0.30, 0.080, 1.7,
		Color(0.95, 0.99, 1.0, 0.96),
		Color(0.68, 0.93, 1.0, 0.84),
		Color(0.30, 0.78, 1.0, 0.40),
		Color(0.14, 0.56, 0.92, 0.0)
	)

	# Shimmering crystalline glints embedded along the frost ribbon
	var sub := _subdivide_polyline(clean_pts, raw_total, 42.0, 14, 0.88)
	var g_pts: Array[Vector2] = sub["pts"]
	var g_dists: Array[float] = sub["dists"]
	var gn: int = g_pts.size()
	if gn >= 2:
		var g_total: float = maxf(g_dists[gn - 1], 1.0)
		for i in range(1, gn - 1):
			var t: float = g_dists[i] / g_total
			var seg_dir: Vector2 = (g_pts[i + 1] - g_pts[i - 1]).normalized()
			var seg_norm := Vector2(-seg_dir.y, seg_dir.x)
			var offset_side: float = _hash_signed(float(i) * 23.17 + 4.1) * base_width * 0.36 * (1.0 - t)
			var twinkle: float = 0.60 + 0.40 * sin(_anim_time * 10.0 + float(i) * 2.1)
			var g_col := Color(0.86, 0.97, 1.0, _current_alpha * (1.0 - t) * 0.85 * twinkle)
			var g_rad: float = (4.2 - 1.8 * t) * twinkle
			_draw_ice_crystal(g_pts[i] + seg_norm * offset_side, g_rad, g_col, seg_dir.angle() + float(i) * 0.5, i % 2 == 0)

	# Crisp rotating frost star at puck head
	_draw_ice_crystal(
		clean_pts[0] + head_dir * 1.5,
		base_width * 0.62,
		Color(0.76, 0.95, 1.0, 0.92 * _current_alpha),
		_anim_time * 2.2,
		true
	)


func _draw_galaxy_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	var head_dir := (clean_pts[1] - clean_pts[0]).normalized()
	var head_center := clean_pts[0] + head_dir * 2.0
	var pulse: float = 1.0 + 0.10 * sin(_anim_time * 16.0)

	# Cosmic violet-magenta head aura
	_draw_radial_glow(
		head_center,
		base_width * 1.28 * pulse,
		Color(0.52, 0.14, 0.92, 0.52 * _current_alpha),
		Color(0.14, 0.04, 0.36, 0.0),
		12
	)

	# Layer 0: Deep cosmic void-indigo backdrop (dramatic contrast on white ice)
	_draw_flame_layer(
		clean_pts, raw_total,
		1.82, 1.0, 0.72, 0.16, 0.032, 10.0, 2.0, 0.0,
		Color(0.10, 0.04, 0.28, 0.90),
		Color(0.15, 0.05, 0.36, 0.82),
		Color(0.09, 0.03, 0.24, 0.48),
		Color(0.04, 0.01, 0.12, 0.0)
	)

	# Layer 1: Braided magenta-violet nebula stream A
	_draw_flame_layer(
		clean_pts, raw_total,
		0.86, 0.94, 0.76, 0.24, 0.044, 15.0, 4.4, 0.0,
		Color(0.96, 0.24, 0.82, 0.84),
		Color(0.68, 0.16, 0.94, 0.70),
		Color(0.38, 0.10, 0.74, 0.34),
		Color(0.18, 0.04, 0.44, 0.0)
	)

	# Layer 2: Braided cyan-cosmic nebula stream B (opposite phase helix)
	_draw_flame_layer(
		clean_pts, raw_total,
		0.74, 0.88, 0.78, 0.22, 0.044, 15.0, 4.4, PI,
		Color(0.24, 0.88, 1.0, 0.80),
		Color(0.26, 0.50, 0.98, 0.64),
		Color(0.30, 0.20, 0.80, 0.28),
		Color(0.14, 0.08, 0.46, 0.0)
	)

	# Layer 3: Luminous starlight-gold inner comet core
	_draw_flame_layer(
		clean_pts, raw_total,
		0.36, 0.54, 0.84, 0.14, 0.060, 20.0, 1.0, 1.2,
		Color(1.0, 0.97, 0.84, 0.96),
		Color(0.98, 0.78, 1.0, 0.74),
		Color(0.60, 0.36, 1.0, 0.30),
		Color(0.32, 0.14, 0.76, 0.0)
	)

	# Embedded twinkling starfield inside the cosmic ribbon
	var sub := _subdivide_polyline(clean_pts, raw_total, 30.0, 18, 0.94)
	var s_pts: Array[Vector2] = sub["pts"]
	var s_dists: Array[float] = sub["dists"]
	var sn: int = s_pts.size()
	if sn >= 2:
		var s_total: float = maxf(s_dists[sn - 1], 1.0)
		for i in range(1, sn - 1):
			var t: float = s_dists[i] / s_total
			var seg_dir: Vector2 = (s_pts[i + 1] - s_pts[i - 1]).normalized()
			var seg_norm := Vector2(-seg_dir.y, seg_dir.x)
			var lateral: float = _hash_signed(float(i) * 37.91 + 1.3) * base_width * 0.62 * pow(maxf(1.0 - t, 0.0), 0.65)
			var twinkle: float = 0.55 + 0.45 * sin(_anim_time * 14.0 + float(i) * 2.7)
			var star_c: Color = GALAXY_STAR_COLORS[i % GALAXY_STAR_COLORS.size()]
			star_c.a = _current_alpha * pow(maxf(1.0 - t, 0.0), 0.55) * 0.95 * twinkle
			var star_r: float = (4.0 - 1.5 * t) * twinkle
			_draw_sparkle_star(s_pts[i] + seg_norm * lateral, star_r, star_c, float(i) * 0.7 + _anim_time * 1.4)

	# Bright starlight head core hugging the puck
	_draw_radial_glow(
		clean_pts[0] + head_dir * 1.5,
		base_width * 0.56 * pulse,
		Color(1.0, 0.96, 0.82, 0.94 * _current_alpha),
		Color(0.84, 0.32, 1.0, 0.0),
		10
	)


func _draw_particles() -> void:
	if _particles.is_empty():
		return
	for p in _particles:
		var age: float = float(p["age"])
		var lifetime: float = maxf(float(p["lifetime"]), 0.001)
		var life_t: float = clampf(age / lifetime, 0.0, 1.0)
		var inv_t: float = 1.0 - life_t
		var pos: Vector2 = p["pos"]
		var size: float = float(p["size"]) * (0.45 + 0.55 * inv_t)
		var p_style: int = int(p["style"])

		if p_style == Globals.MaxPowerTailStyle.FLAME:
			var col: Color
			if life_t < 0.28:
				col = Color(1.0, 0.96, 0.55, 0.95).lerp(Color(1.0, 0.55, 0.04, 0.90), life_t / 0.28)
			elif life_t < 0.68:
				col = Color(1.0, 0.55, 0.04, 0.90).lerp(Color(0.92, 0.14, 0.01, 0.65), (life_t - 0.28) / 0.40)
			else:
				col = Color(0.92, 0.14, 0.01, 0.65).lerp(Color(0.45, 0.02, 0.0, 0.0), (life_t - 0.68) / 0.32)
			var vel: Vector2 = p["vel"]
			var dir: Vector2 = vel.normalized() if vel.length_squared() > 1.0 else Vector2.RIGHT
			var perp := Vector2(-dir.y, dir.x)
			var tip_f := pos + dir * (size * 1.45)
			var tip_b := pos - dir * (size * 1.15)
			var side_l := pos + perp * (size * 0.65)
			var side_r := pos - perp * (size * 0.65)
			var hot := col.lightened(0.25)
			_draw_tri(tip_f, side_l, side_r, hot, col, col)
			_draw_tri(tip_b, side_r, side_l, Color(col.r, col.g * 0.5, 0.0, col.a * 0.55), col, col)
		elif p_style == Globals.MaxPowerTailStyle.RAINBOW:
			var band_idx: int = clampi(int(p.get("band", 0)), 0, RAINBOW_BANDS.size() - 1)
			var phase: float = float(p.get("phase", 0.0))
			var twinkle: float = 0.68 + 0.32 * sin(_anim_time * 24.0 + phase)
			var col: Color = RAINBOW_BANDS[band_idx].lightened(0.22)
			col.a = inv_t * inv_t * 0.95 * twinkle
			_draw_sparkle_star(pos, size * twinkle, col, phase * 0.25 + _anim_time * 2.5)
		elif p_style == Globals.MaxPowerTailStyle.LIGHTNING:
			var vel: Vector2 = p["vel"]
			var dir: Vector2 = vel.normalized() if vel.length_squared() > 1.0 else Vector2.RIGHT
			var phase: float = float(p.get("phase", 0.0))
			var flicker: float = 0.65 + 0.35 * sin(_anim_time * 60.0 + phase)
			var col := Color(0.52, 0.92, 1.0, inv_t * 0.96 * flicker)
			_draw_spark_bolt(pos, dir, size * (0.75 + 0.45 * inv_t), col, float(p.get("kink", 1.0)))
		elif p_style == Globals.MaxPowerTailStyle.FROST:
			var phase: float = float(p.get("phase", 0.0))
			var spin: float = float(p.get("spin", 1.5))
			var is_sf: bool = bool(p.get("is_snowflake", true))
			var glint: float = 0.72 + 0.28 * sin(_anim_time * 16.0 + phase)
			var col := Color(0.32, 0.80, 1.0, inv_t * inv_t * 0.95 * glint)
			_draw_ice_crystal(pos, size * glint, col, phase + _anim_time * spin, is_sf)
		elif p_style == Globals.MaxPowerTailStyle.GALAXY:
			var c_idx: int = clampi(int(p.get("color_idx", 0)), 0, GALAXY_STAR_COLORS.size() - 1)
			var phase: float = float(p.get("phase", 0.0))
			var twinkle: float = 0.58 + 0.42 * sin(_anim_time * 18.0 + phase)
			var col: Color = GALAXY_STAR_COLORS[c_idx]
			col.a = inv_t * inv_t * 0.96 * twinkle
			_draw_sparkle_star(pos, size * twinkle, col, phase * 0.4 + _anim_time * 2.0)


func _draw_standard_trail(clean_pts: Array[Vector2], raw_total: float) -> void:
	# Inject a gradient midpoint vertex so long straight segments still show mid_color
	var mid_dist := raw_total * mid_stop
	var pts: Array[Vector2] = [clean_pts[0]]
	var dists: Array[float] = [0.0]
	var acc: float = 0.0
	var mid_inserted: bool = false
	for i in range(clean_pts.size() - 1):
		var p0 := clean_pts[i]
		var p1 := clean_pts[i + 1]
		var seg_len := p0.distance_to(p1)
		if not mid_inserted and acc + seg_len > mid_dist + 2.0 and acc < mid_dist - 2.0:
			var frac := (mid_dist - acc) / maxf(seg_len, 0.0001)
			pts.append(p0.lerp(p1, frac))
			dists.append(mid_dist)
			mid_inserted = true
		acc += seg_len
		pts.append(p1)
		dists.append(acc)

	var n := pts.size()
	var total := dists[n - 1]
	var base_hw := base_width * 0.5

	var hws: Array[float] = []
	var cols: Array[Color] = []
	hws.resize(n)
	cols.resize(n)
	for i in range(n):
		var t := dists[i] / total
		hws[i] = base_hw * (1.0 - t)
		cols[i] = _sample_color(t)

	var geom := _build_ribbon_geometry(pts, hws, hws)
	var seg_s_l: Array[Vector2] = geom["seg_s_l"]
	var seg_s_r: Array[Vector2] = geom["seg_s_r"]
	var seg_e_l: Array[Vector2] = geom["seg_e_l"]
	var seg_e_r: Array[Vector2] = geom["seg_e_r"]

	for arc in geom["hairpin_arcs"]:
		var col: Color = cols[int(arc["idx"])]
		var center: Vector2 = arc["center"]
		var a0: float = float(arc["a0"])
		var da: float = float(arc["da"])
		var hw: float = float(arc["hw"])
		var steps := 5
		for k in range(steps):
			var t0 := a0 + da * (float(k) / float(steps))
			var t1 := a0 + da * (float(k + 1) / float(steps))
			var p_a := center + Vector2(cos(t0), sin(t0)) * hw
			var p_b := center + Vector2(cos(t1), sin(t1)) * hw
			_draw_tri(center, p_a, p_b, col, col, col)

	for ct in geom["corner_tris"]:
		var col: Color = cols[int(ct["idx"])]
		_draw_tri(ct["a"], ct["b"], ct["c"], col, col, col)

	# Draw segments from head to tail
	for i in range(n - 1):
		var cs := cols[i]
		var ce := cols[i + 1]
		if i == n - 2:
			_draw_tri(seg_s_l[i], seg_s_r[i], seg_e_l[i], cs, cs, ce)
		else:
			_draw_quad_pair(seg_s_l[i], seg_s_r[i], seg_e_l[i], seg_e_r[i], cs, ce)


func _draw() -> void:
	var has_ribbon: bool = _points.size() >= 2 and _current_alpha > 0.005
	if not has_ribbon and _particles.is_empty():
		return

	if has_ribbon:
		# Clean out any near-duplicate consecutive vertices
		var clean_pts: Array[Vector2] = [_points[0]]
		for i in range(1, _points.size() - 1):
			if _points[i].distance_to(clean_pts[clean_pts.size() - 1]) > MIN_POINT_SPACING:
				clean_pts.append(_points[i])
		var tail_pt := _points[_points.size() - 1]
		if tail_pt.distance_to(clean_pts[clean_pts.size() - 1]) > MIN_POINT_SPACING:
			clean_pts.append(tail_pt)
		elif clean_pts.size() >= 2:
			clean_pts[clean_pts.size() - 1] = tail_pt

		if clean_pts.size() >= 2:
			var raw_total: float = 0.0
			for i in range(clean_pts.size() - 1):
				raw_total += clean_pts[i].distance_to(clean_pts[i + 1])
			if raw_total >= 1.0:
				match tail_style:
					Globals.MaxPowerTailStyle.FLAME:
						_draw_flame_trail(clean_pts, raw_total)
					Globals.MaxPowerTailStyle.RAINBOW:
						_draw_rainbow_trail(clean_pts, raw_total)
					Globals.MaxPowerTailStyle.LIGHTNING:
						_draw_lightning_trail(clean_pts, raw_total)
					Globals.MaxPowerTailStyle.FROST:
						_draw_frost_trail(clean_pts, raw_total)
					Globals.MaxPowerTailStyle.GALAXY:
						_draw_galaxy_trail(clean_pts, raw_total)
					_:
						_draw_standard_trail(clean_pts, raw_total)

	_draw_particles()
