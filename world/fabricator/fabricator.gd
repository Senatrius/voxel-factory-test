class_name Fabricator
extends PowerDevice
## The fabricator: builds a Blueprint voxel by voxel on the build plate, one slag per voxel taken
## as each one goes down, so running out of slag pauses it and bringing more resumes it. Needs
## power (it is a PowerDevice on the machine's body).
##
## The player finds it wrecked: while its body has a Restoration with something missing it does
## nothing. When the last section is in, it cools, powers up (lights flicker on, the gantry runs
## round the plate) and is ready.
##
## The gantry is painted in the machine's model (the bridge, head and tool parts) and moves as
## VoxelMovingParts: the bridge along z on the side rails, the head along the bridge in x, the
## tool up and down below the head.
##
## Choosing a blueprint shows its ghost on the plate; building replaces the ghost with real
## voxels that arrive white-hot and cool to their colour, under a print head on a bridge over the
## plate. The finished item has no physics: it is drawn on the plate, with a body on the pickups
## layer (nothing collides with it) so the player can take it with E, which grants the
## blueprint's unlock.
##
## The scene's origin is the top centre of the build plate. The console (FabricatorTerminal)
## drives it through select(), start(), cancel(); take() is the item's E.

signal state_changed(state: State)
signal voxel_built(count: int)
signal finished(blueprint: Blueprint)
signal taken(blueprint: Blueprint, by: Node)
## Restored and powered up: it can be used from now on.
signal became_operational
## Restored and cooled down: the power comes on.
signal waking
## The lights go on while it powers up (they flicker).
signal lights_flickered

enum State { IDLE, PREVIEW, BUILDING, DONE }

const GROUP := &"fabricators"
## Everything a fabricator has put into the level (a drone), with the blueprint it came from in
## BLUEPRINT_META: how a save finds them.
const DEPLOYED_GROUP := &"deployed"
const BLUEPRINT_META := &"blueprint"
## Seconds the print head waits over the plate after the last voxel before parking.
const PARK_DELAY := 0.6
## After the last section: seconds of quiet while the metal cools (the gantry's glow goes with
## its voxels when it starts to move), then how the lights come on: seconds on, off, on...
const COOL_DOWN := 5.0
const LIGHTS_ON: Array[float] = [0.06, 0.3, 0.05, 0.12, 0.1, 0.5]

## Everything it could make. It offers those whose ticket was inserted (get_known_blueprints()).
@export var blueprints: Array[Blueprint] = []
## Build time per voxel: a small part is done quickly, a big one takes a while.
@export_range(0.001, 5.0, 0.001, "or_greater") var seconds_per_voxel := 0.2
## Seconds a new voxel takes to cool from white-hot to its colour.
@export_range(0.1, 10.0, 0.1) var cool_seconds := 1.5
## How fast the print head moves to the next voxel (m/s).
@export var head_speed := 1.5
## The moving parts of the machine's model.
@export var bridge_part: VoxelPart
@export var head_part: VoxelPart
@export var tool_part: VoxelPart
## Where the tool's tip is painted in the model, which is where it waits when not printing (local
## to the plate centre).
@export var tool_rest := Vector3(0.0, 0.74, 0.27)
## The corner of the plate the gantry visits when it powers up (local; mirrored for the others).
@export var plate_corner := Vector3(0.6, 0.06, 0.36)
## Underside of the head, where the rod to the tool comes out (local height).
@export var rod_top := 1.15

var state := State.IDLE

var _blueprint: Blueprint
var _built := 0
var _spent := 0
var _timer := 0.0
var _waiting := false
var _positions := PackedVector3Array()
var _park_timer := 0.0
var _deployed: Node3D
var _restoration: Restoration
var _operational := false
var _lights_out := false
## Tip of the tool now, and places it still has to visit (power-up).
var _tip := Vector3.ZERO
var _tour: Array[Vector3] = []
var _gantry_moving := false

@onready var _ghost: MultiMeshInstance3D = $Ghost
@onready var _voxels: MultiMeshInstance3D = $Voxels
@onready var _bridge: Node3D = $Bridge
@onready var _head: Node3D = $Bridge/Head
@onready var _tool: Node3D = $Bridge/Head/Tool
@onready var _rod: MeshInstance3D = $Bridge/Head/Rod
@onready var _spark: CPUParticles3D = $Bridge/Head/Tool/Sparks
@onready var _light: OmniLight3D = $Bridge/Head/Tool/Light
@onready var _pickup: StaticBody3D = $Pickup
@onready var _pickup_shape: CollisionShape3D = $Pickup/Shape


