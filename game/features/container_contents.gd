class_name ContainerContents
extends Node
## What lies in a container: seated in its slots, still and cheap. A seated item is frozen
## (kinematic) and carried along with the container, colliding with everything except the
## container and its doors. Loose items pressed against a container's walls kept it jittering
## and creeping: a 195 kg vending machine full of 0.1 kg cans is a 2000:1 mass ratio the
## physics solver can't settle. To anything else a seated item is a solid obstacle, and the
## player's rays see it as usual.
##
## Slots: each surface (the inside floor, each shelf or tray; ContentsFeature.levels) is a map
## of room in the container's voxels (ContainerSurface). Things take the space they need, so a
## shelf holds two boxes, one big one or a row of cans. How they are set out (`layout`):
## ROWS from the back (shelves, a fridge), LANES filled from the front (a vending machine's
## spirals), SCATTERED at random spots and angles (a chest, a crate).
##
## Putting things in: a loose thing that comes to rest on a surface of an upright container
## (within SNAP_TILT) glides into the nearest free spot that fits it, turned onto the face it
## lies on and square to the container (put-away things pack tidily, even where spawned loot
## lies scattered). One that fits nowhere (a full shelf) but lies still inside is held where
## it is (a resting item) instead, so nothing inside a container is ever left loose to jitter.
##
## Taking out: E on a seated item slides it out of the opening nearest the player (whatever is
## in its way comes out first: the front can of a lane), then lets it go, tossed towards them.
## Seated items come loose too when the player grabs one, when anything edits one (torch,
## blast), when voxels near one are cut away or break off with a piece (a hole next to it, a
## shelf cut loose), and when the container goes away. While the container is open (a door
## open or gone, or open shelves), it spills them when tipped more than SPILL_TILT from upright
## (so a container shut and turned over keeps them, and spills them when opened), and resting
## items when it turns more than REST_TILT from how it lay when they settled.
##
## Far from the player (beyond SLEEP_DISTANCE, while still) a container keeps what sits in its
## slots as records instead of bodies: preset, look (variant), slot. A yard and a factory hold
## dozens of containers; only the few near the player have bodies to build and simulate. Things
## are made again, where they were, when the player comes within WAKE_DISTANCE (a few per
## frame), and at once when anything could free them: the container is cut, breaks, or is
## tipped open. Containers spawned far away start as records and make no bodies at all. Only
## untouched things become records (cut or hot ones stay bodies, so no damage is lost), and
## only those in slots. `records_enabled` turns this off (tests that look inside containers).
##
## Added to a body by ContentsFeature.

enum Phase { SEATED, GLIDING, TAKING }

## Every container in the tree.
## Shapes of a seated item checked against other bodies while its container moves (see
## _release_pressing); seated items collide as one simple shape almost always.
const PRESS_CHECK_SHAPES := 4
const GROUP := &"containers"
## Seconds between looks for loose things to seat and open containers to empty.
const CHECK_INTERVAL := 0.2
## Seconds after the container was last cut before loose things are seated again: seating
## re-measures the shelves over everything the cuts changed (12 ms once, on a vending machine
## torn up by the wide nozzle), and nothing should settle into something being torched anyway.
const SEAT_AFTER_EDIT := 1.0
## A container counts as still below these speeds (m/s, rad/s); so does a thing that may be
## held where it rests.
const STILL_SPEED := 0.15
const STILL_SPIN := 0.3
## A loose thing slower than this (m/s) at two looks in a row may glide into a slot.
const SNAP_SPEED := 0.5
## Only upright containers (tipped less than this, rad) take things into their slots.
const SNAP_TILT := deg_to_rad(30.0)
## An open container tipped more than this from upright spills what is in its slots.
const SPILL_TILT := deg_to_rad(35.0)
## An open container turned more than this from how it lay when a resting item settled lets
## the item go.
const REST_TILT := deg_to_rad(25.0)
## Seconds a thing takes to glide into its slot.
const SNAP_TIME := 0.15
## Speed (m/s) a thing slides out at when taken, and the speeds it is let go at: on out of the
## opening, and towards the player and up.
const TAKE_SPEED := 1.4
const TAKE_OUT_SPEED := 0.6
const TAKE_TOSS_SPEED := 0.8
## How far (m) past the container's bounds a thing slides before it is let go.
const TAKE_CLEARANCE := 0.03
## How far (m) above and below an item's bottom the check for what holds it up looks.
const SUPPORT_PROBE := 0.03
## Voxels removed within this distance (m) of an item let it go.
const RELEASE_REACH := 0.06
## How far (m) a thing may stick out of the container's bounds (other than over the top) and
## still rest inside.
const INSIDE_TOLERANCE := 0.02
## Seconds a released item stays loose at least: it starts out as still as the container, and
## must get the chance to fall (out of a tipped container, through a hole).
const RELEASE_GRACE := 1.0
## Tries at a random spot per item (SCATTERED) before giving up.
const ATTEMPTS_PER_ITEM := 40
## A container makes its records into bodies when the player comes nearer than this (m, to
## its centre), and turns untouched seated things into records beyond SLEEP_DISTANCE. More than
## the scanner's reach (8 m), which looks for parts inside containers.
const WAKE_DISTANCE := 10.0
const SLEEP_DISTANCE := 14.0
## Records made into bodies per physics frame while the player walks up.
const WAKE_PER_FRAME := 6

