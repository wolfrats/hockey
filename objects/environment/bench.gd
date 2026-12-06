extends Area3D

@export var home: bool = true

var bench_visuals: Array = []


func _ready() -> void:
	collision_layer = 32
	collision_mask = 12 # Skaters (4) + Goalies (8)
	monitoring = true
	if not body_entered.is_connected(_on_bench_body_entered):
		body_entered.connect(_on_bench_body_entered)

	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6.2, 2.2, 1.5)
		col.shape = box
		add_child(col)

	var team_index: int = Globals.home_team_index if home else Globals.away_team_index
	var team_data: Dictionary = StatBook.TEAMS[team_index]
	var composition: Array = team_data["composition"]
	var count: int = composition.size()
	var colors: Dictionary = Globals.get_team_colors(team_index, home)

	for i in range(count):
		var stats_type = composition[i]
		var holder := Node3D.new()
		holder.name = "BenchSkater%d" % (i + 1)
		var offset_x: float = (float(i) - float(count - 1) * 0.5) * 1.15
		holder.position = Vector3(offset_x, 0.35, -1.35)
		add_child(holder)

		var torso_mat := StandardMaterial3D.new()
		torso_mat.albedo_color = colors["jersey"]
		var head_mat := StandardMaterial3D.new()
		head_mat.albedo_color = colors["helmet"]
		var face_mat := StandardMaterial3D.new()
		var variants: Array = Globals.get_skater_variants(team_index, i)
		var prof: Dictionary = variants[1] if variants.size() >= 2 else (variants[0] if variants.size() == 1 else {})
		face_mat.albedo_color = Color.from_string(str(prof.get("skin", "")), Globals.skin_tone)

		var torso := MeshInstance3D.new()
		var tm := BoxMesh.new()
		var w_scale: float = 1.15 if stats_type == Stats.ClassTypes.HEAVY else (0.88 if stats_type == Stats.ClassTypes.LIGHT else 1.0)
		tm.size = Vector3(0.46 * w_scale, 0.56, 0.30)
		torso.mesh = tm
		torso.position = Vector3(0.0, 0.45, 0.0)
		torso.material_override = torso_mat
		holder.add_child(torso)

		var face := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.16
		fm.height = 0.32
		face.mesh = fm
		face.position = Vector3(0.0, 0.88, 0.0)
		face.material_override = face_mat
		holder.add_child(face)

		var helmet := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.18
		hm.height = 0.22
		helmet.mesh = hm
		helmet.position = Vector3(0.0, 0.96, 0.0)
		helmet.material_override = head_mat
		holder.add_child(helmet)

		bench_visuals.append({"holder": holder, "face_mat": face_mat})


func set_bench_skater_profile(slot_index: int, profile: Dictionary) -> void:
	if slot_index < 0 or slot_index >= bench_visuals.size():
		return
	var entry: Dictionary = bench_visuals[slot_index]
	var face_mat: StandardMaterial3D = entry.get("face_mat", null)
	if face_mat != null and not profile.is_empty():
		face_mat.albedo_color = Color.from_string(str(profile.get("skin", "")), Globals.skin_tone)


func _on_bench_body_entered(body: Node3D) -> void:
	if not (body is Skater) and not (body is Goalie):
		return

	if body is Goalie:
		var goalie: Goalie = body
		if goalie.home_team == home and not goalie.pulled:
			goalie.pull()
		return

	var skater: Skater = body
	if skater.home_team == home and skater.anim_state == "" and not skater.is_out_of_play():
		skater.start_bench_swap(self)
