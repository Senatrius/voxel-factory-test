@tool
class_name VoxelModel
extends Node3D

enum CollisionMode {
	BOX,
	SPHERE,
	CYLINDER,
	TRIMESH,
}

@export var data: VoxelModelData:
	set(value):
		data = value
		_update_mesh()

@export_range(0.001, 10.0, 0.001, "or_greater") var voxel_size: float = 0.1:
	set(value):
		voxel_size = value
		_update_mesh()

@export var pivot_bottom_center: bool = true:
	set(value):
		pivot_bottom_center = value
		_update_mesh()

@export_group("Collision")
@export var fit_collision_shape: CollisionShape3D:
	set(value):
		fit_collision_shape = value
		_update_mesh()

@export var collision_mode: CollisionMode = CollisionMode.BOX:
	set(value):
		collision_mode = value
		_fit_collision()

@export var cylinder_axis: Vector3.Axis = Vector3.AXIS_Y:
	set(value):
		cylinder_axis = value
		_fit_collision()

var _mesh_instance: MeshInstance3D

func _ready() -> void:
	_mesh_instance = MeshInstance3D.new()
	add_child(_mesh_instance, false, Node.INTERNAL_MODE_FRONT)
	_update_mesh()

func _update_mesh() -> void:
	if _mesh_instance == null:
		return

	if data == null or data.static_mesh == null:
		_mesh_instance.mesh = null
		return

	_mesh_instance.mesh = data.static_mesh
	_mesh_instance.scale = Vector3.ONE * voxel_size
	_mesh_instance.position = get_local_aabb().position
	_fit_collision()

func get_local_aabb() -> AABB:
	if data == null:
		return AABB()

	var model_size := Vector3(data.size) * voxel_size
	var corner := Vector3.ZERO

	if pivot_bottom_center:
		corner = Vector3(-model_size.x * 0.5, 0.0, -model_size.z * 0.5)

	return AABB(corner, model_size)

func _fit_collision() -> void:
	if fit_collision_shape == null or data == null:
		return

	var aabb := get_local_aabb()
	fit_collision_shape.scale = Vector3.ONE
	fit_collision_shape.rotation = Vector3.ZERO

	match collision_mode:
		CollisionMode.BOX:
			var box := fit_collision_shape.shape as BoxShape3D
			if box == null:
				box = BoxShape3D.new()
				fit_collision_shape.shape = box
			if not box.size.is_equal_approx(aabb.size):
				box.size = aabb.size
			fit_collision_shape.position = aabb.get_center()

		CollisionMode.SPHERE:
			var sphere := fit_collision_shape.shape as SphereShape3D
			if sphere == null:
				sphere = SphereShape3D.new()
				fit_collision_shape.shape = sphere
			var radius := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)) * 0.5
			if not is_equal_approx(sphere.radius, radius):
				sphere.radius = radius
			fit_collision_shape.position = aabb.get_center()

		CollisionMode.CYLINDER:
			var cyl := fit_collision_shape.shape as CylinderShape3D
			if cyl == null:
				cyl = CylinderShape3D.new()
				fit_collision_shape.shape = cyl

			match cylinder_axis:
				Vector3.AXIS_Y:
					cyl.height = aabb.size.y
					cyl.radius = maxf(aabb.size.x, aabb.size.z) * 0.5
				Vector3.AXIS_X:
					cyl.height = aabb.size.x
					cyl.radius = maxf(aabb.size.y, aabb.size.z) * 0.5
					fit_collision_shape.rotation = Vector3(0.0, 0.0, PI * 0.5)
				Vector3.AXIS_Z:
					cyl.height = aabb.size.z
					cyl.radius = maxf(aabb.size.x, aabb.size.y) * 0.5
					fit_collision_shape.rotation = Vector3(PI * 0.5, 0.0, 0.0)

			fit_collision_shape.position = aabb.get_center()

		CollisionMode.TRIMESH:
			if data.static_mesh == null:
				return
			var body := fit_collision_shape.get_parent() as RigidBody3D
			if body != null and not body.freeze:
				push_warning("%s: trimesh collision only works on static or frozen bodies; this RigidBody3D will fall through things." % name)

			var raw_faces: PackedVector3Array = data.static_mesh.get_faces()
			var scaled_faces := PackedVector3Array()
			scaled_faces.resize(raw_faces.size())
			for i in raw_faces.size():
				scaled_faces[i] = raw_faces[i] * voxel_size

			var trimesh := ConcavePolygonShape3D.new()
			trimesh.set_faces(scaled_faces)
			fit_collision_shape.shape = trimesh
			fit_collision_shape.position = aabb.position
