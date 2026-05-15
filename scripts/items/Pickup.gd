# Pickup.gd
# Base script used by Coin / Heart / Bomb / Key. Subclasses set kind and
# amount in _init / _ready.
extends Area2D
class_name Pickup

@export var kind: String = "coin"
@export var amount: float = 1.0

@onready var sprite: Sprite2D = $Sprite2D


# Optional initial pop direction set by spawners (e.g. enemy death drop)
# before the pickup is added to the tree.  When set, the pickup launches
# in that direction with a short fly-out animation so loot doesn't all
# pile on the corpse.
var pop_direction: Vector2 = Vector2.ZERO
var pop_strength: float = 110.0
var _can_pickup: bool = true


func _ready() -> void:
	add_to_group("pickup")
	collision_layer = 1 << 5
	collision_mask = 1 << 1   # player
	body_entered.connect(_on_body_entered)
	_apply_visual()
	if pop_direction.length() > 0.05:
		_play_pop_animation()


func _apply_visual() -> void:
	var tex: String = ""
	match kind:
		"coin": tex = "res://assets/sprites/pickups/coin.png"
		"coin_double": tex = "res://assets/sprites/pickups/coin_double.png"
		"heart_red": tex = "res://assets/sprites/pickups/heart_red.png"
		"heart_half": tex = "res://assets/sprites/pickups/heart_half.png"
		"heart_soul": tex = "res://assets/sprites/pickups/heart_soul.png"
		"bomb": tex = "res://assets/sprites/pickups/bomb.png"
		"key": tex = "res://assets/sprites/pickups/key.png"
	if tex != "" and ResourceLoader.exists(tex):
		sprite.texture = load(tex)


func _play_pop_animation() -> void:
	# Brief 2D pop — loot springs away from the corpse, lands with a small
	# bounce, then sits there until picked up.  We can't actually do a Y
	# arc in a top-down view, so we fake the bounce with a scale wobble +
	# slight Y offset.
	var start_pos: Vector2 = position
	var target_pos: Vector2 = start_pos + pop_direction.normalized() * pop_strength
	# Block pickup until the pop finishes so the player can't walk over
	# loot in the same frame it spawns (felt unfair before).
	_can_pickup = false
	var t := create_tween()
	t.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "position", target_pos, 0.32)
	if sprite:
		var t2 := create_tween()
		var base: Vector2 = sprite.scale
		sprite.scale = base * 0.4
		t2.tween_property(sprite, "scale", base * 1.25, 0.18)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t2.tween_property(sprite, "scale", base, 0.16)
	t.tween_callback(func(): _can_pickup = true)


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if not _can_pickup:
		return
	_apply_effect()
	EventBus.pickup_collected.emit(kind, amount)
	AudioManager.play_sfx("pickup_" + kind)
	queue_free()


func _apply_effect() -> void:
	match kind:
		"coin": GameState.add_coins(1)
		"coin_double": GameState.add_coins(2)
		"heart_red": GameState.heal_red(2.0)
		"heart_half": GameState.heal_red(1.0)
		"heart_soul": GameState.heal_soul(2.0)
		"bomb": GameState.add_bombs(1)
		"key": GameState.add_keys(1)
