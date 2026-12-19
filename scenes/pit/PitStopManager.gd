class_name PitStopManager
extends Node

enum Phase { IDLE, APPROACHING, ACTIVE, LAUNCHING, COOLDOWN }

@export var pit_duration: float = 30.0
@export var cooldown_duration: float = 4.0

@export var elevator: PitElevator
@export var pod_racer: PodRacer
@export var oil_slick: OilSlick
@export var timer_label: Label3D
@export var status_label: Label3D

var current_phase: Phase = Phase.IDLE
var time_remaining: float = 30.0
var lap_number: int = 1
var score_cleared_stops: int = 0

var _cooldown_timer: float = 0.0
var _last_synced_second: int = -1


func _ready() -> void:
	set_multiplayer_authority(1)
	if elevator != null:
		elevator.platform_lowered.connect(_on_platform_lowered)
		elevator.platform_elevated.connect(_on_platform_elevated)
		if elevator.pit_slot != null:
			elevator.pit_slot.prop_installed.connect(_on_binder_installed)
	if pod_racer != null:
		pod_racer.all_faults_cleared.connect(_on_all_faults_cleared)
		pod_racer.fault_count_changed.connect(_on_fault_count_changed)
		pod_racer.coolant_leaked.connect(_on_coolant_leaked)

	NetworkManager.player_connected.connect(_on_player_connected)

	if multiplayer.is_server():
		call_deferred("_start_next_pit_stop")
	else:
		_update_board_visuals()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return

	if current_phase == Phase.ACTIVE:
		time_remaining = maxf(0.0, time_remaining - delta)
		var whole_second := ceili(time_remaining)
		if whole_second != _last_synced_second:
			_last_synced_second = whole_second
			_broadcast_hud()

		if time_remaining <= 0.0:
			_begin_launch()
	elif current_phase == Phase.COOLDOWN:
		_cooldown_timer -= delta
		if _cooldown_timer <= 0.0:
			lap_number += 1
			_start_next_pit_stop()


func _start_next_pit_stop() -> void:
	if not multiplayer.is_server():
		return
	current_phase = Phase.APPROACHING
	time_remaining = pit_duration
	_last_synced_second = ceili(time_remaining)

	if oil_slick != null:
		oil_slick.set_slick_active(false)
	if elevator != null and elevator.pit_slot != null:
		elevator.pit_slot.reset_slot()
	if pod_racer != null:
		pod_racer.randomize_faults()
	if elevator != null:
		elevator.position = elevator.raised_position
		elevator.lower_platform()
	else:
		_on_platform_lowered()

	_broadcast_hud()


func _on_platform_lowered() -> void:
	if not multiplayer.is_server() or current_phase != Phase.APPROACHING:
		return
	current_phase = Phase.ACTIVE
	time_remaining = pit_duration
	_last_synced_second = ceili(time_remaining)
	_broadcast_hud()


func _on_coolant_leaked() -> void:
	if multiplayer.is_server() and oil_slick != null:
		oil_slick.reset_slick()


func _on_binder_installed(_prop: GrabbableProp) -> void:
	if not multiplayer.is_server():
		return
	_broadcast_hud()
	if current_phase == Phase.ACTIVE and _are_all_tasks_complete():
		_complete_clean_stop()


func _on_all_faults_cleared() -> void:
	if not multiplayer.is_server() or current_phase != Phase.ACTIVE:
		return
	if _are_all_tasks_complete():
		_complete_clean_stop()
	else:
		_broadcast_hud()


func _complete_clean_stop() -> void:
	score_cleared_stops += 1
	if PlayerProgression != null:
		var time_bonus := int(time_remaining) * 2
		PlayerProgression.award_scrap(75 + time_bonus, "Clean Pit Stop #%d" % score_cleared_stops)
	print("[PitStop] All faults & binder cleared with %.1fs remaining!" % time_remaining)
	_begin_launch(true)


