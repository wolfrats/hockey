class_name Referee
extends RigidBody3D

var initial_position: Vector3 = Vector3(0.0, 0.0, -3.5)
var needs_reset: bool = false
var last_move: Vector3 = Vector3.RIGHT
var anim_state: String = ""
var target_pos: Vector3 = Vector3.ZERO
var health: float = 100.0
var knocked_over: int = 0
var delayed_penalty_active: bool = false
var fight_anim_override: String = ""
var fight_frame_override: int = -1
var fight_flip_override: int = 0

var cone_angle: float = PI / 3.0
var cone_radius: float = 9.5

var visual: SkaterVisual3D = null
var visual_yaw: float = 0.0
var sight_cone_mesh: MeshInstance3D = null
var sight_cone_mat: StandardMaterial3D = null
var delayed_label_3d: Label3D = null
var damage_flash_timer: float = 0.0
var damage_flash_color: Color = Color.WHITE
var shake_timer: float = 0.0


func _ready() -> void:
	add_to_group("referees")
	initial_position = Vector3(global_position.x, 0.0, global_position.z)
	target_pos = initial_position
	global_position = initial_position

	collision_layer = 4
	collision_mask = 13 # Ice/Boards(1) | Skaters(4) | Goalies(8) — doesn't accidentally block pucks!
	mass = 110.0
	gravity_scale = 0.0
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_y = true
	axis_lock_angular_z = true
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 2.0

	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.42
		cap.height = 1.75
		col.shape = cap
		col.position = Vector3(0.0, 0.875, 0.0)
		add_child(col)

	visual = SkaterVisual3D.new()
	visual.name = "Visual3D"
	add_child(visual)
	visual.build({}, null, true)

	_build_sight_cone_3d()

	delayed_label_3d = Label3D.new()
	delayed_label_3d.text = "! PENALTY !"
	delayed_label_3d.position = Vector3(0.0, 2.35, 0.0)
	delayed_label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	delayed_label_3d.font_size = 44
	delayed_label_3d.modulate = Color(1.0, 0.85, 0.1)
	delayed_label_3d.outline_size = 10
	delayed_label_3d.visible = false
	add_child(delayed_label_3d)


func _build_sight_cone_3d() -> void:
	sight_cone_mesh = MeshInstance3D.new()
	sight_cone_mesh.name = "SightCone3D"
	sight_cone_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var imm := ImmediateMesh.new()
	var segs: int = 12
	imm.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = -cone_angle * 0.5 + cone_angle * (float(i) / float(segs))
		var a1: float = -cone_angle * 0.5 + cone_angle * (float(i + 1) / float(segs))
		# Forward is +Z in local visual frame
		imm.surface_add_vertex(Vector3(0.0, 0.025, 0.0))
		imm.surface_add_vertex(Vector3(sin(a0) * cone_radius, 0.025, cos(a0) * cone_radius))
		imm.surface_add_vertex(Vector3(sin(a1) * cone_radius, 0.025, cos(a1) * cone_radius))
	imm.surface_end()
	sight_cone_mesh.mesh = imm

	sight_cone_mat = StandardMaterial3D.new()
	sight_cone_mat.albedo_color = Color(1.0, 1.0, 0.15, 0.16)
	sight_cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sight_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sight_cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sight_cone_mesh.material_override = sight_cone_mat
	add_child(sight_cone_mesh)


func get_skater_display() -> String:
	return "THE REFEREE"


func get_jersey_color() -> Color:
	return Color(0.85, 0.85, 0.88)


func set_delayed_penalty_signal(active: bool) -> void:
	delayed_penalty_active = active
	if delayed_label_3d:
		delayed_label_3d.visible = active
	if sight_cone_mat:
		sight_cone_mat.albedo_color = Color(1.0, 0.35, 0.0, 0.30) if active else Color(1.0, 1.0, 0.15, 0.16)


func set_shootout_hidden(hidden: bool) -> void:
	visible = not hidden
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col:
		col.set_deferred("disabled", hidden)
	set_deferred("freeze", hidden)


func take_damage(damage: float, color: Color = Color(1.0, 0.25, 0.25)) -> void:
	if knocked_over > Globals.ticks:
		return
	health -= damage
	damage_flash_color = color
	damage_flash_timer = 0.28
	if health <= 0.0:
		knocked_over = Globals.ticks + 120


