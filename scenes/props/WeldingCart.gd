class_name WeldingCart
extends GrabbableProp

@export var max_cable_length: float = 6.5

@onready var welder_gun: ToolProp = get_node_or_null("WelderGun")
@onready var hose_mesh: MeshInstance3D = get_node_or_null("HoseMesh")
@onready var cart_body_mesh: MeshInstance3D = get_node_or_null("CartBodyMesh")

var _dynamic_hose_mesh: MeshInstance3D = null


func _ready() -> void:
	is_installable_part = false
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

	var segments := 12
	var radius := 0.035
	var sides := 8
	var rings: Array = []

	for i in range(segments + 1):
		var t := float(i) / float(segments)
		var p := start_pos.lerp(end_pos, t)
		p.y -= sin(t * PI) * 0.75 # Sag

		var p_prev := start_pos.lerp(end_pos, maxf(0.0, float(i - 1) / float(segments)))
		p_prev.y -= sin(maxf(0.0, float(i - 1) / float(segments)) * PI) * 0.75
		var p_next := start_pos.lerp(end_pos, minf(1.0, float(i + 1) / float(segments)))
		p_next.y -= sin(minf(1.0, float(i + 1) / float(segments)) * PI) * 0.75
		var tangent := (p_next - p_prev).normalized()
		if tangent.is_zero_approx():
			tangent = Vector3.UP

		var up_ref := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var right := tangent.cross(up_ref).normalized()
		var up := right.cross(tangent).normalized()

		var ring: Array[Vector3] = []
		var norms: Array[Vector3] = []
		for s in range(sides):
			var angle := float(s) / float(sides) * TAU
			var n := (right * cos(angle) + up * sin(angle)).normalized()
			ring.append(p + n * radius)
			norms.append(n)
		rings.append({"pts": ring, "norms": norms, "t": t})

	var st := ImmediateMesh.new()
	st.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segments):
		var r0: Dictionary = rings[i]
		var r1: Dictionary = rings[i + 1]
		var pts0: Array[Vector3] = r0["pts"]
		var pts1: Array[Vector3] = r1["pts"]
		var n0: Array[Vector3] = r0["norms"]
		var n1: Array[Vector3] = r1["norms"]
		var t0: float = r0["t"] * 3.0
		var t1: float = r1["t"] * 3.0
		for s in range(sides):
			var sn := (s + 1) % sides
			var u0 := float(s) / float(sides)
			var u1 := float(s + 1) / float(sides)

			st.surface_set_normal(n0[s])
			st.surface_set_uv(Vector2(u0, t0))
			st.surface_add_vertex(pts0[s])
			st.surface_set_normal(n1[s])
			st.surface_set_uv(Vector2(u0, t1))
			st.surface_add_vertex(pts1[s])
			st.surface_set_normal(n1[sn])
			st.surface_set_uv(Vector2(u1, t1))
			st.surface_add_vertex(pts1[sn])

			st.surface_set_normal(n0[s])
			st.surface_set_uv(Vector2(u0, t0))
			st.surface_add_vertex(pts0[s])
			st.surface_set_normal(n1[sn])
			st.surface_set_uv(Vector2(u1, t1))
			st.surface_add_vertex(pts1[sn])
			st.surface_set_normal(n0[sn])
			st.surface_set_uv(Vector2(u1, t0))
			st.surface_add_vertex(pts0[sn])
	st.surface_end()
	_dynamic_hose_mesh.mesh = st

	var mat := _dynamic_hose_mesh.material_override as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_dynamic_hose_mesh.material_override = mat
	mat.albedo_color = Color(0.2, 0.8, 0.95, 1.0)
	mat.roughness = 0.4
