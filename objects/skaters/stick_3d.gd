class_name Stick3D
extends Node3D

# Physical stick constants (meters / rad/s)
const MIN_REACH: float = 0.82
const MAX_REACH: float = 1.88
const DEFAULT_REACH: float = 1.28
const BLADE_LENGTH: float = 0.60
const BLADE_HEIGHT: float = 0.22
const BLADE_THICKNESS: float = 0.09
const BLADE_CENTER_Y: float = 0.11

const MAX_ANG_SPEED: float = 17.5
const MAX_RADIAL_SPEED: float = 9.0
const MOMENTUM_TRANSFER_SCALE: float = 0.35
const SUBSTEPS: int = 5

var owner_skater = null # Skater

# Control targets (world-space XZ angle = atan2(z, x), reach in meters, loft 0..1)
var target_angle: float = 0.0
var target_reach: float = DEFAULT_REACH
var target_loft: float = 0.0

# Current simulated stick state
var current_angle: float = 0.0
var current_reach: float = DEFAULT_REACH
var current_loft: float = 0.0
var angular_velocity: float = 0.0
var radial_velocity: float = 0.0

var prev_blade_center: Vector3 = Vector3.ZERO
var prev_heel: Vector3 = Vector3.ZERO
var prev_toe: Vector3 = Vector3.ZERO
var has_prev_pose: bool = false

# Visual & physics nodes
var blade_body: AnimatableBody3D = null
var blade_visual: MeshInstance3D = null
var blade_toe_cap: MeshInstance3D = null
var shaft_visual: MeshInstance3D = null
var aim_reticle: MeshInstance3D = null
var aim_reticle_mat: StandardMaterial3D = null
var stick_visible: bool = true

var _sound_cd: float = 0.0


func _ready() -> void:
	top_level = true
	_build_stick_nodes()


func _build_stick_nodes() -> void:
	# 3D blade pivot node (physics contact with Puck is resolved continuously via sub-stepped 3D sweep below)
	blade_body = AnimatableBody3D.new()
	blade_body.name = "BladeBody"
	blade_body.collision_layer = 16
	blade_body.collision_mask = 0
	blade_body.sync_to_physics = false
	var bphys := PhysicsMaterial.new()
	bphys.friction = 0.35
	bphys.bounce = 0.06
	blade_body.physics_material_override = bphys

	var bcol := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(BLADE_LENGTH, BLADE_HEIGHT, BLADE_THICKNESS)
	bcol.shape = bshape
	blade_body.add_child(bcol)

	var tape_mat := StandardMaterial3D.new()
	tape_mat.albedo_color = Color(0.11, 0.11, 0.13)
	tape_mat.roughness = 0.85

	var tape_stripe_mat := StandardMaterial3D.new()
	tape_stripe_mat.albedo_color = Color(0.92, 0.92, 0.94)
	tape_stripe_mat.roughness = 0.75

	blade_visual = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(BLADE_LENGTH, BLADE_HEIGHT * 0.82, BLADE_THICKNESS * 0.65)
	blade_visual.mesh = bm
	blade_visual.material_override = tape_mat
	blade_body.add_child(blade_visual)

	blade_toe_cap = MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.14, BLADE_HEIGHT * 0.84, BLADE_THICKNESS * 0.72)
	blade_toe_cap.mesh = tm
	blade_toe_cap.position = Vector3(BLADE_LENGTH * 0.36, 0.0, 0.0)
	blade_toe_cap.material_override = tape_stripe_mat
	blade_body.add_child(blade_toe_cap)

	add_child(blade_body)

	# Stick shaft connecting skater hands down to blade heel
	shaft_visual = MeshInstance3D.new()
	shaft_visual.name = "StickShaft"
	var sm := BoxMesh.new()
	sm.size = Vector3(0.042, 0.042, 1.0)
	shaft_visual.mesh = sm
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.62, 0.45, 0.26)
	shaft_mat.roughness = 0.45
	shaft_visual.material_override = shaft_mat
	add_child(shaft_visual)

	# Subtle ice-surface reticle for human-controlled skaters
	aim_reticle = MeshInstance3D.new()
	aim_reticle.name = "StickReticle"
	aim_reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring := TorusMesh.new()
	ring.inner_radius = 0.16
	ring.outer_radius = 0.22
	ring.rings = 18
	ring.ring_segments = 8
	aim_reticle.mesh = ring
	aim_reticle_mat = StandardMaterial3D.new()
	aim_reticle_mat.albedo_color = Color(0.25, 0.90, 1.0, 0.55)
	aim_reticle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aim_reticle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aim_reticle.material_override = aim_reticle_mat
	aim_reticle.visible = false
	add_child(aim_reticle)


