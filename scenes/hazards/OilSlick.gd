class_name OilSlick
extends Area3D

@export var slip_duration: float = 1.25
@export var clean_duration: float = 1.2
@export var is_active: bool = true:
	set(value):
		is_active = value
		_update_visual()

var _clean_progress: float = 0.0

@onready var mesh_instance: MeshInstance3D = get_node_or_null("MeshInstance3D")


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_update_visual()


func _on_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or not is_active:
		return
	if body is DroidPlayer:
		var droid := body as DroidPlayer
		var horiz_speed := Vector2(droid.velocity.x, droid.velocity.z).length()
		var threshold := 3.5 + (PlayerProgression.get_slip_threshold_bonus() if PlayerProgression != null else 0.0)
		var duration_mult := PlayerProgression.get_slip_duration_multiplier() if PlayerProgression != null else 1.0
		if horiz_speed >= threshold:
			droid.apply_slip_tumble.rpc_id(droid.get_multiplayer_authority(), slip_duration * duration_mult, droid.velocity)


func scrub_clean(delta: float) -> void:
	if not multiplayer.is_server() or not is_active:
		return
	_clean_progress += delta / maxf(0.25, clean_duration)
	if _clean_progress >= 1.0:
		_clean_progress = 0.0
		_set_active_state.rpc(false)


func reset_slick() -> void:
	set_slick_active(true)


func set_slick_active(active: bool) -> void:
	if multiplayer.is_server():
		_clean_progress = 0.0
		_set_active_state.rpc(active)


@rpc("authority", "call_local", "reliable")
func _set_active_state(active: bool) -> void:
	is_active = active


func _update_visual() -> void:
	visible = is_active
	monitoring = is_active