func _are_all_tasks_complete() -> bool:
	var faults_clear := pod_racer == null or pod_racer.get_active_fault_count() == 0
	var binder_ready := elevator == null or elevator.pit_slot == null or elevator.pit_slot.is_installed
	return faults_clear and binder_ready


func _begin_launch(was_clean_stop: bool = false) -> void:
	if current_phase == Phase.LAUNCHING:
		return
	current_phase = Phase.LAUNCHING
	if not was_clean_stop and multiplayer.is_server() and PlayerProgression != null and pod_racer != null:
		var fixed := maxi(0, pod_racer.get_total_fault_count() - pod_racer.get_active_fault_count())
		if fixed > 0:
			PlayerProgression.award_scrap(fixed * 15, "Partial Pit Repairs")
	_broadcast_hud()
	if elevator != null:
		elevator.raise_platform()
	else:
		_on_platform_elevated()


func _on_platform_elevated() -> void:
	if not multiplayer.is_server() or current_phase != Phase.LAUNCHING:
		return
	current_phase = Phase.COOLDOWN
	_cooldown_timer = cooldown_duration
	_broadcast_hud()


func _on_fault_count_changed(_remaining: int, _total: int) -> void:
	if multiplayer.is_server():
		_broadcast_hud()


func _on_player_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		if pod_racer != null:
			pod_racer.sync_to_peer(peer_id)
		_sync_hud.rpc_id(peer_id, current_phase, time_remaining, lap_number, score_cleared_stops, _get_faults_remaining(), _is_binder_installed())


func _get_faults_remaining() -> int:
	return pod_racer.get_active_fault_count() if pod_racer != null else 0


func _is_binder_installed() -> bool:
	return elevator == null or elevator.pit_slot == null or elevator.pit_slot.is_installed


func _broadcast_hud() -> void:
	_sync_hud.rpc(current_phase, time_remaining, lap_number, score_cleared_stops, _get_faults_remaining(), _is_binder_installed())


@rpc("authority", "call_local", "reliable")
func _sync_hud(phase: int, remaining_time: float, lap: int, cleared: int, faults_left: int, binder_installed: bool) -> void:
	current_phase = phase as Phase
	time_remaining = remaining_time
	lap_number = lap
	score_cleared_stops = cleared
	_update_board_visuals(faults_left, binder_installed)


func _update_board_visuals(faults_left: int = -1, binder_installed: bool = false) -> void:
	var shown_faults := faults_left if faults_left >= 0 else _get_faults_remaining()
	var binder_ok := binder_installed or _is_binder_installed()
	var binder_text := "OK" if binder_ok else "NEEDED"

	if timer_label != null:
		var secs := maxi(0, ceili(time_remaining))
		timer_label.text = "LAP %d  |  00:%02d" % [lap_number, secs]
		if current_phase == Phase.ACTIVE and secs <= 8:
			timer_label.modulate = Color(1.0, 0.25, 0.2, 1.0)
		elif current_phase == Phase.ACTIVE:
			timer_label.modulate = Color(0.95, 0.85, 0.25, 1.0)
		else:
			timer_label.modulate = Color(0.3, 0.9, 0.45, 1.0)

	if status_label != null:
		match current_phase:
			Phase.APPROACHING:
				status_label.text = "INCOMING POD — STAND CLEAR OF LIFT"
			Phase.ACTIVE:
				status_label.text = "FAULTS: %d  |  BINDER: %s  |  CLEAN STOPS: %d" % [shown_faults, binder_text, score_cleared_stops]
			Phase.LAUNCHING:
				if shown_faults == 0 and binder_ok:
					status_label.text = "POD LAUNCHING — ALL SYSTEMS GREEN!"
				else:
					status_label.text = "POD LAUNCHING (%d FAULTS, BINDER %s)!" % [shown_faults, binder_text]
			Phase.COOLDOWN:
				status_label.text = "NEXT PIT STOP INBOUND..."
			_:
				status_label.text = "GARAGE STANDBY"
