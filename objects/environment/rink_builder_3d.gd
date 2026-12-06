class_name RinkBuilder3D
extends Node3D

@export var is_practice: bool = false

var boards_body: StaticBody3D = null
var boards_colliders: Array[CollisionShape3D] = []
var lights_node: Node3D = null
var arena_dir_light: DirectionalLight3D = null
var ice_mesh_instance: MeshInstance3D = null

func _ready() -> void:
	_build_environment_and_lights()
	_build_ice_floor()
	_build_boards_and_glass()
	_build_arena_stands()
	_build_penalty_box_and_bench_frames()


func set_boards_disabled(disabled: bool) -> void:
	for col in boards_colliders:
		if is_instance_valid(col):
			col.set_deferred("disabled", disabled)


func set_pregame_darkness(dark: bool) -> void:
	if arena_dir_light:
		arena_dir_light.light_energy = 0.25 if dark else 1.25
	if lights_node:
		for child in lights_node.get_children():
			if child is SpotLight3D:
				child.visible = dark


func _build_environment_and_lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.10, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.82, 0.92)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.13, 0.18)
	env.fog_density = 0.004

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	arena_dir_light = DirectionalLight3D.new()
	arena_dir_light.name = "ArenaSunLight"
	arena_dir_light.rotation_degrees = Vector3(-58.0, 28.0, 0.0)
	arena_dir_light.light_color = Color(0.96, 0.98, 1.0)
	arena_dir_light.light_energy = 0.25 if not is_practice else 1.25
	arena_dir_light.shadow_enabled = true
	arena_dir_light.shadow_opacity = 0.45
	add_child(arena_dir_light)

	# Overhead arena fill lights
	for lx in [-16.0, 0.0, 16.0]:
		var fill := OmniLight3D.new()
		fill.position = Vector3(lx, 12.5, 0.0)
		fill.light_color = Color(0.92, 0.96, 1.0)
		fill.light_energy = 1.6
		fill.omni_range = 32.0
		fill.omni_attenuation = 1.1
		add_child(fill)

	# Pre-game sweeping spotlights
	lights_node = Node3D.new()
	lights_node.name = "Lights"
	add_child(lights_node)
	var home_team: Dictionary = StatBook.TEAMS[Globals.home_team_index]
	var spot_colors: Array[Color] = [
		home_team["body_color"],
		home_team["head_color"],
		home_team["foot_color"],
	]
	for i in range(3):
		var col: Color = spot_colors[i]
		col.v = 1.0
		var spot := SpotLight3D.new()
		spot.name = "Light%d" % (i + 1)
		spot.position = Vector3((i - 1) * 8.0, 11.0, 0.0)
		spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		spot.light_color = col
		spot.light_energy = 18.0
		spot.spot_range = 24.0
		spot.spot_angle = 26.0
		spot.visible = not is_practice
		lights_node.add_child(spot)


func _build_ice_floor() -> void:
	var hl: float = Globals.RINK_HALF_LENGTH
	var hw: float = Globals.RINK_HALF_WIDTH

	# Physics floor
	var floor_body := StaticBody3D.new()
	floor_body.name = "IceFloor"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 14
	var floor_phys := PhysicsMaterial.new()
	floor_phys.friction = 0.03
	floor_phys.bounce = 0.22
	floor_body.physics_material_override = floor_phys

	var floor_col := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3((hl + 6.0) * 2.0, 1.0, (hw + 6.0) * 2.0)
	floor_col.shape = floor_shape
	floor_col.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(floor_col)

	# Safety arena ceiling so lofted pucks never escape
	var ceil_col := CollisionShape3D.new()
	var ceil_shape := BoxShape3D.new()
	ceil_shape.size = Vector3((hl + 4.0) * 2.0, 1.0, (hw + 4.0) * 2.0)
	ceil_col.shape = ceil_shape
	ceil_col.position = Vector3(0.0, 11.5, 0.0)
	floor_body.add_child(ceil_col)

	add_child(floor_body)

	# Visual Ice Mesh with procedural rink markings + home logo
	ice_mesh_instance = MeshInstance3D.new()
	ice_mesh_instance.name = "IceMesh"
	var quad := PlaneMesh.new()
	quad.size = Vector2(hl * 2.0 + 0.4, hw * 2.0 + 0.4)
	ice_mesh_instance.mesh = quad
	ice_mesh_instance.position = Vector3(0.0, 0.0, 0.0)

	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_texture = _generate_rink_texture()
	ice_mat.roughness = 0.16
	ice_mat.metallic = 0.04
	ice_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	ice_mesh_instance.material_override = ice_mat
	add_child(ice_mesh_instance)

	# Surrounding dark arena floor outside rink
	var apron := MeshInstance3D.new()
	var apron_mesh := PlaneMesh.new()
	apron_mesh.size = Vector2(120.0, 80.0)
	apron.mesh = apron_mesh
	apron.position = Vector3(0.0, -0.05, 0.0)
	var apron_mat := StandardMaterial3D.new()
	apron_mat.albedo_color = Color(0.14, 0.16, 0.20)
	apron_mat.roughness = 0.85
	apron.material_override = apron_mat
	add_child(apron)


