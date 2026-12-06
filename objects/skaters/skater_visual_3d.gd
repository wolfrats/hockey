class_name SkaterVisual3D
extends Node3D

var root_body: Node3D = null
var torso_mesh: MeshInstance3D = null
var logo_quad: MeshInstance3D = null
var number_quad: MeshInstance3D = null
var head_node: Node3D = null
var face_mesh: MeshInstance3D = null
var helmet_mesh: MeshInstance3D = null
var pants_mesh: MeshInstance3D = null
var left_leg: Node3D = null
var right_leg: Node3D = null
var left_arm: Node3D = null
var right_arm: Node3D = null

var jersey_mat: StandardMaterial3D = null
var sleeve_mat: StandardMaterial3D = null
var helmet_mat: StandardMaterial3D = null
var pants_mat: StandardMaterial3D = null
var face_mat: StandardMaterial3D = null
var logo_mat: StandardMaterial3D = null
var number_mat: StandardMaterial3D = null
var glove_mat: StandardMaterial3D = null

var _all_materials: Array[StandardMaterial3D] = []
var _flash_color: Color = Color.WHITE
var _alpha: float = 1.0
var stride_phase: float = 0.0
var body_scale_vec: Vector3 = Vector3.ONE


func build(colors: Dictionary, logo_tex: Texture2D = null, is_referee: bool = false) -> void:
	for child in get_children():
		child.queue_free()
	_all_materials.clear()

	root_body = Node3D.new()
	root_body.name = "BodyPivot"
	add_child(root_body)

	jersey_mat = StandardMaterial3D.new()
	jersey_mat.albedo_color = Color(0.92, 0.92, 0.95) if is_referee else colors.get("jersey", Color.BLUE)
	jersey_mat.roughness = 0.65

	sleeve_mat = StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color(0.12, 0.12, 0.14) if is_referee else colors.get("sleeve", jersey_mat.albedo_color)
	sleeve_mat.roughness = 0.65

	helmet_mat = StandardMaterial3D.new()
	helmet_mat.albedo_color = Color(0.08, 0.08, 0.10) if is_referee else colors.get("helmet", Color.DARK_BLUE)
	helmet_mat.roughness = 0.35
	helmet_mat.metallic = 0.15

	pants_mat = StandardMaterial3D.new()
	pants_mat.albedo_color = Color(0.08, 0.08, 0.10) if is_referee else colors.get("pants", Color.BLACK)
	pants_mat.roughness = 0.7

	face_mat = StandardMaterial3D.new()
	face_mat.albedo_color = Globals.skin_tone
	face_mat.roughness = 0.6

	glove_mat = StandardMaterial3D.new()
	glove_mat.albedo_color = helmet_mat.albedo_color.darkened(0.25)
	glove_mat.roughness = 0.75

	var skate_boot_mat := StandardMaterial3D.new()
	skate_boot_mat.albedo_color = Color(0.07, 0.08, 0.10)
	skate_boot_mat.roughness = 0.45

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.85, 0.90, 0.96)
	blade_mat.metallic = 0.85
	blade_mat.roughness = 0.18

	_all_materials = [jersey_mat, sleeve_mat, helmet_mat, pants_mat, face_mat, glove_mat, skate_boot_mat, blade_mat]

	# Torso (local +Z is forward facing direction)
	torso_mesh = MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.56, 0.62, 0.34)
	torso_mesh.mesh = tm
	torso_mesh.position = Vector3(0.0, 1.12, 0.0)
	torso_mesh.material_override = jersey_mat
	root_body.add_child(torso_mesh)

	# Referee black vertical stripes
	if is_referee:
		var stripe_mat := StandardMaterial3D.new()
		stripe_mat.albedo_color = Color(0.06, 0.06, 0.07)
		_all_materials.append(stripe_mat)
		for sx in [-0.20, -0.07, 0.07, 0.20]:
			var st := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.055, 0.63, 0.355)
			st.mesh = sm
			st.position = Vector3(sx, 1.12, 0.0)
			st.material_override = stripe_mat
			root_body.add_child(st)
	else:
		# Front team logo quad
		if logo_tex != null:
			logo_quad = MeshInstance3D.new()
			var lq := QuadMesh.new()
			lq.size = Vector2(0.32, 0.32)
			logo_quad.mesh = lq
			logo_quad.position = Vector3(0.0, 1.15, 0.176)
			logo_mat = StandardMaterial3D.new()
			logo_mat.albedo_texture = logo_tex
			logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			logo_mat.roughness = 0.6
			logo_quad.material_override = logo_mat
			root_body.add_child(logo_quad)

		# Back jersey number quad
		number_quad = MeshInstance3D.new()
		var nq := QuadMesh.new()
		nq.size = Vector2(0.34, 0.34)
		number_quad.mesh = nq
		number_quad.position = Vector3(0.0, 1.16, -0.176)
		number_quad.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		number_mat = StandardMaterial3D.new()
		number_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		number_mat.roughness = 0.6
		number_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		number_quad.material_override = number_mat
		root_body.add_child(number_quad)

	# Shoulder pads cap
	var shoulders := MeshInstance3D.new()
	var sh_m := BoxMesh.new()
	sh_m.size = Vector3(0.68, 0.16, 0.36)
	shoulders.mesh = sh_m
	shoulders.position = Vector3(0.0, 1.38, 0.0)
	shoulders.material_override = sleeve_mat
	root_body.add_child(shoulders)

	# Hockey pants / hips
	pants_mesh = MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.54, 0.28, 0.34)
	pants_mesh.mesh = pm
	pants_mesh.position = Vector3(0.0, 0.72, 0.0)
	pants_mesh.material_override = pants_mat
	root_body.add_child(pants_mesh)

	# Head + Helmet + Visor
	head_node = Node3D.new()
	head_node.position = Vector3(0.0, 1.62, 0.02)
	root_body.add_child(head_node)

	face_mesh = MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.17
	fm.height = 0.34
	face_mesh.mesh = fm
	face_mesh.material_override = face_mat
	head_node.add_child(face_mesh)

	helmet_mesh = MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.195
	hm.height = 0.26
	helmet_mesh.mesh = hm
	helmet_mesh.position = Vector3(0.0, 0.07, -0.01)
	helmet_mesh.material_override = helmet_mat
	head_node.add_child(helmet_mesh)

	# Clear/tinted visor in front of eyes
	var visor := MeshInstance3D.new()
	var vm := BoxMesh.new()
	vm.size = Vector3(0.28, 0.09, 0.10)
	visor.mesh = vm
	visor.position = Vector3(0.0, 0.03, 0.15)
	var vmat := StandardMaterial3D.new()
	vmat.albedo_color = Color(0.12, 0.18, 0.24, 0.65)
	vmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vmat.roughness = 0.1
	visor.material_override = vmat
	head_node.add_child(visor)

	# Left & Right Legs + Skates
	left_leg = _make_leg(-0.15, pants_mat, sleeve_mat, skate_boot_mat, blade_mat)
	right_leg = _make_leg(0.15, pants_mat, sleeve_mat, skate_boot_mat, blade_mat)
	root_body.add_child(left_leg)
	root_body.add_child(right_leg)

	# Left & Right Arms + Gloves
	left_arm = _make_arm(-0.37, sleeve_mat, glove_mat)
	right_arm = _make_arm(0.37, sleeve_mat, glove_mat)
	root_body.add_child(left_arm)
	root_body.add_child(right_arm)


