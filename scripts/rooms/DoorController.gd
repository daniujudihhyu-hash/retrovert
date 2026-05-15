# DoorController.gd
# A 2D door that locks while enemies are alive, opens on clear, and
# transitions the player to the neighbour room on overlap.
extends Area2D

@export var direction: String = "north"
@export var room_pos: Vector2i = Vector2i.ZERO

@onready var sprite: Sprite2D = $Sprite2D

const RoomGenCls := preload("res://scripts/autoloads/RoomGen.gd")

var is_open: bool = false
var is_locked: bool = false
var requires_key: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_apply_visual()
	_face_direction()
	# Subtle idle pulse so closed/locked doors read as *interactive* rather
	# than just background tile decoration.  When the door is later
	# unlocked we tween to fully opaque and play a flash so the player
	# can see exactly which exits opened.
	if sprite:
		sprite.modulate = Color(0.78, 0.78, 0.78, 1.0)


func _face_direction() -> void:
	match direction:
		"north": rotation_degrees = 0
		"south": rotation_degrees = 180
		"east": rotation_degrees = 90
		"west": rotation_degrees = -90


func _apply_visual() -> void:
	var tex_path := "res://assets/sprites/rooms/door_closed.png"
	if is_open:
		tex_path = "res://assets/sprites/rooms/door_open.png"
	elif is_locked:
		tex_path = "res://assets/sprites/rooms/door_locked.png"
	if ResourceLoader.exists(tex_path):
		sprite.texture = load(tex_path)


func lock() -> void:
	is_open = false
	is_locked = true
	_apply_visual()


func unlock() -> void:
	is_locked = false
	is_open = true
	_apply_visual()
	_play_open_animation()


func _play_open_animation() -> void:
	if sprite == null:
		return
	# Quick flash + scale-bump so an unlocking door is impossible to miss.
	var t := create_tween()
	t.set_parallel(true)
	sprite.modulate = Color(2.0, 1.8, 1.2, 1.0)
	t.tween_property(sprite, "modulate",
		Color(1.0, 1.0, 1.0, 1.0), 0.35)
	var base: Vector2 = sprite.scale
	sprite.scale = base * 1.18
	t.tween_property(sprite, "scale", base, 0.30)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func require_key(req: bool) -> void:
	requires_key = req
	if req:
		is_locked = true
		_apply_visual()


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if is_locked and not requires_key:
		return
	if is_locked and requires_key:
		if GameState.player_keys <= 0:
			return
		GameState.add_keys(-1)
		requires_key = false
		unlock()
		AudioManager.play_sfx("door_unlock")
	var next_pos: Vector2i = room_pos + RoomGenCls.DIRS[direction]
	EventBus.door_transition.emit(next_pos, RoomGenCls.DIR_OPPOSITE[direction])