## Whether far containers keep their contents as records.
static var records_enabled := true

## Which container holds each seated item, by the item's instance id.
static var _holders: Dictionary[int, ContainerContents] = {}

## Whether the container closes around its contents when its doors are shut (a locker, a safe).
## False for open shelves: they count as open whatever their doors do.
var enclosed := true
var layout := ContentsFeature.Layout.SCATTERED
## Heights (voxels) of the surfaces; empty: the inside floor.
var levels := PackedInt32Array()
## LANES: the centre column (x, voxels) of each lane.
var lanes := PackedInt32Array()
## Directions things come out along (the container's axes): the front of a fridge, the top of
## a chest. ROWS pack away from the first, LANES towards it.
var openings: Array[Vector3i] = [Vector3i(0, 0, 1)]

var body: VoxelBody
var _items: Dictionary[int, Item] = {}
var _records: Array[Record] = []
## False while far from the player: no looks for loose things, untouched things kept as records.
var _awake := true
var _awake_known := false
## Making records into bodies a few per frame.
var _waking := false
## When items let go (Time.get_ticks_msec()), by instance id, for RELEASE_GRACE.
var _released_at: Dictionary[int, int] = {}
## Loose things that were slow at the last look, by instance id.
var _slow: Dictionary[int, bool] = {}
var _surfaces: Array[ContainerSurface] = []
## Cells changed since the surfaces were worked out (lo, hi; lo > hi: none).
var _changed_lo := Vector3i.MAX
var _changed_hi := Vector3i.MIN
var _timer := 0.0
var _last_edit := -INF
var _door_lost := false
var _animating := 0
var _last_transform := Transform3D.IDENTITY
var _box := BoxShape3D.new()


## Lets `item` go if it is seated in a container. Safe to call with anything (or null).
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


## The container holding `item`, or null.
static func holder_of(item: Node) -> ContainerContents:
	return null if item == null else _holders.get(item.get_instance_id())


func _ready() -> void:
	body = get_parent() as VoxelBody
	add_to_group(GROUP)
	body.voxels_removed.connect(_on_voxels_removed)
	body.piece_detached.connect(_on_piece_detached)
	body.shape_changed.connect(_on_shape_changed)
	body.tree_exiting.connect(release_all)
	_last_transform = body.global_transform
	# Doors are added by features too, maybe after this one: connect to them once all are in.
	_doors.call_deferred()
	# Spread the containers' looks over the interval.
	_timer = randf() * CHECK_INTERVAL


## Seated items.
func get_items() -> Array[VoxelBody]:
	var out: Array[VoxelBody] = []
	for item: Item in _items.values():
		out.append(item.body)
	return out


## How many things it holds: bodies and records.
func get_item_count() -> int:
	return _items.size() + _records.size()


## How many things it keeps as records (far from the player).
func get_record_count() -> int:
	return _records.size()


func is_awake() -> bool:
	return _awake


## Makes every record into a body now.
func wake_all() -> void:
	_awake = true
	_awake_known = true
	_wake_some(_records.size())


## Whether `item` sits in a slot (rather than resting where it fell, or not held at all).
func is_in_slot(item: VoxelBody) -> bool:
	var state: Item = _items.get(item.get_instance_id()) if item != null else null
	return state != null and state.surface >= 0


## The surfaces' room maps, brought up to date over where the container's voxels changed.
func get_surfaces() -> Array[ContainerSurface]:
	if _surfaces.is_empty():
		var heights := levels if not levels.is_empty() else PackedInt32Array([_floor_height(body.grid)])
		_surfaces = ContainerSurface.of(body, heights)
		_changed_lo = Vector3i.MAX
		_changed_hi = Vector3i.MIN
	elif _changed_lo.x <= _changed_hi.x:
		for i in _surfaces.size():
			_surfaces[i] = _surfaces[i].patched(body.grid, _changed_lo, _changed_hi)
		_changed_lo = Vector3i.MAX
		_changed_hi = Vector3i.MIN
	return _surfaces


## Whether the doors are shut around the contents.
func is_closed() -> bool:
	if not enclosed or _door_lost:
		return false
	for hinge: HingedDoor in _doors():
		if hinge.is_open() or not hinge.is_attached():
			return false
	return true


## The angle (rad) the container is tipped from upright.
func get_tilt() -> float:
	return body.global_basis.y.normalized().angle_to(Vector3.UP)


## Sets a new thing in wherever there is room, taking other things out (for good) until there
## is. For what must be in there: a hidden ticket. False if it doesn't fit an empty container.
func spawn_item_for_sure(preset: VoxelBodyPreset) -> bool:
	while true:
		var order := _range(get_surfaces().size())
		_shuffle(order)
		for index in order:
			if spawn_item(preset, index):
				return true
		if not _discard_one():
			break
	return false


