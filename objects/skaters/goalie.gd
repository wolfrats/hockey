class_name Goalie
extends RigidBody3D

@export var ghost: Ghost
@export var home_team: bool = true
@export var stats: Stats.ClassTypes = Stats.ClassTypes.HEAVY
@export var jersey_number: int = 30
@export var skater_name: String = ""
@export var max_z: float = 1.45
@export var min_z: float = -1.45

var statbook: Stats.StatBlock = null
var rammed: bool = false
var charging: bool = false
var knocked_over: int = 0
var home_x: float = -22.2
var anim_state: String = ""
var needs_reset: bool = false
var pulled: bool = false
var extra_attacker: Skater = null

var block_timer: float = 0.0
var bump_timer: float = 0.0
var visual_root: Node3D = null
var puck = null


func _ready() -> void:
	home_x = global_position.x
	global_position.y = 0.0
	statbook = StatBook.Classes[stats]

	collision_layer = 8
	collision_mask = 15 # Ice/Boards(1) | Pucks(2) | Skaters(4) | Goalies(8)
	mass = 120.0
	gravity_scale = 0.0
	axis_lock_linear_y = true
	axis_lock_angular_x = true
	axis_lock_angular_y = true
	axis_lock_angular_z = true
	contact_monitor = true
	max_contacts_reported = 8
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 4.0

	var phys := PhysicsMaterial.new()
	phys.friction = 0.2
	phys.bounce = 0.55
	physics_material_override = phys

	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		# Wide goalie butterfly/pads stance!
		box.size = Vector3(0.68, 1.42, 1.18)
		col.shape = box
		col.position = Vector3(0.0, 0.71, 0.0)
		add_child(col)

	var team_index: int = get_team_index()
	var profile: Dictionary = Globals.get_goalie_profile(team_index)
	jersey_number = clampi(int(profile.get("number", 30)), 1, 98)
	skater_name = str(profile.get("name", "Goalie #%d" % jersey_number))

	_build_goalie_visual(team_index, profile)


func _build_goalie_visual(team_index: int, profile: Dictionary) -> void:
	visual_root = Node3D.new()
	visual_root.name = "GoalieVisual"
	# Face center ice: home goalie faces +X (+90 deg Y), away goalie faces -X (-90 deg Y)
	visual_root.rotation.y = PI * 0.5 if home_team else -PI * 0.5
	add_child(visual_root)

	var colors: Dictionary = Globals.get_team_colors(team_index, home_team)
	var jersey_mat := StandardMaterial3D.new()
	jersey_mat.albedo_color = colors["jersey"]
	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.95, 0.96, 0.98)
	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = colors["helmet"]
	var mask_mat := StandardMaterial3D.new()
	mask_mat.albedo_color = Color(0.96, 0.96, 0.98)
	mask_mat.roughness = 0.25
	var stick_mat := StandardMaterial3D.new()
	stick_mat.albedo_color = Color(0.76, 0.62, 0.42)

	# Wide leg pads
	for sx in [-0.30, 0.30]:
		var pad := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.32, 0.72, 0.28)
		pad.mesh = pm
		pad.position = Vector3(sx, 0.36, 0.06)
		pad.material_override = pad_mat
		visual_root.add_child(pad)

		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.10, 0.68, 0.30)
		stripe.mesh = sm
		stripe.position = Vector3(sx, 0.36, 0.06)
		stripe.material_override = accent_mat
		visual_root.add_child(stripe)

	# Bulky chest protector / jersey torso
	var torso := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.76, 0.62, 0.42)
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.98, 0.0)
	torso.material_override = jersey_mat
	visual_root.add_child(torso)

	# Goalie mask
	var mask := MeshInstance3D.new()
	var mm := SphereMesh.new()
	mm.radius = 0.20
	mm.height = 0.38
	mask.mesh = mm
	mask.position = Vector3(0.0, 1.48, 0.04)
	mask.material_override = mask_mat
	visual_root.add_child(mask)

	# Catcher glove (left) & Blocker (right)
	var glove := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.24, 0.28, 0.22)
	glove.mesh = gm
	glove.position = Vector3(-0.52, 0.96, 0.20)
	glove.material_override = pad_mat
	visual_root.add_child(glove)

	var blocker := MeshInstance3D.new()
	var blm := BoxMesh.new()
	blm.size = Vector3(0.24, 0.30, 0.14)
	blocker.mesh = blm
	blocker.position = Vector3(0.50, 0.92, 0.22)
	blocker.material_override = accent_mat
	visual_root.add_child(blocker)

	# Goalie stick blade across the five-hole!
	var gstick := MeshInstance3D.new()
	var gsm := BoxMesh.new()
	gsm.size = Vector3(0.72, 0.14, 0.06)
	gstick.mesh = gsm
	gstick.position = Vector3(0.10, 0.10, 0.30)
	gstick.material_override = stick_mat
	visual_root.add_child(gstick)

	var gshaft := MeshInstance3D.new()
	var gshm := BoxMesh.new()
	gshm.size = Vector3(0.08, 0.95, 0.06)
	gshaft.mesh = gshm
	gshaft.position = Vector3(0.44, 0.55, 0.25)
	gshaft.rotation_degrees = Vector3(0.0, 0.0, 14.0)
	gshaft.material_override = stick_mat
	visual_root.add_child(gshaft)

	# Back jersey number
	var num_tex: ImageTexture = Globals.get_number_texture(jersey_number)
	if num_tex:
		var nq := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.36, 0.36)
		nq.mesh = qm
		nq.position = Vector3(0.0, 1.0, -0.215)
		nq.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		var nmat := StandardMaterial3D.new()
		nmat.albedo_texture = num_tex
		nmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		nmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		nq.material_override = nmat
		visual_root.add_child(nq)

	var _unused = profile


