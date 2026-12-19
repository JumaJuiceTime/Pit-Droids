class_name PitElevator
extends AnimatableBody3D

signal platform_lowered
signal platform_elevated

@export var raised_position: Vector3 = Vector3(0, 4.0, 0)
@export var lowered_position: Vector3 = Vector3(0, 0.0, 0)
@export var travel_duration: float = 2.5

@onready var pit_slot: PitSlot = $PitSlot

var current_tween: Tween = null


func lower_platform() -> void:
	_animate_to(lowered_position, func(): platform_lowered.emit())


func raise_platform() -> void:
	_animate_to(raised_position, func(): platform_elevated.emit())


func _animate_to(target_pos: Vector3, on_completed: Callable) -> void:
	if current_tween and current_tween.is_valid():
		current_tween.kill()

	current_tween = create_tween().set_parallel(false).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	current_tween.tween_property(self, "position", target_pos, travel_duration)
	current_tween.tween_callback(on_completed)