func _discard_one() -> bool:
	for i in _records.size():
		if not TicketFeature.is_ticket(_records[i].preset):
			_records.remove_at(i)
			return true
	for state: Item in _items.values():
		if is_instance_valid(state.body) and not state.body.is_queued_for_deletion() \
				and not TicketFeature.is_ticket(state.body.preset):
			var thing := state.body
			release_item(thing)
			thing.queue_free()
			return true
	return false


## Sets a new thing of `preset` into a free slot of surface `index`, as the layout sets things
## out: a seated body, or a record while the container is far from the player. False when it
## fits nowhere.
func spawn_item(preset: VoxelBodyPreset, index: int) -> bool:
	_update_awake()
	var surface := get_surfaces()[index]
	var variant := randi() % preset.get_variant_count()
	var extent := preset.get_variant_extent(variant)
	var turn := Basis.IDENTITY
	match layout:
		ContentsFeature.Layout.SCATTERED:
			turn = Basis(Vector3.UP, randf() * TAU)
		_:
			# Face the way out (models face +Z).
			var front := _front()
			if front.z < 0:
				turn = Basis(Vector3.UP, PI)
			elif front.x != 0:
				turn = Basis(Vector3.UP, PI * 0.5 * front.x)
	var spot := Vector2i(-1, -1)
	var size := _footprint(extent, turn)
	var taken := _taken()
	match layout:
		ContentsFeature.Layout.ROWS:
			var xs := _range(surface.width - size.x + 1)
			_shuffle(xs)
			spot = surface.find_packed(size, taken, xs, _front().z >= 0)
		ContentsFeature.Layout.LANES:
			var xs := _lane_columns(size.x)
			_shuffle(xs)
			spot = surface.find_packed(size, taken, xs, _front().z < 0)
		ContentsFeature.Layout.SCATTERED:
			spot = surface.find_random(size, taken, ATTEMPTS_PER_ITEM)
			if spot.x < 0:
				turn = Basis.IDENTITY
				size = _footprint(extent, turn)
				spot = surface.find_random(size, taken, ATTEMPTS_PER_ITEM)
	if spot.x < 0:
		return false
	var record := Record.new()
	record.preset = preset
	record.variant = variant
	record.surface = index
	record.offset = _slot_transform(extent, turn, surface, spot, size)
	record.box = record.offset * AABB(Vector3.ZERO, extent)
	if _awake:
		return _make(record) != null
	_records.append(record)
	return true


## Starts taking `item` out: it slides out of the opening nearest `by` (the player; or the
## first opening), first whatever is in its way. Returns the item that comes out, or null.
func take(item: VoxelBody, by: Node3D = null) -> VoxelBody:
	var state: Item = _items.get(item.get_instance_id()) if item != null else null
	if state == null or state.phase == Phase.TAKING:
		return null
	var way := _opening_towards(state, by)
	var seen: Dictionary[Item, bool] = {state: true}
	while true:
		var blocker := _front_blocker(state, way)
		if blocker == null or seen.has(blocker):
			break
		seen[blocker] = true
		state = blocker
	if state.phase == Phase.TAKING:
		return null
	_finish_glide(state)
	state.phase = Phase.TAKING
	state.way = way
	state.from = state.offset
	state.distance = _clear_distance(state.box, way)
	state.time = 0.0
	state.taker = by
	_animating += 1
	_drop_handle(state)
	var player := by as Player
	if player != null:
		player.grab.pass_through(state.body)
	return state.body


## Lets `item` go: it is an ordinary loose body again, moving as the container moves.
func release(item: VoxelBody) -> void:
	var id := item.get_instance_id()
	var state: Item = _items.get(id)
	if state == null:
		return
	_forget(id)
	_released_at[id] = Time.get_ticks_msec()
	# The item collides with the container again: the container's exact inside, not its simple
	# shape (the item is in it). It goes simple again only once nothing loose is inside.
	if body.is_inside_tree() and not body.is_queued_for_deletion():
		body.request_detailed_collision()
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


func _physics_process(delta: float) -> void:
	_timer -= delta
	if body.sleeping and _timer > 0.0 and _animating == 0 and not _waking:
		return
	var moved := body.global_transform != _last_transform
	if moved:
		_last_transform = body.global_transform
	var pt := VoxelProfile.begin()
	if moved or _animating > 0:
		_move_items(delta, moved)
	VoxelProfile.end(&"contents.move", pt)
	pt = VoxelProfile.begin()
	if moved and not _items.is_empty() and not body.freeze:
		_release_pressing()
	VoxelProfile.end(&"contents.pressing", pt)
	if _waking:
		_wake_some(WAKE_PER_FRAME)
	if _timer > 0.0:
		return
	_timer = CHECK_INTERVAL
	var still := body.freeze or (body.linear_velocity.length() < STILL_SPEED and body.angular_velocity.length() < STILL_SPIN)
	if not is_closed():
		# Open, its inside matters: things go in and out (a simple shape would fill it in).
		body.request_detailed_collision(CHECK_INTERVAL * 2.5)
	_update_awake()
	if not _awake and still:
		_sleep()
	if not is_closed() and not _records.is_empty() and get_tilt() > SPILL_TILT:
		wake_all()
	pt = VoxelProfile.begin()
	if not _items.is_empty():
		_ignore_doors()
		if not is_closed():
			_spill()
	VoxelProfile.end(&"contents.spill", pt)
	pt = VoxelProfile.begin()
	var being_cut := Time.get_ticks_msec() / 1000.0 - _last_edit < SEAT_AFTER_EDIT
	if _awake and still and not being_cut:
		_seat_loose()
	else:
		_slow.clear()
	VoxelProfile.end(&"contents.seat", pt)


