extends Control

var home_idx: int = 0
var away_idx: int = 1

@onready var home_label = %HomeLabel
@onready var home_head = %HomeHead
@onready var home_body = %HomeBody
@onready var home_foot = %HomeFoot

@onready var away_label = %AwayLabel
@onready var away_head = %AwayHead
@onready var away_body = %AwayBody
@onready var away_foot = %AwayFoot

@onready var home_difficulty = %HomeDifficulty
@onready var home_difficulty_label = %HomeDifficultyLabel
@onready var away_difficulty = %AwayDifficulty
@onready var away_difficulty_label = %AwayDifficultyLabel

const TIME_MAP = 	[
	["30s", 30],
	["1 min", 60],
	["2 min", 120],
	["3 min", 180],
	["4 min", 240]	
]

var ot_btn: Button = null
var game_mode_btn: Button = null
var game_mode_desc: Label = null
var goalie_control: CheckBox = null

func _ready() -> void:
	Season.season_on = false
	Globals.clamp_selected_teams()
	home_idx = Globals.home_team_index
	away_idx = Globals.away_team_index

	var time_idx: int = 2
	for i in range(TIME_MAP.size()):
		if int(TIME_MAP[i][1]) == int(Globals.period_length):
			time_idx = i
			break
	Globals.period_length = TIME_MAP[time_idx][1]
	%Time.set_value_no_signal(float(time_idx))
	%TimeLabel.text = "Period Length: " + TIME_MAP[time_idx][0]

	goalie_control = %GoalieControl
	goalie_control.button_pressed = Globals.allow_goalie_control
	home_difficulty.value = Globals.home_ai_difficulty
	away_difficulty.value = Globals.away_ai_difficulty
	home_difficulty.value_changed.connect(_on_home_difficulty_changed)
	away_difficulty.value_changed.connect(_on_away_difficulty_changed)
	_on_home_difficulty_changed(home_difficulty.value)
	_on_away_difficulty_changed(away_difficulty.value)

	$VBoxContainer.add_theme_constant_override("separation", 12)

	# Game Type Selector (< Game Type: ... > + description)
	var mode_box := VBoxContainer.new()
	mode_box.add_theme_constant_override("separation", 4)
	mode_box.alignment = BoxContainer.ALIGNMENT_CENTER

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	mode_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mode_box.add_child(mode_row)

	var mode_prev := Button.new()
	mode_prev.text = "<"
	mode_prev.custom_minimum_size = Vector2(56, 42)
	mode_prev.pressed.connect(func(): _step_game_mode(-1))
	mode_row.add_child(mode_prev)

	game_mode_btn = Button.new()
	game_mode_btn.custom_minimum_size = Vector2(320, 42)
	game_mode_btn.pressed.connect(func(): _step_game_mode(1))
	mode_row.add_child(game_mode_btn)

	var mode_next := Button.new()
	mode_next.text = ">"
	mode_next.custom_minimum_size = Vector2(56, 42)
	mode_next.pressed.connect(func(): _step_game_mode(1))
	mode_row.add_child(mode_next)

	game_mode_desc = Label.new()
	game_mode_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_mode_desc.add_theme_font_size_override("font_size", 15)
	game_mode_desc.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	game_mode_desc.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	game_mode_desc.add_theme_constant_override("outline_size", 5)
	mode_box.add_child(game_mode_desc)

	var insert_idx: int = goalie_control.get_index()
	$VBoxContainer.add_child(mode_box)
	$VBoxContainer.move_child(mode_box, insert_idx)

	# Compact Match Options Row (Goalie Control + Overtime Mode)
	var options_row := HBoxContainer.new()
	options_row.add_theme_constant_override("separation", 24)
	options_row.alignment = BoxContainer.ALIGNMENT_CENTER
	$VBoxContainer.add_child(options_row)
	$VBoxContainer.move_child(options_row, mode_box.get_index() + 1)

	goalie_control.reparent(options_row, false)

	ot_btn = Button.new()
	ot_btn.custom_minimum_size = Vector2(320, 42)
	ot_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ot_btn.pressed.connect(_on_ot_mode_pressed)
	options_row.add_child(ot_btn)

	_update_game_mode_ui()
	$VBoxContainer/Buttons/Play.grab_focus()
	update_ui()

