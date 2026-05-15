# MainMenu.gd
extends Control

@onready var play_btn: Button = $Center/VBox/PlayButton
@onready var mods_btn: Button = $Center/VBox/ModsButton
@onready var docs_btn: Button = $Center/VBox/DocsButton
@onready var settings_btn: Button = $Center/VBox/SettingsButton
@onready var quit_btn: Button = $Center/VBox/QuitButton


func _ready() -> void:
	play_btn.pressed.connect(_on_play)
	mods_btn.pressed.connect(_on_mods)
	docs_btn.pressed.connect(_on_docs)
	settings_btn.pressed.connect(_on_settings)
	quit_btn.pressed.connect(_on_quit)
	_apply_mcpe_style()


func _apply_mcpe_style() -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.30, 0.22, 0.14)
	normal.border_color = Color(0.62, 0.45, 0.25)
	normal.set_border_width_all(3)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	var hover := normal.duplicate()
	hover.bg_color = Color(0.42, 0.30, 0.18)
	hover.border_color = Color(0.95, 0.78, 0.40)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.18, 0.13, 0.08)
	for b in [play_btn, mods_btn, docs_btn, settings_btn, quit_btn]:
		if b == null:
			continue
		b.add_theme_stylebox_override("normal", normal.duplicate())
		b.add_theme_stylebox_override("hover", hover.duplicate())
		b.add_theme_stylebox_override("pressed", pressed.duplicate())
		b.add_theme_color_override("font_color", Color(0.98, 0.93, 0.78))
		b.add_theme_color_override("font_hover_color", Color(1, 1, 0.85))
		b.add_theme_font_size_override("font_size", 22)


func _on_play() -> void:
	GameState.reset_run()
	get_tree().change_scene_to_file("res://scenes/ui/Game.tscn")


func _on_mods() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/ModManager.tscn")


func _on_docs() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/ModDocs.tscn")


func _on_settings() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/Settings.tscn")


func _on_quit() -> void:
	get_tree().quit()
