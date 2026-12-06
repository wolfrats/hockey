class_name IceSpray3D
extends Node3D

var particles: Array[Dictionary] = []
var lifetime: float = 0.45
var age: float = 0.0
var spray_dir: Vector3 = Vector3.UP


func setup(origin: Vector3, direction: Vector3, count: int = 12, speed: float = 4.0) -> void:
	global_position = origin
	spray_dir = direction.normalized() if direction.length_squared() > 0.001 else Vector3.UP

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.97, 1.0, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.2

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 0.08)

	for _i in range(count):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		add_child(mi)
		var jitter := Vector3(randf_range(-0.65, 0.65), randf_range(0.35, 1.15), randf_range(-0.65, 0.65))
		var vel: Vector3 = (spray_dir * 0.7 + jitter).normalized() * randf_range(speed * 0.5, speed * 1.15)
		particles.append({"node": mi, "vel": vel})


func _process(delta: float) -> void:
	age += delta
	if age >= lifetime:
		queue_free()
		return
	var s: float = maxf(0.01, 1.0 - (age / lifetime))
	for p in particles:
		var n: MeshInstance3D = p["node"]
		var v: Vector3 = p["vel"]
		v.y -= 9.8 * delta
		n.position += v * delta
		if n.position.y < 0.02:
			n.position.y = 0.02
			v.y = 0.0
		n.scale = Vector3.ONE * s
		p["vel"] = v
