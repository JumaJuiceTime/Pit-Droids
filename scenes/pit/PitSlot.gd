class_name PitSlot
extends Area3D

signal prop_installed(prop: GrabbableProp)

@export var empty_color: Color = Color(0.85, 0.25, 0.2, 1.0)
@export var installed_color: Color = Color(0.2, 0.85, 0.35, 1.0)
@export var install_half_extent_xz: float = 0.65
@export var required_prop_name: String = ""

@export var is_installed: bool = false:
	set(value):
		if is_installed == value:
			return
		is_installed = value
		_update_status_visual()

@onready var slot_anchor: Marker3D = $SlotAnchor
@onready var status_mesh: MeshInstance3D = $StatusMesh
@onready var slot_label: Label3D = get_node_or_null("SlotLabel")

var _installed_prop: GrabbableProp = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_update_status_visual()


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or is_installed:
		return

	# Poll overlapping bodies so props released while already inside the slot
	# install immediately without relying solely on body_entered.
	for body in get_overlapping_bodies():
		if _try_install_body(body):
			break


func _on_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or is_installed:
		return
	_try_install_body(body)


func _try_install_body(body: Node3D) -> bool:
	if is_installed or not (body is GrabbableProp) or (body is ToolProp):
		return false

	var prop := body as GrabbableProp
	if not prop.can_install():
		return false
	if not required_prop_name.is_empty() and prop.prop_name != required_prop_name:
		return false

	if not _is_within_install_zone(prop):
		return false

	is_installed = true
	_installed_prop = prop
	prop.install_into_slot(slot_anchor.global_transform)
	prop_installed.emit(prop)
	return true


func reset_slot() -> void:
	if not multiplayer.is_server():
		return
	if is_instance_valid(_installed_prop):
		_installed_prop.reset_to_spawn.rpc()
	_installed_prop = null
	is_installed = false


func _is_within_install_zone(prop: GrabbableProp) -> bool:
	var local_offset := slot_anchor.to_local(prop.global_position)
	return (
		absf(local_offset.x) <= install_half_extent_xz
		and absf(local_offset.z) <= install_half_extent_xz
	)


func _update_status_visual() -> void:
	if not is_node_ready() or status_mesh == null:
		return
	var mat := status_mesh.get_surface_override_material(0) as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		status_mesh.set_surface_override_material(0, mat)
	var color := installed_color if is_installed else empty_color
	mat.albedo_color = color
	if slot_label != null:
		slot_label.text = "BINDER LOCKED" if is_installed else "ENERGY BINDER SLOT"
		slot_label.modulate = color
