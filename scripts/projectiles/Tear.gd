# Tear.gd
# Both player tears and enemy tears use this script. is_player_tear flips
# collision masks and groups.
#
# Visuals: a particle trail (CPUParticles2D added at runtime) follows
# every active tear and lingers for a fraction of a second after impact.
# Impact spawns an EventBus impact_effect at the hit position.
extends Area2D

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision: CollisionShape2D = $CollisionShape2D

var _velocity: Vector2 = Vector2.ZERO
var damage: float = 3.5
var speed: float = 400.0
var lifetime: float = 1.25
var _age: float = 0.0
var is_player_tear: bool = true
var _active: bool = false
var _trail: CPUParticles2D = null
# Explicit pool-availability flag.  BulletPool.get_tear() consults this
# rather than `visible` because we hide the sprite immediately on impact
# but defer `_recycle()` so the trail particles can finish — during that
# gap the tear is *not* available even though it is invisible.
var _pooled: bool = true


func _ready() -> void:
	if not area_entered.is_connected(_on_area_entered):
		area_entered.connect(_on_area_entered)
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	z_index = 5  # above floor, below walls
	_ensure_trail()
	visible = false
	_pooled = true


func _ensure_trail() -> void:
	if _trail != null and is_instance_valid(_trail):
		return
	_trail = CPUParticles2D.new()
	_trail.amount = 18
	_trail.lifetime = 0.32
	_trail.one_shot = false
	_trail.explosiveness = 0.0
	_trail.local_coords = false
	_trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	_trail.emission_sphere_radius = 1.0
	_trail.gravity = Vector2.ZERO
	_trail.initial_velocity_min = 0.0
	_trail.initial_velocity_max = 6.0
	_trail.scale_amount_min = 0.4
	_trail.scale_amount_max = 0.9
	_trail.scale_amount_curve = _make_falloff_curve()
	_trail.color = Color(0.85, 0.95, 1.0, 0.85)
	_trail.emitting = false
	add_child(_trail)


func _make_falloff_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	return c


func launch(dir: Vector2, dmg: float, spd: float, life: float,
		from_player: bool = true) -> void:
	_ensure_trail()
	_velocity = dir.normalized() * spd
	damage = dmg
	speed = spd
	lifetime = max(0.1, life)
	_age = 0.0
	is_player_tear = from_player
	_active = true
	_pooled = false
	visible = true
	set_process(true)
	set_physics_process(true)
	modulate = Color(1, 1, 1, 1)

	# Visual scale grows with damage so heavier shots read clearly.
	var sc: float = clampf(0.65 + dmg * 0.13, 0.55, 2.6)
	scale = Vector2(sc, sc)
	# Layer masks. Layer 4 = player_bullet, 5 = enemy_bullet, 3 = enemy,
	# 2 = player.
	if from_player:
		collision_layer = 1 << 3   # bit 4 = layer 4
		collision_mask = (1 << 2) | (1 << 6)   # enemy + wall
		add_to_group("player_bullet")
		remove_from_group("enemy_bullet")
		set_meta("damage", damage)
		modulate = Color(0.95, 0.98, 1.0)
		if sprite and ResourceLoader.exists("res://assets/sprites/player/tear_blue.png"):
			sprite.texture = load("res://assets/sprites/player/tear_blue.png")
		if _trail:
			_trail.color = Color(0.78, 0.93, 1.0, 0.9)
	else:
		collision_layer = 1 << 4   # bit 5 = layer 5
		collision_mask = (1 << 1) | (1 << 6)
		add_to_group("enemy_bullet")
		remove_from_group("player_bullet")
		set_meta("damage", damage)
		modulate = Color(1.0, 0.65, 0.65)
		if sprite and ResourceLoader.exists("res://assets/sprites/player/tear_red.png"):
			sprite.texture = load("res://assets/sprites/player/tear_red.png")
		if _trail:
			_trail.color = Color(1.0, 0.55, 0.55, 0.85)

	if _trail:
		_trail.emitting = true


func _physics_process(delta: float) -> void:
	if not _active:
		return
	global_position += _velocity * delta
	_age += delta
	# Soft fade-in/out: full alpha for the first 80 % then fade.
	var pct_remaining: float = 1.0 - (_age / lifetime)
	modulate.a = clampf(pct_remaining * 3.0, 0.0, 1.0)
	if _age >= lifetime:
		_impact(false)


func _on_area_entered(area: Area2D) -> void:
	if not _active:
		return
	if is_player_tear:
		if area.is_in_group("enemy_hurtbox"):
			var enemy := area.get_parent()
			if enemy and enemy.has_method("take_damage"):
				enemy.take_damage(damage)
			_impact(true)
	else:
		if area.is_in_group("player_hurtbox"):
			_impact(true)


func _on_body_entered(_body: Node) -> void:
	if not _active:
		return
	# Wall / static collision.
	_impact(false)


func _impact(hit: bool) -> void:
	if not _active:
		return
	_active = false
	EventBus.impact_effect.emit(global_position)
	if hit:
		AudioManager.play_sfx("tear_hit_enemy")
	else:
		AudioManager.play_sfx("tear_hit_wall")
	# Let the trail fade naturally rather than yanking it off-screen.
	if _trail:
		_trail.emitting = false
	# Hide the sprite immediately but keep the node a moment so trail particles linger.
	visible = false
	set_physics_process(false)
	# Defer recycle so trail particles can complete their natural lifetime.
	get_tree().create_timer(0.35).timeout.connect(_recycle)


func _recycle() -> void:
	# Guard: if `launch()` reused this tear during the deferred window
	# (_active will already be true again) we must not return it to the
	# pool or set _pooled, otherwise we'd kill an in-flight tear.
	if _active:
		return
	visible = false
	set_physics_process(false)
	if _trail:
		_trail.emitting = false
	remove_from_group("player_bullet")
	remove_from_group("enemy_bullet")
	_pooled = true
	BulletPool.return_tear(self)


# BulletPool calls this to find unused tears.  Returning false during the
# brief deferred-recycle window prevents the pool from handing out a tear
# whose recycle timer is about to fire.
func is_available() -> bool:
	return _pooled
