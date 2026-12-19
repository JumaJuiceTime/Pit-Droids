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
@onready var fault_ray: RayCast3D = get_node_or_null("Head/Camera3D/FaultRay")
@onready var hold_point: Marker3D = $Head/Camera3D/HoldPoint
@onready var flashlight: SpotLight3D = $Head/Camera3D/SpotLight3D
@onready var visual_mesh: GeometryInstance3D = get_node_or_null("VisualMesh")
@onready var visor_mesh: GeometryInstance3D = get_node_or_null("Head/VisorMesh")
@onready var player_hud: CanvasLayer = get_node_or_null("PlayerHUD")
@onready var visor_smudge: ColorRect = get_node_or_null("PlayerHUD/VisorSmudge")
@onready var prompt_label: Label = get_node_or_null("PlayerHUD/PromptLabel")
@onready var scrap_label: Label = get_node_or_null("PlayerHUD/ScrapLabel")

var held_prop: GrabbableProp = null
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _slip_timer: float = 0.0
var _slip_velocity: Vector3 = Vector3.ZERO
var _slip_cooldown: float = 0.0
var _smudge_timer: float = 0.0
var _smudge_duration: float = 1.0
var _smudge_intensity: float = 0.0

var is_flashlight_on: bool = false:
	set(value):
		is_flashlight_on = value
		if flashlight != null:
			flashlight.visible = is_flashlight_on


func _enter_tree() -> void:
	# Node name is set to the peer_id by the spawner
	set_multiplayer_authority(name.to_int())


func _ready() -> void:
	if is_multiplayer_authority():
		camera.current = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if player_hud != null:
			player_hud.visible = true
		if visual_mesh != null:
			visual_mesh.visible = true
			visual_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if visor_mesh != null:
			visor_mesh.visible = true
			visor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	else:
		camera.current = false
		if player_hud != null:
			player_hud.visible = false
		if visual_mesh != null:
			visual_mesh.visible = true
			visual_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if visor_mesh != null:
			visor_mesh.visible = true
			visor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	if PlayerProgression != null:
		PlayerProgression.progression_changed.connect(_apply_cosmetics)
		_apply_cosmetics()


func _apply_cosmetics() -> void:
	if PlayerProgression == null:
		return
	var peer_id := name.to_int()
	if visual_mesh != null:
		var body_mat := visual_mesh.material_override as StandardMaterial3D
		if body_mat == null:
			body_mat = StandardMaterial3D.new()
			visual_mesh.material_override = body_mat
		body_mat.albedo_color = PlayerProgression.get_peer_paint_color(peer_id)
		body_mat.metallic = 0.45
		body_mat.roughness = 0.4
	if visor_mesh != null:
		var visor_mat := visor_mesh.material_override as StandardMaterial3D
		if visor_mat == null:
			visor_mat = StandardMaterial3D.new()
			visor_mesh.material_override = visor_mat
		var visor_col: Color = PlayerProgression.get_peer_visor_color(peer_id)
		visor_mat.albedo_color = visor_col
		visor_mat.emission_enabled = true
		visor_mat.emission = visor_col
		visor_mat.emission_energy_multiplier = 2.0
	if scrap_label != null and is_multiplayer_authority():
		scrap_label.text = "SCRAP: %d CR" % PlayerProgression.scrap_credits


func _is_modal_ui_open() -> bool:
	return get_tree().get_first_node_in_group("modal_ui_open") != null


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or _is_modal_ui_open():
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

	if event.is_action_pressed("flashlight"):
		_toggle_flashlight.rpc()


@rpc("any_peer", "call_local", "reliable")
func _toggle_flashlight() -> void:
	is_flashlight_on = not is_flashlight_on


@rpc("any_peer", "call_local", "reliable")
func apply_knockback(impulse: Vector3) -> void:
	if not is_multiplayer_authority():
		return
	velocity += impulse


@rpc("any_peer", "call_local", "reliable")
func apply_slip_tumble(duration: float, slide_dir: Vector3) -> void:
	if not is_multiplayer_authority() or _slip_timer > 0.0 or _slip_cooldown > 0.0:
		return
	_slip_timer = duration
	_slip_cooldown = duration + 1.5
	var dir := slide_dir
	dir.y = 0.0
	if dir.is_zero_approx():
		dir = -global_transform.basis.z
	_slip_velocity = dir.normalized() * 7.5
	if held_prop != null:
		_release_held_prop(false)


