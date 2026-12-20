class_name PodRacer
extends StaticBody3D

signal all_faults_cleared
signal fault_count_changed(remaining: int, total: int)
signal coolant_leaked

@export var pod_name: String = "Boonta Speeder Mark IV"

@onready var left_turbine_zone: PodFaultZone = $FaultZones/LeftTurbineZone
@onready var right_turbine_zone: PodFaultZone = $FaultZones/RightTurbineZone
@onready var coupling_bolts_zone: PodFaultZone = $FaultZones/CouplingBoltsZone
@onready var radiator_zone: PodFaultZone = $FaultZones/RadiatorZone
@onready var starter_zone: PodFaultZone = get_node_or_null("FaultZones/StarterZone")
@onready var refuel_zone: PodFaultZone = get_node_or_null("FaultZones/RefuelZone")
@onready var air_line_zone: PodFaultZone = get_node_or_null("FaultZones/AirLineZone")

var _zones: Array[PodFaultZone] = []
var _total_faults_this_stop: int = 0


func _ready() -> void:
	set_multiplayer_authority(1)
	_zones = [left_turbine_zone, right_turbine_zone, coupling_bolts_zone, radiator_zone]
	for extra_zone in [starter_zone, refuel_zone, air_line_zone]:
		if extra_zone != null:
			_zones.append(extra_zone)

	for zone in _zones:
		if zone != null:
			zone.fault_resolved.connect(_on_zone_fault_resolved)

	if multiplayer.is_server():
		randomize_faults()


func randomize_faults() -> void:
	if not multiplayer.is_server():
		return

	left_turbine_zone.set_fault_state(
		PodFaultZone.FaultType.ON_FIRE if randf() > 0.45 else PodFaultZone.FaultType.DAMAGED
	)
	right_turbine_zone.set_fault_state(
		PodFaultZone.FaultType.DAMAGED if randf() > 0.4 else PodFaultZone.FaultType.NORMAL
	)
	var has_coolant_leak := randf() > 0.5
	coupling_bolts_zone.set_fault_state(
		PodFaultZone.FaultType.COOLANT_LEAK if has_coolant_leak else PodFaultZone.FaultType.LOOSE
	)
	radiator_zone.set_fault_state(
		PodFaultZone.FaultType.CLOGGED if randf() > 0.35 else PodFaultZone.FaultType.NORMAL
	)
	if starter_zone != null:
		starter_zone.set_fault_state(
			PodFaultZone.FaultType.IGNITION_FAILURE if randf() > 0.4 else PodFaultZone.FaultType.NORMAL
		)
	if refuel_zone != null:
		refuel_zone.set_fault_state(
			PodFaultZone.FaultType.REFUELING if randf() > 0.45 else PodFaultZone.FaultType.NORMAL
		)
	if air_line_zone != null:
		air_line_zone.set_fault_state(
			PodFaultZone.FaultType.AIR_LINE if randf() > 0.5 else PodFaultZone.FaultType.NORMAL
		)

	_total_faults_this_stop = get_active_fault_count()
	if _total_faults_this_stop == 0:
		coupling_bolts_zone.set_fault_state(PodFaultZone.FaultType.LOOSE)
		_total_faults_this_stop = 1

	if has_coolant_leak:
		coolant_leaked.emit()

	fault_count_changed.emit(_total_faults_this_stop, _total_faults_this_stop)
	print("[PodRacer] %s pit faults rolled: %d active" % [pod_name, _total_faults_this_stop])


func get_active_fault_count() -> int:
	var count := 0
	for zone in _zones:
		if zone != null and zone.fault_type != PodFaultZone.FaultType.NORMAL:
			count += 1
	return count


func get_total_fault_count() -> int:
	return _total_faults_this_stop


func sync_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	for zone in _zones:
		if zone != null:
			zone._apply_state.rpc_id(peer_id, zone.fault_type, zone.repair_progress)


func _on_zone_fault_resolved(_subsystem_name: String) -> void:
	var remaining := get_active_fault_count()
	fault_count_changed.emit(remaining, _total_faults_this_stop)
	if remaining == 0:
		all_faults_cleared.emit()