func snap_to_angle(world_angle: float, reach: float = DEFAULT_REACH) -> void:
	target_angle = world_angle
	current_angle = world_angle
	target_reach = clampf(reach, MIN_REACH, MAX_REACH)
	current_reach = target_reach
	angular_velocity = 0.0
	radial_velocity = 0.0
	has_prev_pose = false
	_update_visual_and_body(true)


func set_stick_active(active: bool) -> void:
	stick_visible = active
	visible = active
	if blade_body:
		var col := blade_body.get_child(0) as CollisionShape3D
		if col:
			col.set_deferred("disabled", not active)


func get_blade_world_position() -> Vector3:
	if owner_skater == null or not is_instance_valid(owner_skater):
		return global_position
	var origin: Vector3 = owner_skater.global_position
	var radial := Vector3(cos(current_angle), 0.0, sin(current_angle))
	return Vector3(origin.x, 0.0, origin.z) + radial * current_reach + Vector3(0.0, BLADE_CENTER_Y, 0.0)


func step_physics(delta: float, is_human: bool, can_collide: bool) -> void:
	if owner_skater == null or not is_instance_valid(owner_skater):
		return
	if _sound_cd > 0.0:
		_sound_cd = maxf(0.0, _sound_cd - delta)

	if not stick_visible:
		if aim_reticle:
			aim_reticle.visible = false
		has_prev_pose = false
		return

	var shot_mult: float = 1.0
	if owner_skater.statbook != null:
		shot_mult = clampf(owner_skater.statbook.shot_power, 0.85, 1.35)

	# Smooth spring-damper angular and radial stick motion (fast & punchy, never teleports!)
	var max_ang: float = MAX_ANG_SPEED * (1.0 + current_loft * 0.18) * sqrt(shot_mult)
	var angle_err: float = wrapf(target_angle - current_angle, -PI, PI)
	var desired_ang_vel: float = clampf(angle_err * 18.0, -max_ang, max_ang)
	angular_velocity = lerpf(angular_velocity, desired_ang_vel, clampf(delta * 24.0, 0.0, 1.0))
	current_angle = wrapf(current_angle + angular_velocity * delta, -PI, PI)

	var clamped_reach: float = clampf(target_reach, MIN_REACH, MAX_REACH)
	var reach_err: float = clamped_reach - current_reach
	var desired_rad_vel: float = clampf(reach_err * 18.0, -MAX_RADIAL_SPEED, MAX_RADIAL_SPEED)
	radial_velocity = lerpf(radial_velocity, desired_rad_vel, clampf(delta * 22.0, 0.0, 1.0))
	current_reach = clampf(current_reach + radial_velocity * delta, MIN_REACH, MAX_REACH)

	current_loft = lerpf(current_loft, clampf(target_loft, 0.0, 1.0), clampf(delta * 16.0, 0.0, 1.0))

	_update_visual_and_body(false)

	# Show target reticle for human player
	if aim_reticle:
		aim_reticle.visible = is_human and can_collide
		if aim_reticle.visible:
			var o: Vector3 = owner_skater.global_position
			var tr := Vector3(cos(target_angle), 0.0, sin(target_angle)) * clamped_reach
			aim_reticle.global_position = Vector3(o.x + tr.x, 0.02, o.z + tr.z)
			if aim_reticle_mat:
				var base_c: Color = Color(0.25, 0.90, 1.0, 0.55)
				var loft_c: Color = Color(1.0, 0.72, 0.15, 0.85)
				aim_reticle_mat.albedo_color = base_c.lerp(loft_c, current_loft)
				var s: float = 1.0 + current_loft * 0.35
				aim_reticle.scale = Vector3(s, 1.0, s)

	# Swept 3D physics stick-blade <-> puck contact resolution!
	var o_pos: Vector3 = owner_skater.global_position
	var radial := Vector3(cos(current_angle), 0.0, sin(current_angle))
	var curr_center := Vector3(o_pos.x, 0.0, o_pos.z) + radial * current_reach + Vector3(0.0, BLADE_CENTER_Y, 0.0)
	var curr_heel: Vector3 = curr_center - radial * (BLADE_LENGTH * 0.45)
	var curr_toe: Vector3 = curr_center + radial * (BLADE_LENGTH * 0.55)

	if can_collide and has_prev_pose:
		_resolve_swept_puck_contacts(delta, curr_heel, curr_toe, radial, shot_mult)

	prev_blade_center = curr_center
	prev_heel = curr_heel
	prev_toe = curr_toe
	has_prev_pose = true


