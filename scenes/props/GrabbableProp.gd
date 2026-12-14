class_name GrabbableProp
extends RigidBody3D

@export var prop_name: String = "Spare Part"
@export var is_heavy: bool = false
@export var throw_force: float = 10.0

var held_by_peer_id: int = 0
var is_installed: bool = false
var _holder_node: Node3D = null


func _ready() -> void:
	# Ensure server controls physics initially
	set_multiplayer_authority(1)


func _physics_process(delta: float) -> void:
	if is_installed or held_by_peer_id == 0:
		return

	if not is_instance_valid(_holder_node):
		if multiplayer.is_server():
			server_release(Vector3.ZERO)
		return

	# Smoothly follow the holding player's HoldPoint on all peers
	var hold_point: Marker3D = _holder_node.get_node_or_null("Head/Camera3D/HoldPoint")
	if hold_point:
		global_transform = global_transform.interpolate_with(hold_point.global_transform, 25.0 * delta)


@rpc("any_peer", "call_local", "reliable")
func request_grab() -> void:
	if not multiplayer.is_server() or is_installed:
		return
	if held_by_peer_id != 0:
		return # Already held by someone else

	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1

	_set_held_state.rpc(sender_id)


@rpc("any_peer", "call_local", "reliable")
func request_release(throw_impulse: Vector3) -> void:
	if not multiplayer.is_server() or is_installed:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if held_by_peer_id != sender_id:
		return

	server_release(throw_impulse)


func server_release(throw_impulse: Vector3) -> void:
	if is_installed:
		return
	_set_held_state.rpc(0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if throw_impulse.length() > 0.01:
		apply_central_impulse(throw_impulse)


func install_into_slot(target_transform: Transform3D) -> void:
	if not multiplayer.is_server() or is_installed:
		return
	is_installed = true
	_apply_installed_state.rpc(target_transform)


@rpc("authority", "call_local", "reliable")
func _apply_installed_state(target_transform: Transform3D) -> void:
	is_installed = true
	held_by_peer_id = 0
	_holder_node = null
	call_deferred("_snap_to_slot", target_transform)


func _snap_to_slot(target_transform: Transform3D) -> void:
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	global_transform = target_transform


@rpc("authority", "call_local", "reliable")
func _set_held_state(peer_id: int) -> void:
	held_by_peer_id = peer_id
	if peer_id == 0:
		_holder_node = null
		if not is_installed:
			freeze = false
			collision_layer = 1
			collision_mask = 1
	else:
		freeze = true
		collision_layer = 0
		collision_mask = 0
		# Find the player node named after peer_id inside the Players container
		var players_root := get_tree().current_scene.get_node_or_null("Players")
		if players_root:
			_holder_node = players_root.get_node_or_null(str(peer_id))
