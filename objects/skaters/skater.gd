class_name Skater
extends RigidBody2D
var counter = 0
@export var ghost: Ghost
var ai: Ghost
@export var home_team: bool
@export var stats: Stats.ClassTypes
@export var jersey_number: int = 0
@export var skater_name: String = ""
var statbook: Stats.StatBlock
var rammed: bool = false
var charging: bool = false
var sprinting: bool = false
var started_charge: int = 0
var knocked_over: int = 0
var was_knocked_over: bool = false
var checking: int = 0
var holding: int = 0
var swapping: int = 0
var puck: Puck = null
var skate_dir: Vector2 = Vector2.ONE
var last_move: Vector2 = Vector2.ONE
var facing_dir: Vector2 = Vector2.ONE
var scrape_counter: int = 0
var faceoff_cooldown: float = 0.0
var faceoff_shake: float = 0.0
var initial_position: Vector2
var base_initial_position: Vector2
var needs_reset: bool = false
var anim_state: String = ""
var celebrating: bool = false
var health: float
var spring: DampedSpringJoint2D
var penalty_time: float = 0.0
var is_major_penalty: bool = false
var needs_penalty_reset: bool = false
var ot_benched: bool = false
var morale_boost_timer: float = 0.0
var fight_heat: Dictionary = {}
var fight_spectate_target: Vector2 = Vector2.ZERO
var fight_anim_override: String = ""
var fight_frame_override: int = -1
var fight_flip_override: int = 0
var shot_followthrough_start: int = 0
var shot_followthrough_until: int = 0
var shot_followthrough_flip_h: bool = false
const PENALTY_STATES = ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]
const GRAB_FABRIC_SCRIPT = preload("res://objects/skaters/grab_fabric.gd")
const ICESPLUTTER_SCENE = preload("res://objects/environment/icesplutter.tscn")

var damage_tween: Tween
var skater_size: String = "medium"
var current_anim_name: String = "Skate Left"
var current_frame: int = 0
var replay_grab_target: Skater = null
var grab_fabric: Node2D = null
var skater_slot_index: int = -1
var skater_variants: Array = []
var active_variant_index: int = 0
var swapped_this_shift: bool = false
var active_bench: Node = null

@onready var sprite: Sprite2D = $Sprite
var _collision_layer_4_disabled: bool = false
var _last_logo_anim: String = ""
var _last_logo_frame: int = -1
var _last_logo_flip: bool = false
var _last_applied_variant: int = -1
var _cached_jersey_color: Color = Color.WHITE
var _has_cached_jersey_color: bool = false

enum LookDir {
	SIDE,
	DOWN,
	UP
}


func _ready() -> void:
	initial_position = global_position
	base_initial_position = initial_position
	add_to_group("skaters")

	var team_index: int = Globals.home_team_index if home_team else Globals.away_team_index
	var team_data = StatBook.TEAMS[team_index]
	var index = get_index()
	skater_slot_index = index
	if index >= 0 and index < team_data["composition"].size():
		stats = team_data["composition"][index]
	
	statbook = StatBook.Classes[stats]
	skater_size = statbook.size
	mass = statbook.weight
	health = statbook.max_health
	spring = $Spring #DampedSpringJoint2D.new()
	#add_child(spring)
	spring.node_a = get_path()
	# The texture itself will be updated dynamically in _physics_process based on animation state
	if home_team:
		facing_dir = Vector2(1, 0)
		sprite.material = Globals.home_shader_material.duplicate()
	else:
		facing_dir = Vector2(-1, 0)
		sprite.material = Globals.away_shader_material.duplicate()
	if sprite.material is ShaderMaterial:
		var shader_shirt = sprite.material.get_shader_parameter("replace_shirt")
		if shader_shirt is Color:
			_cached_jersey_color = shader_shirt
			_has_cached_jersey_color = true
	sprite.region_enabled = true

	skater_variants = Globals.get_skater_variants(team_index, index)
	active_variant_index = 0
	if skater_variants.is_empty():
		var fallback_profile: Dictionary = Globals.get_goalie_profile(team_index)
		if not fallback_profile.is_empty():
			skater_variants = [fallback_profile]
	apply_active_appearance()
	if stats == Stats.ClassTypes.LIGHT:
		$Sprite.scale.x = 0.9
		$Sprite.scale.y = 1.1
	if stats == Stats.ClassTypes.DMAN:
		$Sprite.scale.x = 0.9
		$Sprite.scale.y = 1.2
	if stats == Stats.ClassTypes.HEAVY:
		$Sprite.scale.x = 1.2
		#$Sprite.scale.y = 1.1
	if stats == StatBook.ClassTypes.GIANT:
		$Sprite.scale *= 2
		$CollisionShape2D.scale *= 2
	if not Globals.manager.is_practice:
		ai = preload("res://objects/skaters/ai.tscn").instantiate()
		add_child(ai)

	grab_fabric = GRAB_FABRIC_SCRIPT.new()
	grab_fabric.name = "GrabFabric"
	add_child(grab_fabric)