## Wakes when the player comes near, sleeps when they are far (see WAKE_DISTANCE).
func _update_awake() -> void:
	if not records_enabled:
		if not _awake or not _records.is_empty():
			wake_all()
		return
	var player := get_tree().get_first_node_in_group(Player.GROUP) as Node3D
	if player == null:
		return
	var distance := player.global_position.distance_to(body.global_transform * (body.get_extent() * 0.5))
	if not _awake_known:
		_awake_known = true
		_awake = distance < WAKE_DISTANCE
	elif _awake and distance > SLEEP_DISTANCE:
		_awake = false
	elif not _awake and distance < WAKE_DISTANCE:
		_awake = true
		_waking = not _records.is_empty()


## Untouched things seated in slots become records.
func _sleep() -> void:
	for state: Item in _items.values():
		var item := state.body
		if state.phase != Phase.SEATED:
			continue
		var record := _record_of(state)
		if record == null:
			continue
		_records.append(record)
		_forget(item.get_instance_id())
		for other in state.ignored:
			if is_instance_valid(other):
				other.remove_collision_exception_with(item)
		item.queue_free()


## A record of a thing in a slot, or null if it must stay a body (cut, hot, resting outside the
## slots). A thing still gliding counts as in the slot it glides to.
func _record_of(state: Item) -> Record:
	var item := state.body
	if state.phase == Phase.TAKING or state.surface < 0 or item.template == null \
			or item.solid_count != item.template.solid_count or (item.heat != null and item.heat.is_hot()):
		return null
	var variant := item.preset.variant_of(item)
	if variant < 0:
		return null
	var record := Record.new()
	record.preset = item.preset
	record.variant = variant
	record.surface = state.surface
	record.offset = state.to if state.phase == Phase.GLIDING else state.offset
	record.box = state.box
	return record


## What ContentsFeature saves. Untouched things go in as records, here as when the player is
## far away; the rest are bodies in the save like any other, and named here so they are held
## again.
func save_state(context: SaveContext) -> Dictionary:
	var things := []
	for record in _records:
		_save_record(record, things)
	var held := []
	for state: Item in _items.values():
		if not is_instance_valid(state.body) or state.phase == Phase.TAKING:
			continue
		var record := _record_of(state)
		if record != null and _save_record(record, things):
			context.leave_out(state.body)
		else:
			held.append([context.id_of(state.body), state.surface])
	return {"things": things, "held": held, "door_lost": _door_lost}


func _save_record(record: Record, things: Array) -> bool:
	var key := SaveContext.preset_key(record.preset)
	if key.is_empty():
		return false
	things.append([key, record.variant, record.surface, SaveContext.pack_transform(record.offset)])
	return true


## Fills a new holder with what save_state() gave. The held bodies are taken hold of once every
## body (doors too) is back.
func load_state(state: Dictionary, context: SaveContext) -> void:
	_door_lost = state.get("door_lost", false)
	# Asleep until the next look, which makes the records into bodies if the player is near.
	_awake = false
	_awake_known = true
	for thing: Array in state.get("things", []):
		var preset := SaveContext.load_preset(thing[0])
		if preset == null:
			continue
		var record := Record.new()
		record.preset = preset
		record.variant = int(thing[1]) % preset.get_variant_count()
		record.surface = thing[2]
		record.offset = SaveContext.unpack_transform(thing[3])
		record.box = record.offset * AABB(Vector3.ZERO, preset.get_variant_extent(record.variant))
		_records.append(record)
	context.run_after(func() -> void:
		for entry: Array in state.get("held", []):
			var held := _seat(context.body_of(entry[0]))
			if held != null:
				held.surface = entry[1])


## Makes up to `count` records into seated bodies.
func _wake_some(count: int) -> void:
	for i in mini(count, _records.size()):
		_make(_records.pop_back())
	_waking = not _records.is_empty() and _awake


## A seated body for `record`, where it was.
func _make(record: Record) -> VoxelBody:
	var item := record.preset.create_body(null, record.variant)
	record.preset.place(item, body.get_parent(), body.global_transform * record.offset, VoxelBodyPreset.Pivot.MIN_CORNER)
	item.linear_velocity = body.linear_velocity
	var state := _seat(item)
	if state == null:
		return item
	state.surface = record.surface
	return item


## Carries seated items along and runs glides and take-outs.
func _move_items(delta: float, moved: bool) -> void:
	var done: Array[Item] = []
	for state: Item in _items.values():
		match state.phase:
			Phase.SEATED:
				if not moved:
					continue
			Phase.GLIDING:
				state.time += delta
				var t := smoothstep(0.0, 1.0, minf(state.time / SNAP_TIME, 1.0))
				var rotation := state.from.basis.get_rotation_quaternion().slerp(state.to.basis.get_rotation_quaternion(), t)
				state.offset = Transform3D(Basis(rotation), state.from.origin.lerp(state.to.origin, t))
				if state.time >= SNAP_TIME:
					_finish_glide(state)
			Phase.TAKING:
				state.time += delta
				var travelled := minf(state.time * TAKE_SPEED, state.distance)
				state.offset = Transform3D(state.from.basis, state.from.origin + Vector3(state.way) * travelled)
				if travelled >= state.distance:
					done.append(state)
		state.body.global_transform = _last_transform * state.offset
	for state in done:
		_let_out(state)