func _generate_rink_texture() -> ImageTexture:
	var w: int = 1200
	var h: int = 560
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var ice_base := Color(0.90, 0.95, 0.99, 1.0)
	img.fill(ice_base)

	var hl: float = Globals.RINK_HALF_LENGTH
	var hw: float = Globals.RINK_HALF_WIDTH

	var to_px := func(wx: float, wz: float) -> Vector2i:
		var px: int = int(round((wx + hl) / (hl * 2.0) * float(w)))
		var py: int = int(round((wz + hw) / (hw * 2.0) * float(h)))
		return Vector2i(clampi(px, 0, w - 1), clampi(py, 0, h - 1))

	var px_per_m: float = float(w) / (hl * 2.0)

	var draw_vline := func(wx: float, thickness_m: float, col: Color) -> void:
		var cx: int = to_px.call(wx, 0.0).x
		var half_t: int = maxi(1, int(round(thickness_m * px_per_m * 0.5)))
		for x in range(maxi(0, cx - half_t), mini(w, cx + half_t + 1)):
			for y in range(h):
				img.set_pixel(x, y, col)

	var draw_circle := func(wx: float, wz: float, radius_m: float, thickness_m: float, col: Color, filled: bool = false) -> void:
		var c: Vector2i = to_px.call(wx, wz)
		var r_px: float = radius_m * px_per_m
		var half_t: float = maxf(1.0, thickness_m * px_per_m * 0.5)
		var min_x: int = maxi(0, int(floor(c.x - r_px - half_t)))
		var max_x: int = mini(w - 1, int(ceil(c.x + r_px + half_t)))
		var min_y: int = maxi(0, int(floor(c.y - r_px - half_t)))
		var max_y: int = mini(h - 1, int(ceil(c.y + r_px + half_t)))
		for x in range(min_x, max_x + 1):
			for y in range(min_y, max_y + 1):
				var d: float = Vector2(float(x - c.x), float(y - c.y)).length()
				if filled:
					if d <= r_px:
						img.set_pixel(x, y, col)
				else:
					if absf(d - r_px) <= half_t:
						img.set_pixel(x, y, col)

	# Subtle skate-scratch horizontal shading bands for ice texture
	for y in range(0, h, 4):
		var tint: float = 0.985 if (y / 4) % 2 == 0 else 1.0
		var band_col := Color(ice_base.r * tint, ice_base.g * tint, ice_base.b, 1.0)
		for x in range(w):
			img.set_pixel(x, y, band_col)

	var red_line := Color(0.84, 0.14, 0.16, 1.0)
	var blue_line := Color(0.14, 0.34, 0.80, 1.0)
	var crease_fill := Color(0.58, 0.80, 0.96, 1.0)

	# Goal lines
	draw_vline.call(Globals.HOME_GOAL_X, 0.14, red_line)
	draw_vline.call(Globals.AWAY_GOAL_X, 0.14, red_line)

	# Blue lines
	draw_vline.call(-Globals.BLUE_LINE_X, 0.36, blue_line)
	draw_vline.call(Globals.BLUE_LINE_X, 0.36, blue_line)

	# Center red line
	draw_vline.call(0.0, 0.36, red_line)

	# Goal creases (semi-circles facing center ice)
	for side in [-1.0, 1.0]:
		var gx: float = Globals.HOME_GOAL_X if side < 0.0 else Globals.AWAY_GOAL_X
		var c: Vector2i = to_px.call(gx, 0.0)
		var r_px: float = 2.15 * px_per_m
		var min_x: int = maxi(0, int(floor(c.x - r_px - 2)))
		var max_x: int = mini(w - 1, int(ceil(c.x + r_px + 2)))
		var min_y: int = maxi(0, int(floor(c.y - r_px - 2)))
		var max_y: int = mini(h - 1, int(ceil(c.y + r_px + 2)))
		for x in range(min_x, max_x + 1):
			var in_front: bool = (x >= c.x) if side < 0.0 else (x <= c.x)
			if not in_front:
				continue
			for y in range(min_y, max_y + 1):
				var d: float = Vector2(float(x - c.x), float(y - c.y)).length()
				if d <= r_px - 2.0:
					img.set_pixel(x, y, crease_fill)
				elif d <= r_px + 1.0:
					img.set_pixel(x, y, red_line)

	# Center circle + dot
	draw_circle.call(0.0, 0.0, 4.4, 0.12, blue_line, false)
	draw_circle.call(0.0, 0.0, 0.35, 0.1, blue_line, true)

	# 4 End-zone faceoff circles + dots
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var fx: float = sx * Globals.FACEOFF_ZONE_X
			var fz: float = sz * Globals.FACEOFF_ZONE_Z
			draw_circle.call(fx, fz, 3.8, 0.10, red_line, false)
			draw_circle.call(fx, fz, 0.32, 0.1, red_line, true)
		# Neutral zone dots
		for sz in [-1.0, 1.0]:
			draw_circle.call(sx * (Globals.BLUE_LINE_X - 2.2), sz * Globals.FACEOFF_ZONE_Z, 0.28, 0.1, red_line, true)

	# Stamp home team logo at center ice (subtly frosted under ice)
	var logo_tex: Texture2D = Globals.get_team_logo_texture(Globals.home_team_index)
	if logo_tex != null:
		var logo_img: Image = logo_tex.get_image()
		if logo_img != null:
			logo_img = logo_img.duplicate()
			if logo_img.is_compressed():
				logo_img.decompress()
			if logo_img.get_format() != Image.FORMAT_RGBA8:
				logo_img.convert(Image.FORMAT_RGBA8)
			var target_sz: int = int(6.0 * px_per_m)
			logo_img.resize(target_sz, target_sz, Image.INTERPOLATE_BILINEAR)
			var cx: int = w / 2 - target_sz / 2
			var cy: int = h / 2 - target_sz / 2
			for lx in range(target_sz):
				for ly in range(target_sz):
					var px_col: Color = logo_img.get_pixel(lx, ly)
					if px_col.a > 0.05:
						var ix: int = cx + lx
						var iy: int = cy + ly
						if ix >= 0 and ix < w and iy >= 0 and iy < h:
							var dst: Color = img.get_pixel(ix, iy)
							var alpha: float = px_col.a * 0.42
							img.set_pixel(ix, iy, dst.lerp(Color(px_col.r, px_col.g, px_col.b, 1.0), alpha))

	return ImageTexture.create_from_image(img)