func apply_active_appearance() -> void:
	if skater_variants.is_empty():
		return
	var variant_idx: int = active_variant_index % skater_variants.size()
	var profile: Dictionary = skater_variants[variant_idx]
	jersey_number = Globals.apply_player_profile(sprite.material, profile)
	skater_name = str(profile.get("name", "Skater #%d" % jersey_number))
	_last_applied_variant = variant_idx


func apply_replay_appearance(variant_idx: int, anim_name: String, frame: int, flip_h: bool) -> void:
	if not skater_variants.is_empty():
		var wrapped_idx: int = variant_idx % skater_variants.size()
		if wrapped_idx != _last_applied_variant:
			Globals.apply_player_profile(sprite.material, skater_variants[wrapped_idx])
			_last_applied_variant = wrapped_idx
	if anim_name != _last_logo_anim or frame != _last_logo_frame or flip_h != _last_logo_flip:
		Globals.apply_logo_offset(sprite.material, anim_name, frame, flip_h)
		_last_logo_anim = anim_name
		_last_logo_frame = frame
		_last_logo_flip = flip_h

func get_team_index() -> int:
	return Globals.home_team_index if home_team else Globals.away_team_index

func get_skater_display() -> String:
	var n: String = skater_name if skater_name != "" else ("Skater #%d" % jersey_number)
	return "#%d %s" % [jersey_number, n]

func is_out_of_play() -> bool:
	return is_in_penalty() or ot_benched

func set_ot_benched(benched: bool) -> void:
	ot_benched = benched
	visible = not benched
	if has_node("CollisionShape2D"):
		$CollisionShape2D.set_deferred("disabled", benched)
	set_deferred("freeze", benched)
	if benched:
		release_grab()
		charging = false
		sprinting = false
		if puck:
			puck.shoot(name, Vector2.ZERO)
			puck = null
		linear_velocity = Vector2.ZERO
	else:
		$Sprite.modulate = Color.WHITE

func release_from_penalty_early() -> void:
	if not is_in_penalty() or is_major_penalty:
		return
	penalty_time = 0.0
	is_major_penalty = false
	if anim_state == "entering_penalty" or anim_state == "in_penalty":
		anim_state = "leaving_penalty"

func finish_expired_penalty() -> void:
	if not is_in_penalty() or penalty_time > 0.0:
		return
	penalty_time = 0.0
	is_major_penalty = false
	needs_penalty_reset = false
	needs_reset = false
	anim_state = ""
	$Sprite.modulate.a = 1.0

func grant_morale_boost(duration: float = 15.0) -> void:
	morale_boost_timer = maxf(morale_boost_timer, duration)
	if statbook != null:
		health = statbook.max_health

func add_fight_heat(opponent: Skater, amount: float) -> float:
	if opponent == null or opponent == self or opponent.home_team == home_team:
		return 0.0
	var opp_id: int = opponent.get_instance_id()
	var my_id: int = get_instance_id()
	var next_val: float = float(fight_heat.get(opp_id, 0.0)) + amount
	fight_heat[opp_id] = next_val
	opponent.fight_heat[my_id] = float(opponent.fight_heat.get(my_id, 0.0)) + amount
	return maxf(next_val, float(opponent.fight_heat[my_id]))


func start_bench_swap(bench: Node = null) -> void:
	anim_state = "swapping"
	swapping = 0
	swapped_this_shift = false
	active_bench = bench
	health = statbook.max_health


func toggle_skater_variant() -> void:
	if skater_variants.size() < 2:
		return
	active_variant_index = 1 - active_variant_index
	apply_active_appearance()
	if active_bench != null and is_instance_valid(active_bench) and active_bench.has_method("set_bench_skater_profile"):
		var bench_variant_index: int = 1 - active_variant_index
		active_bench.set_bench_skater_profile(skater_slot_index, skater_variants[bench_variant_index])
		

func get_player_name() -> String:
	var current_name = "Home AI" if home_team else "Away AI"
	if ghost:
		current_name = ghost.name
	return current_name

func home() -> void:
	needs_reset = true
	self.puck = null
	health = statbook.max_health
	penalty_time = 0.0
	is_major_penalty = false
	holding = 0
	charging = false
	sprinting = false
	celebrating = false
	if ai != null:
		if "is_charging" in ai:
			ai.set("is_charging", false)
		if "power" in ai:
			ai.set("power", 0.0)
	fight_anim_override = ""
	fight_frame_override = -1
	fight_flip_override = 0
	shot_followthrough_until = 0
	knocked_over = 0
	was_knocked_over = false
	if not spring.node_b.is_empty():
		spring.node_b = NodePath("")

func penalty(duration: float, major: bool = false) -> void:
	var current_name = get_player_name()
	if not Globals.penalty_stats.has(current_name):
		Globals.penalty_stats[current_name] = 0
	Globals.penalty_stats[current_name] += 1
	Globals.record_skater_stat(get_team_index(), home_team, jersey_number, skater_name, "penalties", 1)

	penalty_time = duration
	is_major_penalty = major
	anim_state = "entering_penalty"
	if damage_tween and damage_tween.is_valid():
		damage_tween.kill()
	$Sprite.modulate = Color.WHITE
	fight_anim_override = ""
	fight_frame_override = -1
	fight_flip_override = 0
	shot_followthrough_until = 0
	checking = 0
	charging = false
	sprinting = false
	holding = 0
	if puck:
		puck.shoot(name, Vector2.ZERO)
		puck = null
	if not spring.node_b.is_empty():
		spring.node_b = NodePath("")

