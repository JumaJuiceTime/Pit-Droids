class_name ToolProp
extends GrabbableProp

enum ToolType { WRENCH, EXTINGUISHER, WELDER, RADIATOR_BRUSH }

@export var tool_type: ToolType = ToolType.WRENCH
@export var tool_action_range: float = 3.0
@export var tool_color: Color = Color(0.9, 0.6, 0.1, 1.0)

var is_using_tool: bool = false:
	set(value):
		is_using_tool = value
		_update_active_visual()

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var active_tip: MeshInstance3D = get_node_or_null("ActiveTip")

var _spray_particles: GPUParticles3D = null


func _ready() -> void:
	is_installable_part = false
	super._ready()
	_apply_tool_color()
	_setup_particles()
	_update_active_visual()


func _unhandled_input(event: InputEvent) -> void:
	if held_by_peer_id == 0 or held_by_peer_id != multiplayer.get_unique_id():
		return

	if event.is_action_pressed("primary_action"):
		_set_tool_active.rpc(true)
	elif event.is_action_released("primary_action"):
		_set_tool_active.rpc(false)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if not multiplayer.is_server():
		return

	if held_by_peer_id == 0:
		if is_using_tool:
			_set_tool_active.rpc(false)
		return

	if is_using_tool and is_instance_valid(_holder_node):
		_apply_tool_raycast(delta)


@rpc("any_peer", "call_local", "reliable")
func _set_tool_active(active: bool) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()
	if active and sender_id != held_by_peer_id:
		return

	is_using_tool = active


func _apply_tool_raycast(delta: float) -> void:
	var cam := _holder_node.get_node_or_null("Head/Camera3D") as Camera3D
	if cam == null:
		return

	var space_state := get_world_3d().direct_space_state
	var origin := cam.global_position
	var forward := -cam.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * tool_action_range, 4)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.exclude = [get_rid(), _holder_node.get_rid()]

	var result := space_state.intersect_ray(query)
	if not result.is_empty():
		var collider: Object = result.get("collider")
		if collider is PodFaultZone:
			(collider as PodFaultZone).apply_tool_work(tool_type, delta, _holder_node)
		elif collider is OilSlick and tool_type == ToolType.RADIATOR_BRUSH:
			(collider as OilSlick).scrub_clean(delta)

	if tool_type == ToolType.EXTINGUISHER:
		var push_query := PhysicsRayQueryParameters3D.create(origin, origin + forward * tool_action_range, 1)
		push_query.collide_with_areas = false
		push_query.collide_with_bodies = true
		push_query.exclude = [get_rid(), _holder_node.get_rid()]
		var push_hit := space_state.intersect_ray(push_query)
		if not push_hit.is_empty() and push_hit.get("collider") is DroidPlayer:
			var target := push_hit.get("collider") as DroidPlayer
			var power_mult := PlayerProgression.get_extinguisher_power_multiplier() if PlayerProgression != null else 1.0
			target.apply_knockback.rpc_id(target.get_multiplayer_authority(), forward * 12.0 * power_mult * delta)


func _apply_tool_color() -> void:
	if mesh_instance == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tool_color
	mat.metallic = 0.6
	mat.roughness = 0.4
	mesh_instance.material_override = mat


func _setup_particles() -> void:
	if active_tip == null:
		return
	_spray_particles = GPUParticles3D.new()
	_spray_particles.amount = 20
	_spray_particles.lifetime = 0.45
	_spray_particles.emitting = false

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, -1)
	pm.spread = 22.0
	pm.initial_velocity_min = 3.5
	pm.initial_velocity_max = 6.0
	pm.gravity = Vector3(0, -1.5, 0) if tool_type == ToolType.EXTINGUISHER else Vector3.ZERO
	_spray_particles.process_material = pm

	var sphere := SphereMesh.new()
	sphere.radius = 0.06 if tool_type == ToolType.EXTINGUISHER else 0.035
	sphere.height = sphere.radius * 2.0
	var mat := StandardMaterial3D.new()
	var fx_color := Color(0.92, 0.96, 1.0, 1.0) if tool_type == ToolType.EXTINGUISHER else tool_color
	mat.albedo_color = fx_color
	mat.emission_enabled = true
	mat.emission = fx_color
	mat.emission_energy_multiplier = 2.2
	sphere.material = mat
	_spray_particles.draw_pass_1 = sphere
	active_tip.add_child(_spray_particles)


func _update_active_visual() -> void:
	if active_tip != null:
		active_tip.visible = is_using_tool
	if _spray_particles != null:
		_spray_particles.emitting = is_using_tool
