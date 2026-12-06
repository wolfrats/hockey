class_name DroppedStick
extends Node3D

var velocity: Vector3 = Vector3.ZERO
var angular_vel_y: float = 0.0
var on_ice: bool = false


func _init() -> void:
	_build_stick_mesh()


func _build_stick_mesh() -> void:
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.58, 0.42, 0.24)
	shaft_mat.roughness = 0.5

	var tape_mat := StandardMaterial3D.new()
	tape_mat.albedo_color = Color(0.12, 0.12, 0.14)
	tape_mat.roughness = 0.85

	var shaft := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(1.55, 0.045, 0.035)
	shaft.mesh = sm
	shaft.material_override = shaft_mat
	add_child(shaft)

	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.045, 0.14)
	blade.mesh = bm
	blade.position = Vector3(0.84, 0.0, 0.08)
	blade.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	blade.material_override = tape_mat
	add_child(blade)


func launch(start_ground_pos: Vector3, outward_x: float, _facing_right: bool = true) -> void:
	global_position = Vector3(start_ground_pos.x, 0.75, start_ground_pos.z)
	on_ice = false
	var dir_xz := Vector2(outward_x * randf_range(0.5, 1.0), randf_range(-0.85, 0.85)).normalized()
	var spd: float = randf_range(4.2, 6.8)
	velocity = Vector3(dir_xz.x * spd, randf_range(1.6, 3.0), dir_xz.y * spd)
	angular_vel_y = (-1.0 if randf() < 0.5 else 1.0) * randf_range(4.0, 9.0)


func _physics_process(delta: float) -> void:
	if global_position.y > 0.04 or velocity.y > 0.0:
		velocity.y -= 14.0 * delta
		global_position.y += velocity.y * delta
		if global_position.y <= 0.04:
			global_position.y = 0.04
			on_ice = true
			if absf(velocity.y) > 1.2:
				velocity.y = -velocity.y * 0.25
			else:
				velocity.y = 0.0

	var horiz := Vector2(velocity.x, velocity.z)
	if horiz.length_squared() > 0.001:
		global_position.x += velocity.x * delta
		global_position.z += velocity.z * delta
		var drag: float = 2.4 if on_ice else 0.4
		horiz *= exp(-drag * delta)
		if on_ice:
			var sp: float = maxf(0.0, horiz.length() - 2.2 * delta)
			horiz = horiz.normalized() * sp if sp > 0.05 else Vector2.ZERO
		velocity.x = horiz.x
		velocity.z = horiz.y

		var max_x: float = Globals.RINK_HALF_LENGTH - 1.2
		var max_z: float = Globals.RINK_HALF_WIDTH - 1.2
		if absf(global_position.x) > max_x:
			global_position.x = clampf(global_position.x, -max_x, max_x)
			velocity.x = -velocity.x * 0.4
		if absf(global_position.z) > max_z:
			global_position.z = clampf(global_position.z, -max_z, max_z)
			velocity.z = -velocity.z * 0.4

	rotation.y += angular_vel_y * delta
	angular_vel_y *= exp(-(3.2 if on_ice else 0.5) * delta)


func fade_and_free(duration: float = 0.6) -> void:
	if duration <= 0.0 or not is_inside_tree():
		queue_free()
		return
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(0.01, 0.01, 0.01), duration)
	tw.tween_callback(queue_free)