func _ready() -> void:
	super()
	add_to_group(GROUP)
	_pickup.collision_layer = PhysicsLayers.PICKUPS
	_pickup.collision_mask = 0
	_pickup_shape.disabled = true
	(_pickup.get_node("Take") as Interactable).interacted.connect(func(by: Node) -> void: take(by))
	_clear_visuals()
	_tip = tool_rest
	_pose_gantry()
	_restoration = Restoration.find_on(body) if body != null else null
	if _restoration == null or _restoration.is_restored():
		_assemble()
		_operational = true
	else:
		_rod.visible = false
		_restoration.restored.connect(_power_up)
	update_body_lights()
	Tickets.inserted.connect(_on_ticket_inserted)


## The blueprints the player can choose from.
func get_known_blueprints() -> Array[Blueprint]:
	return blueprints.filter(Tickets.is_known)


## Shows what the ticket was for, if the plate is free.
func _on_ticket_inserted(blueprint: Blueprint) -> void:
	if blueprints.has(blueprint):
		select(blueprint)


## Whether it is whole and running: false for a wreck, and until it has powered up.
func is_operational() -> bool:
	return _operational


## What is left to rebuild, or null if it never was a wreck.
func get_restoration() -> Restoration:
	return _restoration


## Whole and running at once, without slag or ceremony (tests, debugging).
func restore_now() -> void:
	if _operational:
		return
	if not _restoration.is_restored():
		_restoration.restored.disconnect(_power_up)
		_restoration.finish_now()
	_assemble()
	_operational = true
	update_body_lights()
	became_operational.emit()


## Whether it is laying down voxels right now.
func is_printing() -> bool:
	return state == State.BUILDING and powered and not _waiting and _built < _positions.size()


func is_gantry_moving() -> bool:
	return _gantry_moving


func is_lit() -> bool:
	return super() and not _lights_out and (_restoration == null or _restoration.is_restored())


## Takes the gantry out of the body, to be moved by this.
func _assemble() -> void:
	# The moving parts are measured from the body's corner.
	var corner := global_transform.affine_inverse() * body.global_transform if body != null else Transform3D.IDENTITY
	var homes: Array[Node3D] = [_bridge, _head, _tool]
	var painted: Array[VoxelPart] = [bridge_part, head_part, tool_part]
	for i in homes.size():
		var part := VoxelMovingPart.take(body, painted[i]) if body != null else null
		if part != null:
			homes[i].add_child(part)
			part.transform = corner * part.transform
	_rod.visible = true


## Quiet while it cools, the lights flicker on, then the gantry makes its round
## (_update_head), and it is ready.
func _power_up() -> void:
	_set_lights_out(true)
	var tween := create_tween()
	tween.tween_interval(COOL_DOWN)
	tween.tween_callback(_assemble)
	tween.tween_callback(waking.emit)
	for i in LIGHTS_ON.size():
		tween.tween_callback(_set_lights_out.bind(i % 2 == 1))
		tween.tween_interval(LIGHTS_ON[i])
	tween.tween_callback(_set_lights_out.bind(false))
	tween.tween_callback(_start_round)


func _set_lights_out(value: bool) -> void:
	_lights_out = value
	update_body_lights()
	if is_lit():
		lights_flickered.emit()


func _start_round() -> void:
	for side: Vector2 in [Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1)]:
		_tour.append(Vector3(plate_corner.x * side.x, plate_corner.y, plate_corner.z * side.y))
	_tour.append(tool_rest)


func _finish_power_up() -> void:
	_operational = true
	became_operational.emit()
	_show_first_blueprint()


## Something to make, on the plate right away.
func _show_first_blueprint() -> void:
	for blueprint in get_known_blueprints():
		if state == State.IDLE and blueprint != null and blueprint.is_available():
			select(blueprint)


## The blueprint chosen (shown as a ghost, being built, or done), or null.
func get_blueprint() -> Blueprint:
	return _blueprint


## Voxels built of the current blueprint.
func get_built_count() -> int:
	return _built


## 0..1 of the current build.
func get_progress() -> float:
	if _blueprint == null or _blueprint.get_slag_cost() == 0:
		return 0.0
	return float(_built) / _blueprint.get_slag_cost()


## Seconds left at the current rate (not counting pauses).
func get_time_left() -> float:
	if _blueprint == null:
		return 0.0
	return maxf(0.0, (_blueprint.get_slag_cost() - _built) * seconds_per_voxel - _timer)


## True while building is paused because there is no slag for the next voxel.
func is_waiting_for_slag() -> bool:
	return state == State.BUILDING and _waiting


## Slag spent on the build so far (refunded by cancel()).
func get_spent() -> int:
	return _spent


