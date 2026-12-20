class_name FlexibleHoseProp
extends GrabbableProp

enum HoseType { FUEL, COOLANT, PNEUMATIC_POWER }

@export var hose_type: HoseType = HoseType.FUEL
@export var max_reach: float = 8.5
@export var socket_node_path: NodePath
@export var dispenser_node_path: NodePath

var is_connected_to_pod: bool = false:
	set(value):
		is_connected_to_pod = value
		_update_hose_visuals()

var connection_progress: float = 0.0:
	set(value):
		connection_progress = clampf(value, 0.0, 1.0)
		_update_hose_visuals()

var _socket_target_node: Node3D = null
var _dispenser_node: Node3D = null
var _mesh_inst: MeshInstance3D = null

@onready var nozzle_tip: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	is_installable_part = false
	super._ready()
	if not socket_node_path.is_empty():
		_socket_target_node = get_node_or_null(socket_node_path)
	if not dispenser_node_path.is_empty():
		_dispenser_node = get_node_or_null(dispenser_node_path)
	_setup_hose_mesh()
	_update_hose_visuals()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if not multiplayer.is_server():
		_update_hose_mesh()
		return

	if is_connected_to_pod:
		if is_instance_valid(_socket_target_node):
			global_transform = _socket_target_node.global_transform
		_update_hose_mesh()
		return

	if held_by_peer_id == 0 and has_been_released and is_instance_valid(_socket_target_node):
		var dist := global_position.distance_to(_socket_target_node.global_position)
		if dist <= 2.0:
			connect_to_socket.rpc()

	_update_hose_mesh()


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


func _setup_hose_mesh() -> void:
	if has_node("DynamicHoseMesh"):
		_mesh_inst = get_node("DynamicHoseMesh") as MeshInstance3D
		return

	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.name = "DynamicHoseMesh"
	add_child(_mesh_inst)


func _update_hose_mesh() -> void:
	if _mesh_inst == null:
		return

	var start_pos := Vector3.ZERO
	if is_instance_valid(_dispenser_node):
		start_pos = to_local(_dispenser_node.global_position)
	elif not socket_node_path.is_empty():
		var parent_node := get_parent()
		if parent_node != null:
			start_pos = Vector3(-6.5, 0.5, 0.0) # Default rack anchor

	var end_pos := Vector3.ZERO # Local nozzle pos

	var st := ImmediateMesh.new()
	st.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)

	var segments := 16
	var radius := 0.055
	var sides := 6

	for i in range(segments + 1):
		var t := float(i) / float(segments)
		# Quadratic bezier with sagging midpoint
		var p := start_pos.lerp(end_pos, t)
		p.y -= sin(t * PI) * 1.25 # Gravity sag

		var next_t := minf(1.0, float(i + 1) / float(segments))
		var p_next := start_pos.lerp(end_pos, next_t)
		p_next.y -= sin(next_t * PI) * 1.25
		var tangent := (p_next - p).normalized()
		if tangent.is_zero_approx():
			tangent = Vector3.UP

		var up := Vector3.UP
		var right := tangent.cross(up).normalized()
		if right.is_zero_approx():
			right = Vector3.RIGHT
		up = right.cross(tangent).normalized()

		for s in range(sides + 1):
			var angle := float(s) / float(sides) * TAU
			var offset := (right * cos(angle) + up * sin(angle)) * radius
			var vert := p + offset
			var uv := Vector2(float(s) / float(sides), t * 4.0)
			st.surface_set_uv(uv)
			st.surface_add_vertex(vert)

			var vert_next := p + offset * 0.5 # Simplified strip
			st.surface_set_uv(uv)
			st.surface_add_vertex(vert_next)

	st.surface_end()
	_mesh_inst.mesh = st

	var mat := _mesh_inst.material_override as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		_mesh_inst.material_override = mat
	match hose_type:
		HoseType.FUEL:
			mat.albedo_color = Color(0.95, 0.45, 0.1, 1.0)
		HoseType.COOLANT:
			mat.albedo_color = Color(0.15, 0.75, 0.95, 1.0)
		HoseType.PNEUMATIC_POWER:
			mat.albedo_color = Color(0.85, 0.85, 0.2, 1.0)
	mat.roughness = 0.5


func _update_hose_visuals() -> void:
	if nozzle_tip == null:
		return
	var mat := nozzle_tip.material_override as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		nozzle_tip.material_override = mat

	if is_connected_to_pod:
		mat.albedo_color = Color(0.2, 0.9, 0.35, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(0.2, 0.9, 0.35, 1.0)
		mat.emission_energy_multiplier = 2.0
	else:
		mat.albedo_color = Color(0.25, 0.28, 0.32, 1.0)
		mat.emission_enabled = false
