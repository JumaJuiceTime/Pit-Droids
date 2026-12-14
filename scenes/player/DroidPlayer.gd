class_name DroidPlayer
extends CharacterBody3D

@export var walk_speed: float = 5.5
@export var sprint_speed: float = 8.5
@export var heavy_carry_multiplier: float = 0.65
@export var jump_velocity: float = 4.5
@export var mouse_sensitivity: float = 0.0025

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var interact_ray: RayCast3D = $Head/Camera3D/InteractRay
@onready var hold_point: Marker3D = $Head/Camera3D/HoldPoint
@onready var visual_mesh: GeometryInstance3D = get_node_or_null("VisualMesh")

var held_prop: GrabbableProp = null
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _enter_tree() -> void:
	# Node name is set to the peer_id by the spawner
	set_multiplayer_authority(name.to_int())


func _ready() -> void:
	if is_multiplayer_authority():
		camera.current = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if visual_mesh != null:
			visual_mesh.visible = true
			visual_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	else:
		camera.current = false
		if visual_mesh != null:
			visual_mesh.visible = true
			visual_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("interact"):
		_handle_interact()

	if event.is_action_pressed("throw"):
		if held_prop != null:
			_release_held_prop(true)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return

	# Keep held_prop during grab sync unless invalid or claimed by a different peer
	if held_prop != null:
		if not is_instance_valid(held_prop):
			held_prop = null
		elif held_prop.held_by_peer_id != 0 and held_prop.held_by_peer_id != name.to_int():
			held_prop = null

	# Gravity
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity

	# Movement speed (penalized if carrying heavy pod parts)
	var is_carrying_heavy := held_prop != null and held_prop.is_heavy
	var current_speed := walk_speed
	if Input.is_action_pressed("sprint") and not is_carrying_heavy:
		current_speed = sprint_speed
	if is_carrying_heavy:
		current_speed *= heavy_carry_multiplier

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	if direction:
		velocity.x = direction.x * current_speed
		velocity.z = direction.z * current_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, current_speed)
		velocity.z = move_toward(velocity.z, 0.0, current_speed)

	move_and_slide()


func _handle_interact() -> void:
	# If already holding something, drop it gently
	if held_prop != null:
		_release_held_prop(false)
		return

	if interact_ray.is_colliding():
		var collider := interact_ray.get_collider()
		if collider is GrabbableProp and collider.held_by_peer_id == 0:
			held_prop = collider
			collider.request_grab.rpc_id(1)


func _release_held_prop(throw_item: bool) -> void:
	if held_prop == null:
		return
	var impulse := Vector3.ZERO
	if throw_item:
		var forward := -camera.global_transform.basis.z.normalized()
		impulse = (forward * held_prop.throw_force) + (velocity * 0.5)
	held_prop.request_release.rpc_id(1, impulse)
	held_prop = null