func home() -> void:
	needs_reset = true


func shake() -> void:
	if knocked_over > Globals.ticks:
		return
	shake_timer = 0.45


func impulse(dx: float, dz: float) -> void:
	last_move = Vector3(dx, 0.0, dz)
	apply_central_force(last_move * mass * 18.0)


func is_in_cone(point: Vector3) -> bool:
	if knocked_over > Globals.ticks:
		return false
	var diff := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	if diff.length() > cone_radius:
		return false
	var fwd := Vector3(sin(visual_yaw), 0.0, cos(visual_yaw))
	var d_n: Vector3 = diff.normalized() if diff.length_squared() > 0.001 else fwd
	return acos(clampf(fwd.dot(d_n), -1.0, 1.0)) <= cone_angle * 0.5


func _physics_process(delta: float) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		return

	if anim_state == "fighting":
		linear_damp = 0.2
		if sight_cone_mesh:
			sight_cone_mesh.visible = false
		if delayed_label_3d:
			delayed_label_3d.visible = false
		if visual:
			if fight_flip_override != 0:
				visual_yaw = PI * 0.5 if fight_flip_override > 0 else -PI * 0.5
			visual.rotation.y = visual_yaw
			visual.animate(delta, Vector2(linear_velocity.x, linear_velocity.z).length(), "fighting", 0.0, false, false, false, fight_anim_override)
		return

	if knocked_over <= Globals.ticks and health < 100.0:
		health = minf(100.0, health + delta * 5.0)

	if knocked_over > Globals.ticks:
		linear_damp = 4.0
		if sight_cone_mesh:
			sight_cone_mesh.visible = false
		if visual:
			visual.animate(delta, 0.0, "", 0.0, true)
		return

	linear_damp = 2.0
	if sight_cone_mesh:
		sight_cone_mesh.visible = true

	if anim_state == "skating_around":
		if randf() < 0.05:
			impulse(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
	elif anim_state == "skate_to":
		var diff: Vector3 = target_pos - global_position
		diff.y = 0.0
		if diff.length() > 1.8:
			var dn: Vector3 = diff.normalized()
			impulse(dn.x * 0.9, dn.z * 0.9)
	else:
		var diff: Vector3 = target_pos - global_position
		diff.y = 0.0
		if diff.length() < 2.5 or randf() < 0.01:
			target_pos = Vector3(randf_range(-20.0, 20.0), 0.0, randf_range(-10.5, 10.5))
			diff = target_pos - global_position
			diff.y = 0.0
		if diff.length() > 0.5:
			var dn: Vector3 = diff.normalized()
			impulse(dn.x * 0.55, dn.z * 0.55)

	var hvel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	if hvel.length() > 0.35:
		visual_yaw = lerp_angle(visual_yaw, atan2(hvel.x, hvel.z), clampf(delta * 8.0, 0.0, 1.0))
	if visual:
		visual.rotation.y = visual_yaw
		if shake_timer > 0.0:
			shake_timer = maxf(0.0, shake_timer - delta)
			visual.position = Vector3(randf_range(-0.12, 0.12), 0.0, randf_range(-0.12, 0.12))
		else:
			visual.position = Vector3.ZERO
		visual.animate(delta, hvel.length(), anim_state, 0.0, false)
		if damage_flash_timer > 0.0:
			damage_flash_timer = maxf(0.0, damage_flash_timer - delta)
			visual.set_modulate_color(damage_flash_color)
		else:
			visual.set_modulate_color(Color.WHITE)
	if sight_cone_mesh:
		sight_cone_mesh.rotation.y = visual_yaw


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var trans: Transform3D = state.transform
	if absf(trans.origin.y) > 0.001:
		trans.origin.y = 0.0
		state.transform = trans
	state.linear_velocity.y = 0.0
	state.angular_velocity = Vector3.ZERO

	if anim_state == "fighting":
		return
	if anim_state == "lerping":
		trans = state.transform
		trans.origin = trans.origin.lerp(initial_position, 0.06)
		trans.origin.y = 0.0
		state.transform = trans
		state.linear_velocity = Vector3.ZERO
		return
	if needs_reset:
		trans = state.transform
		trans.origin = Vector3(initial_position.x, 0.0, initial_position.z)
		state.transform = trans
		state.linear_velocity = Vector3.ZERO
		needs_reset = false
		return
