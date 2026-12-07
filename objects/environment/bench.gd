extends Area3D

@export var home: bool = true

var bench_visuals: Array = []


func _add_bench_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, cast_shadows: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Globals.get_unit_box_mesh()
	mi.scale = size
	mi.position = pos
	mi.material_override = mat
	if not cast_shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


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

	# Share team jersey & helmet materials across all bench players for mobile efficiency
	var torso_mat := StandardMaterial3D.new()
	torso_mat.albedo_color = colors["jersey"]
	torso_mat.roughness = 0.80
	var helmet_mat := StandardMaterial3D.new()
	helmet_mat.albedo_color = colors["helmet"]
	helmet_mat.roughness = 0.42

	for i in range(count):
		var stats_type = composition[i]
		var holder := Node3D.new()
		holder.name = "BenchSkater%d" % (i + 1)
		var offset_x: float = (float(i) - float(count - 1) * 0.5) * 1.15
		holder.position = Vector3(offset_x, 0.25, -1.35)
		var w_scale: float = 1.15 if stats_type == Stats.ClassTypes.HEAVY else (0.86 if stats_type == Stats.ClassTypes.LIGHT else 1.0)
		holder.scale = Vector3(w_scale, 1.0, w_scale)
		add_child(holder)

		var variants: Array = Globals.get_skater_variants(team_index, i)
		var prof: Dictionary = variants[1] if variants.size() >= 2 else (variants[0] if variants.size() == 1 else {})
		var skin_col: Color = Color.from_string(str(prof.get("skin", "")), Globals.skin_tone)
		var nose_col: Color = Color.from_string(str(prof.get("nose", "")), Globals.derive_nose_color(skin_col))
		var eye_col: Color = Color.from_string(str(prof.get("eye", "")), Globals.eye_color)

		var face_mat := StandardMaterial3D.new()
		face_mat.albedo_color = skin_col
		face_mat.roughness = 0.75
		var nose_mat := StandardMaterial3D.new()
		nose_mat.albedo_color = nose_col
		nose_mat.roughness = 0.75
		var eye_mat := StandardMaterial3D.new()
		eye_mat.albedo_color = eye_col
		eye_mat.roughness = 0.35

		# Lightweight chibi bust matching the 2D-sprite skaters on ice
		_add_bench_box(holder, Vector3(0.56, 0.44, 0.38), Vector3(0.0, 0.62, 0.0), torso_mat, true)
		_add_bench_box(holder, Vector3(0.54, 0.46, 0.48), Vector3(0.0, 1.14, 0.02), face_mat, true)
		_add_bench_box(holder, Vector3(0.10, 0.10, 0.04), Vector3(-0.13, 1.21, 0.268), eye_mat, false)
		_add_bench_box(holder, Vector3(0.10, 0.10, 0.04), Vector3(0.13, 1.21, 0.268), eye_mat, false)
		_add_bench_box(holder, Vector3(0.10, 0.10, 0.07), Vector3(0.0, 1.10, 0.285), nose_mat, false)
		_add_bench_box(holder, Vector3(0.68, 0.24, 0.60), Vector3(0.0, 1.40, -0.01), helmet_mat, true)
		_add_bench_box(holder, Vector3(0.52, 0.10, 0.46), Vector3(0.0, 1.55, -0.02), helmet_mat, false)
		_add_bench_box(holder, Vector3(0.68, 0.46, 0.28), Vector3(0.0, 1.16, -0.17), helmet_mat, false)

		bench_visuals.append({"holder": holder, "face_mat": face_mat, "nose_mat": nose_mat, "eye_mat": eye_mat})


func set_bench_skater_profile(slot_index: int, profile: Dictionary) -> void:
	if slot_index < 0 or slot_index >= bench_visuals.size() or profile.is_empty():
		return
	var entry: Dictionary = bench_visuals[slot_index]
	var skin_col: Color = Color.from_string(str(profile.get("skin", "")), Globals.skin_tone)
	var face_mat: StandardMaterial3D = entry.get("face_mat", null)
	if face_mat != null:
		face_mat.albedo_color = skin_col
	var nose_mat: StandardMaterial3D = entry.get("nose_mat", null)
	if nose_mat != null:
		nose_mat.albedo_color = Color.from_string(str(profile.get("nose", "")), Globals.derive_nose_color(skin_col))
	var eye_mat: StandardMaterial3D = entry.get("eye_mat", null)
	if eye_mat != null:
		eye_mat.albedo_color = Color.from_string(str(profile.get("eye", "")), Globals.eye_color)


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
