class_name MitesController
extends Node3D

const MIN_X: float = -13.0
const MAX_X: float = 13.0
const MIN_Z: float = -8.0
const MAX_Z: float = 8.0
const LEFT_GOAL_X: float = -11.2
const RIGHT_GOAL_X: float = 11.2
const GOAL_HALF_W: float = 1.15
const MITES_PER_TEAM: int = 8

var manager: Manager = null
var active: bool = false
var home_score: int = 0
var away_score: int = 0
var celly_timer: float = 0.0
var celly_home_scored: bool = true

var mites: Array = []
var puck_mesh: MeshInstance3D = null
var puck_pos: Vector3 = Vector3(0.0, 0.04, 0.0)
var puck_vel: Vector3 = Vector3.ZERO
var puck_carrier_idx: int = -1

var props_root: Node3D = null
var ui_panel: PanelContainer = null
var ui_title: Label = null
var ui_sub: Label = null


func start_mites(mgr: Manager) -> void:
	stop_mites()
	manager = mgr
	active = true
	home_score = 0
	away_score = 0
	celly_timer = 0.0
	puck_carrier_idx = -1

	props_root = Node3D.new()
	props_root.name = "MitesProps3D"
	add_child(props_root)

	_build_mini_rink()
	_spawn_mites()
	_spawn_puck()
	_build_ui()
	_reset_faceoff()


func stop_mites() -> void:
	active = false
	mites.clear()
	puck_carrier_idx = -1
	puck_mesh = null
	if props_root != null and is_instance_valid(props_root):
		props_root.queue_free()
	props_root = null
	if ui_panel != null and is_instance_valid(ui_panel):
		ui_panel.queue_free()
	ui_panel = null
	ui_title = null
	ui_sub = null


func _build_mini_rink() -> void:
	var foam_mat := StandardMaterial3D.new()
	foam_mat.albedo_color = Color(0.18, 0.42, 0.85)
	foam_mat.roughness = 0.6

	# 4 foam divider walls
	for sz in [-1.0, 1.0]:
		var wall := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(MAX_X - MIN_X, 0.45, 0.25)
		wall.mesh = bm
		wall.position = Vector3(0.0, 0.225, sz * MAX_Z)
		wall.material_override = foam_mat
		props_root.add_child(wall)

	for sx in [-1.0, 1.0]:
		var wall := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.25, 0.45, MAX_Z - MIN_Z)
		wall.mesh = bm
		wall.position = Vector3(sx * MAX_X, 0.225, 0.0)
		wall.material_override = foam_mat
		props_root.add_child(wall)

	# Mini nets
	var net_mat := StandardMaterial3D.new()
	net_mat.albedo_color = Color(0.90, 0.14, 0.14)
	for gx in [LEFT_GOAL_X, RIGHT_GOAL_X]:
		var frame := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.75, 0.95, GOAL_HALF_W * 2.0)
		frame.mesh = fm
		frame.position = Vector3(gx + (-0.38 if gx < 0 else 0.38), 0.475, 0.0)
		frame.material_override = net_mat
		props_root.add_child(frame)


func _spawn_mites() -> void:
	mites.clear()
	var home_colors: Dictionary = Globals.get_team_colors(Globals.home_team_index, true)
	var away_colors: Dictionary = Globals.get_team_colors(Globals.home_team_index, false)

	for is_home in [true, false]:
		var cols: Dictionary = home_colors if is_home else away_colors
		for i in range(MITES_PER_TEAM):
			var vis := SkaterVisual3D.new()
			props_root.add_child(vis)
			vis.build(cols, null, false)
			vis.scale = Vector3.ONE * randf_range(0.48, 0.56)
			var role: String = "goalie" if i == 0 else ("defense" if i <= 2 else "swarm")
			mites.append({
				"node": vis,
				"home_jersey": is_home,
				"role": role,
				"pos": Vector3.ZERO,
				"vel": Vector3.ZERO,
				"fall_timer": 0.0,
				"pickup_cd": 0.0,
				"shoot_timer": 0.0,
				"wander_offset": Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2)),
				"wander_timer": randf_range(0.5, 2.0),
				"speed": randf_range(4.2, 5.6),
			})


func _spawn_puck() -> void:
	puck_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.16
	cyl.height = 0.06
	puck_mesh.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.06, 0.06, 0.08)
	puck_mesh.material_override = mat
	props_root.add_child(puck_mesh)


