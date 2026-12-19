class_name FlexibleHoseProp
extends GrabbableProp

enum HoseType { FUEL, COOLANT, PNEUMATIC_POWER }

@export var hose_type: HoseType = HoseType.FUEL
@export var max_reach: float = 7.5
@export var socket_node_path: NodePath

var is_connected_to_pod: bool = false:
	set(value):
		is_connected_to_pod = value
		_update_hose_visuals()

var connection_progress: float = 0.0:
	set(value):
		connection_progress = clampf(value, 0.0, 1.0)
		_update_hose_visuals()

var _socket_target_node: Node3D = null
@onready var nozzle_tip: MeshInstance3D = $MeshInstance3D
@onready var line_mesh: MeshInstance3D = get_node_or_null("LineMesh")


func _ready() -> void:
	is_installable_part = false
	super._ready()
	if not socket_node_path.is_empty():
		_socket_target_node = get_node_or_null(socket_node_path)
	_update_hose_visuals()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if not multiplayer.is_server():
		return

	if is_connected_to_pod:
		if is_instance_valid(_socket_target_node):
			global_transform = _socket_target_node.global_transform
		return

	# If dropped near the pod socket, check connection distance
	if held_by_peer_id == 0 and has_been_released and is_instance_valid(_socket_target_node):
		var dist := global_position.distance_to(_socket_target_node.global_position)
		if dist <= 1.8:
			connect_to_socket.rpc()


@rpc("any_peer", "call_local", "reliable")
func connect_to_socket() -> void:
	if not multiplayer.is_server() or is_connected_to_pod:
		return
	is_connected_to_pod = true
	held_by_peer_id = 0
	freeze = true
	collision_layer = 0
	collision_mask = 0
	if is_instance_valid(_socket_target_node):
		global_transform = _socket_target_node.global_transform
	print("[Hose] %s connected to socket!" % prop_name)


@rpc("any_peer", "call_local", "reliable")
func disconnect_hose() -> void:
	if not multiplayer.is_server() or not is_connected_to_pod:
		return
	is_connected_to_pod = false
	connection_progress = 0.0
	freeze = false
	collision_layer = 1
	collision_mask = 1
	has_been_released = true
	print("[Hose] %s disconnected." % prop_name)


func pump_fluid_or_power(delta: float, speed_mult: float = 1.0) -> void:
	if not multiplayer.is_server() or not is_connected_to_pod:
		return
	var next_prog := connection_progress + (delta * speed_mult / 2.0)
	if next_prog >= 1.0:
		connection_progress = 1.0
	else:
		_sync_progress.rpc(next_prog)


@rpc("authority", "call_local", "reliable")
func _sync_progress(prog: float) -> void:
	connection_progress = prog


func _update_hose_visuals() -> void:
	if nozzle_tip == null:
		return
	var mat := nozzle_tip.material_override as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		nozzle_tip.material_override = mat

	var base_col := Color(0.95, 0.55, 0.1, 1.0)
	match hose_type:
		HoseType.FUEL:
			base_col = Color(0.95, 0.45, 0.1, 1.0)
		HoseType.COOLANT:
			base_col = Color(0.2, 0.85, 0.95, 1.0)
		HoseType.PNEUMATIC_POWER:
			base_col = Color(0.9, 0.85, 0.2, 1.0)

	if is_connected_to_pod:
		mat.albedo_color = Color(0.2, 0.9, 0.35, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(0.2, 0.9, 0.35, 1.0)
		mat.emission_energy_multiplier = 2.0
	else:
		mat.albedo_color = base_col
		mat.emission_enabled = false