func _get_rink_perimeter_points() -> PackedVector2Array:
	var hl: float = Globals.RINK_HALF_LENGTH
	var hw: float = Globals.RINK_HALF_WIDTH
	var r: float = Globals.RINK_CORNER_RADIUS
	var pts := PackedVector2Array()
	var corner_steps: int = 8

	# 4 corner centers (clockwise in XZ plane)
	var corners := [
		{"cx": hl - r, "cz": -hw + r, "start": -PI * 0.5, "end": 0.0},
		{"cx": hl - r, "cz": hw - r, "start": 0.0, "end": PI * 0.5},
		{"cx": -hl + r, "cz": hw - r, "start": PI * 0.5, "end": PI},
		{"cx": -hl + r, "cz": -hw + r, "start": PI, "end": PI * 1.5},
	]
	for c in corners:
		for s in range(corner_steps + 1):
			var t: float = float(s) / float(corner_steps)
			var ang: float = lerpf(float(c["start"]), float(c["end"]), t)
			pts.append(Vector2(float(c["cx"]) + cos(ang) * r, float(c["cz"]) + sin(ang) * r))
	return pts


func _build_boards_and_glass() -> void:
	boards_body = StaticBody3D.new()
	boards_body.name = "Boards"
	boards_body.collision_layer = 1
	boards_body.collision_mask = 14
	var board_phys := PhysicsMaterial.new()
	board_phys.friction = 0.08
	board_phys.bounce = 0.62
	boards_body.physics_material_override = board_phys
	add_child(boards_body)

	var kick_mat := StandardMaterial3D.new()
	kick_mat.albedo_color = Color(0.95, 0.78, 0.12)
	kick_mat.roughness = 0.4

	var board_mat := StandardMaterial3D.new()
	board_mat.albedo_color = Color(0.94, 0.95, 0.97)
	board_mat.roughness = 0.35

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.82, 0.14, 0.16)
	rail_mat.roughness = 0.3

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.75, 0.90, 1.0, 0.16)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.08
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.22, 0.25, 0.30)
	post_mat.metallic = 0.6
	post_mat.roughness = 0.4

	var pts: PackedVector2Array = _get_rink_perimeter_points()
	var n: int = pts.size()
	var wall_thick: float = 0.5
	var glass_height: float = 1.95
	var board_height: float = 1.15

	var visual_root := Node3D.new()
	visual_root.name = "BoardsVisual"
	add_child(visual_root)

	for i in range(n):
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[(i + 1) % n]
		var seg: Vector2 = p2 - p1
		var seg_len: float = seg.length()
		if seg_len < 0.05:
			continue

		var mid: Vector2 = (p1 + p2) * 0.5
		var dir2: Vector2 = seg / seg_len
		# Outward normal (clockwise perimeter -> outward is (dir2.y, -dir2.x))
		var out2 := Vector2(dir2.y, -dir2.x)
		var yaw: float = atan2(dir2.x, dir2.y) # +Z aligned along seg? Let's align X along seg:
		var seg_yaw: float = atan2(-dir2.y, dir2.x)

		# Solid collider (boards + glass combined up to y=3.2)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(seg_len + 0.16, board_height + glass_height, wall_thick)
		col.shape = box
		var col_center := mid + out2 * (wall_thick * 0.5)
		col.position = Vector3(col_center.x, (board_height + glass_height) * 0.5, col_center.y)
		col.rotation.y = seg_yaw
		boards_body.add_child(col)
		boards_colliders.append(col)

		# Visual segment container
		var seg_node := Node3D.new()
		var vis_center := mid + out2 * 0.14
		seg_node.position = Vector3(vis_center.x, 0.0, vis_center.y)
		seg_node.rotation.y = seg_yaw
		visual_root.add_child(seg_node)

		# Yellow kickplate
		var kick := MeshInstance3D.new()
		var kick_box := BoxMesh.new()
		kick_box.size = Vector3(seg_len + 0.06, 0.18, 0.28)
		kick.mesh = kick_box
		kick.position = Vector3(0.0, 0.09, 0.0)
		kick.material_override = kick_mat
		seg_node.add_child(kick)

		# White dasher board
		var dasher := MeshInstance3D.new()
		var dasher_box := BoxMesh.new()
		dasher_box.size = Vector3(seg_len + 0.06, 0.92, 0.26)
		dasher.mesh = dasher_box
		dasher.position = Vector3(0.0, 0.18 + 0.46, 0.0)
		dasher.material_override = board_mat
		seg_node.add_child(dasher)

		# Red top rail
		var rail := MeshInstance3D.new()
		var rail_box := BoxMesh.new()
		rail_box.size = Vector3(seg_len + 0.08, 0.08, 0.32)
		rail.mesh = rail_box
		rail.position = Vector3(0.0, 1.14, 0.0)
		rail.material_override = rail_mat
		seg_node.add_child(rail)

		# Translucent plexiglass (omit directly in front of player benches for realistic look)
		var is_bench_front: bool = absf(mid.y + Globals.RINK_HALF_WIDTH) < 0.6 and (
			(mid.x > -10.0 and mid.x < -3.0) or (mid.x > 3.0 and mid.x < 10.0)
		)
		if not is_bench_front:
			var glass := MeshInstance3D.new()
			var glass_box := BoxMesh.new()
			glass_box.size = Vector3(seg_len + 0.02, glass_height, 0.05)
			glass.mesh = glass_box
			glass.position = Vector3(0.0, board_height + glass_height * 0.5, 0.0)
			glass.material_override = glass_mat
			seg_node.add_child(glass)

			# Glass stanchion at segment end
			var post := MeshInstance3D.new()
			var post_box := BoxMesh.new()
			post_box.size = Vector3(0.08, glass_height + 0.04, 0.10)
			post.mesh = post_box
			post.position = Vector3(seg_len * 0.5, board_height + glass_height * 0.5, 0.0)
			post.material_override = post_mat
			seg_node.add_child(post)