func _finish_glide(state: Item) -> void:
	if state.phase != Phase.GLIDING:
		return
	state.offset = state.to
	state.phase = Phase.SEATED
	_animating -= 1


## A taken item has slid clear: let it go, on out and tossed towards whoever took it.
func _let_out(state: Item) -> void:
	var item := state.body
	var taker := state.taker
	var out := body.global_basis * Vector3(state.way)
	release(item)
	var toward := Vector3.ZERO
	if is_instance_valid(taker):
		toward = (taker.global_position - item.global_transform * item.center_of_mass) * Vector3(1.0, 0.0, 1.0)
		toward = toward.normalized() if toward.length_squared() > 0.0001 else Vector3.ZERO
	item.linear_velocity += out.normalized() * TAKE_OUT_SPEED + (toward + Vector3.UP) * TAKE_TOSS_SPEED


## While open: what is in the slots spills when the container is tipped over; resting items go
## when it has turned away from how it lay when they settled.
func _spill() -> void:
	var tipped := get_tilt() > SPILL_TILT
	var up := body.global_basis.y.normalized()
	for state: Item in _items.values():
		if state.phase == Phase.TAKING:
			continue
		if (state.surface >= 0 and tipped) or (state.surface < 0 and state.up.angle_to(up) > REST_TILT):
			release(state.body)


## Seats loose things inside: into a slot when one fits, otherwise where they lie once still.
func _seat_loose() -> void:
	var extent := body.get_extent()
	# A little above too: things on a top shelf stand out of the bounds.
	var reach := Vector3(INSIDE_TOLERANCE, 0.3, INSIDE_TOLERANCE)
	_box.size = extent + reach * 2.0
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _box
	params.transform = body.global_transform * Transform3D(Basis.IDENTITY, extent * 0.5)
	params.collision_mask = PhysicsLayers.WORLD
	# Not what it already holds: a hit per collision shape, and a full vending machine's cans
	# alone would use up the query's results.
	var exclude: Array[RID] = [body.get_rid()]
	for state: Item in _items.values():
		exclude.append(state.body.get_rid())
	params.exclude = exclude
	var now := Time.get_ticks_msec()
	for id: int in _released_at.keys():
		if now - _released_at[id] > RELEASE_GRACE * 1000.0:
			_released_at.erase(id)
	var upright := get_tilt() < SNAP_TILT
	# Inside, or piled up over the rim: anything resting in it, whatever sticks out at the top.
	var inside_box := AABB(Vector3.ZERO, extent + Vector3.UP * extent.y).grow(INSIDE_TOLERANCE)
	var slow: Dictionary[int, bool] = {}
	for hit in body.get_world_3d().direct_space_state.intersect_shape(params, 64):
		var item := hit.collider as VoxelBody
		if item == null or item.freeze or item.hand_driven or item.preset == body.preset or is_attached(item) \
				or _is_container(item) or _released_at.has(item.get_instance_id()) \
				or (item.heat != null and item.heat.is_hot()) or item.is_fracturing():
			continue
		var id := item.get_instance_id()
		if item.linear_velocity.length() > SNAP_SPEED:
			continue
		slow[id] = true
		if not _slow.has(id):
			continue
		var still := item.linear_velocity.length() < STILL_SPEED and item.angular_velocity.length() < STILL_SPIN
		if not _rests_on_us(item):
			continue
		if upright and _snap(item, still):
			continue
		if still and inside_box.encloses(_local_box(item, _relative(item))):
			_seat(item)
	_slow = slow


## Whether what holds `item` up is this container, something seated in it, or a loose thing (a
## pile): not another body, such as a shelf cut off the container that the item still lies on.
## Seating is kinematic: an item glided down "through" that shelf to the one below rammed it.
func _rests_on_us(item: VoxelBody) -> bool:
	var box := _local_box(item, _relative(item))
	var bottom := body.global_transform * (box.get_center() - Vector3(0.0, box.size.y * 0.5, 0.0))
	var up := body.global_basis.y.normalized()
	var query := PhysicsRayQueryParameters3D.create(bottom + up * SUPPORT_PROBE, bottom - up * SUPPORT_PROBE,
			PhysicsLayers.WORLD, [item.get_rid()])
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		# Over a gap (a perforation, a tray's lane): judged by the container's own surfaces.
		return true
	var support := hit.collider as VoxelBody
	if support == body or (support != null and _items.has(support.get_instance_id())):
		return true
	# A loose thing in a pile, but not a piece of the container itself (same preset).
	return support != null and support.preset != body.preset and not _is_container(support)