## One line for the console.
func get_status() -> String:
	if not _operational:
		return _restoration.get_status() if not _restoration.is_restored() else "Starting up..."
	match state:
		State.IDLE:
			return "Choose a blueprint."
		State.PREVIEW:
			var reason := _blueprint.get_unavailable_reason()
			if reason == "owned":
				return "Already made."
			if reason.begins_with("needs"):
				return "It %s first." % reason
			if reason != "":
				return "Limit reached: %s." % reason
			return "Ready to build." if powered else "No power."
		State.BUILDING:
			if not powered:
				return "No power: paused."
			if _waiting:
				return "Waiting for slag: bring more to continue."
			return "Building %d%%" % floori(get_progress() * 100.0)
		State.DONE:
			return "Done: take it from the plate."
	return ""


## Shows `blueprint` as a ghost on the plate (null clears). Only while not building or done.
func select(blueprint: Blueprint) -> bool:
	if not _operational or state == State.BUILDING or state == State.DONE:
		return false
	if blueprint == _blueprint:
		return true
	if blueprint != null and not Tickets.is_known(blueprint):
		return false
	_blueprint = blueprint
	_clear_visuals()
	if blueprint == null:
		_set_state(State.IDLE)
		return true
	_make_visuals(blueprint)
	_set_state(State.PREVIEW)
	return true


## Starts building the chosen blueprint. False if none is chosen, it can't be made again, or
## something is already on the plate.
func start() -> bool:
	if state != State.PREVIEW or _blueprint == null or not _blueprint.is_available():
		return false
	_built = 0
	_spent = 0
	_timer = 0.0
	_waiting = false
	_set_state(State.BUILDING)
	return true


## Stops a build: the slag spent so far comes back and the plate shows the ghost again.
func cancel() -> bool:
	if state != State.BUILDING:
		return false
	Slag.add(_spent)
	_spent = 0
	_built = 0
	_timer = 0.0
	_waiting = false
	_show_built(0)
	_set_state(State.PREVIEW)
	return true


## The finished item is taken (E on it): grants the blueprint's unlock, or puts its deployed
## scene where the item stood and activates it, and clears the plate.
func take(by: Node) -> bool:
	if state != State.DONE:
		return false
	var blueprint := _blueprint
	_blueprint = null
	_pickup_shape.disabled = true
	_clear_visuals()
	_set_state(State.IDLE)
	if blueprint.grants != &"":
		Unlocks.grant(blueprint.grants)
	if blueprint.deploys != null:
		# Next to the machine in the level, not under it: it outlives the plate.
		_deployed = deploy(blueprint, body.get_parent() if body != null else get_parent(), global_transform)
	taken.emit(blueprint, by)
	return true


## The last thing deployed (for tests and the HUD), or null.
func get_last_deployed() -> Node3D:
	return _deployed if is_instance_valid(_deployed) else null


## Puts the scene `blueprint` deploys into the level at a transform and starts it. Returns it.
static func deploy(blueprint: Blueprint, level: Node, at: Transform3D) -> Node3D:
	var node := blueprint.deploys.instantiate() as Node3D
	if node == null:
		return null
	level.add_child(node)
	node.global_transform = at
	node.add_to_group(DEPLOYED_GROUP)
	node.set_meta(BLUEPRINT_META, blueprint)
	if blueprint.active_group != &"":
		node.add_to_group(blueprint.active_group)
	if node.has_method(&"activate"):
		node.call(&"activate", blueprint)
	return node


## Where the finished item sits (world), for the HUD and tests.
func get_item_center() -> Vector3:
	if _blueprint == null:
		return global_position
	return to_global(Vector3(0.0, _blueprint.get_extent().y * 0.5, 0.0))


func _physics_process(delta: float) -> void:
	_voxels.set_instance_shader_parameter(&"now", _now())
	if state == State.BUILDING and powered:
		_build(delta)
	_update_head(delta)


func _build(delta: float) -> void:
	var total := _blueprint.get_slag_cost()
	_timer += delta
	while _timer >= seconds_per_voxel and _built < total:
		if not Slag.spend(1):
			_waiting = true
			_timer = seconds_per_voxel
			return
		_waiting = false
		_timer -= seconds_per_voxel
		_spent += 1
		_place(_built)
		_built += 1
		voxel_built.emit(_built)
	if _built >= total:
		_finish()


func _place(i: int) -> void:
	_voxels.multimesh.set_instance_custom_data(i, Color(_now(), 0.0, 0.0, 0.0))
	_show_built(i + 1)
	_park_timer = PARK_DELAY


func _show_built(count: int) -> void:
	_voxels.multimesh.visible_instance_count = count
	_ghost.set_instance_shader_parameter(&"built_count", count)


