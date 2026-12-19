class_name ShopRagProp
extends GrabbableProp

@export var max_grime: int = 3
@export var wipe_range: float = 3.0
@export var wash_duration: float = 1.6

var grime_level: int = 0:
	set(value):
		grime_level = clampi(value, 0, max_grime)
		_update_rag_state_visuals()

var is_wiping: bool = false:
	set(value):
		is_wiping = value
		_update_rag_state_visuals()

var _wipe_soak_timer: float = 0.0
var _wash_progress: float = 0.0
var _throw_grace_timer: float = 0.0
var _last_holder_peer_id: int = 0

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var wipe_indicator: MeshInstance3D = get_node_or_null("WipeIndicator")


func _ready() -> void:
	is_installable_part = false
	super._ready()
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	_update_rag_state_visuals()


func _unhandled_input(event: InputEvent) -> void:
	if held_by_peer_id == 0 or held_by_peer_id != multiplayer.get_unique_id():
		return

	if event.is_action_pressed("primary_action"):
		_set_wiping_state.rpc(true)
	elif event.is_action_released("primary_action"):
		_set_wiping_state.rpc(false)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if not multiplayer.is_server():
		return

	if _throw_grace_timer > 0.0:
		_throw_grace_timer = maxf(0.0, _throw_grace_timer - delta)

	if held_by_peer_id == 0:
		if is_wiping:
			_set_wiping_state.rpc(false)
		return

	_last_holder_peer_id = held_by_peer_id

	if is_wiping and is_instance_valid(_holder_node):
		_apply_rag_raycast(delta)


func server_release(throw_impulse: Vector3) -> void:
	if throw_impulse.length() > 0.5:
		_throw_grace_timer = 0.25
	super.server_release(throw_impulse)


func is_soaked() -> bool:
	return grime_level >= max_grime


func wash_clean(delta: float, speed_multiplier: float = 1.0) -> float:
	if not multiplayer.is_server() or grime_level <= 0:
		return 1.0
	_wash_progress += (delta * speed_multiplier) / maxf(0.3, wash_duration)
	if _wash_progress >= 1.0:
		_wash_progress = 0.0
		_sync_grime_level.rpc(0)
		return 1.0
	return _wash_progress


@rpc("any_peer", "call_local", "reliable")
func _set_wiping_state(active: bool) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()
	if active and sender_id != held_by_peer_id:
		return
	is_wiping = active


@rpc("authority", "call_local", "reliable")
func _sync_grime_level(new_grime: int) -> void:
	grime_level = new_grime


func _apply_rag_raycast(delta: float) -> void:
	var cam := _holder_node.get_node_or_null("Head/Camera3D") as Camera3D
	if cam == null:
		return

	var space_state := get_world_3d().direct_space_state
	var origin := cam.global_position
	var forward := -cam.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * wipe_range, 4)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.exclude = [get_rid(), _holder_node.get_rid()]

	var result := space_state.intersect_ray(query)
	if result.is_empty():
		return

	var collider: Object = result.get("collider")
	if collider is WashStation:
		var station := collider as WashStation
		var wash_pct := wash_clean(delta, station.get_wash_speed_multiplier())
		station.show_wash_progress.rpc(wash_pct)
		return

	if is_soaked():
		return

	if collider is OilSlick and (collider as OilSlick).is_active:
		var slick := collider as OilSlick
		slick.scrub_clean(delta * 1.6)
		_accumulate_grime(delta, 0.75)
	elif collider is PodFaultZone:
		var zone := collider as PodFaultZone
		if zone.apply_rag_wipe(delta):
			_accumulate_grime(delta, 0.9)


func _accumulate_grime(delta: float, soak_interval: float) -> void:
	_wipe_soak_timer += delta
	if _wipe_soak_timer >= soak_interval:
		_wipe_soak_timer = 0.0
		_sync_grime_level.rpc(mini(max_grime, grime_level + 1))


func _on_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or held_by_peer_id != 0 or grime_level <= 0:
		return
	if linear_velocity.length() < 2.2:
		return
	if body is DroidPlayer:
		var droid := body as DroidPlayer
		if _throw_grace_timer > 0.0 and droid.name.to_int() == _last_holder_peer_id:
			return
		var intensity := clampf(0.45 + 0.15 * float(grime_level), 0.45, 0.92)
		droid.apply_visor_smudge.rpc_id(droid.get_multiplayer_authority(), 3.5, intensity)


func _update_rag_state_visuals() -> void:
	is_heavy = grime_level >= max_grime
	if grime_level == 0:
		prop_name = "Shop Rag (CLEAN)"
	elif grime_level >= max_grime:
		prop_name = "Shop Rag (GREASE-SOAKED)"
	else:
		prop_name = "Shop Rag (DIRTY %d/%d)" % [grime_level, max_grime]

	if mesh_instance != null:
		var mat := mesh_instance.get_surface_override_material(0) as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			mesh_instance.set_surface_override_material(0, mat)
		var grime_ratio := float(grime_level) / float(maxi(1, max_grime))
		var clean_col := Color(0.88, 0.94, 0.98, 1.0)
		var dirty_col := Color(0.22, 0.16, 0.09, 1.0)
		mat.albedo_color = clean_col.lerp(dirty_col, grime_ratio)
		mat.roughness = lerpf(0.9, 0.35, grime_ratio)

	if wipe_indicator != null:
		wipe_indicator.visible = is_wiping