func _build_arena_stands() -> void:
	var stands := Node3D.new()
	stands.name = "ArenaStands"
	add_child(stands)

	var concrete_mat := StandardMaterial3D.new()
	concrete_mat.albedo_color = Color(0.20, 0.22, 0.27)
	concrete_mat.roughness = 0.85

	var seat_mat := StandardMaterial3D.new()
	var home_col: Color = StatBook.TEAMS[Globals.home_team_index]["body_color"]
	seat_mat.albedo_color = home_col.darkened(0.35)
	seat_mat.roughness = 0.65

	# 4 stepped rows along -Z, +Z, -X, +X
	for row in range(4):
		var step_h: float = 0.8 + float(row) * 0.95
		var offset_z: float = Globals.RINK_HALF_WIDTH + 3.2 + float(row) * 1.9
		var offset_x: float = Globals.RINK_HALF_LENGTH + 2.6 + float(row) * 1.9

		# North & South stands
		for sz in [-1.0, 1.0]:
			var tier := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(Globals.RINK_HALF_LENGTH * 2.0 + 4.0, step_h, 1.8)
			tier.mesh = bm
			tier.position = Vector3(0.0, step_h * 0.5, sz * offset_z)
			tier.material_override = concrete_mat if row % 2 == 0 else seat_mat
			stands.add_child(tier)

		# West & East stands
		for sx in [-1.0, 1.0]:
			var tier := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(1.8, step_h, Globals.RINK_HALF_WIDTH * 2.0 + 4.0)
			tier.mesh = bm
			tier.position = Vector3(sx * offset_x, step_h * 0.5, 0.0)
			tier.material_override = concrete_mat if row % 2 == 0 else seat_mat
			stands.add_child(tier)


