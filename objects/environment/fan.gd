class_name Fan
extends Node3D

@export var side: bool = false
var missing: bool = false
var stand_until: int = 0
var base_y: float = 0.0
var phase_offset: float = 0.0
var body_mesh: MeshInstance3D = null
var head_mesh: MeshInstance3D = null


func _ready() -> void:
	var pop: float = StatBook.TEAMS[Globals.home_team_index].get("popularity", 0.85)
	if randf() > pop:
		missing = true
		visible = false
		return

	base_y = position.y
	phase_offset = randf() * TAU

	var is_home_fan: bool = randf() < 0.72
	var col: Color
	if is_home_fan:
		col = StatBook.TEAMS[Globals.home_team_index]["body_color"]
	elif randf() < 0.5:
		col = StatBook.TEAMS[Globals.away_team_index]["body_color"]
	else:
		col = Color.from_hsv(randf(), randf_range(0.25, 0.6), randf_range(0.45, 0.85))

	var torso_mat := StandardMaterial3D.new()
	torso_mat.albedo_color = col
	torso_mat.roughness = 0.75

	body_mesh = MeshInstance3D.new()
	var bm := CapsuleMesh.new()
	bm.radius = 0.24
	bm.height = 0.72
	body_mesh.mesh = bm
	body_mesh.position = Vector3(0.0, 0.38, 0.0)
	body_mesh.material_override = torso_mat
	add_child(body_mesh)

	var skin_arr: Array[Color] = Globals.random_skin_tone()
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = skin_arr[0]
	head_mat.roughness = 0.7

	head_mesh = MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.19
	hm.height = 0.38
	head_mesh.mesh = hm
	head_mesh.position = Vector3(0.0, 0.90, 0.0)
	head_mesh.material_override = head_mat
	add_child(head_mesh)


func stand(duration_ticks: int = 180) -> void:
	if missing:
		return
	stand_until = maxi(stand_until, Globals.ticks + duration_ticks)


func _process(_delta: float) -> void:
	if missing:
		return
	if Globals.ticks < stand_until:
		var hop: float = absf(sin(float(Globals.ticks) * 0.22 + phase_offset)) * 0.32
		position.y = base_y + 0.25 + hop
	else:
		position.y = lerpf(position.y, base_y, 0.15)