func _update_visual_and_body(teleport: bool) -> void:
	if owner_skater == null or not is_instance_valid(owner_skater):
		return
	var o_pos: Vector3 = owner_skater.global_position
	var radial := Vector3(cos(current_angle), 0.0, sin(current_angle))
	var tangent := Vector3(-sin(current_angle), 0.0, cos(current_angle))
	var blade_pos := Vector3(o_pos.x, 0.0, o_pos.z) + radial * current_reach + Vector3(0.0, BLADE_CENTER_Y, 0.0)

	# Blade local X = radial (heel->toe), local Y = up (tilted by loft), local Z = tangent (blade face normal)
	var blade_basis := Basis(radial, Vector3.UP, tangent).orthonormalized()
	# Open/loft the blade face around its long X axis (tilting top back in direction of swing or open face)
	var swing_sign: float = -1.0 if angular_velocity < -0.5 else 1.0
	var loft_rad: float = current_loft * deg_to_rad(32.0) * swing_sign
	blade_basis = blade_basis.rotated(radial, loft_rad)

	if blade_body:
		var xform := Transform3D(blade_basis, blade_pos)
		if teleport:
			blade_body.global_transform = xform
		else:
			blade_body.global_transform = xform

	# Dynamic 3D stick shaft from skater's hands to blade heel
	if shaft_visual:
		var heel_pos: Vector3 = blade_pos - radial * (BLADE_LENGTH * 0.42) + Vector3(0.0, 0.04, 0.0)
		var hand_pos: Vector3 = Vector3(o_pos.x, 1.02, o_pos.z) + radial * 0.34
		var shaft_vec: Vector3 = heel_pos - hand_pos
		var shaft_len: float = maxf(0.25, shaft_vec.length())
		var mid: Vector3 = (hand_pos + heel_pos) * 0.5
		shaft_visual.global_position = mid
		var dir: Vector3 = shaft_vec / shaft_len
		var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		shaft_visual.look_at(heel_pos, up_ref)
		shaft_visual.scale = Vector3(1.0, 1.0, shaft_len)