func _make_leg(x_off: float, upper_mat: Material, sock_mat: Material, boot_mat: Material, blade_mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(x_off, 0.62, 0.0)

	var thigh := MeshInstance3D.new()
	var th_m := BoxMesh.new()
	th_m.size = Vector3(0.19, 0.26, 0.20)
	thigh.mesh = th_m
	thigh.position = Vector3(0.0, -0.13, 0.0)
	thigh.material_override = upper_mat
	pivot.add_child(thigh)

	var shin := MeshInstance3D.new()
	var sh_m := BoxMesh.new()
	sh_m.size = Vector3(0.16, 0.26, 0.18)
	shin.mesh = sh_m
	shin.position = Vector3(0.0, -0.36, 0.0)
	shin.material_override = sock_mat
	pivot.add_child(shin)

	var boot := MeshInstance3D.new()
	var bt_m := BoxMesh.new()
	bt_m.size = Vector3(0.15, 0.12, 0.28)
	boot.mesh = bt_m
	boot.position = Vector3(0.0, -0.52, 0.04)
	boot.material_override = boot_mat
	pivot.add_child(boot)

	var blade := MeshInstance3D.new()
	var bl_m := BoxMesh.new()
	bl_m.size = Vector3(0.03, 0.05, 0.30)
	blade.mesh = bl_m
	blade.position = Vector3(0.0, -0.60, 0.04)
	blade.material_override = blade_mat
	pivot.add_child(blade)

	return pivot


func _make_arm(x_off: float, arm_mat: Material, g_mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(x_off, 1.32, 0.0)

	var limb := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.15, 0.44, 0.16)
	limb.mesh = lm
	limb.position = Vector3(0.0, -0.20, 0.06)
	limb.material_override = arm_mat
	pivot.add_child(limb)

	var glove := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.17, 0.16, 0.18)
	glove.mesh = gm
	glove.position = Vector3(0.0, -0.44, 0.12)
	glove.material_override = g_mat
	pivot.add_child(glove)

	return pivot


func apply_profile(profile: Dictionary) -> int:
	if profile.is_empty():
		return 0
	var skin_col: Color = Color.from_string(str(profile.get("skin", "")), Globals.skin_tone)
	if face_mat:
		face_mat.albedo_color = skin_col
	var num: int = clampi(int(profile.get("number", 1)), 1, 98)
	if number_mat:
		var num_tex: ImageTexture = Globals.get_number_texture(num)
		if num_tex:
			number_mat.albedo_texture = num_tex
	return num


