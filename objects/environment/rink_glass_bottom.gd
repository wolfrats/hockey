extends Sprite2D

const _HIDDEN_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(0.0, 1.8),
	Vector2(0.0, -1.8),
	Vector2(2.5, 0.0),
	Vector2(-2.5, 0.0),
	Vector2(2.0, 1.5),
	Vector2(-2.0, 1.5),
]

var _mat: ShaderMaterial = null
var _tex_size: Vector2 = Vector2.ZERO
var _tex_half_size: Vector2 = Vector2.ZERO
var _wall_w: int = 0
var _wall_h: int = 0
var _wall_image: Image = null
var _wall_bounds: Rect2 = Rect2()
var _positions: PackedVector2Array = PackedVector2Array()
var _hidden_vals: PackedFloat32Array = PackedFloat32Array()
var _last_puck_count: int = -1


func _ready() -> void:
	_mat = material as ShaderMaterial
	if texture == null:
		return
	_tex_size = texture.get_size()
	_tex_half_size = _tex_size * 0.5
	_positions.resize(8)
	_hidden_vals.resize(8)
	var img: Image = texture.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		_wall_image = img
		_wall_w = img.get_width()
		_wall_h = img.get_height()
		var used: Rect2i = img.get_used_rect()
		if used.size.x > 0 and used.size.y > 0:
			_wall_bounds = Rect2(used).grow(4.0)
		else:
			_wall_bounds = Rect2(Vector2.ZERO, _tex_size).grow(4.0)


func _is_bottom_wall(tex_x: float, tex_y: float) -> float:
	var ix: int = clampi(int(floor(tex_x)), 0, _wall_w - 1)
	var iy: int = clampi(int(floor(tex_y)), 0, _wall_h - 1)
	var c: Color = _wall_image.get_pixel(ix, iy)
	return 1.0 if (c.a > 0.5 and c.r > 0.92) else 0.0


func _sample_bottom_wall_smooth(tex_pos: Vector2) -> float:
	var px: float = tex_pos.x - 0.5
	var py: float = tex_pos.y - 0.5
	var p0x: float = floor(px) + 0.5
	var p0y: float = floor(py) + 0.5
	var fx: float = px - floor(px)
	var fy: float = py - floor(py)
	var v00: float = _is_bottom_wall(p0x, p0y)
	var v10: float = _is_bottom_wall(p0x + 1.0, p0y)
	var v01: float = _is_bottom_wall(p0x, p0y + 1.0)
	var v11: float = _is_bottom_wall(p0x + 1.0, p0y + 1.0)
	return lerpf(lerpf(v00, v10, fx), lerpf(v01, v11, fx), fy)


func _get_puck_hidden_amount(puck_pos: Vector2) -> float:
	if _wall_image == null:
		return 1.0
	if not _wall_bounds.has_point(puck_pos):
		return 0.0
	var hits: float = 0.0
	for off in _HIDDEN_OFFSETS:
		hits += _sample_bottom_wall_smooth(puck_pos + off)
	if hits <= 0.0:
		return 0.0
	return smoothstep(0.0, 1.5, hits)


func _process(_delta: float) -> void:
	if _mat == null or texture == null:
		return
	var pucks := get_tree().get_nodes_in_group("pucks")
	var count: int = 0
	var half_offset := _tex_half_size if centered else Vector2.ZERO
	for node in pucks:
		if node is Node2D and node.is_visible_in_tree():
			var visual_global_pos: Vector2
			if node is Puck:
				visual_global_pos = node.get_visual_position()
			else:
				var sprite := node.get_node_or_null("Sprite") as Node2D
				if sprite:
					visual_global_pos = sprite.global_position + Vector2(4.0, 2.0)
				else:
					visual_global_pos = node.global_position + Vector2(0.0, 38.0)
			var tex_pos := to_local(visual_global_pos) + half_offset
			var hidden := _get_puck_hidden_amount(tex_pos)
			if hidden > 0.0:
				_positions[count] = tex_pos
				_hidden_vals[count] = hidden
				count += 1
				if count >= 8:
					break
	if count != _last_puck_count:
		_mat.set_shader_parameter("puck_count", count)
		_last_puck_count = count
	if count > 0:
		_mat.set_shader_parameter("puck_positions", _positions)
		_mat.set_shader_parameter("puck_hidden", _hidden_vals)
