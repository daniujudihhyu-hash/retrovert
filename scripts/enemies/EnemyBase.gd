# EnemyBase.gd
# Base class for all enemies. Subclasses override _on_ready_override
# and _ai_process(delta) to add behaviour.
extends CharacterBody2D
class_name EnemyBase

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var hurt_box: Area2D = $HurtBox
@onready var contact_box: Area2D = $ContactBox
@onready var hp_bar: ProgressBar = $HPBar
@onready var knockback_timer: Timer = $KnockbackTimer
@onready var shoot_timer: Timer = $ShootTimer if has_node("ShootTimer") else null

var max_hp: float = 2.0
var current_hp: float = 2.0
var move_speed: float = 80.0
var contact_damage: float = 1.0
var enemy_type: String = "base"
var drop_chance: float = 0.2
var floor_scale: float = 1.0
var is_dead: bool = false
var is_stunned: bool = false
var knockback_vel: Vector2 = Vector2.ZERO
const KNOCKBACK_FRICTION := 700.0
var player_ref: Node = null

signal died(pos: Vector2, type: String)


func _ready() -> void:
	add_to_group("enemy")
	hurt_box.add_to_group("enemy_hurtbox")
	contact_box.add_to_group("enemy_contact")
	hurt_box.area_entered.connect(_on_hurt)
	contact_box.area_entered.connect(_on_contact)
	player_ref = get_tree().get_first_node_in_group("player")
	# Let the subclass set base stats BEFORE we apply floor scaling so
	# scaling actually compounds onto the subclass values (otherwise the
	# subclass override wipes the scaled max_hp / contact_damage). Bosses
	# that previously had to multiply by floor_scale manually can still do
	# so safely — we re-scale here only the values they didn't touch.
	_on_ready_override()
	floor_scale = 1.0 + (GameState.run_floor - 1) * 0.35
	max_hp *= floor_scale
	current_hp = max_hp
	contact_damage = max(0.5, contact_damage
		* (1.0 + (GameState.run_floor - 1) * 0.2))
	contact_box.set_meta("damage", contact_damage)
	hp_bar.max_value = max_hp
	hp_bar.value = current_hp
	hp_bar.visible = false  # hidden until first damage, then stays.
	_style_hp_bar()
	EventBus.enemy_spawned.emit(self)


func _style_hp_bar() -> void:
	# Make the bar pop visually so the player can tell when an enemy is
	# nearly dead.  We override the built-in styleboxes with two flat
	# colours: a dark backdrop and a vivid red fill.  No theme is needed.
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.06, 0.06, 0.85)
	bg.border_width_left = 1
	bg.border_width_right = 1
	bg.border_width_top = 1
	bg.border_width_bottom = 1
	bg.border_color = Color(0, 0, 0, 0.9)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.93, 0.20, 0.18, 1.0)
	fg.corner_radius_top_left = 2
	fg.corner_radius_top_right = 2
	fg.corner_radius_bottom_left = 2
	fg.corner_radius_bottom_right = 2
	hp_bar.add_theme_stylebox_override("background", bg)
	hp_bar.add_theme_stylebox_override("fill", fg)


func _on_ready_override() -> void:
	pass


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	if knockback_vel.length() > 5.0:
		knockback_vel = knockback_vel.move_toward(
			Vector2.ZERO, KNOCKBACK_FRICTION * delta)
		velocity = knockback_vel
		is_stunned = true
	else:
		knockback_vel = Vector2.ZERO
		is_stunned = false
		_ai_process(delta)
	move_and_slide()
	z_index = int(global_position.y * 0.1)


func _ai_process(_delta: float) -> void:
	pass


func _on_hurt(area: Area2D) -> void:
	if not area.is_in_group("player_bullet"):
		return
	var dmg: float = 3.5
	if area.has_meta("damage"):
		dmg = float(area.get_meta("damage"))
	take_damage(dmg)


func take_damage(amount: float) -> void:
	if is_dead:
		return
	current_hp -= amount
	_show_hp_bar()
	_hit_flash()
	_apply_knockback_from_player()
	AudioManager.play_sfx("enemy_hurt")
	EventBus.blood_splatter.emit(global_position, 4)
	EventBus.enemy_hurt.emit(global_position, self, amount)
	EventBus.camera_shake.emit(2.0, 0.1)
	if current_hp <= 0.0:
		_die()


func _show_hp_bar() -> void:
	# Once damaged, the HP bar stays visible until the enemy dies. This
	# matches Isaac/MCPE feel and lets the player track progress without
	# having to keep re-hitting just to peek at HP.
	hp_bar.visible = true
	hp_bar.value = current_hp


func _apply_knockback_from_player() -> void:
	if player_ref and is_instance_valid(player_ref):
		var dir: Vector2 = (global_position - player_ref.global_position)\
			.normalized()
		knockback_vel = dir * 350.0


func _hit_flash() -> void:
	if not is_instance_valid(sprite):
		return
	sprite.modulate = Color(1.5, 0.6, 0.6)
	var t := create_tween()
	t.tween_property(sprite, "modulate", Color.WHITE, 0.15)


func _on_contact(area: Area2D) -> void:
	if area.is_in_group("player_hurtbox") and player_ref \
			and is_instance_valid(player_ref):
		if player_ref.has_method("take_damage"):
			player_ref.take_damage(contact_damage)


func _die() -> void:
	is_dead = true
	set_physics_process(false)
	AudioManager.play_sfx("enemy_die")
	GameState.kills_this_run += 1
	_spawn_drop()
	died.emit(global_position, enemy_type)
	EventBus.enemy_died.emit(global_position, enemy_type)
	EventBus.blood_splatter.emit(global_position, 8)
	var t := create_tween()
	t.tween_property(self, "scale", Vector2.ZERO, 0.25)
	t.tween_callback(queue_free)


func _spawn_drop() -> void:
	if randf() > drop_chance:
		return
	var pick: float = randf()
	var scene_path: String
	if pick < 0.55:
		scene_path = "res://scenes/items/Coin.tscn"
	elif pick < 0.78:
		scene_path = "res://scenes/items/Heart.tscn"
	elif pick < 0.92:
		scene_path = "res://scenes/items/Bomb.tscn"
	else:
		scene_path = "res://scenes/items/Key.tscn"
	if not ResourceLoader.exists(scene_path):
		return
	var pickup := load(scene_path).instantiate() as Node2D
	if pickup == null:
		return
	# Tell the pickup to spring outward from the corpse so loot doesn't
	# stack on the same tile and is obviously connected to the kill.
	var dir: Vector2 = Vector2.from_angle(randf() * TAU)
	if "pop_direction" in pickup:
		pickup.set("pop_direction", dir)
	if "pop_strength" in pickup:
		pickup.set("pop_strength", randf_range(70.0, 130.0))
	get_parent().add_child(pickup)
	pickup.global_position = global_position