func _resolve_swept_puck_contacts(delta: float, curr_heel: Vector3, curr_toe: Vector3, radial: Vector3, shot_mult: float) -> void:
	var pucks := get_tree().get_nodes_in_group("pucks")
	if pucks.is_empty():
		return

	var skater_id: int = owner_skater.get_instance_id()
	var skater_vel: Vector3 = owner_skater.linear_velocity
	var skater_xz := Vector3(owner_skater.global_position.x, 0.0, owner_skater.global_position.z)
	var hit_radius: float = Puck.PUCK_RADIUS + BLADE_THICKNESS * 0.55

	for node in pucks:
		if not (node is Puck):
			continue
		var puck: Puck = node as Puck
		if puck.freeze or not puck.colidable or not puck.visible:
			continue

		# Quick broadphase reject
		var p_pos: Vector3 = puck.global_position
		var rough_dist_sq: float = Vector2(p_pos.x - skater_xz.x, p_pos.z - skater_xz.z).length_squared()
		if rough_dist_sq > 9.5:
			continue

		# Vertical reach check (blade covers y in [0, BLADE_HEIGHT + 0.14])
		if p_pos.y > BLADE_HEIGHT + Puck.PUCK_HEIGHT * 0.5 + 0.12:
			continue

		if not puck.can_be_swept_by_skater(skater_id):
			continue

		# Sub-stepped sweep from prev segment to curr segment
		var hit_found: bool = false
		var hit_closest: Vector3 = Vector3.ZERO
		var hit_dist: float = INF
		var hit_t: float = 1.0

		for s in range(1, SUBSTEPS + 1):
			var t: float = float(s) / float(SUBSTEPS)
			var h_t: Vector3 = prev_heel.lerp(curr_heel, t)
			var toe_t: Vector3 = prev_toe.lerp(curr_toe, t)
			var c_pt: Vector3 = _closest_point_on_segment_xz(p_pos, h_t, toe_t)
			var d_xz: float = Vector2(p_pos.x - c_pt.x, p_pos.z - c_pt.z).length()
			if d_xz <= hit_radius:
				hit_found = true
				hit_closest = c_pt
				hit_dist = d_xz
				hit_t = t
				break

		if not hit_found:
			continue

		# Compute exact world velocity of the blade at contact point `hit_closest`
		var r_vec: Vector3 = Vector3(hit_closest.x - skater_xz.x, 0.0, hit_closest.z - skater_xz.z)
		var r_len: float = maxf(0.2, r_vec.length())
		var r_dir: Vector3 = r_vec / r_len
		var tan_dir := Vector3(-r_dir.z, 0.0, r_dir.x)
		var blade_sweep_vel: Vector3 = tan_dir * (angular_velocity * r_len) + r_dir * radial_velocity
		var blade_world_vel: Vector3 = Vector3(skater_vel.x, 0.0, skater_vel.z) + blade_sweep_vel

		var puck_vel_xz := Vector3(puck.linear_velocity.x, 0.0, puck.linear_velocity.z)
		var rel_vel: Vector3 = blade_world_vel - puck_vel_xz
		var swing_speed: float = blade_sweep_vel.length()
		var rel_speed: float = rel_vel.length()

		# Contact push-out normal from blade to puck
		var push_vec := Vector3(p_pos.x - hit_closest.x, 0.0, p_pos.z - hit_closest.z)
		var push_n: Vector3 = push_vec.normalized() if push_vec.length_squared() > 0.0001 else (rel_vel.normalized() if rel_speed > 0.1 else tan_dir)

		# Separate overlap gently so puck never clips through the blade
		var pen: float = hit_radius - hit_dist
		if pen > 0.002:
			puck.global_position.x += push_n.x * (pen + 0.004)
			puck.global_position.z += push_n.z * (pen + 0.004)

		# Decide cradling/pass-reception vs manual pass/shot/one-timer purely from physical blade velocity!
		if swing_speed < 4.8:
			# Tactile manual cradling & soft pass reception!
			# Cushion incoming passes onto the taped blade instead of bouncing them away
			var cushion_blend: float = clampf(delta * 26.0, 0.0, 0.85)
			if rel_speed > 5.0:
				# Fast incoming pass: absorb most energy softly onto the blade
				cushion_blend = 0.72
			var soft_blade_vel: Vector3 = Vector3(skater_vel.x, 0.0, skater_vel.z) + blade_sweep_vel * MOMENTUM_TRANSFER_SCALE
			var target_vel: Vector3 = soft_blade_vel + push_n * maxf(0.0, pen * 4.0)
			var blended_xz: Vector3 = puck_vel_xz.lerp(target_vel, cushion_blend)
			puck.linear_velocity = Vector3(blended_xz.x, puck.linear_velocity.y * 0.45, blended_xz.z)
			puck.register_touch(owner_skater, rel_speed * 0.4)
			if rel_speed > 2.5 and _sound_cd <= 0.0:
				_sound_cd = 0.12
				Globals.play_sound_at("HitSlow", p_pos, true)
		else:
			# Manual Pass / Wrist Shot / Slapshot / One-Timer — pure physical momentum transfer!
			var sweep_dir: Vector3 = blade_sweep_vel / maxf(swing_speed, 0.001)
			var hit_dir: Vector3 = sweep_dir
			if rel_speed > 0.5 and rel_vel.dot(sweep_dir) > 0.0:
				hit_dir = (sweep_dir * 0.72 + (rel_vel / rel_speed) * 0.28).normalized()

			# Combine swing speed with incoming closing speed for crisp one-timers!
			var closing_speed: float = maxf(0.0, (blade_world_vel - puck_vel_xz).dot(hit_dir))
			var effective_speed: float = maxf(swing_speed * 1.15, closing_speed)
			var flex_boost: float = 1.05 + clampf((swing_speed - 3.5) / 14.0, 0.0, 0.42)
			var out_speed: float = clampf(effective_speed * flex_boost * shot_mult * MOMENTUM_TRANSFER_SCALE, 2.2, 16.0)
			var new_vel_xz: Vector3 = hit_dir * out_speed + Vector3(skater_vel.x, 0.0, skater_vel.z) * 0.28

			# 3D Lift / Loft from open blade face (saucer passes & top-shelf snipes!)
			var vy: float = puck.linear_velocity.y
			if current_loft > 0.06 and out_speed > 3.0:
				var loft_rad: float = lerpf(deg_to_rad(8.0), deg_to_rad(28.0), current_loft)
				vy = clampf(out_speed * sin(loft_rad) * 0.72, 0.8, 6.2)
			elif out_speed > 9.5:
				# Natural slight rise on heavy slapshots
				vy = maxf(vy, clampf((out_speed - 9.0) * 0.16, 0.3, 1.5))

			puck.linear_velocity = Vector3(new_vel_xz.x, vy, new_vel_xz.z)
			puck.angular_velocity = Vector3(0.0, angular_velocity * 0.8, 0.0)
			puck.mark_swept_by_skater(skater_id, 0.075)
			puck.register_touch(owner_skater, out_speed)

			# Audio & visual juice scaled by physical impact speed
			if _sound_cd <= 0.0:
				_sound_cd = 0.08
				if out_speed >= 11.0:
					Globals.play_sound_at("HitFast", p_pos, true)
					_spawn_ice_spray(p_pos, hit_dir, 14, 4.2)
					if owner_skater.ghost != null and Globals.manager != null and Globals.manager.has_method("add_camera_shake"):
						Globals.manager.add_camera_shake(0.15)
				elif out_speed >= 6.5:
					Globals.play_sound_at("HitMedium", p_pos, true)
					_spawn_ice_spray(p_pos, hit_dir, 8, 2.8)
				else:
					Globals.play_sound_at("HitSlow", p_pos, true)


func _spawn_ice_spray(origin: Vector3, dir: Vector3, count: int, spd: float) -> void:
	if Globals.manager == null:
		return
	var spray := IceSpray3D.new()
	Globals.manager.add_child(spray)
	spray.setup(origin + Vector3(0.0, 0.06, 0.0), dir, count, spd)


func _closest_point_on_segment_xz(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var len_sq: float = ab.length_squared()
	if len_sq < 0.00001:
		return a
	var ap := Vector2(p.x - a.x, p.z - a.z)
	var t: float = clampf(ap.dot(ab) / len_sq, 0.0, 1.0)
	return Vector3(a.x + ab.x * t, a.y, a.z + ab.y * t)
