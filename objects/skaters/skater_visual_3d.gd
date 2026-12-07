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
var nose_mat: StandardMaterial3D = null
var eye_mat: StandardMaterial3D = null
var strap_mat: StandardMaterial3D = null
var logo_mat: StandardMaterial3D = null
var number_mat: StandardMaterial3D = null

var _all_materials: Array[StandardMaterial3D] = []
var _alpha_quad_materials: Array[StandardMaterial3D] = []
var _flash_color: Color = Color.WHITE
var _alpha: float = 1.0
var stride_phase: float = 0.0
var body_scale_vec: Vector3 = Vector3.ONE

# Optional world-space stick hand grip targets supplied by Stick3D
var _has_stick_targets: bool = false
var _top_hand_world: Vector3 = Vector3.ZERO
var _bottom_hand_world: Vector3 = Vector3.ZERO


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, cast_shadows: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Globals.get_unit_box_mesh()
	mi.scale = size
	mi.position = pos
	mi.material_override = mat
	if not cast_shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func build(colors: Dictionary, logo_tex: Texture2D = null, is_referee: bool = false) -> void:
	for child in get_children():
		child.queue_free()
	_all_materials.clear()
	_alpha_quad_materials.clear()
	_flash_color = Color.WHITE
	_alpha = 1.0

	root_body = Node3D.new()
	root_body.name = "BodyPivot"
	add_child(root_body)

	jersey_mat = StandardMaterial3D.new()
	jersey_mat.albedo_color = Color(0.92, 0.92, 0.95) if is_referee else colors.get("jersey", Color.BLUE)
	jersey_mat.roughness = 0.80

	sleeve_mat = StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color(0.10, 0.10, 0.12) if is_referee else colors.get("sleeve", jersey_mat.albedo_color)
	sleeve_mat.roughness = 0.80

	helmet_mat = StandardMaterial3D.new()
	helmet_mat.albedo_color = Color(0.08, 0.08, 0.10) if is_referee else colors.get("helmet", Color.DARK_BLUE)
	helmet_mat.roughness = 0.42
	helmet_mat.metallic = 0.08

	pants_mat = StandardMaterial3D.new()
	pants_mat.albedo_color = Color(0.08, 0.08, 0.10) if is_referee else colors.get("pants", Color.CYAN)
	pants_mat.roughness = 0.80

	face_mat = StandardMaterial3D.new()
	face_mat.albedo_color = Globals.skin_tone
	face_mat.roughness = 0.75

	nose_mat = StandardMaterial3D.new()
	nose_mat.albedo_color = Globals.nose_color
	nose_mat.roughness = 0.75

	eye_mat = StandardMaterial3D.new()
	eye_mat.albedo_color = Globals.eye_color
	eye_mat.roughness = 0.35

	strap_mat = StandardMaterial3D.new()
	strap_mat.albedo_color = Color(0.68, 0.69, 0.72) # #B0B0B0 retro chinstrap from 2D sprites
	strap_mat.roughness = 0.70

	var skate_boot_mat := StandardMaterial3D.new()
	skate_boot_mat.albedo_color = Color(0.56, 0.58, 0.62) # #999999 retro grey skate boot
	skate_boot_mat.roughness = 0.55

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.84, 0.88, 0.93)
	blade_mat.metallic = 0.75
	blade_mat.roughness = 0.22

	_all_materials = [
		jersey_mat, sleeve_mat, helmet_mat, pants_mat,
		face_mat, nose_mat, eye_mat, strap_mat,
		skate_boot_mat, blade_mat
	]

	# --- COMPACT CHIBI TORSO & LOWER PANTS BAND (matching 2D sprite proportions) ---
	pants_mesh = _add_box(root_body, Vector3(0.54, 0.16, 0.38), Vector3(0.0, 0.40, 0.0), pants_mat, true)
	torso_mesh = _add_box(root_body, Vector3(0.56, 0.42, 0.40), Vector3(0.0, 0.68, 0.0), jersey_mat, true)
	_add_box(root_body, Vector3(0.42, 0.06, 0.36), Vector3(0.0, 0.91, 0.0), sleeve_mat, false)

	# Referee black vertical jersey stripes
	if is_referee:
		var stripe_mat := StandardMaterial3D.new()
		stripe_mat.albedo_color = Color(0.06, 0.06, 0.07)
		stripe_mat.roughness = 0.85
		_all_materials.append(stripe_mat)
		for sx in [-0.20, -0.07, 0.07, 0.20]:
			_add_box(root_body, Vector3(0.055, 0.43, 0.415), Vector3(sx, 0.68, 0.0), stripe_mat, false)
	else:
		# Front pixel-sharp team logo
		if logo_tex != null:
			logo_quad = MeshInstance3D.new()
			var lq := QuadMesh.new()
			lq.size = Vector2(0.32, 0.32)
			logo_quad.mesh = lq
			logo_quad.position = Vector3(0.0, 0.68, 0.206)
			logo_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			logo_mat = StandardMaterial3D.new()
			logo_mat.albedo_texture = logo_tex
			logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			logo_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			logo_mat.roughness = 0.75
			logo_quad.material_override = logo_mat
			root_body.add_child(logo_quad)
			_alpha_quad_materials.append(logo_mat)

		# Back pixel-sharp jersey number
		number_quad = MeshInstance3D.new()
		var nq := QuadMesh.new()
		nq.size = Vector2(0.32, 0.32)
		number_quad.mesh = nq
		number_quad.position = Vector3(0.0, 0.69, -0.206)
		number_quad.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		number_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		number_mat = StandardMaterial3D.new()
		number_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		number_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		number_mat.roughness = 0.75
		number_quad.material_override = number_mat
		root_body.add_child(number_quad)
		_alpha_quad_materials.append(number_mat)

	# --- OVERSIZED CHIBI HEAD & STEPPED VOXEL HELMET (~45% of total height!) ---
	head_node = Node3D.new()
	head_node.name = "HeadPivot"
	head_node.position = Vector3(0.0, 1.24, 0.02)
	root_body.add_child(head_node)

	# Big blocky chibi face
	face_mesh = _add_box(head_node, Vector3(0.56, 0.48, 0.50), Vector3(0.0, -0.03, 0.02), face_mat, true)

	# Pixel-square eyes (using roster eye color)
	_add_box(head_node, Vector3(0.10, 0.10, 0.04), Vector3(-0.13, 0.05, 0.272), eye_mat, false)
	_add_box(head_node, Vector3(0.10, 0.10, 0.04), Vector3(0.13, 0.05, 0.272), eye_mat, false)

	# Protruding blocky pixel nose (using roster nose color)
	_add_box(head_node, Vector3(0.10, 0.10, 0.08), Vector3(0.0, -0.06, 0.295), nose_mat, false)

	# Iconic grey chinstraps framing cheeks/ears (from 2D side sprites!)
	_add_box(head_node, Vector3(0.045, 0.28, 0.075), Vector3(-0.292, -0.09, 0.05), strap_mat, false)
	_add_box(head_node, Vector3(0.045, 0.28, 0.075), Vector3(0.292, -0.09, 0.05), strap_mat, false)

	# Stepped retro voxel helmet (3 clean blocks matching the 2D sprite silhouette — NO visor!)
	helmet_mesh = _add_box(head_node, Vector3(0.70, 0.25, 0.62), Vector3(0.0, 0.24, -0.02), helmet_mat, true)
	_add_box(head_node, Vector3(0.54, 0.11, 0.48), Vector3(0.0, 0.40, -0.03), helmet_mat, false)
	_add_box(head_node, Vector3(0.70, 0.48, 0.32), Vector3(0.0, -0.02, -0.17), helmet_mat, true)

	# --- SHORT STUBBY LEGS & CHUNKY GREY SKATES ---
	left_leg = _make_leg(-0.145, pants_mat, skate_boot_mat, blade_mat)
	right_leg = _make_leg(0.145, pants_mat, skate_boot_mat, blade_mat)
	root_body.add_child(left_leg)
	root_body.add_child(right_leg)

	# --- SHORT CHIBI ARMS & BLOCKY SKIN-TONED HANDS (matching 2D sprites!) ---
	left_arm = _make_arm(-0.34, sleeve_mat, face_mat)
	right_arm = _make_arm(0.34, sleeve_mat, face_mat)
	root_body.add_child(left_arm)
	root_body.add_child(right_arm)