## Glides `item` into the free slot nearest where it lies, on the surface it rests on (or, when
## `still`, the one under the pile it rests on). False if none fits.
func _snap(item: VoxelBody, still: bool) -> bool:
	var relative := _relative(item)
	var box := _local_box(item, relative)
	var vs := body.voxel_size
	var centre := box.get_center() / vs
	var column := Vector2i(floori(centre.x), floori(centre.z))
	var bottom := box.position.y / vs
	var surfaces := get_surfaces()
	var index := -1
	for i in surfaces.size():
		var surface := surfaces[i]
		# On it or just above (bouncing), or on a pile on it, with nothing solid in between.
		var above := bottom - surface.level
		if above < -1.5 or (above > 1.5 and not still) or surface.room_at(column.x, column.y) < maxf(above, 1.0):
			continue
		if index < 0 or surface.level > surfaces[index].level:
			index = i
	if index < 0:
		return false
	var surface := surfaces[index]
	# Square to the container, the nearest quarter turn first: things put away pack tidily
	# (askew ones waste room), even where spawned loot lies scattered.
	var upright := _upright(relative.basis, true)
	var turns: Array[Basis] = [upright, Basis(Vector3.UP, PI * 0.5) * upright]
	var taken := _taken()
	for turn in turns:
		var size := _footprint(item.get_extent(), turn)
		var near := Vector2i(roundi(centre.x - size.x * 0.5), roundi(centre.z - size.z * 0.5))
		var spot := Vector2i(-1, -1)
		if layout == ContentsFeature.Layout.LANES:
			spot = _lane_spot(surface, size, taken, centre.x)
		else:
			spot = surface.find_nearest(size, taken, near)
		if spot.x < 0:
			continue
		var state := _seat(item)
		if state == null:
			return false
		state.surface = index
		state.from = relative
		state.to = _slot_transform(item.get_extent(), turn, surface, spot, size)
		state.offset = relative
		state.box = _local_box(item, state.to)
		state.reach_box = state.box.grow(RELEASE_REACH)
		state.phase = Phase.GLIDING
		state.time = 0.0
		_animating += 1
		return true
	return false


## The front-most free spot of the lane nearest `x` (voxels) that has one.
func _lane_spot(surface: ContainerSurface, size: Vector3i, taken: Array[AABB], x: float) -> Vector2i:
	var xs := _lane_columns(size.x)
	var order := Array(xs)
	order.sort_custom(func(a: int, b: int) -> bool: return absf(a + size.x * 0.5 - x) < absf(b + size.x * 0.5 - x))
	for x0: int in order:
		var spot := surface.find_packed(size, taken, PackedInt32Array([x0]), _front().z < 0)
		if spot.x >= 0:
			return spot
	return Vector2i(-1, -1)


## Freezes `item` where it is and carries it along. Null if it can't be (already seated, held,
## frozen).
func _seat(item: VoxelBody) -> Item:
	if item == null or item == body or is_attached(item) or item.freeze or item.hand_driven \
			or _is_container(item) or not item.is_inside_tree():
		return null
	var state := Item.new()
	state.body = item
	state.offset = _relative(item)
	state.up = body.global_basis.y.normalized()
	state.freeze_mode = item.freeze_mode
	state.box = _local_box(item, state.offset)
	state.reach_box = state.box.grow(RELEASE_REACH)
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
	# Leaving the tree (pocketed, melted): drop the exceptions both ways first, or the container
	# keeps a dead body in its exception list.
	state.on_exit = func() -> void:
		for other in state.ignored:
			if is_instance_valid(other):
				item.remove_collision_exception_with(other)
				other.remove_collision_exception_with(item)
		_forget(id)
	item.editing.connect(state.on_editing)
	item.tree_exiting.connect(state.on_exit)
	# Pocketed things (cash) have their own prompt.
	if item.get_node_or_null("Collectible") == null:
		state.handle = TakeOutHandle.new()
		state.handle.holder = self
		item.add_child(state.handle)
		state.handle.position = item.get_extent() * 0.5
	_items[id] = state
	_holders[id] = self
	return state


func _forget(id: int) -> void:
	var state: Item = _items.get(id)
	if state == null:
		return
	if state.phase != Phase.SEATED:
		_animating -= 1
	_items.erase(id)
	_holders.erase(id)
	_drop_handle(state)
	if is_instance_valid(state.body):
		if state.body.editing.is_connected(state.on_editing):
			state.body.editing.disconnect(state.on_editing)
		if state.body.tree_exiting.is_connected(state.on_exit):
			state.body.tree_exiting.disconnect(state.on_exit)


func _drop_handle(state: Item) -> void:
	if is_instance_valid(state.handle):
		state.handle.queue_free()
	state.handle = null


## Boxes (voxels) the seated items take up, grown by the gap kept between neighbours.
func _taken() -> Array[AABB]:
	var out: Array[AABB] = []
	var vs := body.voxel_size
	var gap := Vector3(ContainerSurface.GAP, 0.0, ContainerSurface.GAP)
	var boxes: Array[AABB] = []
	for state: Item in _items.values():
		if state.phase != Phase.TAKING:
			boxes.append(state.box)
	for record in _records:
		boxes.append(record.box)
	for box in boxes:
		out.append(AABB(box.position / vs - gap, box.size / vs + gap * 2.0))
	return out


