class_name DroppedStick
extends Node3D

var velocity: Vector3 = Vector3.ZERO
var angular_vel_y: float = 0.0
var on_ice: bool = false
var _accent_color: Color = Color(0.20, 0.65, 1.0)
var _stripe_mat: StandardMaterial3D = null


func _ready() -> void:
	_build_stick_mesh()


func _build_stick_mesh() -> void:
	# Lie flat on the ice (XZ plane) using the exact same sculpted shaft & curved blade as Stick3D!
	var assembly := Node3D.new()
	assembly.name = "StickAssembly"
	assembly.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	add_child(assembly)

	var shaft_pivot := Node3D.new()
	shaft_pivot.position = Vector3(-0.70, 0.0, 0.0)
	shaft_pivot.rotation_degrees = Vector3(0.0, 0.0, -90.0)
	_stripe_mat = Stick3D.build_shaft_visuals(shaft_pivot, _accent_color)
	assembly.add_child(shaft_pivot)

	var blade_root := Node3D.new()
	# Attach blade heel (-0.24, 0.025) seamlessly to shaft base (-0.70, 0) at authentic 132-deg hockey lie angle
	blade_root.position = Vector3(-0.880, -0.162, 0.0)
	blade_root.rotation_degrees = Vector3(0.0, 0.0, -132.0)
	Stick3D.build_blade_visuals(blade_root)
	assembly.add_child(blade_root)


func set_team_accent(col: Color) -> void:
	_accent_color = col
	if _stripe_mat != null:
		_stripe_mat.albedo_color = col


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