func is_in_penalty() -> bool:
	return anim_state in PENALTY_STATES

func do_check() -> void:
	if is_out_of_play() or anim_state == "fighting" or anim_state == "fight_spectate":
		return
	if checking <= Globals.ticks and knocked_over <= Globals.ticks:
		checking = Globals.ticks + 20

		var current_name = get_player_name()
		if not Globals.check_stats.has(current_name):
			Globals.check_stats[current_name] = 0
		Globals.check_stats[current_name] += 1

		# Find nearest opposing skater or referee
		var nearest_skater: Node2D = null
		var min_dist: float = INF
		var skaters = get_tree().get_nodes_in_group("skaters")
		var referees = get_tree().get_nodes_in_group("referees")
		var checkable_targets = skaters + referees
		for s in checkable_targets:
			if s is Skater and s.is_out_of_play():
				continue
			var is_opponent = true
			if "home_team" in s:
				is_opponent = s.home_team != home_team

			if is_opponent and s != self:
				var dist = global_position.distance_to(s.global_position)
				if dist < min_dist:
					min_dist = dist
					nearest_skater = s

		# Lunge forward
		var lunge_dir = Vector2.RIGHT if $Sprite.flip_h else Vector2.LEFT
		if nearest_skater:
			lunge_dir = (nearest_skater.global_position - global_position).normalized()
		else:
			if abs(last_move.y) > abs(last_move.x):
				lunge_dir = Vector2.DOWN if last_move.y > 0 else Vector2.UP
			elif last_move.length() > 0:
				lunge_dir = last_move.normalized()
		apply_impulse(lunge_dir * statbook.speed * 10.0)

		var hit_target = false
		var fight_started = false
		for s in checkable_targets:
			if s is Skater and s.is_out_of_play():
				continue
			if s != self and global_position.distance_to(s.global_position) < 80:
				var was_grabbing_target: bool = (spring != null and spring.node_b == s.get_path())
				var dmg = statbook.check_damage * randf_range(0.8, 1.2)
				if was_grabbing_target:
					dmg *= 1.5
				var target_downed_before = ("knocked_over" in s and s.knocked_over > Globals.ticks)
				if s.has_method("take_damage"):
					s.take_damage(dmg)
				if "spring" in s and s.spring:
					s.spring.node_b = NodePath("")

				if not Globals.hit_stats.has(current_name):
					Globals.hit_stats[current_name] = 0
				Globals.hit_stats[current_name] += 1
				Globals.record_skater_stat(get_team_index(), home_team, jersey_number, skater_name, "hits", 1)

				if not target_downed_before and "knocked_over" in s and s.knocked_over > Globals.ticks:
					if not Globals.down_stats.has(current_name):
						Globals.down_stats[current_name] = 0
					Globals.down_stats[current_name] += 1
					Globals.record_skater_stat(get_team_index(), home_team, jersey_number, skater_name, "downs", 1)

				# Knockback target
				var knockback_dir = (s.global_position - global_position).normalized()
				var mass_ratio = s.mass / mass if s is RigidBody2D else 1.0
				if s is RigidBody2D:
					s.apply_impulse(knockback_dir * dmg * 1.0 * mass_ratio)
				hit_target = true

				# Accumulate fight rivalry heat with opposing skaters
				if s is Skater and s.home_team != home_team and not fight_started and s.knocked_over <= Globals.ticks:
					var heat_gain: float = 35.0 if was_grabbing_target else 22.0
					if stats == Stats.ClassTypes.HEAVY or s.stats == Stats.ClassTypes.HEAVY:
						heat_gain += 10.0
					var total_heat: float = add_fight_heat(s, heat_gain)
					if Globals.manager != null and Globals.manager.has_method("try_start_fight"):
						if Globals.manager.try_start_fight(self, s, total_heat, was_grabbing_target):
							fight_started = true
							break
				elif s is Referee and not fight_started and not target_downed_before:
					if Globals.manager != null and Globals.manager.has_method("try_start_ref_fight"):
						if Globals.manager.try_start_ref_fight(self, s):
							fight_started = true
							break

		if hit_target:
			Globals.play_sound_at("Check", global_position)
			var camera = get_viewport().get_camera_2d()
			if camera:
				var shake_tween = create_tween()
				shake_tween.tween_property(camera, "offset", Vector2(randf_range(-10, 10), randf_range(-10, 10)), 0.05)
				shake_tween.tween_property(camera, "offset", Vector2(randf_range(-5, 5), randf_range(-5, 5)), 0.05)
				shake_tween.tween_property(camera, "offset", Vector2.ZERO, 0.05)
		else:
			Globals.play_sound_at("CheckMiss", global_position)
		if fight_started:
			return
		for ref in referees:
			if ref.has_method("is_in_cone") and ref.is_in_cone(global_position):
				if randf() < 0.3: # 30% chance to trigger a penalty
					if Globals.manager != null and Globals.manager.has_method("call_penalty_on_skater"):
						Globals.manager.call_penalty_on_skater(self, ref, 30.0)
					else:
						penalty(30.0)
					break