func _finish() -> void:
	_waiting = false
	var extent := _blueprint.get_extent()
	(_pickup_shape.shape as BoxShape3D).size = extent.max(Vector3.ONE * 0.04)
	_pickup_shape.position = Vector3(0.0, extent.y * 0.5, 0.0)
	_pickup_shape.disabled = false
	(_pickup.get_node("Take") as Interactable).prompt = "%s %s" % [_blueprint.take_verb, _blueprint.display_name]
	_set_state(State.DONE)
	finished.emit(_blueprint)


func _set_state(value: State) -> void:
	if value == state:
		return
	state = value
	state_changed.emit(value)


func _make_visuals(blueprint: Blueprint) -> void:
	var grid := blueprint.get_grid()
	var order := blueprint.get_build_order()
	var palette := blueprint.get_palette()
	var size := blueprint.voxel_size
	var extent := blueprint.get_extent()
	var offset := Vector3(extent.x * 0.5, 0.0, extent.z * 0.5)
	_positions.resize(order.size())
	var ghost := _new_multimesh(order.size(), size, false)
	var voxels := _new_multimesh(order.size(), size, true)
	for i in order.size():
		var idx := order[i]
		var p := (Vector3(grid.position_of(idx)) + Vector3.ONE * 0.5) * size - offset
		_positions[i] = p
		var t := Transform3D(Basis.IDENTITY, p)
		ghost.set_instance_transform(i, t)
		voxels.set_instance_transform(i, t)
		var cell := grid.cells[idx]
		voxels.set_instance_color(i, palette[cell] if cell < palette.size() else Color(0.6, 0.6, 0.6))
		voxels.set_instance_custom_data(i, Color(-1000.0, 0.0, 0.0, 0.0))
	_ghost.multimesh = ghost
	_voxels.multimesh = voxels
	_voxels.set_instance_shader_parameter(&"cool_seconds", cool_seconds)
	_show_built(0)


func _new_multimesh(count: int, voxel_size: float, colored: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.use_custom_data = colored
	var box := BoxMesh.new()
	box.size = Vector3.ONE * voxel_size
	mm.mesh = box
	mm.instance_count = count
	return mm


func _clear_visuals() -> void:
	_ghost.multimesh = null
	_voxels.multimesh = null
	_positions.clear()
	_built = 0
	_spent = 0


## The tool goes to just above the voxel being printed; the gantry parks once nothing is
## printing. When powering up it makes its round first.
func _update_head(delta: float) -> void:
	var printing := is_printing()
	if not printing:
		_park_timer -= delta
	var target := tool_rest
	if not _tour.is_empty():
		target = _tour[0]
	elif printing or (_park_timer > 0.0 and _built > 0 and _built <= _positions.size()):
		var i := mini(_built, _positions.size() - 1)
		target = _positions[i] + Vector3(0.0, _blueprint.voxel_size * 0.5 + 0.03, 0.0)
	_gantry_moving = _tip != target and powered
	if _gantry_moving:
		_tip = _tip.move_toward(target, head_speed * delta)
		_pose_gantry()
	if not _tour.is_empty() and _tip == target:
		_tour.remove_at(0)
		if _tour.is_empty():
			_finish_power_up()
	var working := printing and _tip.distance_to(target) < 0.02
	_spark.emitting = working
	_light.light_energy = randf_range(0.8, 1.4) if working else 0.0


## Moves each part by how far the tip is from where it was painted, in the axis it runs along.
## The rod shows between the head and the lowered tool.
func _pose_gantry() -> void:
	var moved := _tip - tool_rest
	_bridge.position = Vector3(0.0, 0.0, moved.z)
	_head.position = Vector3(moved.x, 0.0, 0.0)
	_tool.position = Vector3(0.0, moved.y, 0.0)
	var length := maxf(0.001, -moved.y)
	_rod.position = Vector3(tool_rest.x, rod_top - length * 0.5, tool_rest.z)
	_rod.scale = Vector3(1.0, length, 1.0)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func save_state(_context: SaveContext) -> Dictionary:
	return {
		"state": state,
		"blueprint": _blueprint.resource_path if _blueprint != null else "",
		"built": _built,
	}


## Puts the plate back as it was: the ghost, a half-built item, or a finished one.
func load_state(saved: Dictionary, _context: SaveContext) -> void:
	var blueprint: Blueprint = null
	for candidate in blueprints:
		if candidate != null and candidate.resource_path == saved.get("blueprint", ""):
			blueprint = candidate
	var was: State = saved.get("state", State.IDLE)
	if blueprint == null:
		return
	# On the plate, so it was known: saves from before there were tickets don't say.
	Tickets.learn(blueprint)
	select(blueprint)
	if was != State.BUILDING and was != State.DONE:
		return
	_built = clampi(saved.get("built", 0), 0, blueprint.get_slag_cost())
	_spent = _built
	_show_built(_built)
	_set_state(State.BUILDING)
	if was == State.DONE or _built >= blueprint.get_slag_cost():
		_finish()
