class_name WashStation
extends Area3D

@onready var basin_trigger: Area3D = get_node_or_null("BasinTrigger")
@onready var station_label: Label3D = get_node_or_null("StationLabel")

var _status_reset_timer: float = 0.0


func _ready() -> void:
	_reset_label()


func _physics_process(delta: float) -> void:
	if _status_reset_timer > 0.0:
		_status_reset_timer = maxf(0.0, _status_reset_timer - delta)
		if _status_reset_timer <= 0.0:
			_reset_label()


func get_wash_speed_multiplier() -> float:
	var prog := get_node_or_null("/root/PlayerProgression")
	if prog != null and prog.has_method("get_solvent_speed_multiplier"):
		return prog.get_solvent_speed_multiplier()
	return 1.0


@rpc("any_peer", "call_local", "reliable")
func request_wash_basin() -> void:
	if not multiplayer.is_server() or basin_trigger == null:
		return

	var washed_any := false
	for body in basin_trigger.get_overlapping_bodies():
		if body is ShopRagProp:
			var rag := body as ShopRagProp
			if rag.grime_level > 0:
				rag._sync_grime_level.rpc(0)
				washed_any = true

	if washed_any:
		show_wash_progress.rpc(1.0)


@rpc("authority", "call_local", "reliable")
func show_wash_progress(progress: float) -> void:
	if station_label == null:
		return
	_status_reset_timer = 1.2
	if progress >= 0.99:
		station_label.text = "SOLVENT WASH BASIN\nRAG CLEANED!"
		station_label.modulate = Color(0.35, 1.0, 0.55, 1.0)
	else:
		station_label.text = "SOLVENT WASH BASIN\nSCRUBBING... %d%%" % int(roundf(progress * 100.0))
		station_label.modulate = Color(0.4, 0.9, 1.0, 1.0)


func _reset_label() -> void:
	if station_label == null:
		return
	station_label.text = "SOLVENT WASH BASIN\n[LMB w/ Rag or Drop + E]"
	station_label.modulate = Color(0.45, 0.85, 0.95, 1.0)