func release_grab() -> void:
	spring.node_b = NodePath("")
	holding = 0


func get_grabbed_skater() -> Skater:
	if spring == null or spring.node_b.is_empty():
		return null
	var held := get_node_or_null(spring.node_b)
	if held != null and is_instance_valid(held) and held is Skater:
		return held as Skater
	return null


func get_visual_grab_target() -> Skater:
	if Globals.manager != null and Globals.manager.is_replay:
		if replay_grab_target != null and is_instance_valid(replay_grab_target):
			return replay_grab_target
		return null
	return get_grabbed_skater()


func get_grab_hand_global_position() -> Vector2:
	var offset := Vector2(-34.0, 10.0)
	match current_anim_name:
		"Grab Left":
			offset = Vector2(-34.0, 10.0)
		"Grab Down", "Pummel Down", "Check Down":
			offset = Vector2(-33.0, 3.0)
		"Grab Up", "Check Up":
			offset = Vector2(-32.0, 1.0)
		"Pummel Up":
			offset = Vector2(-31.0, 3.0)
		"Check Left":
			offset = Vector2(-28.5, 15.5)
		"Shoot Left":
			offset = Vector2(-30.0, 19.0)
		"Die 1":
			offset = Vector2(-11.0, 17.0)
	if $Sprite.flip_h:
		offset.x = -offset.x
	return $Sprite.to_global(offset)


func get_jersey_anchor_info() -> Dictionary:
	var center_offset := Vector2(9.0, 17.5)
	var radii := Vector2(15.5, 9.0)
	match current_anim_name:
		"Skate Down", "Skate Up", "Grab Down", "Grab Up", "Check Down", "Check Up", "Pummel Down", "Pummel Up":
			center_offset = Vector2(-1.0, 17.5)
			radii = Vector2(17.0, 9.0)
		"Die 1":
			center_offset = Vector2(5.0, 11.0)
			radii = Vector2(16.0, 10.5)
	if $Sprite.flip_h:
		center_offset.x = -center_offset.x
	var sprite_scale: Vector2 = $Sprite.scale.abs()
	return {
		"center": $Sprite.to_global(center_offset),
		"radii": Vector2(radii.x * sprite_scale.x, radii.y * sprite_scale.y),
	}


func get_jersey_color() -> Color:
	if _has_cached_jersey_color:
		return _cached_jersey_color
	return Globals.home_color if home_team else Globals.away_color


func get_sprite_modulate() -> Color:
	return sprite.modulate


func get_sprite_global_y() -> float:
	return sprite.global_position.y


func get_sprite_scale() -> Vector2:
	return sprite.scale

func do_grab(is_just_pressed: bool = true) -> void:
	if is_out_of_play() or anim_state == "fighting" or anim_state == "fight_spectate":
		return
	holding = 1
	if not spring.node_b.is_empty():
		return
	#if is_just_pressed and checking <= Globals.ticks and knocked_over <= Globals.ticks:
	#	checking = Globals.ticks + 30

	if knocked_over <= Globals.ticks:
		var skaters = get_tree().get_nodes_in_group("skaters")
		for s in skaters:
			if s is Skater and s.is_out_of_play():
				continue
			if s != self and global_position.distance_to(s.global_position) < 80:
				spring.node_b = s.get_path()
				s.take_damage(0, Color.DIM_GRAY)
				if s is Skater and s.home_team != home_team:
					add_fight_heat(s, 14.0)
				Globals.play_sound_at("Grab", global_position)
				# Camera shake feedback
				var camera = get_viewport().get_camera_2d()
				if camera:
					var shake_tween = create_tween()
					shake_tween.tween_property(camera, "offset", Vector2(randf_range(-5, 5), randf_range(-5, 5)), 0.05)
					shake_tween.tween_property(camera, "offset", Vector2(randf_range(-2, 2), randf_range(-2, 2)), 0.05)
					shake_tween.tween_property(camera, "offset", Vector2.ZERO, 0.05)
				break


func take_damage(damage: float, color: Color = Color(1, 0, 0)) -> void:
	if knocked_over > Globals.ticks or anim_state in ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]:
		return
	if not spring.node_b.is_empty() and randf() < 0.3333:
		release_grab()
	health -= damage
	if damage_tween and damage_tween.is_valid():
		damage_tween.kill()
	$Sprite.modulate = color
	damage_tween = create_tween()
	damage_tween.tween_property($Sprite, "modulate", Color.WHITE, 0.3)
	if health <= 0:
		health = 0.0
		knocked_over = Globals.ticks + 120
		was_knocked_over = true
		checking = 0
		charging = false
		sprinting = false
		shot_followthrough_until = 0
		if puck:
			puck.shoot(name, Vector2.ZERO)