func home() -> void:
	needs_reset = true


func get_team_index() -> int:
	return Globals.home_team_index if home_team else Globals.away_team_index


func pull() -> void:
	if pulled:
		return
	pulled = true
	var skater_scene = load("res://objects/skaters/skater.tscn")
	extra_attacker = skater_scene.instantiate()
	extra_attacker.home_team = home_team
	extra_attacker.global_position = Vector3(Globals.HOME_BENCH_X if home_team else Globals.AWAY_BENCH_X, 0.0, Globals.BENCH_Z + 2.0)
	extra_attacker.stats = Stats.ClassTypes.MEDIUM
	var manager = get_parent()
	var team_node = manager.get_node_or_null("Team1" if home_team else "Team2")
	if team_node:
		team_node.call_deferred("add_child", extra_attacker)

	if ghost:
		var temp_ghost = ghost
		ghost.skater = null
		ghost = null
		temp_ghost.skater = extra_attacker
		extra_attacker.ghost = temp_ghost

	visible = false
	set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
	set_deferred("freeze", true)


func return_to_net() -> void:
	if not pulled:
		return
	pulled = false
	visible = true
	set_deferred("process_mode", Node.PROCESS_MODE_INHERIT)
	set_deferred("freeze", false)
	needs_reset = true

	if extra_attacker != null and is_instance_valid(extra_attacker):
		if extra_attacker.ghost:
			var temp_ghost = extra_attacker.ghost
			extra_attacker.ghost.skater = null
			extra_attacker.ghost = null
			temp_ghost.skater = self
			ghost = temp_ghost
		extra_attacker.remove_from_group("skaters")
		extra_attacker.queue_free()
		extra_attacker = null