## The item nearest the way out among those in the way of `state` sliding along `way`.
func _front_blocker(state: Item, way: Vector3i) -> Item:
	var path := state.box.merge(AABB(state.box.position + Vector3(way) * _clear_distance(state.box, way), state.box.size))
	# Neighbours a gap apart, or just touching, are not in the way.
	path = path.grow(-0.002)
	var best: Item = null
	var best_ahead := -INF
	for other: Item in _items.values():
		if other == state or other.phase == Phase.TAKING or not other.box.intersects(path):
			continue
		var ahead := other.box.get_center().dot(Vector3(way))
		if ahead > best_ahead:
			best = other
			best_ahead = ahead
	return best


## How far a box (container space) must slide along `way` to be clear of the container.
func _clear_distance(box: AABB, way: Vector3i) -> float:
	var extent := body.get_extent()
	var distance := 0.0
	for axis in 3:
		if way[axis] > 0:
			distance = extent[axis] + TAKE_CLEARANCE - box.position[axis]
		elif way[axis] < 0:
			distance = box.end[axis] + TAKE_CLEARANCE
	return maxf(distance, 0.0)


## The opening facing `by` most (container space), or the first.
func _opening_towards(state: Item, by: Node3D) -> Vector3i:
	if by == null or openings.size() < 2:
		return _front()
	var to := body.global_transform.affine_inverse() * by.global_position - state.box.get_center()
	var best := openings[0]
	for way in openings:
		if Vector3(way).dot(to) > Vector3(best).dot(to):
			best = way
	return best


func _front() -> Vector3i:
	return openings[0] if not openings.is_empty() else Vector3i(0, 0, 1)


## Corner columns (x, voxels) that centre a footprint `width` wide on each lane.
func _lane_columns(width: int) -> PackedInt32Array:
	var xs := PackedInt32Array()
	@warning_ignore("integer_division")
	var half := (width - 1) / 2
	for centre in lanes:
		xs.append(centre - half)
	return xs


## A thing's transform relative to the container when it sits in the footprint of `size`
## with its corner at `spot` on `surface`, turned by `turn`: centred on the footprint, its
## bottom on the surface.
func _slot_transform(extent: Vector3, turn: Basis, surface: ContainerSurface, spot: Vector2i, size: Vector3i) -> Transform3D:
	var vs := body.voxel_size
	var turned := Transform3D(turn, Vector3.ZERO) * AABB(Vector3.ZERO, extent)
	var corner := Vector3(spot.x, surface.level, spot.y) * vs
	var centring := (Vector3(size.x, 0.0, size.z) * vs - Vector3(turned.size.x, 0.0, turned.size.z)) * 0.5
	return Transform3D(turn, corner + centring - turned.position)


## Footprint (container voxels: x, height, z) of a thing of `extent` (m) turned by `turn`.
func _footprint(extent: Vector3, turn: Basis) -> Vector3i:
	var turned := Transform3D(turn, Vector3.ZERO) * AABB(Vector3.ZERO, extent)
	return Vector3i((turned.size / body.voxel_size - Vector3.ONE * 0.01).ceil()).maxi(1)


func _relative(item: Node3D) -> Transform3D:
	return body.global_transform.affine_inverse() * item.global_transform


## Voxels cut away near an item let it go (it may fall out of the hole).
func _on_voxels_removed(cells: PackedInt32Array) -> void:
	var pt := VoxelProfile.begin()
	_release_near_removed(cells)
	VoxelProfile.end(&"contents.removed", pt)


func _release_near_removed(cells: PackedInt32Array) -> void:
	if not _records.is_empty():
		wake_all()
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
		if not state.reach_box.intersects(removed):
			continue
		for idx in cells:
			if state.reach_box.has_point((Vector3(grid.position_of(idx)) + Vector3.ONE * 0.5) * body.voxel_size):
				release(state.body)
				break


func _on_shape_changed(lo: Vector3i, hi: Vector3i) -> void:
	_last_edit = Time.get_ticks_msec() / 1000.0
	if not _surfaces.is_empty():
		_changed_lo = _changed_lo.min(lo)
		_changed_hi = _changed_hi.max(hi)


## A piece broke off: what stood on it or next to it goes with it.
func _on_piece_detached(piece: VoxelBody) -> void:
	if not _records.is_empty():
		wake_all()
	var box := _local_box(piece, _relative(piece))
	for state: Item in _items.values():
		if state.reach_box.intersects(box):
			release(state.body)