func _make_leg(x_off: float, sock_mat: Material, boot_mat: Material, blade_mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(x_off, 0.36, 0.0)

	_add_box(pivot, Vector3(0.17, 0.24, 0.18), Vector3(0.0, -0.12, 0.0), sock_mat, true)
	_add_box(pivot, Vector3(0.18, 0.10, 0.30), Vector3(0.0, -0.28, 0.04), boot_mat, true)
	_add_box(pivot, Vector3(0.045, 0.04, 0.32), Vector3(0.0, -0.34, 0.04), blade_mat, false)

	return pivot


func _make_arm(x_off: float, arm_mat: Material, hand_mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(x_off, 0.80, 0.02)

	_add_box(pivot, Vector3(0.15, 0.24, 0.15), Vector3(0.0, -0.12, 0.0), arm_mat, true)
	_add_box(pivot, Vector3(0.165, 0.165, 0.165), Vector3(0.0, -0.29, 0.0), hand_mat, false)

	return pivot


func set_stick_hand_targets(active: bool, top_hand_world: Vector3 = Vector3.ZERO, bottom_hand_world: Vector3 = Vector3.ZERO) -> void:
	_has_stick_targets = active
	_top_hand_world = top_hand_world
	_bottom_hand_world = bottom_hand_world


func apply_profile(profile: Dictionary) -> int:
	if profile.is_empty():
		return 0
	var skin_col: Color = Color.from_string(str(profile.get("skin", "")), Globals.skin_tone)
	var nose_col: Color = Color.from_string(str(profile.get("nose", "")), Globals.derive_nose_color(skin_col))
	var eye_col: Color = Color.from_string(str(profile.get("eye", "")), Globals.eye_color)
	if face_mat:
		face_mat.albedo_color = Color(skin_col.r, skin_col.g, skin_col.b, _alpha)
	if nose_mat:
		nose_mat.albedo_color = Color(nose_col.r, nose_col.g, nose_col.b, _alpha)
	if eye_mat:
		eye_mat.albedo_color = Color(eye_col.r, eye_col.g, eye_col.b, _alpha)
	var num: int = clampi(int(profile.get("number", 1)), 1, 98)
	if number_mat:
		var num_tex: ImageTexture = Globals.get_number_texture(num)
		if num_tex:
			number_mat.albedo_texture = num_tex
	return num


func apply_class_proportions(stats_type: int) -> void:
	# Mirrors the light / medium / heavy 2D sprite proportions
	match stats_type:
		Stats.ClassTypes.LIGHT:
			body_scale_vec = Vector3(0.86, 1.04, 0.88)
		Stats.ClassTypes.DMAN:
			body_scale_vec = Vector3(1.06, 1.07, 1.04)
		Stats.ClassTypes.HEAVY:
			body_scale_vec = Vector3(1.18, 0.96, 1.15)
		_:
			body_scale_vec = Vector3.ONE
	scale = body_scale_vec


func set_modulate_color(col: Color) -> void:
	if col.is_equal_approx(_flash_color):
		return
	_flash_color = col
	_alpha = col.a
	var is_fading: bool = _alpha < 0.99
	var is_tinted: bool = (absf(col.r - 1.0) > 0.005 or absf(col.g - 1.0) > 0.005 or absf(col.b - 1.0) > 0.005)
	for m in _all_materials:
		if m == null:
			continue
		var target_trans := BaseMaterial3D.TRANSPARENCY_ALPHA if is_fading else BaseMaterial3D.TRANSPARENCY_DISABLED
		if m.transparency != target_trans:
			m.transparency = target_trans
		m.albedo_color.a = _alpha
		if is_tinted:
			m.emission_enabled = true
			m.emission = Color(col.r, col.g, col.b) * 0.65
			m.emission_energy_multiplier = 1.0
		elif m.emission_enabled:
			m.emission_enabled = false
	for qm in _alpha_quad_materials:
		if qm != null:
			qm.albedo_color.a = _alpha


func _aim_arm_toward_world(arm: Node3D, target_world: Vector3, blend: float) -> void:
	if arm == null or root_body == null or not root_body.is_inside_tree():
		return
	var target_local: Vector3 = root_body.to_local(target_world)
	var diff: Vector3 = target_local - arm.position
	if diff.length_squared() < 0.0001:
		return
	var down_dir: Vector3 = diff.normalized()
	# Arm mesh extends along local -Y, so desired +Y = -down_dir
	var y_axis: Vector3 = -down_dir
	var ref_fwd: Vector3 = Vector3.BACK if absf(y_axis.z) < 0.92 else Vector3.RIGHT
	var x_axis: Vector3 = y_axis.cross(ref_fwd).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	var target_q: Quaternion = Basis(x_axis, y_axis, z_axis).orthonormalized().get_rotation_quaternion().normalized()
	arm.quaternion = arm.quaternion.normalized().slerp(target_q, blend).normalized()


func animate(delta: float, horiz_speed: float, state: String, stick_local_angle: float = 0.0, is_knocked: bool = false, is_checking: bool = false, is_celly: bool = false, fight_anim: String = "") -> void:
	if root_body == null:
		return

	var dt_smooth: float = clampf(delta * 10.0, 0.0, 1.0)

	if is_knocked or fight_anim == "Die 1":
		root_body.rotation.x = lerpf(root_body.rotation.x, -PI * 0.48, dt_smooth)
		root_body.position.y = lerpf(root_body.position.y, 0.24, dt_smooth)
		if left_arm:
			left_arm.quaternion = left_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(-0.4, 0.0, 0.65)), dt_smooth)
		if right_arm:
			right_arm.quaternion = right_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(-0.4, 0.0, -0.65)), dt_smooth)
		return

	# Upright recovery
	root_body.position.y = lerpf(root_body.position.y, 0.0, dt_smooth)

	if is_celly or fight_anim == "Celly 1":
		var hop: float = absf(sin(float(Globals.ticks) * 0.20)) * 0.24
		root_body.position.y = hop
		root_body.rotation.x = lerpf(root_body.rotation.x, -0.06, clampf(delta * 8.0, 0.0, 1.0))
		var pump: float = sin(float(Globals.ticks) * 0.26) * 0.28
		if left_arm:
			left_arm.quaternion = Quaternion.from_euler(Vector3(-2.65 + pump, 0.0, 0.28))
		if right_arm:
			right_arm.quaternion = Quaternion.from_euler(Vector3(-2.65 - pump, 0.0, -0.28))
		return

	# Forward skating lean & cute chibi stride bob
	var target_lean: float = clampf(horiz_speed * 0.024, 0.0, 0.24)
	if is_checking:
		target_lean = 0.38
	root_body.rotation.x = lerpf(root_body.rotation.x, target_lean, dt_smooth)

	# Stubby leg skating stride + subtle side-to-side waddle like the 2D sprites!
	if horiz_speed > 0.6:
		stride_phase += delta * (5.0 + horiz_speed * 0.95)
		var swing: float = sin(stride_phase) * clampf(horiz_speed * 0.095, 0.22, 0.78)
		if left_leg:
			left_leg.rotation.x = swing
		if right_leg:
			right_leg.rotation.x = -swing
		root_body.rotation.z = lerpf(root_body.rotation.z, sin(stride_phase) * 0.045, dt_smooth)
	else:
		if left_leg:
			left_leg.rotation.x = lerpf(left_leg.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		if right_leg:
			right_leg.rotation.x = lerpf(right_leg.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		root_body.rotation.z = lerpf(root_body.rotation.z, 0.0, dt_smooth)

	# Arm poses
	if state == "fighting":
		var guard_x: float = -1.35
		var l_x: float = guard_x
		var r_x: float = guard_x
		if fight_anim == "Fight Jab":
			l_x = -1.75
		elif fight_anim == "Fight Cross":
			r_x = -1.95
		elif fight_anim == "Fight Uppercut":
			r_x = -2.40
		var fight_blend: float = clampf(delta * 18.0, 0.0, 1.0)
		if left_arm:
			left_arm.quaternion = left_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(l_x, 0.28, 0.08)), fight_blend)
		if right_arm:
			right_arm.quaternion = right_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(r_x, -0.28, -0.08)), fight_blend)
	elif _has_stick_targets and not is_checking:
		var arm_blend: float = clampf(delta * 18.0, 0.0, 1.0)
		# right_arm (+X in local +Z-forward frame = anatomical left) holds upper grip; left_arm holds lower shaft
		_aim_arm_toward_world(right_arm, _top_hand_world, arm_blend)
		_aim_arm_toward_world(left_arm, _bottom_hand_world, arm_blend)
	else:
		var arm_yaw: float = clampf(stick_local_angle, -1.25, 1.25)
		var arm_blend: float = clampf(delta * 14.0, 0.0, 1.0)
		var l_pitch: float = -0.95 if is_checking else (-0.45 + sin(stride_phase) * 0.25 if horiz_speed > 0.6 else -0.25)
		var r_pitch: float = -0.95 if is_checking else (-0.45 - sin(stride_phase) * 0.25 if horiz_speed > 0.6 else -0.25)
		if left_arm:
			left_arm.quaternion = left_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(l_pitch, arm_yaw * 0.45, 0.14)), arm_blend)
		if right_arm:
			right_arm.quaternion = right_arm.quaternion.normalized().slerp(Quaternion.from_euler(Vector3(r_pitch, arm_yaw * 0.65, -0.14)), arm_blend)
