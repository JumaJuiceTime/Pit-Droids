class_name PitSlot
extends Area3D

@export var empty_color: Color = Color(0.85, 0.25, 0.2, 1.0)
@export var installed_color: Color = Color(0.2, 0.85, 0.35, 1.0)

@export var is_installed: bool = false:
	set(value):
		if is_installed == value:
			return
		is_installed = value
		_update_status_visual()

@onready var slot_anchor: Marker3D = $SlotAnchor
@onready var status_mesh: MeshInstance3D = $StatusMesh


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_update_status_visual()


func _on_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or is_installed:
		return
	if body is GrabbableProp and not body.is_installed:
		is_installed = true
		body.install_into_slot(slot_anchor.global_transform)


func _update_status_visual() -> void:
	if not is_node_ready() or status_mesh == null:
		return
	var mat := status_mesh.get_surface_override_material(0) as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		status_mesh.set_surface_override_material(0, mat)
	mat.albedo_color = installed_color if is_installed else empty_color