func _reset_faceoff() -> void:
	puck_carrier_idx = -1
	puck_pos = Vector3(0.0, 0.04, 0.0)
	puck_vel = Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
	if puck_mesh:
		puck_mesh.position = puck_pos
	var h_i: int = 0
	var a_i: int = 0
	for m in mites:
		m["vel"] = Vector3.ZERO
		m["fall_timer"] = 0.0
		m["pickup_cd"] = 0.35
		m["shoot_timer"] = 0.0
		var is_h: bool = m["home_jersey"]
		var idx: int = h_i if is_h else a_i
		if is_h:
			h_i += 1
		else:
			a_i += 1
		var start_p: Vector3
		if idx == 0:
			start_p = Vector3(LEFT_GOAL_X + 1.0 if is_h else RIGHT_GOAL_X - 1.0, 0.0, 0.0)
		else:
			var sgn: float = -1.0 if is_h else 1.0
			var col: int = int((idx - 1) / 3)
			var row: int = (idx - 1) % 3
			start_p = Vector3(sgn * (2.0 + float(col) * 2.5), 0.0, (float(row) - 1.0) * 3.0)
		m["pos"] = start_p
		m["node"].position = start_p


func _build_ui() -> void:
	if manager == null or manager.ui_layer == null:
		return
	ui_panel = PanelContainer.new()
	ui_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	ui_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ui_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ui_panel.position = Vector2(0, -48)
	ui_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.11, 0.17, 0.90)
	style.border_color = Color(1.0, 0.85, 0.2)
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	ui_panel.add_theme_stylebox_override("panel", style)
	manager.ui_layer.add_child(ui_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	ui_panel.add_child(vbox)

	ui_title = Label.new()
	ui_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_title.add_theme_font_size_override("font_size", 24)
	ui_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.25))
	vbox.add_child(ui_title)

	ui_sub = Label.new()
	ui_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_sub.add_theme_font_size_override("font_size", 17)
	ui_sub.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	vbox.add_child(ui_sub)
	_update_ui_text()


func _update_ui_text() -> void:
	if ui_title == null or ui_sub == null:
		return
	var team_name: String = StatBook.TEAMS[Globals.home_team_index]["name"]
	if celly_timer > 0.0:
		ui_title.text = "MITES GOAL!  %s Home %d - %d %s Away" % [team_name, home_score, away_score, team_name]
	else:
		ui_title.text = "1ST INTERMISSION: MITES ON ICE!  (%d - %d)" % [home_score, away_score]
	ui_sub.text = "Click or Press SPACE to start Period 2"


func _physics_process(delta: float) -> void:
	if not active:
		return
	if celly_timer > 0.0:
		celly_timer -= delta
		for m in mites:
			var vis: SkaterVisual3D = m["node"]
			vis.animate(delta, 2.0, "", 0.0, false, false, m["home_jersey"] == celly_home_scored)
		if celly_timer <= 0.0:
			_reset_faceoff()
			_update_ui_text()
		return

	_step_mites_ai(delta)
	_step_puck(delta)