func _process(delta: float) -> void:
	if visual_root == null:
		return
	if block_timer > 0.0:
		block_timer = maxf(0.0, block_timer - delta)
		# Butterfly drop stance when blocking a shot!
		visual_root.scale = visual_root.scale.lerp(Vector3(1.18, 0.80, 1.05), clampf(delta * 18.0, 0.0, 1.0))
	elif bump_timer > 0.0:
		bump_timer = maxf(0.0, bump_timer - delta)
		visual_root.scale = visual_root.scale.lerp(Vector3(1.06, 1.06, 1.06), clampf(delta * 12.0, 0.0, 1.0))
	else:
		visual_root.scale = visual_root.scale.lerp(Vector3.ONE, clampf(delta * 10.0, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		return
	if ghost:
		ghost.handle(delta, self)
		return

	var puck_node: Puck = Globals.get_closest_node(global_position, "pucks") as Puck
	if puck_node == null:
		return

	var difficulty: int = Globals.home_ai_difficulty if home_team else Globals.away_ai_difficulty
	var target_z: float = clampf(puck_node.global_position.z, min_z, max_z)
	var out_sign: float = 1.0 if home_team else -1.0
	var target_x: float = home_x

	# Challenge slightly out of crease when puck is in the slot
	var puck_in_zone: bool = (puck_node.global_position.x < -8.0) if home_team else (puck_node.global_position.x > 8.0)
	if puck_in_zone:
		var challenge: float = 0.45 if difficulty == 0 else (0.75 if difficulty == 1 else 1.05)
		target_x = home_x + out_sign * challenge

	# Predict puck intercept Z when a shot is flying toward the net!
	var pvel: Vector3 = puck_node.linear_velocity
	var moving_toward_net: bool = (pvel.x < -3.0) if home_team else (pvel.x > 3.0)
	if moving_toward_net and absf(pvel.x) > 0.5:
		var t_arrive: float = (home_x - puck_node.global_position.x) / pvel.x
		if t_arrive > 0.0 and t_arrive < 1.2:
			var pred_z: float = puck_node.global_position.z + pvel.z * t_arrive
			var react_blend: float = 0.45 if difficulty == 0 else (0.72 if difficulty == 1 else 0.92)
			target_z = clampf(lerpf(target_z, pred_z, react_blend), min_z, max_z)

	var speed_gain: float = 24.0 if difficulty == 0 else (34.0 if difficulty == 1 else 44.0)
	var err_x: float = target_x - global_position.x
	var err_z: float = target_z - global_position.z
	apply_central_force(Vector3(clampf(err_x, -1.5, 1.5), 0.0, clampf(err_z, -1.5, 1.5)) * mass * speed_gain)


func impulse(dx: float, dz: float) -> void:
	apply_central_force(Vector3(dx, 0.0, dz) * mass * 26.0)


func do_check() -> void:
	pass


func do_grab(_is_just_pressed: bool = true) -> void:
	pass


func release_grab() -> void:
	pass


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var trans: Transform3D = state.transform
	if absf(trans.origin.y) > 0.001:
		trans.origin.y = 0.0
		state.transform = trans
	state.linear_velocity.y = 0.0
	state.angular_velocity = Vector3.ZERO

	if needs_reset:
		trans = state.transform
		trans.origin = Vector3(home_x, 0.0, 0.0)
		state.transform = trans
		state.linear_velocity = Vector3.ZERO
		needs_reset = false
		return

	for i in range(state.get_contact_count()):
		var collider = state.get_contact_collider_object(i)
		if collider is Puck:
			var p: Puck = collider as Puck
			block_timer = 0.45
			# Kick rebound outward & slightly toward corners like real goalie pads!
			var out_x: float = 1.0 if home_team else -1.0
			var side_z: float = signf(p.global_position.z - global_position.z)
			if absf(side_z) < 0.1:
				side_z = -1.0 if randf() < 0.5 else 1.0
			var kick_dir := Vector3(out_x * 0.85, 0.12, side_z * 0.55).normalized()
			var kick_spd: float = clampf(p.linear_velocity.length() * 0.55 + 4.0, 4.5, 12.5)
			p.linear_velocity = kick_dir * kick_spd
			Globals.play_sound_at("Bump", global_position, true)

			if not p.shot_on_goal_counted and p.last_possessor != "":
				if not Globals.shot_stats.has(p.last_possessor):
					Globals.shot_stats[p.last_possessor] = 0
				Globals.shot_stats[p.last_possessor] += 1
				if not p.last_possessor_info.is_empty():
					var info: Dictionary = p.last_possessor_info
					Globals.record_skater_stat(
						int(info.get("team_index", -1)),
						bool(info.get("home_team", false)),
						int(info.get("number", 0)),
						str(info.get("name", "")),
						"shots",
						1
					)
				var is_live_play: bool = Globals.manager == null or (not Globals.manager.is_practice and (Globals.manager.anim_manager == null or Globals.manager.anim_manager.current_phase == AnimationManager.Phase.PLAYING))
				if is_live_play and p.possessor_team != home_team:
					Globals.record_skater_stat(get_team_index(), home_team, jersey_number, skater_name, "saves", 1)
				p.shot_on_goal_counted = true

			if Globals.manager != null and Globals.manager.has_method("on_shootout_goalie_touch"):
				Globals.manager.on_shootout_goalie_touch(self)
		elif collider is Skater:
			bump_timer = 0.35