func _build_penalty_box_and_bench_frames() -> void:
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.18, 0.20, 0.24)
	frame_mat.roughness = 0.6

	var bench_wood := StandardMaterial3D.new()
	bench_wood.albedo_color = Color(0.36, 0.24, 0.16)
	bench_wood.roughness = 0.7

	# Home & Away team benches on -Z side
	for bx in [Globals.HOME_BENCH_X, Globals.AWAY_BENCH_X]:
		var seat := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(6.6, 0.45, 0.7)
		seat.mesh = bm
		seat.position = Vector3(bx, 0.25, -Globals.RINK_HALF_WIDTH - 1.3)
		seat.material_override = bench_wood
		add_child(seat)

		var back_wall := MeshInstance3D.new()
		var bw := BoxMesh.new()
		bw.size = Vector3(6.8, 1.25, 0.2)
		back_wall.mesh = bw
		back_wall.position = Vector3(bx, 0.625, -Globals.RINK_HALF_WIDTH - 1.9)
		back_wall.material_override = frame_mat
		add_child(back_wall)

	# Penalty box on +Z side
	var pen_seat := MeshInstance3D.new()
	var pbm := BoxMesh.new()
	pbm.size = Vector3(5.4, 0.45, 0.7)
	pen_seat.mesh = pbm
	pen_seat.position = Vector3(0.0, 0.25, Globals.RINK_HALF_WIDTH + 1.3)
	pen_seat.material_override = bench_wood
	add_child(pen_seat)

	var pen_back := MeshInstance3D.new()
	var pbw := BoxMesh.new()
	pbw.size = Vector3(5.6, 1.3, 0.2)
	pen_back.mesh = pbw
	pen_back.position = Vector3(0.0, 0.65, Globals.RINK_HALF_WIDTH + 1.9)
	pen_back.material_override = frame_mat
	add_child(pen_back)
