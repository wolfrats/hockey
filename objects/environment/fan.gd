class_name Fan extends Node2D

var side: bool = false
var home_team: bool
var missing: bool
var stand_timer: int = 0
var sitstr: String = "Sit"
var standstr: String = "Stand"
var _person_sprite: Sprite2D = null
var _is_standing: bool = false


func _apply_sprite_region(sprite: Sprite2D, tex: Texture2D, region_key: String) -> void:
	sprite.texture = tex
	var reg: Dictionary = Globals.fan_texture_regions.get(region_key, {})
	if not reg.is_empty():
		sprite.region_enabled = true
		sprite.region_rect = reg["rect"]
		sprite.offset = reg["offset"]
	else:
		sprite.region_enabled = false
		sprite.offset = Vector2.ZERO


func _ready() -> void:
	set_physics_process(false)

	var chair_key: String = "Chair-Side" if side else "Chair"
	var chair_tex: Texture2D = Globals.chair_textures.get(chair_key, $Chair.texture)
	_apply_sprite_region($Chair, chair_tex, chair_key)

	var popularity = StatBook.TEAMS[Globals.home_team_index].get("popularity", 0.8)
	home_team = randf() < popularity
	missing = randf() < (0.24 / popularity)

	if Globals.manager.is_practice:
		home_team = true
		missing = randf() < 0.93

	if missing:
		$Person.queue_free()
		return

	_person_sprite = $Person
	if side:
		sitstr += "-Side"
		standstr += "-Side"

	var gm = ["X", "F", "M"][randi_range(0, 2)]
	sitstr += "-" + gm
	standstr += "-" + gm

	_apply_sprite_region(_person_sprite, Globals.fan_textures[sitstr], sitstr)
	_person_sprite.material = Globals.manager.create_fan_material(home_team)
	Globals.manager.active_fans.append(self)


func _physics_process(_delta: float) -> void:
	if stand_timer > 0:
		stand_timer -= 1
		if stand_timer <= 0:
			_is_standing = false
			if _person_sprite != null:
				_apply_sprite_region(_person_sprite, Globals.fan_textures[sitstr], sitstr)
			set_physics_process(false)


func stand(timer: int = 180) -> void:
	if missing or _person_sprite == null:
		return
	stand_timer = timer
	if not _is_standing:
		_is_standing = true
		_apply_sprite_region(_person_sprite, Globals.fan_textures[standstr], standstr)
		set_physics_process(true)