func _step_game_mode(delta_idx: int) -> void:
	var count: int = Globals.GAME_MODE_INFO.size()
	Globals.game_mode = (Globals.game_mode + delta_idx + count) % count
	_update_game_mode_ui()
	Globals.save_settings()

func _get_ot_label(ot_idx: int, skaters_per_team: int) -> String:
	var ot_skaters: int = mini(skaters_per_team, 3)
	match ot_idx:
		0:
			return "Overtime: Ties Allowed"
		1:
			return "Overtime: %dv%d Sudden Death" % [ot_skaters, ot_skaters]
		_:
			return "Overtime: %dv%d OT + Shootout" % [ot_skaters, ot_skaters]

func _update_game_mode_ui() -> void:
	var info: Dictionary = Globals.get_game_mode_info(Globals.game_mode)
	var is_so_only: bool = bool(info.get("shootout_only", false))
	var skaters: int = int(info.get("skaters", 5))
	if game_mode_btn:
		game_mode_btn.text = "Game Type: %s" % str(info.get("name", "5v5 (Standard)"))
	if game_mode_desc:
		game_mode_desc.text = str(info.get("desc", ""))
	if ot_btn:
		ot_btn.text = _get_ot_label(clampi(Globals.ot_mode, 0, 2), skaters)
		ot_btn.visible = not is_so_only
	%TimeLabel.visible = not is_so_only
	%Time.visible = not is_so_only

func _on_ot_mode_pressed() -> void:
	Globals.ot_mode = (Globals.ot_mode + 1) % 3
	_update_game_mode_ui()
	Globals.save_settings()

func _on_home_difficulty_changed(value: float) -> void:
	home_difficulty_label.text = "AI: Hard" if value == 1 else "AI: Extra Hard" if value > 1.5 else "AI: Easy"

func _on_away_difficulty_changed(value: float) -> void:
	away_difficulty_label.text = "AI: Hard" if value == 1 else "AI: Extra Hard" if value > 1.5 else "AI: Easy"

func update_ui() -> void:
	var home_team = StatBook.TEAMS[home_idx]
	var away_team = StatBook.TEAMS[away_idx]

	home_label.text = home_team["name"]
	home_head.color = home_team["head_color"]
	home_body.color = home_team["body_color"]
	home_foot.color = home_team["foot_color"]

	away_label.text = away_team["name"]
	away_head.color = away_team.get("away_head_color", away_team["head_color"])
	away_body.color = away_team.get("away_body_color", away_team["body_color"])
	away_foot.color = away_team.get("away_foot_color", away_team["foot_color"])

func _on_home_prev_pressed() -> void:
	var team_count: int = Globals.get_selectable_team_count()
	home_idx -= 1
	if home_idx < 0:
		home_idx = team_count - 1
	update_ui()

func _on_home_next_pressed() -> void:
	var team_count: int = Globals.get_selectable_team_count()
	home_idx += 1
	if home_idx >= team_count:
		home_idx = 0
	update_ui()

func _on_away_prev_pressed() -> void:
	var team_count: int = Globals.get_selectable_team_count()
	away_idx -= 1
	if away_idx < 0:
		away_idx = team_count - 1
	update_ui()

func _on_away_next_pressed() -> void:
	var team_count: int = Globals.get_selectable_team_count()
	away_idx += 1
	if away_idx >= team_count:
		away_idx = 0
	update_ui()

func _on_play_pressed() -> void:
	Globals.allow_goalie_control = goalie_control.button_pressed
	Globals.home_team_index = home_idx
	Globals.away_team_index = away_idx
	Globals.home_ai_difficulty = int(home_difficulty.value)
	Globals.away_ai_difficulty = int(away_difficulty.value)
	Globals.save_settings()
	Globals.update_team_textures()
	get_tree().change_scene_to_file("res://objects/environment/match_rink.tscn")

func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://menu/main_menu.tscn")

func _on_time_value_changed(value: float) -> void:
	var setting = TIME_MAP[int(value)]
	%TimeLabel.text = "Period Length: " + setting[0]
	Globals.period_length = setting[1]