func _physics_process(delta: float) -> void:
	if _collision_layer_4_disabled:
		set_collision_layer_value(4, true)
		_collision_layer_4_disabled = false
	if puck and puck.posessor != self:
		puck = null
	if Globals.manager.is_replay:
		return
	if ot_benched:
		return
	if morale_boost_timer > 0.0:
		morale_boost_timer = maxf(0.0, morale_boost_timer - delta)
	if not fight_heat.is_empty():
		var expired_heat: Array = []
		for k in fight_heat:
			fight_heat[k] = float(fight_heat[k]) - delta * 4.0
			if float(fight_heat[k]) <= 0.0:
				expired_heat.append(k)
		for k in expired_heat:
			fight_heat.erase(k)
	if faceoff_shake > 0:
		faceoff_shake -= delta
	if faceoff_cooldown > 0:
		faceoff_cooldown -= delta
	if was_knocked_over and knocked_over <= Globals.ticks:
		was_knocked_over = false
		health = randf_range(0.0, 0.25) * statbook.max_health
	var is_actively_sprinting = sprinting and health > 1.0 and knocked_over <= Globals.ticks and checking <= Globals.ticks and not charging and anim_state == ""
	if is_actively_sprinting:
		health = max(1.0, health - delta * 15.0 * statbook.weight * statbook.weight)
	elif not sprinting and knocked_over <= Globals.ticks and health < statbook.max_health:
		var regen_rate: float = 24.0 if morale_boost_timer > 0.0 else 15.0
		health = min(statbook.max_health, health + delta * regen_rate)
	if anim_state == "fighting":
		linear_damp = 0.0
	elif anim_state == "fight_spectate":
		var diff_spec: Vector2 = fight_spectate_target - global_position
		if diff_spec.length() > 20.0:
			impulse(diff_spec.normalized().x * 0.6, diff_spec.normalized().y * 0.6)
		else:
			linear_velocity = linear_velocity.lerp(Vector2.ZERO, 0.2)
	elif anim_state in ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]:
		if anim_state == "entering_penalty":
			linear_velocity = Vector2(0, 100)
			$Sprite.modulate.a = max(0.0, $Sprite.modulate.a - delta * 1.5)
			if $Sprite.modulate.a <= 0.0:
				anim_state = "in_penalty"
				needs_penalty_reset = true
		elif anim_state == "in_penalty":
			$Sprite.modulate.a = min(1.0, $Sprite.modulate.a + delta * 2.0)
			if penalty_time > 0:
				if Globals.manager and "anim_manager" in Globals.manager and Globals.manager.anim_manager:
					if Globals.manager.anim_manager.current_phase == AnimationManager.Phase.PLAYING:
						penalty_time -= delta
				else:
					penalty_time -= delta
				if penalty_time <= 0:
					anim_state = "leaving_penalty"
		elif anim_state == "leaving_penalty":
			var can_leave: bool = Globals.manager == null or Globals.manager.is_practice or Globals.manager.anim_manager == null or Globals.manager.anim_manager.current_phase == AnimationManager.Phase.PLAYING
			if can_leave:
				linear_velocity = Vector2(0, -100)
				$Sprite.modulate.a = max(0.0, $Sprite.modulate.a - delta * 1.5)
				if $Sprite.modulate.a <= 0.0:
					anim_state = "return_from_penalty"
					needs_reset = true
			else:
				linear_velocity = Vector2.ZERO
		elif anim_state == "return_from_penalty":
			var can_return: bool = Globals.manager == null or Globals.manager.is_practice or Globals.manager.anim_manager == null or Globals.manager.anim_manager.current_phase == AnimationManager.Phase.PLAYING
			if can_return:
				$Sprite.modulate.a = min(1.0, $Sprite.modulate.a + delta * 2.0)
				if $Sprite.modulate.a >= 1.0:
					anim_state = ""
	elif anim_state == "skating_around":
		if randf() < 0.05:
			impulse(randf_range(-1, 1), randf_range(-1, 1))
		var diff = initial_position - global_position
		if diff.length() > 500:
			impulse(diff.normalized().x, diff.normalized().y)
	elif anim_state == "skating_circle" or anim_state == "skating_figure8":
		var time_offset = float(get_instance_id() % 1000)
		var time = (Globals.ticks + time_offset) / 60.0
		var target_dir = Vector2.ZERO
		if anim_state == "skating_circle":
			target_dir = Vector2(cos(time), sin(time)) * 4
		else:
			target_dir = Vector2(cos(time), sin(time * 2.0) * 0.8) * 4
		if randf() < 0.1:
			impulse(target_dir.x, target_dir.y)
		var diff = initial_position - global_position
		if diff.length() > 800:
			if randf() < 0.1:
				impulse(diff.normalized().x, diff.normalized().y)
	elif anim_state == "skating_out":
		var target_y = -200
		var diffy = target_y - global_position.y
		if randf() < 0.1:
			impulse(randf_range(-10, 10), 0)
		if abs(diffy) > 10:
			impulse(0, sign(diffy))
		if global_position.y < 200:
			$Sprite.modulate.a = max(0.0, $Sprite.modulate.a - delta)
	elif anim_state == "swapping":
		swapping += 1
		if swapping < 60:
			$Sprite.modulate.a = max(0.0, $Sprite.modulate.a - delta)
			impulse(0, -0.1)
		else:
			if not swapped_this_shift:
				swapped_this_shift = true
				toggle_skater_variant()
			$Sprite.modulate.a = min(1.0, $Sprite.modulate.a + delta)
			impulse(0, 0.1)
		if swapping > 120:
			swapping = 0
			swapped_this_shift = false
			active_bench = null
			anim_state = ""
	elif anim_state == "lerping":
		var diff = initial_position - global_position
		if diff.length() > 5.0:
			facing_dir = diff.normalized()
	elif anim_state == "face_off":
		var in_faceoff_phase: bool = Globals.manager == null or Globals.manager.anim_manager == null or Globals.manager.anim_manager.current_phase == AnimationManager.Phase.FACE_OFF
		# Only players near center can take the face-off
		var faceoff_pos = Vector2(1005.5, 509)
		var pucks = get_tree().get_nodes_in_group("pucks")
		if pucks.size() > 0:
			var sum_pos := Vector2.ZERO
			for pk in pucks:
				sum_pos += pk.global_position
			faceoff_pos = sum_pos / float(pucks.size())

		if in_faceoff_phase and global_position.distance_to(faceoff_pos) < 150:
			var tried_faceoff = false
			if ghost:
				if ghost.has_method("is_action_just_pressed_custom"):
					if ghost.is_action_just_pressed_custom("pass"):
						tried_faceoff = true
			elif ai:
				if pucks.size() > 0:
					var p = pucks[0]
					var chance = 0.02
					if not p.freeze:
						chance = 0.2
					if randf() < chance:
						tried_faceoff = true

			if tried_faceoff:
				faceoff_shake = 0.15

			if tried_faceoff and faceoff_cooldown <= 0:
				if pucks.size() > 0:
					var p = pucks[0]
					if not p.freeze:
						# Won the face-off
						var current_name = get_player_name()
						if not Globals.faceoff_won_stats.has(current_name):
							Globals.faceoff_won_stats[current_name] = 0
						Globals.faceoff_won_stats[current_name] += 1

						var backward_dir = Vector2(-1, randf_range(-0.5, 0.5)) if home_team else Vector2(1, randf_range(-0.5, 0.5))
						var shoot_dir = backward_dir.normalized()
						# Temporarily act like we have puck to shoot it
						p.posessor = self
						self.puck = p
						shoot(shoot_dir, 0.5)

						# Nudge any extra pucks loose on multi-puck faceoffs
						for pi in range(1, pucks.size()):
							var extra_p = pucks[pi]
							if extra_p is Puck:
								extra_p.needs_reset = false
								extra_p.freeze = false
								var opp_dir := Vector2(-backward_dir.x, randf_range(-0.6, 0.6)).normalized()
								extra_p.apply_impulse(opp_dir * 75.0)

						# Change phase to PLAYING
						if Globals.manager and "anim_manager" in Globals.manager and Globals.manager.anim_manager:
							Globals.manager.anim_manager.set_phase(AnimationManager.Phase.PLAYING)
					else:
						# Too early
						faceoff_cooldown = 1.0

	elif ghost:
		ghost.handle(delta, self)
	elif ai:
		ai.handle(delta, self)
	var speed = linear_velocity.length()
	var look_dir: LookDir = LookDir.SIDE

	if knocked_over <= Globals.ticks and checking <= Globals.ticks:
		if facing_dir.x != 0:
			$Sprite.flip_h = (facing_dir.x > 0)

	if (abs(facing_dir.x) < abs(facing_dir.y)):
		$Sprite.flip_h = false
		look_dir = LookDir.DOWN
		if (facing_dir.y < 0):
			look_dir = LookDir.UP

	if not spring.node_b.is_empty():
		var held = get_node_or_null(spring.node_b)
		if held:
			var diff = held.global_position - global_position
			$Sprite.flip_h = (diff.x > 0)
			if abs(diff.x) < abs(diff.y):
				$Sprite.flip_h = false
				look_dir = LookDir.DOWN
				if diff.y < 0:
					look_dir = LookDir.UP
			else:
				look_dir = LookDir.SIDE

	if anim_state != "fighting" and (speed > 5 or speed == 0):
		linear_damp = 0.9

	if rammed:
		rammed = false
		if puck:
			puck.shoot(name, Vector2.ZERO)

	var anim_name = "Glide Left"
	var frame = 0

	if knocked_over > Globals.ticks:
		anim_name = "Die 1"
		z_index = -1
		if knocked_over - Globals.ticks > 90:
			$Sprite.position = Vector2(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0))
		else:
			$Sprite.position = Vector2.ZERO
	elif celebrating and not is_in_penalty():
		z_index = 0
		$Sprite.position = Vector2.ZERO
		started_charge = 0
		anim_name = "Celly 1"
		if facing_dir.x != 0:
			$Sprite.flip_h = (facing_dir.x > 0)
		var is_moving = speed > 5 or (anim_state == "lerping" and global_position.distance_to(initial_position) > 5.0)
		if is_moving:
			frame = (int(Globals.ticks / 10.0) % 6)
		else:
			frame = 0
	elif charging:
		z_index = 0
		if faceoff_shake > 0:
			$Sprite.position = Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
		else:
			$Sprite.position = Vector2.ZERO
		if started_charge == 0:
			started_charge = Globals.ticks
		anim_name = "Shoot Left"
		frame = min(int((Globals.ticks - started_charge) / 4.0), 2)
	elif not spring.node_b.is_empty():
		z_index = 0
		if faceoff_shake > 0:
			$Sprite.position = Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
		else:
			$Sprite.position = Vector2.ZERO
		started_charge = 0
		if checking > Globals.ticks:
			if look_dir == LookDir.UP:
				anim_name = "Pummel Up"
			elif look_dir == LookDir.DOWN:
				anim_name = "Pummel Down"
			else:
				anim_name = "Check Left"
		else:
			if look_dir == LookDir.UP:
				anim_name = "Grab Up"
			elif look_dir == LookDir.DOWN:
				anim_name = "Grab Down"
			else:
				anim_name = "Grab Left"
	elif checking > Globals.ticks:
		z_index = 0
		if faceoff_shake > 0:
			$Sprite.position = Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
		else:
			$Sprite.position = Vector2.ZERO
		started_charge = 0
		if look_dir == LookDir.UP:
			anim_name = "Check Up"
		elif look_dir == LookDir.DOWN:
			anim_name = "Check Down"
		else:
			anim_name = "Check Left"
	elif shot_followthrough_until > Globals.ticks:
		z_index = 0
		$Sprite.position = Vector2.ZERO
		started_charge = 0
		anim_name = "Shoot Left"
		$Sprite.flip_h = shot_followthrough_flip_h
		var elapsed_ticks: int = Globals.ticks - shot_followthrough_start
		frame = 3 if elapsed_ticks < 5 else 4
	else:
		z_index = 0
		if faceoff_shake > 0:
			$Sprite.position = Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
		else:
			$Sprite.position = Vector2.ZERO
		started_charge = 0
		if speed > 5:
			frame = (int(counter / 10.0) % 6)
			if look_dir == LookDir.UP:
				anim_name = "Skate Up"
			elif look_dir == LookDir.DOWN:
				anim_name = "Skate Down"
			else:
				anim_name = "Skate Left"
		else:
			frame = 0
			if look_dir == LookDir.UP:
				anim_name = "Skate Up"
			elif look_dir == LookDir.DOWN:
				anim_name = "Skate Down"
			else:
				anim_name = "Skate Left"
	
	if anim_state == "in_penalty":
		anim_name = "Skate Up"
		$Sprite.flip_h = false
		z_index = 1
	elif fight_anim_override != "":
		anim_name = fight_anim_override
		if fight_frame_override >= 0:
			frame = fight_frame_override
		elif fight_anim_override == "Celly 1":
			frame = (int(Globals.ticks / 10.0) % 6)
		else:
			frame = 0
		if fight_flip_override != 0:
			$Sprite.flip_h = (fight_flip_override > 0)
		z_index = 2 if fight_anim_override != "Die 1" else -1

	current_anim_name = anim_name
	current_frame = frame

	var target_tex: Texture2D = null
	var team_tex_dict: Dictionary = Globals.home_textures[skater_size] if home_team else Globals.away_textures[skater_size]
	if team_tex_dict.has(anim_name):
		target_tex = team_tex_dict[anim_name]
	if target_tex != null and sprite.texture != target_tex:
		sprite.texture = target_tex

	var target_region := Rect2(frame * 192, 0, 192, 192)
	if sprite.region_rect != target_region:
		sprite.region_rect = target_region
	var cur_flip: bool = sprite.flip_h
	if anim_name != _last_logo_anim or frame != _last_logo_frame or cur_flip != _last_logo_flip:
		Globals.apply_logo_offset(sprite.material, anim_name, frame, cur_flip)
		_last_logo_anim = anim_name
		_last_logo_frame = frame
		_last_logo_flip = cur_flip
	if abs(last_move.angle_to(linear_velocity)) > 3.1 and Globals.ticks > scrape_counter:
		#var s: Icesputter = preload("res://objects/environment/icesplutter.tscn").instantiate()
		#Globals.manager.add_child(s)
		skate_dir = linear_velocity
		scrape_counter = Globals.ticks + 20
		#if linear_velocity.x > 0:
			#var m: ParticleProcessMaterial = s.process_material
			#m.direction.x = -m.direction.x
		#s.global_position = (global_position + Vector2.DOWN * 16)
	skate_dir = skate_dir.lerp(self.linear_velocity, 0.03)

