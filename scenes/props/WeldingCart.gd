class_name WeldingCart
extends GrabbableProp

@export var max_cable_length: float = 6.5

@onready var welder_gun: ToolProp = get_node_or_null("WelderGun")
@onready var hose_mesh: MeshInstance3D = get_node_or_null("HoseMesh")
@onready var cart_body_mesh: MeshInstance3D = get_node_or_null("CartBodyMesh")

var _dynamic_hose_mesh: MeshInstance3D = null


func _ready() -> void:
	is_installable_prop = false
	is_heavy = true # Cart is a wheeled heavy prop
	super._ready()
	_setup_hose_mesh()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)

	if not multiplayer.is_server():
		_update_hose_mesh()
		return

	if is_instance_valid(welder_gun) and welder_gun.held_by_peer_id != 0:
		var dist := global_position.distance_to(welder_gun.global_position)
		if dist > max_cable_length:
			# Pull welder gun or constrain position
			var pull_dir := (global_position - welder_gun.global_position).normalized()
			welder_gun.global_position = global_position - pull_dir * max_cable_length

	_update_hose_mesh()


func _setup_hose_mesh() -> void:
	if has_node("DynamicHoseMesh"):
		_dynamic_hose_mesh = get_node("DynamicHoseMesh") as MeshInstance3D
		return

	_dynamic_hose_mesh = MeshInstance3D.new()
	_dynamic_hose_mesh.name = "DynamicHoseMesh"
	add_child(_dynamic_hose_mesh)


func _update_hose_mesh() -> void:
	if _dynamic_hose_mesh == null or not is_instance_valid(welder_gun):
		return

	var start_pos := Vector3(0, 0.8, 0) # Top of cart tank
	var end_pos := to_local(welder_gun.global_position)

	var st := ImmediateMesh.new()
	st.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)

	var segments := 12
	var radius := 0.035
	var sides := 6

	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var p := start_pos.lerp(end_pos, t)
		p.y -= sin(t * PI) * 0.75 # Sag

		var next_t := minf(1.0, float(i + 1) / float(segments))
		var p_next := start_pos.lerp(end_pos, next_t)
		p_next.y -= sin(next_t * PI) * 0.75
		var tangent := (p_next - p).normalized()
		if tangent.is_zero_approx():
			tangent = Vector3.UP

		var up := Vector3.UP
		var right := tangent.cross(up).normalized()
		if right.is_zero_approx():
			right = Vector3.RIGHT
		up = right.cross(tangent).normalized()

		for s in range(sides + 1):
			var angle := float(s) / float(sides) * TAU
			var offset := (right * cos(angle) + up * sin(angle)) * radius
			var vert := p + offset
			var uv := Vector2(float(s) / float(sides), t * 3.0)
			st.surface_set_uv(uv)
			st.surface_add_vertex(vert)
			st.surface_set_uv(uv)
			st.surface_add_vertex(vert * 0.5)

	st.surface_end()
	_dynamic_hose_mesh.mesh = st

	var mat := _dynamic_hose_mesh.material_override as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		_dynamic_hose_mesh.material_override = mat
	mat.albedo_color = Color(0.2, 0.8, 0.95, 1.0)
	mat.roughness = 0.4
