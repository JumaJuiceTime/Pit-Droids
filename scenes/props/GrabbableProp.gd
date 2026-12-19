class_name GrabbableProp
extends RigidBody3D

@export var prop_name: String = "Spare Part"
@export var is_heavy: bool = false
@export var throw_force: float = 10.0
@export var is_installable_part: bool = true

var held_by_peer_id: int = 0
var is_installed: bool = false
var has_been_released: bool = false
var _holder_node: Node3D = null
var _initial_transform: Transform3D


func _ready() -> void:
	# Ensure server controls physics initially
	set_multiplayer_authority(1)
	_initial_transform = global_transform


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


func can_install() -> bool:
	return is_installable_part and not is_installed and held_by_peer_id == 0 and has_been_released


func get_seat_height_offset() -> float:
	var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col_shape != null and col_shape.shape != null:
		var half_height := 0.5
		if col_shape.shape is BoxShape3D:
			half_height = (col_shape.shape as BoxShape3D).size.y * 0.5
		elif col_shape.shape is CylinderShape3D:
			half_height = (col_shape.shape as CylinderShape3D).height * 0.5
		elif col_shape.shape is CapsuleShape3D:
			half_height = (col_shape.shape as CapsuleShape3D).height * 0.5
		elif col_shape.shape is SphereShape3D:
			half_height = (col_shape.shape as SphereShape3D).radius
		else:
			var debug_mesh := col_shape.shape.get_debug_mesh()
			if debug_mesh != null:
				return maxf(0.0, -debug_mesh.get_aabb().position.y * absf(col_shape.scale.y) - col_shape.position.y)
		return maxf(0.0, half_height * absf(col_shape.scale.y) - col_shape.position.y)

	var mesh_inst := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if mesh_inst != null and mesh_inst.mesh != null:
		var aabb := mesh_inst.mesh.get_aabb()
		return maxf(0.0, -(aabb.position.y * absf(mesh_inst.scale.y) + mesh_inst.position.y))

	return 0.5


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
	has_been_released = true
	_set_held_state.rpc(0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if throw_impulse.length() > 0.01:
		apply_central_impulse(throw_impulse)


func install_into_slot(slot_surface_transform: Transform3D) -> void:
	if not multiplayer.is_server() or is_installed:
		return
	is_installed = true
	var seated_transform := _compute_seated_transform(slot_surface_transform)
	_apply_installed_state.rpc(seated_transform)


func _compute_seated_transform(slot_surface_transform: Transform3D) -> Transform3D:
	var up := slot_surface_transform.basis.y.normalized()
	if up.is_zero_approx():
		up = Vector3.UP
	var seated := Transform3D(slot_surface_transform.basis.orthonormalized(), slot_surface_transform.origin)
	seated.origin += up * get_seat_height_offset()
	return seated


@rpc("authority", "call_local", "reliable")
func _apply_installed_state(target_transform: Transform3D) -> void:
	is_installed = true
	held_by_peer_id = 0
	has_been_released = false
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
		has_been_released = false
		freeze = true
		collision_layer = 0
		collision_mask = 0
		# Find the player node named after peer_id inside the Players container
		var players_root := get_tree().current_scene.get_node_or_null("Players")
		if players_root:
			_holder_node = players_root.get_node_or_null(str(peer_id))


@rpc("authority", "call_local", "reliable")
func reset_to_spawn() -> void:
	is_installed = false
	held_by_peer_id = 0
	has_been_released = false
	_holder_node = null
	call_deferred("_restore_spawn_transform")


func _restore_spawn_transform() -> void:
	freeze = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	collision_layer = 1
	collision_mask = 1
	global_transform = _initial_transform