@rpc("any_peer", "call_local", "reliable")
func apply_visor_smudge(duration: float, intensity: float = 0.82) -> void:
	if not is_multiplayer_authority():
		return
	_smudge_duration = maxf(0.5, duration)
	_smudge_timer = _smudge_duration
	_smudge_intensity = clampf(intensity, 0.25, 0.92)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return

	if _slip_cooldown > 0.0:
		_slip_cooldown = maxf(0.0, _slip_cooldown - delta)

	if _smudge_timer > 0.0:
		_smudge_timer = maxf(0.0, _smudge_timer - delta)
	if visor_smudge != null:
		var alpha := (_smudge_timer / maxf(0.1, _smudge_duration)) * _smudge_intensity if _smudge_timer > 0.0 else 0.0
		visor_smudge.color = Color(0.16, 0.12, 0.06, alpha)

	# Keep held_prop during grab sync unless invalid or claimed by a different peer
	if held_prop != null:
		if not is_instance_valid(held_prop):
			held_prop = null
		elif held_prop.held_by_peer_id != 0 and held_prop.held_by_peer_id != name.to_int():
			held_prop = null

	# Gravity
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif Input.is_action_just_pressed("jump") and _slip_timer <= 0.0:
		velocity.y = jump_velocity

	if _slip_timer > 0.0:
		_slip_timer = maxf(0.0, _slip_timer - delta)
		velocity.x = _slip_velocity.x
		velocity.z = _slip_velocity.z
		_slip_velocity = _slip_velocity.move_toward(Vector3.ZERO, 4.5 * delta)
		camera.rotation.z = lerpf(camera.rotation.z, deg_to_rad(18.0), 12.0 * delta)
	else:
		camera.rotation.z = lerpf(camera.rotation.z, 0.0, 12.0 * delta)
		if _is_modal_ui_open():
			velocity.x = move_toward(velocity.x, 0.0, walk_speed)
			velocity.z = move_toward(velocity.z, 0.0, walk_speed)
		else:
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
	_update_prompt_hud()


func _handle_interact() -> void:
	if _slip_timer > 0.0:
		return

	# Check manual turbine cranking or wash basin interaction when hands are free
	if held_prop == null and fault_ray != null and fault_ray.is_colliding():
		var fault_collider := fault_ray.get_collider()
		if fault_collider is PodFaultZone:
			var zone := fault_collider as PodFaultZone
			if zone.supports_manual_interact():
				zone.request_manual_interact.rpc_id(1)
				return
		elif fault_collider is WashStation:
			(fault_collider as WashStation).request_wash_basin.rpc_id(1)
			return
		elif fault_collider is GarageShopTerminal:
			(fault_collider as GarageShopTerminal).open_shop()
			return

	# If already holding something, drop it gently
	if held_prop != null:
		_release_held_prop(false)
		return

	if interact_ray.is_colliding():
		var collider := interact_ray.get_collider()
		if collider is GrabbableProp and collider.held_by_peer_id == 0 and not collider.is_installed:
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


func _update_prompt_hud() -> void:
	if prompt_label == null:
		return

	if _slip_timer > 0.0:
		prompt_label.text = "SLIPPED ON OIL SLICK!"
		return

	if held_prop != null:
		if held_prop is ShopRagProp:
			var rag := held_prop as ShopRagProp
			if rag.is_soaked():
				prompt_label.text = "%s — Wash at Solvent Basin [LMB] or Throw [G/RMB]" % rag.prop_name
			else:
				prompt_label.text = "Holding %s  |  [Hold LMB] Wipe/Wash  |  [E] Drop  |  [G/RMB] Throw" % rag.prop_name
		elif held_prop is ToolProp:
			prompt_label.text = "Holding %s  |  [Hold LMB] Use  |  [E] Drop  |  [G/RMB] Throw" % held_prop.prop_name
		elif held_prop.is_heavy:
			prompt_label.text = "Carrying %s (HEAVY)  |  [E] Drop  |  [G/RMB] Throw" % held_prop.prop_name
		else:
			prompt_label.text = "Holding %s  |  [E] Drop  |  [G/RMB] Throw" % held_prop.prop_name
		return

	if fault_ray != null and fault_ray.is_colliding():
		var fault_collider := fault_ray.get_collider()
		if fault_collider is PodFaultZone:
			var zone := fault_collider as PodFaultZone
			if zone.supports_manual_interact():
				prompt_label.text = "[E] Crank %s Manually" % zone.display_label
				return
		elif fault_collider is WashStation:
			prompt_label.text = "[E] Scrub Rags in Solvent Basin"
			return
		elif fault_collider is GarageShopTerminal:
			prompt_label.text = "[E] Open Garage Shop Terminal"
			return

	if interact_ray.is_colliding():
		var collider := interact_ray.get_collider()
		if collider is GrabbableProp and collider.held_by_peer_id == 0 and not collider.is_installed:
			var heavy_tag := " (HEAVY)" if collider.is_heavy else ""
			prompt_label.text = "[E] Grab %s%s" % [collider.prop_name, heavy_tag]
			return

	prompt_label.text = ""