## Lets go of seated items touching a moving body that is not ours (not the container, a door,
## another seated item, or a loose thing inside). A seated item is kinematic and carried along: pressed into, say, the
## vending machine its chest rests on, it pushed it, which pushed the chest, which carried the
## item further in: chest and machine sped up to 15 m/s. Only while the container moves (only
## then are items carried into things), one shape query per item.
func _release_pressing() -> void:
	var exclude: Array[RID] = [body.get_rid()]
	for hinge: HingedDoor in _doors():
		if is_instance_valid(hinge.door):
			exclude.append(hinge.door.get_rid())
	for state: Item in _items.values():
		if is_instance_valid(state.body):
			exclude.append(state.body.get_rid())
	var space := body.get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	params.collision_mask = PhysicsLayers.WORLD
	params.exclude = exclude
	var pressing: Array[VoxelBody] = []
	var inside := AABB(Vector3.ZERO, body.get_extent())
	var to_local := body.global_transform.affine_inverse()
	for state: Item in _items.values():
		var item := state.body
		if state.phase != Phase.SEATED or not is_instance_valid(item):
			continue
		var owners := item.get_shape_owners()
		for i in mini(owners.size(), PRESS_CHECK_SHAPES):
			if item.shape_owner_get_shape_count(owners[i]) == 0:
				continue
			params.shape = item.shape_owner_get_shape(owners[i], 0)
			params.transform = item.global_transform * item.shape_owner_get_transform(owners[i])
			var touches := false
			for hit in space.intersect_shape(params, 4):
				var other := hit.collider as RigidBody3D
				if other == null or other.freeze:
					continue
				# Loose things inside are ours to seat (a radio dropped onto the others); not another
				# container, though (a chest fallen into a melted-out vending machine).
				var centre := other.global_transform * other.center_of_mass
				if inside.has_point(to_local * centre) and other is VoxelBody and not _is_container(other as VoxelBody):
					continue
				touches = true
				break
			if touches:
				pressing.append(item)
				break
	for item in pressing:
		release(item)


## Seated items and the container (or a door hanging on it) must not touch: a kinematic item
## pressing on its container shoves it with no end.
func _ignore(state: Item, other: PhysicsBody3D) -> void:
	if state.ignored.has(other):
		return
	state.ignored.append(other)
	state.body.add_collision_exception_with(other)
	other.add_collision_exception_with(state.body)


## Doors that became their own bodies since the items settled (opened).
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


## Whether node is a container (has ContainerContents).
static func is_container(node: Node) -> bool:
	return _is_container(node)


static func _is_container(node: Node) -> bool:
	return node.get_node_or_null("Contents") is ContainerContents


## The item's bounds in the container's local space, given its transform relative to it.
static func _local_box(item: VoxelBody, relative: Transform3D) -> AABB:
	return relative * AABB(Vector3.ZERO, item.get_extent())


## `basis` (relative to the container) turned the least way that puts the item on one of its
## faces, square on the surface; with `square`, also turned about up to the nearest quarter.
static func _upright(basis: Basis, square: bool) -> Basis:
	var b := basis.orthonormalized()
	var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var down_axis := Vector3.UP
	var best := -2.0
	for axis in axes:
		for side: float in [1.0, -1.0]:
			var lean := (b * (axis * side)).dot(Vector3.UP)
			if lean > best:
				best = lean
				down_axis = axis * side
	var up := (b * down_axis).normalized()
	if not up.is_equal_approx(Vector3.UP):
		b = Basis(Quaternion(up, Vector3.UP)) * b
	if square:
		var side_axis := Vector3.RIGHT if absf(down_axis.x) < 0.5 else Vector3.BACK
		var flat := b * side_axis
		var yaw := atan2(flat.x, flat.z)
		b = Basis(Vector3.UP, snappedf(yaw, PI * 0.5) - yaw) * b
		b = Basis(b.x.round(), b.y.round(), b.z.round())
	return b.orthonormalized()


## The first empty cell above the bottom in the centre column, skipping any gap under the
## bottom (a locker on feet).
static func _floor_height(grid: VoxelGrid) -> int:
	@warning_ignore("integer_division")
	var column := Vector3i(grid.size.x / 2, 0, grid.size.z / 2)
	while column.y < grid.size.y and grid.get_cell(column) == VoxelGrid.EMPTY:
		column.y += 1
	while column.y < grid.size.y and grid.get_cell(column) != VoxelGrid.EMPTY:
		column.y += 1
	return column.y


static func _range(count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in maxi(count, 0):
		out.append(i)
	return out


static func _shuffle(values: PackedInt32Array) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := randi_range(0, i)
		var swap := values[i]
		values[i] = values[j]
		values[j] = swap


## A thing kept as data while the container is far from the player.
class Record:
	var preset: VoxelBodyPreset
	var variant: int
	var surface: int
	## Relative to the container, and its bounds there.
	var offset: Transform3D
	var box: AABB


## What the container remembers about one seated item.
class Item:
	var body: VoxelBody
	var phase := Phase.SEATED
	## Index of the surface whose slot it sits in; -1: resting where it lies.
	var surface := -1
	## The item relative to the container.
	var offset: Transform3D
	## Its bounds in the container's local space, and those grown by RELEASE_REACH.
	var box: AABB
	var reach_box: AABB
	## The container's up when it settled (world).
	var up: Vector3
	## Its freeze mode before, restored when it lets go.
	var freeze_mode: RigidBody3D.FreezeMode
	## Bodies it doesn't collide with while seated (the container, its doors).
	var ignored: Array[PhysicsBody3D] = []
	var handle: TakeOutHandle
	## Glide into the slot, or slide out: from, to, how long so far, which way, how far.
	var from: Transform3D
	var to: Transform3D
	var time := 0.0
	var way := Vector3i.ZERO
	var distance := 0.0
	var taker: Node3D
	var on_editing: Callable
	var on_exit: Callable
