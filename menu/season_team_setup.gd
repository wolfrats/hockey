extends Control

const TIME_MAP = [
	["30s", 30],
	["1 min", 60],
	["2 min", 120],
	["3 min", 180],
	["4 min", 240]
]

const SERIES_OPTIONS = [1, 3, 5, 7]

var league_opt_idx: int = 0
var league_teams: Array[int] = []
var team_pos: int = 0
var team_idx: int = 0
var series_opt_idx: int = 1
var league_btn: Button = null
var series_btn: Button = null

@onready var team_label = %TeamLabel
@onready var head = %Head
@onready var body = %Body
@onready var foot = %Foot

func _get_current_league_id() -> String:
	return str(Season.LEAGUE_OPTIONS[league_opt_idx]["id"])

func _load_league_teams(preferred_team_idx: int = -1) -> void:
	league_teams = Season.get_league_team_ids(_get_current_league_id())
	if league_teams.is_empty():
		league_teams = [0]
	var found_pos: int = league_teams.find(preferred_team_idx)
	team_pos = found_pos if found_pos >= 0 else 0
	team_idx = league_teams[team_pos]

func _ready() -> void:
	league_opt_idx = 0
	_load_league_teams(Globals.home_team_index)
	Globals.period_length = TIME_MAP[2][1]

	league_btn = Button.new()
	league_btn.custom_minimum_size = Vector2(360, 44)
	league_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	league_btn.pressed.connect(_on_league_cycle_pressed)
	$VBoxContainer.add_child(league_btn)
	$VBoxContainer.move_child(league_btn, $VBoxContainer/HBoxContainer.get_index())
	_update_league_label()

	series_btn = Button.new()
	series_btn.custom_minimum_size = Vector2(320, 44)
	series_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	series_btn.pressed.connect(_on_series_cycle_pressed)
	$VBoxContainer.add_child(series_btn)
	$VBoxContainer.move_child(series_btn, $VBoxContainer/Buttons.get_index())
	_update_series_label()

	$VBoxContainer/Buttons/Start.grab_focus()
	update_ui()

func _update_league_label() -> void:
	if league_btn:
		var opt: Dictionary = Season.LEAGUE_OPTIONS[league_opt_idx]
		league_btn.text = "League: %s (%d Teams)" % [opt["name"], league_teams.size()]

func _on_league_cycle_pressed() -> void:
	var count: int = Season.LEAGUE_OPTIONS.size()
	for _attempt in range(count):
		league_opt_idx = (league_opt_idx + 1) % count
		if not Season.get_league_team_ids(_get_current_league_id()).is_empty():
			break
	_load_league_teams()
	_update_league_label()
	update_ui()

func _update_series_label() -> void:
	if series_btn:
		var games: int = SERIES_OPTIONS[series_opt_idx]
		series_btn.text = "Playoff Series: Single Elimination" if games == 1 else ("Playoff Series: Best of %d" % games)

func _on_series_cycle_pressed() -> void:
	series_opt_idx = (series_opt_idx + 1) % SERIES_OPTIONS.size()
	_update_series_label()

func update_ui() -> void:
	var team = StatBook.TEAMS[team_idx]

	team_label.text = team["name"]
	head.color = team["head_color"]
	body.color = team["body_color"]
	foot.color = team["foot_color"]

func _on_prev_pressed() -> void:
	team_pos = (team_pos - 1 + league_teams.size()) % league_teams.size()
	team_idx = league_teams[team_pos]
	update_ui()

func _on_next_pressed() -> void:
	team_pos = (team_pos + 1) % league_teams.size()
	team_idx = league_teams[team_pos]
	update_ui()

func _on_start_pressed() -> void:
	Globals.home_team_index = team_idx
	Globals.save_settings()
	Season.new_season(team_idx, SERIES_OPTIONS[series_opt_idx], Globals.period_length, _get_current_league_id())
	Season.season_on = true
	get_tree().change_scene_to_file("res://menu/season_hub.tscn")

func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://menu/main_menu.tscn")

func _on_time_value_changed(value: float) -> void:
	var setting = TIME_MAP[int(value)]
	%TimeLabel.text = "Period Length: " + setting[0]
	Globals.period_length = setting[1]
