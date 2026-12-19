class_name ToolRack
extends StaticBody3D

@export var tool_scene: PackedScene
@export var tool_type: ToolProp.ToolType = ToolProp.ToolType.WRENCH
@export var tool_name: String = "Pneumatic Wrench"
@export var tool_color: Color = Color(0.9, 0.6, 0.1, 1.0)

@onready var slot_anchor: Marker3D = $SlotAnchor
@onready var label_3d: Label3D = get_node_or_null("Label3D")

var hosted_tool: Node3D = null


func _ready() -> void:
	if label_3d != null:
		label_3d.text = tool_name
	if tool_scene != null:
		call_deferred("_spawn_initial_tool")


func _spawn_initial_tool() -> void:
	if hosted_tool != null and is_instance_valid(hosted_tool):
		return
	var instance := tool_scene.instantiate()
	if instance is ToolProp:
		var tool_prop := instance as ToolProp
		tool_prop.tool_type = tool_type
		tool_prop.prop_name = tool_name
		tool_prop.tool_color = tool_color
	instance.name = "%s_Tool" % name
	get_parent().add_child(instance)
	instance.global_transform = slot_anchor.global_transform
	hosted_tool = instance