func apply_class_proportions(stats_type: int) -> void:
	match stats_type:
		Stats.ClassTypes.LIGHT:
			body_scale_vec = Vector3(0.88, 0.96, 0.90)
		Stats.ClassTypes.DMAN:
			body_scale_vec = Vector3(1.04, 1.08, 1.04)
		Stats.ClassTypes.HEAVY:
			body_scale_vec = Vector3(1.18, 1.06, 1.15)
		_:
			body_scale_vec = Vector3.ONE
	scale = body_scale_vec


func set_modulate_color(col: Color) -> void:
	_flash_color = col
	_alpha = col.a
	for m in _all_materials:
		if m == null:
			continue
		if _alpha < 0.99:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		else:
			m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		m.albedo_color.a = _alpha
		if col.r != 1.0 or col.g != 1.0 or col.b != 1.0:
			m.emission_enabled = true
			m.emission = Color(col.r, col.g, col.b) * 0.65
			m.emission_energy_multiplier = 1.0
		else:
			m.emission_enabled = false


func animate(delta: float, horiz_speed: float, state: String, stick_local_angle: float = 0.0, is_knocked: bool = false, is_checking: bool = false, is_celly: bool = false, fight_anim: String = "") -> void:
	if root_body == null:
		return

	if is_knocked or fight_anim == "Die 1":
		root_body.rotation.x = lerpf(root_body.rotation.x, -PI * 0.48, clampf(delta * 10.0, 0.0, 1.0))
		root_body.position.y = lerpf(root_body.position.y, 0.22, clampf(delta * 10.0, 0.0, 1.0))
		return

	# Upright recovery
	root_body.position.y = lerpf(root_body.position.y, 0.0, clampf(delta * 10.0, 0.0, 1.0))

	if is_celly or fight_anim == "Celly 1":
		var hop: float = absf(sin(float(Globals.ticks) * 0.18)) * 0.22
		root_body.position.y = hop
		root_body.rotation.x = lerpf(root_body.rotation.x, -0.08, clampf(delta * 8.0, 0.0, 1.0))
		if left_arm:
			left_arm.rotation.x = -2.6 + sin(float(Globals.ticks) * 0.25) * 0.25
		if right_arm:
			right_arm.rotation.x = -2.6 - sin(float(Globals.ticks) * 0.25) * 0.25
		return

	# Forward lean proportional to speed or checking
	var target_lean: float = clampf(horiz_speed * 0.025, 0.0, 0.28)
	if is_checking:
		target_lean = 0.42
	root_body.rotation.x = lerpf(root_body.rotation.x, target_lean, clampf(delta * 10.0, 0.0, 1.0))

	# Leg skating stride
	if horiz_speed > 0.6:
		stride_phase += delta * (4.0 + horiz_speed * 0.85)
		var swing: float = sin(stride_phase) * clampf(horiz_speed * 0.075, 0.15, 0.68)
		if left_leg:
			left_leg.rotation.x = swing
		if right_leg:
			right_leg.rotation.x = -swing
	else:
		if left_leg:
			left_leg.rotation.x = lerpf(left_leg.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		if right_leg:
			right_leg.rotation.x = lerpf(right_leg.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))

	# Arm poses
	if state == "fighting":
		var guard_x: float = -1.1
		var l_x: float = guard_x
		var r_x: float = guard_x
		if fight_anim == "Fight Jab":
			l_x = -1.75
		elif fight_anim == "Fight Cross":
			r_x = -1.95
		elif fight_anim == "Fight Uppercut":
			r_x = -2.35
		if left_arm:
			left_arm.rotation.x = lerpf(left_arm.rotation.x, l_x, clampf(delta * 18.0, 0.0, 1.0))
			left_arm.rotation.y = 0.25
		if right_arm:
			right_arm.rotation.x = lerpf(right_arm.rotation.x, r_x, clampf(delta * 18.0, 0.0, 1.0))
			right_arm.rotation.y = -0.25
	else:
		# Hold stick dynamically toward stick_local_angle
		var arm_yaw: float = clampf(stick_local_angle, -1.25, 1.25)
		if left_arm:
			left_arm.rotation.x = lerpf(left_arm.rotation.x, -0.55 - (0.35 if is_checking else 0.0), clampf(delta * 14.0, 0.0, 1.0))
			left_arm.rotation.y = lerpf(left_arm.rotation.y, arm_yaw * 0.55, clampf(delta * 14.0, 0.0, 1.0))
		if right_arm:
			right_arm.rotation.x = lerpf(right_arm.rotation.x, -0.75 - (0.35 if is_checking else 0.0), clampf(delta * 14.0, 0.0, 1.0))
			right_arm.rotation.y = lerpf(right_arm.rotation.y, arm_yaw * 0.75, clampf(delta * 14.0, 0.0, 1.0))
