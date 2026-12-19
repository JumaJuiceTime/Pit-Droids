class_name PodFaultZone
extends Area3D

signal fault_resolved(subsystem_name: String)

enum FaultType { NORMAL, ON_FIRE, DAMAGED, LOOSE, CLOGGED, IGNITION_FAILURE, COOLANT_LEAK, REFUELING, AIR_LINE }

@export var subsystem_name: String = "subsystem"
@export var display_label: String = "Subsystem"
@export var repair_duration: float = 1.5

@export var fault_type: FaultType = FaultType.NORMAL:
	set(value):
		fault_type = value
		_update_visuals()

@export var repair_progress: float = 0.0:
	set(value):
		repair_progress = clampf(value, 0.0, 1.0)
		_update_visuals()

@onready var beacon_mesh: MeshInstance3D = get_node_or_null("BeaconMesh")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")

var _explosion_cooldown: float = 0.0
var _fault_particles: GPUParticles3D = null
var _particle_mat: StandardMaterial3D = null


func _ready() -> void:
	_setup_particles()
	_update_visuals()


func _physics_process(delta: float) -> void:
	if _explosion_cooldown > 0.0:
		_explosion_cooldown = maxf(0.0, _explosion_cooldown - delta)

	if multiplayer.is_server() and fault_type == FaultType.IGNITION_FAILURE and repair_progress > 0.0:
		var decayed := maxf(0.0, repair_progress - 0.1 * delta)
		if absf(decayed - repair_progress) >= 0.05 or decayed == 0.0:
			_apply_state.rpc(fault_type, decayed)


func supports_manual_interact() -> bool:
	return fault_type == FaultType.IGNITION_FAILURE


func set_fault_state(new_fault: FaultType, new_progress: float = 0.0) -> void:
	if multiplayer.is_server():
		_apply_state.rpc(new_fault, new_progress)


@rpc("authority", "call_local", "reliable")
func _apply_state(new_fault: int, new_progress: float) -> void:
	fault_type = new_fault as FaultType
	repair_progress = new_progress


@rpc("any_peer", "call_local", "reliable")
func request_manual_interact() -> void:
	if not multiplayer.is_server() or fault_type != FaultType.IGNITION_FAILURE:
		return

	var next_progress := repair_progress + 0.25
	if next_progress >= 1.0:
		_apply_state.rpc(FaultType.NORMAL, 0.0)
		print("[PodFaultZone] %s cranked and ignited!" % display_label)
		fault_resolved.emit(subsystem_name)
	else:
		_apply_state.rpc(FaultType.IGNITION_FAILURE, next_progress)


func apply_tool_work(tool_type: ToolProp.ToolType, delta: float, actor: Node3D) -> void:
	if not multiplayer.is_server() or fault_type == FaultType.NORMAL:
		return

	# Welding a burning turbine causes a knockback burst instead of repairing.
	if fault_type == FaultType.ON_FIRE and tool_type == ToolProp.ToolType.WELDER:
		if _explosion_cooldown <= 0.0:
			_explosion_cooldown = 1.0
			print("[PodFaultZone] %s is ON FIRE! Use Extinguisher before Welder." % display_label)
			if actor is DroidPlayer:
				var push_dir := (actor.global_position - global_position).normalized()
				push_dir.y = 0.35
				var droid := actor as DroidPlayer
				droid.apply_knockback.rpc_id(droid.get_multiplayer_authority(), push_dir.normalized() * 6.5)
		return

	if not _is_matching_tool(tool_type):
		return

	var upgrade_mult := 1.0
	if PlayerProgression != null:
		if tool_type == ToolProp.ToolType.EXTINGUISHER:
			upgrade_mult = PlayerProgression.get_extinguisher_power_multiplier()
		else:
			upgrade_mult = PlayerProgression.get_repair_speed_multiplier()

	var next_progress := repair_progress + ((delta * upgrade_mult) / maxf(0.25, repair_duration))
	if next_progress >= 1.0:
		if fault_type == FaultType.ON_FIRE:
			_apply_state.rpc(FaultType.DAMAGED, 0.0)
			print("[PodFaultZone] %s fire extinguished! Needs Welder." % display_label)
		else:
			_apply_state.rpc(FaultType.NORMAL, 0.0)
			print("[PodFaultZone] %s repaired!" % display_label)
			fault_resolved.emit(subsystem_name)
	else:
		_apply_state.rpc(fault_type, next_progress)


func apply_rag_wipe(delta: float) -> bool:
	if not multiplayer.is_server():
		return false
	if fault_type != FaultType.CLOGGED and fault_type != FaultType.COOLANT_LEAK:
		return false

	var wipe_speed := 0.85 if fault_type == FaultType.CLOGGED else 0.35
	var next_progress := repair_progress + (delta * wipe_speed / maxf(0.25, repair_duration))
	if next_progress >= 1.0:
		if fault_type == FaultType.CLOGGED:
			_apply_state.rpc(FaultType.NORMAL, 0.0)
			print("[PodFaultZone] %s wiped clean!" % display_label)
			fault_resolved.emit(subsystem_name)
		else:
			_apply_state.rpc(fault_type, 0.75)
	else:
		_apply_state.rpc(fault_type, next_progress)
	return true


