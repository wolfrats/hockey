class_name PuckTrail3D
extends MeshInstance3D

const MAX_POINTS: int = 24
const TRAIL_HALF_WIDTH: float = 0.10
const MIN_TRAIL_SPEED: float = 5.0
const MAX_TRAIL_SPEED: float = 16.5
const POINT_LIFETIME: float = 0.34

var points: Array[Dictionary] = []
var immediate: ImmediateMesh = null
var trail_mat: StandardMaterial3D = null


func _ready() -> void:
	top_level = true
	immediate = ImmediateMesh.new()
	mesh = immediate
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	trail_mat = StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail_mat.no_depth_test = false
	material_override = trail_mat


func clear() -> void:
	points.clear()
	if immediate:
		immediate.clear_surfaces()


func step_trail(delta: float, world_pos: Vector3, vel: Vector3, is_visible: bool) -> void:
	if not is_visible:
		clear()
		return

	for i in range(points.size() - 1, -1, -1):
		points[i]["age"] = float(points[i]["age"]) + delta
		if float(points[i]["age"]) >= POINT_LIFETIME:
			points.remove_at(i)

	var speed: float = vel.length()
	if speed >= MIN_TRAIL_SPEED:
		var should_add: bool = points.is_empty() or (points[points.size() - 1]["pos"] as Vector3).distance_to(world_pos) > 0.14
		if should_add:
			points.append({
				"pos": world_pos,
				"age": 0.0,
				"speed": speed,
			})
			while points.size() > MAX_POINTS:
				points.pop_front()

	_rebuild_mesh()


func _rebuild_mesh() -> void:
	if immediate == null:
		return
	immediate.clear_surfaces()
	if points.size() < 2:
		return

	immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(points.size()):
		var p: Vector3 = points[i]["pos"]
		var age: float = float(points[i]["age"])
		var speed: float = float(points[i]["speed"])
		var life_t: float = clampf(1.0 - age / POINT_LIFETIME, 0.0, 1.0)
		var speed_t: float = clampf((speed - MIN_TRAIL_SPEED) / (MAX_TRAIL_SPEED - MIN_TRAIL_SPEED), 0.0, 1.0)

		var tangent: Vector3
		if i < points.size() - 1:
			tangent = (points[i + 1]["pos"] as Vector3) - p
		else:
			tangent = p - (points[i - 1]["pos"] as Vector3)
		tangent.y = 0.0
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.RIGHT
		else:
			tangent = tangent.normalized()
		var side: Vector3 = Vector3(-tangent.z, 0.0, tangent.x) * (TRAIL_HALF_WIDTH * life_t * (0.5 + 0.7 * speed_t))

		var base_col: Color = Color(0.45, 0.85, 1.0).lerp(Color(1.0, 0.55, 0.12), speed_t)
		if speed_t > 0.75:
			base_col = base_col.lerp(Color(1.0, 0.18, 0.08), (speed_t - 0.75) * 4.0)
		base_col.a = life_t * (0.28 + 0.52 * speed_t)

		var p_off := Vector3(p.x, maxf(0.03, p.y), p.z)
		immediate.surface_set_color(base_col)
		immediate.surface_add_vertex(p_off - side)
		immediate.surface_set_color(base_col)
		immediate.surface_add_vertex(p_off + side)

	immediate.surface_end()
