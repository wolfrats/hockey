extends Node2D

enum NetEntryState {
	OUTSIDE = 0,
	ENTERED_FRONT = 1,
	ENTERED_WALL = 2,
}

var _net_hull: PackedVector2Array = PackedVector2Array()
var _front_edges: Array = []
var _wall_edges: Array = []
var _net_geometry_built: bool = false


func _ready() -> void:
	add_to_group("goals")
	_build_net_geometry()


func _build_net_geometry() -> void:
	_net_geometry_built = true
	_net_hull = PackedVector2Array()
	_front_edges.clear()
	_wall_edges.clear()

	var parent_node := get_parent()
	if parent_node == null:
		return
	var col_poly := parent_node.get_node_or_null("CollisionPolygon2D") as CollisionPolygon2D
	if col_poly == null or col_poly.polygon.size() < 3:
		return

	var world_pts := PackedVector2Array()
	for pt in col_poly.polygon:
		world_pts.append(col_poly.to_global(pt))

	var hull := Geometry2D.convex_hull(world_pts)
	if hull.size() > 1 and hull[0].is_equal_approx(hull[hull.size() - 1]):
		hull.remove_at(hull.size() - 1)
	if hull.size() < 3:
		return

	var centroid := Vector2.ZERO
	for pt in hull:
		centroid += pt
	centroid /= float(hull.size())

	var goal_center: Vector2 = global_position
	var shape_node := get_node_or_null("Area2D/CollisionShape2D") as CollisionShape2D
	if shape_node != null:
		goal_center = shape_node.global_position
	if centroid.distance_to(goal_center) > 250.0:
		return

	_net_hull = hull
	var open_dir_x: float = 1.0 if goal_center.x < 1005.5 else -1.0
	var count: int = hull.size()
	for i in range(count):
		var a: Vector2 = hull[i]
		var b: Vector2 = hull[(i + 1) % count]
		var edge: Vector2 = b - a
		if edge.length_squared() < 0.0001:
			continue
		var normal: Vector2 = Vector2(edge.y, -edge.x).normalized()
		var mid: Vector2 = (a + b) * 0.5
		if normal.dot(mid - centroid) < 0.0:
			normal = -normal
		if normal.x * open_dir_x > 0.5:
			_front_edges.append([a, b])
		else:
			_wall_edges.append([a, b])


func _segment_intersect_t(p1: Vector2, p2: Vector2, q1: Vector2, q2: Vector2, eps: float = 0.0001) -> float:
	var r: Vector2 = p2 - p1
	var s: Vector2 = q2 - q1
	var denom: float = r.x * s.y - r.y * s.x
	if absf(denom) < 0.000001:
		return -1.0
	var qp: Vector2 = q1 - p1
	var t: float = (qp.x * s.y - qp.y * s.x) / denom
	var u: float = (qp.x * r.y - qp.y * r.x) / denom
	if t >= -eps and t <= 1.0 + eps and u >= -eps and u <= 1.0 + eps:
		return clampf(t, 0.0, 1.0)
	return -1.0


func evaluate_net_step(prev_state: int, from_pos: Vector2, to_pos: Vector2) -> int:
	if not _net_geometry_built:
		_build_net_geometry()
	if _net_hull.size() < 3:
		return NetEntryState.OUTSIDE

	var from_in: bool = Geometry2D.is_point_in_polygon(from_pos, _net_hull)
	var to_in: bool = Geometry2D.is_point_in_polygon(to_pos, _net_hull)

	if not from_in and to_in:
		for edge in _front_edges:
			if _segment_intersect_t(from_pos, to_pos, edge[0], edge[1], 0.001) >= 0.0:
				return NetEntryState.ENTERED_FRONT
		return NetEntryState.ENTERED_WALL
	elif from_in and not to_in:
		return NetEntryState.OUTSIDE
	elif not from_in and not to_in:
		var min_wall_t: float = -1.0
		for edge in _wall_edges:
			var t: float = _segment_intersect_t(from_pos, to_pos, edge[0], edge[1])
			if t >= 0.0 and (min_wall_t < 0.0 or t < min_wall_t):
				min_wall_t = t
		if min_wall_t >= 0.0:
			var min_front_t: float = -1.0
			for edge in _front_edges:
				var t: float = _segment_intersect_t(from_pos, to_pos, edge[0], edge[1])
				if t >= 0.0 and (min_front_t < 0.0 or t < min_front_t):
					min_front_t = t
			if min_front_t >= 0.0 and min_wall_t < min_front_t:
				return NetEntryState.ENTERED_WALL
		return NetEntryState.OUTSIDE
	else:
		return prev_state


func _on_area_2d_body_entered(body: Node2D) -> void:
	if body is Puck:
		if Globals.manager.is_practice:
			body.home.call_deferred()
			return

		var goal_name = get_parent().name
		var through_net: bool = body.did_enter_goal_through_net(self) if body.has_method("did_enter_goal_through_net") else false

		if "anim_manager" in Globals.manager and Globals.manager.anim_manager != null:
			if Globals.manager.anim_manager.current_phase == AnimationManager.Phase.SHOOTOUT_ACTIVE:
				if Globals.manager.has_method("on_shootout_goal"):
					Globals.manager.on_shootout_goal(goal_name, through_net)
				return
			if Globals.manager.anim_manager.current_phase != AnimationManager.Phase.PLAYING:
				return

		if through_net:
			var offender: Skater = null
			if "last_possessor_skater" in body and body.last_possessor_skater != null and is_instance_valid(body.last_possessor_skater):
				offender = body.last_possessor_skater
			elif body.posessor != null and is_instance_valid(body.posessor):
				offender = body.posessor
			if Globals.manager.has_method("call_shot_through_net_penalty"):
				Globals.manager.call_shot_through_net_penalty(offender, goal_name, body.global_position)
			else:
				body.home.call_deferred()
			return

		if body.posessor != null and body.has_method("refresh_current_possessor_info"):
			body.refresh_current_possessor_info()

		if not body.shot_on_goal_counted and body.last_possessor != "":
			if not Globals.shot_stats.has(body.last_possessor):
				Globals.shot_stats[body.last_possessor] = 0
			Globals.shot_stats[body.last_possessor] += 1
			if not body.last_possessor_info.is_empty():
				var info: Dictionary = body.last_possessor_info
				Globals.record_skater_stat(
					int(info.get("team_index", -1)),
					bool(info.get("home_team", false)),
					int(info.get("number", 0)),
					str(info.get("name", "")),
					"shots",
					1
				)
			body.shot_on_goal_counted = true

		Globals.manager.goal_scored(
			goal_name,
			body.last_possessor,
			body.assist_possessor,
			body.last_possessor_info,
			body.assist_possessor_info
		)
		if "anim_manager" in Globals.manager and Globals.manager.anim_manager != null:
			Globals.manager.anim_manager.on_goal_scored(goal_name == "AwayGoal")
		else:
			var pucks = get_tree().get_nodes_in_group("pucks")
			for p in pucks:
				p.home.call_deferred()
			var skaters = get_tree().get_nodes_in_group("skaters")
			for s in skaters:
				if s.has_method("home"):
					s.home.call_deferred()