func apply_hose_work(hose: FlexibleHoseProp, delta: float) -> void:
	if not multiplayer.is_server() or fault_type == FaultType.NORMAL or not hose.is_connected_to_pod:
		return
	if (fault_type == FaultType.REFUELING and hose.hose_type != FlexibleHoseProp.HoseType.FUEL) or \
	   (fault_type == FaultType.COOLANT_LEAK and hose.hose_type != FlexibleHoseProp.HoseType.COOLANT) or \
	   (fault_type == FaultType.AIR_LINE and hose.hose_type != FlexibleHoseProp.HoseType.PNEUMATIC_POWER):
		return

	var next_progress := repair_progress + (delta / maxf(0.3, repair_duration))
	if next_progress >= 1.0:
		_apply_state.rpc(FaultType.NORMAL, 0.0)
		print("[PodFaultZone] %s serviced via hose line!" % display_label)
		fault_resolved.emit(subsystem_name)
	else:
		_apply_state.rpc(fault_type, next_progress)


func _is_matching_tool(tool_type: ToolProp.ToolType) -> bool:
	match fault_type:
		FaultType.ON_FIRE:
			return tool_type == ToolProp.ToolType.EXTINGUISHER
		FaultType.DAMAGED:
			return tool_type == ToolProp.ToolType.WELDER
		FaultType.LOOSE, FaultType.COOLANT_LEAK:
			return tool_type == ToolProp.ToolType.WRENCH
		FaultType.CLOGGED:
			return tool_type == ToolProp.ToolType.RADIATOR_BRUSH
		_:
			return false


func _update_visuals() -> void:
	if not is_node_ready():
		return

	var color := Color(0.2, 0.85, 0.35, 1.0)
	var prompt := "%s: OK" % display_label

	match fault_type:
		FaultType.ON_FIRE:
			color = Color(1.0, 0.3, 0.05, 1.0)
			prompt = "%s\nON FIRE [Extinguisher]" % display_label
		FaultType.DAMAGED:
			color = Color(0.95, 0.65, 0.1, 1.0)
			prompt = "%s\nDAMAGED [Welder]" % display_label
		FaultType.LOOSE:
			color = Color(0.95, 0.9, 0.15, 1.0)
			prompt = "%s\nLOOSE BOLTS [Wrench]" % display_label
		FaultType.CLOGGED:
			color = Color(0.75, 0.35, 0.9, 1.0)
			prompt = "%s\nCLOGGED FIN [Brush]" % display_label
		FaultType.IGNITION_FAILURE:
			color = Color(0.25, 0.75, 1.0, 1.0)
			prompt = "%s\nIGNITION FAIL [Mash E]" % display_label
		FaultType.COOLANT_LEAK:
			color = Color(0.2, 0.95, 0.55, 1.0)
			prompt = "%s\nCOOLANT LEAK [Wrench/Hose]" % display_label
		FaultType.REFUELING:
			color = Color(0.95, 0.55, 0.15, 1.0)
			prompt = "%s\nFUEL EMPTY [Attach Fuel Hose]" % display_label
		FaultType.AIR_LINE:
			color = Color(0.9, 0.9, 0.25, 1.0)
			prompt = "%s\nPNEUMATIC FAULT [Attach Air Hose]" % display_label

	if fault_type != FaultType.NORMAL and repair_progress > 0.01:
		prompt += " (%d%%)" % int(roundf(repair_progress * 100.0))

	if beacon_mesh != null:
		var mat := beacon_mesh.material_override as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			beacon_mesh.material_override = mat
		mat.albedo_color = color
		mat.emission_enabled = fault_type != FaultType.NORMAL
		mat.emission = color
		mat.emission_energy_multiplier = 2.0 if fault_type != FaultType.NORMAL else 0.0

	if status_label != null:
		status_label.text = prompt
		status_label.modulate = color

	if _fault_particles != null:
		_fault_particles.emitting = fault_type != FaultType.NORMAL
		if _particle_mat != null:
			_particle_mat.albedo_color = color
			_particle_mat.emission = color


func _setup_particles() -> void:
	_fault_particles = GPUParticles3D.new()
	_fault_particles.position = Vector3(0, 0.35, 0)
	_fault_particles.amount = 18
	_fault_particles.lifetime = 0.75
	_fault_particles.emitting = false

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 42.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0, -1.8, 0)
	_fault_particles.process_material = pm

	var sphere := SphereMesh.new()
	sphere.radius = 0.075
	sphere.height = 0.15
	_particle_mat = StandardMaterial3D.new()
	_particle_mat.emission_enabled = true
	_particle_mat.emission_energy_multiplier = 2.0
	sphere.material = _particle_mat
	_fault_particles.draw_pass_1 = sphere
	add_child(_fault_particles)
