class_name ContainerContents
extends Node
## Keeps what lies inside a container still and cheap. An item at rest inside the container is
## attached: frozen (kinematic) and carried along with the container, colliding with everything
## except the container and its doors. Loose items pressed against a container's walls kept it
## jittering and creeping: a 195 kg vending machine full of 0.1 kg cans is a 2000:1 mass ratio
## the physics solver can't settle. To anything else an attached item is a solid obstacle (a
## can dropped on it rests on it), and the player's rays see it as usual.
##
## Items stay attached while the container is closed, however it moves. They come loose when
## the player grabs one, when anything edits one (torch, blast), when voxels near one are cut
## away (a hole next to it), when the container breaks apart or goes away, and, while the
## container is open (a door open, a door gone, or open shelves), when it has tilted well away
## from how it lay when they attached, so they can fall out. Loose things that come to rest
## inside attach again, whatever they are: what the container spawned with or what the player
## put in.
##
## Added to a body by ContentsFeature.

## Every container in the tree.
const GROUP := &"containers"
## Seconds between looks for loose things to attach and open containers to empty.
const CHECK_INTERVAL := 0.25
## A container and an item count as still below these speeds (m/s, rad/s).
const STILL_SPEED := 0.15
const STILL_SPIN := 0.3
## An open container tilted more than this (rad) from how it lay when an item attached lets
## the item go.
const RELEASE_TILT := deg_to_rad(25.0)
## Voxels removed within this distance (m) of an item's bounds let it go.
const RELEASE_REACH := 0.06
## How far (m) an item may stick out of the container's bounds and still count as inside.
const INSIDE_TOLERANCE := 0.02
## Seconds a released item stays loose at least: it starts out as still as the container, and
## must get the chance to fall (out of a tilted container, through a hole).
const RELEASE_GRACE := 1.0

## Which container holds each attached item, by the item's instance id.
static var _holders: Dictionary[int, ContainerContents] = {}

## Whether the container closes around its contents when its doors are shut (a locker, a safe).
## False for open shelves: they count as open whatever their doors do.
var enclosed := true

var body: VoxelBody
var _items: Dictionary[int, Item] = {}
## When items let go (Time.get_ticks_msec()), by instance id, for RELEASE_GRACE.
var _released_at: Dictionary[int, int] = {}
var _timer := 0.0
var _door_lost := false
var _last_transform := Transform3D.IDENTITY
var _box := BoxShape3D.new()


## Lets `item` go if it is attached to a container. Safe to call with anything (or null).
static func release_item(item: Node) -> void:
	var item_body := item as VoxelBody
	if item_body == null:
		return
	var holder: ContainerContents = _holders.get(item_body.get_instance_id())
	if holder != null and is_instance_valid(holder):
		holder.release(item_body)


## Whether `item` rides along inside a container.
static func is_attached(item: Node) -> bool:
	return item != null and _holders.has(item.get_instance_id())


func _ready() -> void:
	body = get_parent() as VoxelBody
	add_to_group(GROUP)
	body.voxels_removed.connect(_on_voxels_removed)
	body.piece_detached.connect(func(_piece: VoxelBody) -> void: release_all())
	body.tree_exiting.connect(release_all)
	_last_transform = body.global_transform
	# Doors are added by features too, maybe after this one: connect to them once all are in.
	_doors.call_deferred()
	# Look at once, then spread the containers' checks over the interval.
	_timer = randf() * CHECK_INTERVAL


## Attached items.
func get_items() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for item: Item in _items.values():
		out.append(item.body)
	return out


## Whether the doors are shut around the contents.
func is_closed() -> bool:
	if not enclosed or _door_lost:
		return false
	for hinge: HingedDoor in _doors():
		if hinge.is_open() or not hinge.is_attached():
			return false
	return true


## Attaches `item` where it is now. False if it can't be (already attached, held, frozen).
func attach(item: VoxelBody) -> bool:
	if item == null or item == body or is_attached(item) or item.freeze or item.hand_driven \
			or item.is_in_group(GROUP) or not item.is_inside_tree():
		return false
	var state := Item.new()
	state.body = item
	state.offset = body.global_transform.affine_inverse() * item.global_transform
	state.up = body.global_basis.y
	state.freeze_mode = item.freeze_mode
	state.bounds = _local_bounds(item, state.offset).grow(RELEASE_REACH)
	item.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	item.freeze = true
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	_ignore(state, body)
	for hinge: HingedDoor in _doors():
		if is_instance_valid(hinge.door):
			_ignore(state, hinge.door)
	var id := item.get_instance_id()
	state.on_editing = func() -> void: release(item)
	state.on_exit = func() -> void: _forget(id)
	item.editing.connect(state.on_editing)
	item.tree_exiting.connect(state.on_exit)
	_items[id] = state
	_holders[id] = self
	return true


## Lets `item` go: it is an ordinary loose body again, moving as the container moves.
func release(item: VoxelBody) -> void:
	var id := item.get_instance_id()
	var state: Item = _items.get(id)
	if state == null:
		return
	_forget(id)
	_released_at[id] = Time.get_ticks_msec()
	for other in state.ignored:
		if is_instance_valid(other):
			item.remove_collision_exception_with(other)
			other.remove_collision_exception_with(item)
	item.freeze = false
	item.freeze_mode = state.freeze_mode
	var lever := item.global_transform * item.center_of_mass - body.global_transform * body.center_of_mass
	item.linear_velocity = body.linear_velocity + body.angular_velocity.cross(lever)
	item.angular_velocity = body.angular_velocity
	item.sleeping = false