func impulse(dx: float, dy: float) -> void:
	if knocked_over > Globals.ticks or checking > Globals.ticks or anim_state in ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]:
		return
	last_move = Vector2(dx, dy)
	if last_move.length() > 0:
		counter += 1
	if last_move.length_squared() > 0:
		facing_dir = last_move.normalized()
	var speed_mult = 1.25 if (sprinting and health > 1.0 and anim_state == "") else 1.0
	if morale_boost_timer > 0.0 and anim_state == "":
		speed_mult *= 1.12
	apply_impulse(last_move * statbook.speed * speed_mult)

func passPuck(dir: Vector2, power: float) -> void:
	if knocked_over > Globals.ticks or checking > Globals.ticks or anim_state in ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]:
		return
	var vec = dir.normalized() * 200 * (statbook.snap_power + ((1 - statbook.snap_power) * power)) * statbook.shot_power
	if puck:
		puck.passPuck(name, vec)
		set_collision_layer_value(4, false)
		_collision_layer_4_disabled = true
		Globals.play_sound_at("HitSlow", global_position)

func shoot(dir: Vector2, power: float, inaccuracy_modifier: float = 1) -> void:
	if knocked_over > Globals.ticks or checking > Globals.ticks or anim_state in ["entering_penalty", "in_penalty", "leaving_penalty", "return_from_penalty"]:
		return
	var vec = dir.normalized() * 200 * (statbook.snap_power + ((1 - statbook.snap_power) * power)) * statbook.shot_power
	var vec2 = vec.rotated(inaccuracy_modifier * statbook.shot_variance * (1 - (2*randf())))
	if puck:
		puck.shoot(name, vec2, power >= 0.98)
		puck = null
		set_collision_layer_value(4, false)
		_collision_layer_4_disabled = true
		if power > 0.66:
			shot_followthrough_start = Globals.ticks
			shot_followthrough_until = Globals.ticks + 16
			if absf(dir.x) > 0.01:
				shot_followthrough_flip_h = (dir.x > 0.0)
			else:
				shot_followthrough_flip_h = sprite.flip_h
		if power < 0.33:
			Globals.play_sound_at("HitSlow", global_position)
		elif power < 0.90:
			Globals.play_sound_at("HitMedium", global_position)
		else:
			Globals.play_sound_at("HitFast", global_position)
		var s: GPUParticles2D = ICESPLUTTER_SCENE.instantiate()
		Globals.manager.add_child(s)
		s.global_position = (global_position + dir.normalized() * 16)

		var camera = get_viewport().get_camera_2d()
		if camera:
			var shake_amount = 2.0 + (power * 8.0)
			var shake_tween = create_tween()
			shake_tween.tween_property(camera, "offset", Vector2(randf_range(-shake_amount, shake_amount), randf_range(-shake_amount, shake_amount)), 0.05)
			shake_tween.tween_property(camera, "offset", Vector2(randf_range(-shake_amount/2.0, shake_amount/2.0), randf_range(-shake_amount/2.0, shake_amount/2.0)), 0.05)
			shake_tween.tween_property(camera, "offset", Vector2.ZERO, 0.05)

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if Globals.manager != null and Globals.manager.is_replay:
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0
		return
	if ot_benched:
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0
		return
	if anim_state == "fighting":
		state.angular_velocity = 0
		return
	if (anim_state == "lerping" or anim_state == "face_off") and penalty_time <= 0:
		var trans = state.get_transform()
		trans.origin = trans.origin.lerp(initial_position, 0.05)
		state.set_transform(trans)
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0
		$Sprite.modulate.a = min(1.0, $Sprite.modulate.a + state.step * 2.0)
		return

	if needs_reset:
		var trans = state.get_transform()
		trans.origin = initial_position
		state.set_transform(trans)
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0
		needs_reset = false
		initial_position = base_initial_position
		return

	if needs_penalty_reset:
		var trans = state.get_transform()
		trans.origin = Vector2(1000, 950) # Penalty box position
		state.set_transform(trans)
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0
		needs_penalty_reset = false
		return

	if anim_state == "in_penalty":
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0
		return

	for i in range(state.get_contact_count()):
		var myimpulse: Vector2 = state.get_contact_local_velocity_at_position(i)
		var collider = state.get_contact_collider_object(i)
		if collider is Goalie:
			# Bounce away from goalie
			var bounce_dir = (global_position - collider.global_position).normalized()
			state.linear_velocity = bounce_dir * 300.0
			Globals.play_sound_at("Bump", global_position)
			continue
		if collider is Puck:
			continue

		if "mass" in collider:
			myimpulse *= 1 + (collider.mass - mass)
		var impulse_strength: float = myimpulse.length()
		if impulse_strength > 150.0:
			rammed = true
			if "statbook" in collider and collider.statbook:
				var target_downed_before = knocked_over > Globals.ticks
				# Take half check damage when rammed hard by someone
				take_damage(collider.statbook.check_damage * randf_range(0.8, 1.2) * 0.5)
				Globals.play_sound_at("Bump", global_position)
				if collider.has_method("get_player_name"):
					var collider_name = collider.get_player_name()
					if not Globals.hit_stats.has(collider_name):
						Globals.hit_stats[collider_name] = 0
					Globals.hit_stats[collider_name] += 1
					if collider is Skater:
						Globals.record_skater_stat(collider.get_team_index(), collider.home_team, collider.jersey_number, collider.skater_name, "hits", 1)
					if not target_downed_before and knocked_over > Globals.ticks:
						if not Globals.down_stats.has(collider_name):
							Globals.down_stats[collider_name] = 0
						Globals.down_stats[collider_name] += 1
						if collider is Skater:
							Globals.record_skater_stat(collider.get_team_index(), collider.home_team, collider.jersey_number, collider.skater_name, "downs", 1)
			else:
				take_damage(10)
				Globals.play_sound_at("Board", global_position)