func _step_mites_ai(delta: float) -> void:
	for i in range(mites.size()):
		var m: Dictionary = mites[i]
		m["pickup_cd"] = maxf(0.0, float(m["pickup_cd"]) - delta)
		m["wander_timer"] = float(m["wander_timer"]) - delta
		if float(m["wander_timer"]) <= 0.0:
			m["wander_timer"] = randf_range(0.7, 2.0)
			m["wander_offset"] = Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2))

		var vis: SkaterVisual3D = m["node"]
		if float(m["fall_timer"]) > 0.0:
			m["fall_timer"] = maxf(0.0, float(m["fall_timer"]) - delta)
			vis.animate(delta, 0.0, "", 0.0, true)
			continue

		var is_h: bool = m["home_jersey"]
		var role: String = m["role"]
		var pos: Vector3 = m["pos"]
		var vel: Vector3 = m["vel"]
		var attack_g := Vector3(RIGHT_GOAL_X, 0.0, 0.0) if is_h else Vector3(LEFT_GOAL_X, 0.0, 0.0)
		var defend_g := Vector3(LEFT_GOAL_X + 1.0, 0.0, 0.0) if is_h else Vector3(RIGHT_GOAL_X - 1.0, 0.0, 0.0)
		var target: Vector3 = puck_pos

		if i == puck_carrier_idx:
			target = attack_g
			m["shoot_timer"] = float(m["shoot_timer"]) + delta
			if pos.distance_to(attack_g) < 6.0 and float(m["shoot_timer"]) > 0.5:
				var aim_z: float = randf_range(-GOAL_HALF_W * 0.8, GOAL_HALF_W * 0.8)
				var sdir: Vector3 = (Vector3(attack_g.x, 0.0, aim_z) - pos).normalized()
				puck_carrier_idx = -1
				m["pickup_cd"] = 0.5
				m["shoot_timer"] = 0.0
				puck_vel = sdir * randf_range(9.0, 13.0)
				Globals.play_sound_at("HitSlow", pos)
		elif role == "goalie":
			target = Vector3(defend_g.x, 0.0, clampf(puck_pos.z, -1.0, 1.0))
		else:
			target = puck_pos + (m["wander_offset"] as Vector3) * 0.6

		var desired: Vector3 = target - pos
		desired.y = 0.0
		var d_vel: Vector3 = desired.normalized() * float(m["speed"]) if desired.length() > 0.3 else Vector3.ZERO
		vel = vel.lerp(d_vel, clampf(delta * 4.5, 0.0, 1.0))
		pos += vel * delta
		pos.x = clampf(pos.x, MIN_X + 0.6, MAX_X - 0.6)
		pos.z = clampf(pos.z, MIN_Z + 0.6, MAX_Z - 0.6)
		m["pos"] = pos
		m["vel"] = vel
		vis.position = pos
		if vel.length() > 0.3:
			vis.rotation.y = atan2(vel.x, vel.z)
		vis.animate(delta, vel.length(), "")


func _step_puck(delta: float) -> void:
	if puck_carrier_idx >= 0 and puck_carrier_idx < mites.size():
		var c: Dictionary = mites[puck_carrier_idx]
		var cvel: Vector3 = c["vel"]
		var fwd: Vector3 = cvel.normalized() if cvel.length() > 0.2 else Vector3.RIGHT
		puck_pos = (c["pos"] as Vector3) + fwd * 0.55 + Vector3(0.0, 0.04, 0.0)
		if puck_mesh:
			puck_mesh.position = puck_pos
		return

	puck_pos += puck_vel * delta
	puck_vel = puck_vel.lerp(Vector3.ZERO, clampf(delta * 1.1, 0.0, 1.0))

	if absf(puck_pos.z) <= GOAL_HALF_W:
		if puck_pos.x <= LEFT_GOAL_X and puck_vel.x < 0.0:
			_on_mites_goal(false)
			return
		elif puck_pos.x >= RIGHT_GOAL_X and puck_vel.x > 0.0:
			_on_mites_goal(true)
			return

	if puck_pos.x < MIN_X + 0.35:
		puck_pos.x = MIN_X + 0.35
		puck_vel.x = absf(puck_vel.x) * 0.8
	elif puck_pos.x > MAX_X - 0.35:
		puck_pos.x = MAX_X - 0.35
		puck_vel.x = -absf(puck_vel.x) * 0.8
	if puck_pos.z < MIN_Z + 0.35:
		puck_pos.z = MIN_Z + 0.35
		puck_vel.z = absf(puck_vel.z) * 0.8
	elif puck_pos.z > MAX_Z - 0.35:
		puck_pos.z = MAX_Z - 0.35
		puck_vel.z = -absf(puck_vel.z) * 0.8

	if puck_mesh:
		puck_mesh.position = puck_pos

	for idx in range(mites.size()):
		var m: Dictionary = mites[idx]
		if float(m["fall_timer"]) > 0.0 or float(m["pickup_cd"]) > 0.0:
			continue
		if (m["pos"] as Vector3).distance_to(puck_pos) < 0.85:
			puck_carrier_idx = idx
			m["shoot_timer"] = 0.0
			break


func _on_mites_goal(home_jersey_scored: bool) -> void:
	puck_carrier_idx = -1
	puck_vel = Vector3.ZERO
	celly_timer = 1.9
	celly_home_scored = home_jersey_scored
	if home_jersey_scored:
		home_score += 1
	else:
		away_score += 1
	Globals.play_sound_at("GoalHome", Vector3.ZERO, true)
	_update_ui_text()