func release_all() -> void:
	for state: Item in _items.values():
		if is_instance_valid(state.body):
			release(state.body)


func _forget(id: int) -> void:
	var state: Item = _items.get(id)
	if state == null:
		return
	_items.erase(id)
	_holders.erase(id)
	if is_instance_valid(state.body):
		if state.body.editing.is_connected(state.on_editing):
			state.body.editing.disconnect(state.on_editing)
		if state.body.tree_exiting.is_connected(state.on_exit):
			state.body.tree_exiting.disconnect(state.on_exit)


func _physics_process(delta: float) -> void:
	var moved := body.global_transform != _last_transform
	if moved:
		_last_transform = body.global_transform
		for state: Item in _items.values():
			state.body.global_transform = _last_transform * state.offset
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = CHECK_INTERVAL
	if not _items.is_empty():
		_ignore_doors()
		if not is_closed():
			_release_tilted()
	if body.freeze or (body.linear_velocity.length() < STILL_SPEED and body.angular_velocity.length() < STILL_SPIN):
		_attach_still()


## While open: items whose container tilted well away from how it lay when they attached.
func _release_tilted() -> void:
	var up := body.global_basis.y
	for state: Item in _items.values():
		if state.up.angle_to(up) > RELEASE_TILT:
			release(state.body)


## Attaches loose things that lie still inside.
func _attach_still() -> void:
	var extent := body.get_extent()
	_box.size = extent
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _box
	params.transform = body.global_transform * Transform3D(Basis.IDENTITY, extent * 0.5)
	params.collision_mask = PhysicsLayers.WORLD
	params.exclude = [body.get_rid()]
	var inside_box := AABB(Vector3.ZERO, extent).grow(INSIDE_TOLERANCE)
	var now := Time.get_ticks_msec()
	for id: int in _released_at.keys():
		if now - _released_at[id] > RELEASE_GRACE * 1000.0:
			_released_at.erase(id)
	for hit in body.get_world_3d().direct_space_state.intersect_shape(params, 64):
		var item := hit.collider as VoxelBody
		if item == null or item.freeze or item.hand_driven or item.preset == body.preset or is_attached(item) \
				or _released_at.has(item.get_instance_id()):
			continue
		if item.linear_velocity.length() > STILL_SPEED or item.angular_velocity.length() > STILL_SPIN:
			continue
		if not inside_box.encloses(_local_bounds(item, body.global_transform.affine_inverse() * item.global_transform)):
			continue
		attach(item)


## Voxels cut away near an item let it go (it may fall out of the hole).
func _on_voxels_removed(cells: PackedInt32Array) -> void:
	if _items.is_empty():
		return
	var grid := body.grid
	var lo := Vector3i.MAX
	var hi := Vector3i.MIN
	for idx in cells:
		var p := grid.position_of(idx)
		lo = lo.min(p)
		hi = hi.max(p)
	var removed := AABB(Vector3(lo) * body.voxel_size, Vector3(hi - lo + Vector3i.ONE) * body.voxel_size)
	for state: Item in _items.values():
		if not state.bounds.intersects(removed):
			continue
		for idx in cells:
			if state.bounds.has_point((Vector3(grid.position_of(idx)) + Vector3.ONE * 0.5) * body.voxel_size):
				release(state.body)
				break


## Attached items and the container (or a door hanging on it) must not touch: a kinematic item
## pressing on its container shoves it with no end.
func _ignore(state: Item, other: PhysicsBody3D) -> void:
	if state.ignored.has(other):
		return
	state.ignored.append(other)
	state.body.add_collision_exception_with(other)
	other.add_collision_exception_with(state.body)


## Doors that became their own bodies since the items attached (opened).
func _ignore_doors() -> void:
	for hinge: HingedDoor in _doors():
		if is_instance_valid(hinge.door):
			for state: Item in _items.values():
				_ignore(state, hinge.door)


func _doors() -> Array[HingedDoor]:
	var out: Array[HingedDoor] = []
	for node in body.get_children():
		var hinge := node as HingedDoor
		if hinge == null or hinge.is_queued_for_deletion():
			continue
		if not hinge.broken.is_connected(_on_door_broken):
			hinge.broken.connect(_on_door_broken)
			hinge.woke.connect(func(_door: VoxelBody) -> void: _ignore_doors())
		out.append(hinge)
	return out


func _on_door_broken() -> void:
	_door_lost = true


## The item's bounds in the container's local space, given its transform relative to it.
static func _local_bounds(item: VoxelBody, relative: Transform3D) -> AABB:
	return relative * AABB(Vector3.ZERO, item.get_extent())


## What the container remembers about one attached item.
class Item:
	var body: VoxelBody
	## The item relative to the container.
	var offset: Transform3D
	## The container's up when the item attached (world).
	var up: Vector3
	## Its freeze mode before, restored when it lets go.
	var freeze_mode: RigidBody3D.FreezeMode
	## Bodies it doesn't collide with while attached (the container, its doors).
	var ignored: Array[PhysicsBody3D] = []
	## Its bounds in the container's local space, grown by RELEASE_REACH.
	var bounds: AABB
	var on_editing: Callable
	var on_exit: Callable
