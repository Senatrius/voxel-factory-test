class_name Fabricator
extends PowerDevice
## The fabricator on its table: builds a Blueprint voxel by voxel on the build plate, one slag
## per voxel taken as each one goes down, so running out of slag pauses it and bringing more
## resumes it. Needs power (it is a PowerDevice on the table; its console chains off it).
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

enum State { IDLE, PREVIEW, BUILDING, DONE }

const GROUP := &"fabricators"
## Everything a fabricator has put into the level (a drone), with the blueprint it came from in
## BLUEPRINT_META: how a save finds them.
const DEPLOYED_GROUP := &"deployed"
const BLUEPRINT_META := &"blueprint"
## Seconds the print head waits over the plate after the last voxel before parking.
const PARK_DELAY := 0.6

@export var blueprints: Array[Blueprint] = []
## Build time per voxel: a small part is done quickly, a big one takes a while.
@export_range(0.001, 5.0, 0.001, "or_greater") var seconds_per_voxel := 0.2
## Seconds a new voxel takes to cool from white-hot to its colour.
@export_range(0.1, 10.0, 0.1) var cool_seconds := 1.5
## How fast the print head moves to the next voxel (m/s).
@export var head_speed := 1.5
## Where the head waits when not printing (local to the plate centre).
@export var head_rest := Vector3(0.0, 0.4, 0.28)
## Height of the bridge the head hangs from (top of the gantry rails, local).
@export var bridge_height := 0.64

var state := State.IDLE

var _blueprint: Blueprint
var _built := 0
var _spent := 0
var _timer := 0.0
var _waiting := false
var _positions := PackedVector3Array()
var _park_timer := 0.0
var _deployed: Node3D

@onready var _ghost: MultiMeshInstance3D = $Ghost
@onready var _voxels: MultiMeshInstance3D = $Voxels
@onready var _bridge: Node3D = $Bridge
@onready var _head: Node3D = $Bridge/Head
@onready var _rod: Node3D = $Bridge/Head/Rod
@onready var _carriage: Node3D = $Bridge/Head/Carriage
@onready var _spark: CPUParticles3D = $Bridge/Head/Sparks
@onready var _light: OmniLight3D = $Bridge/Head/Light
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
	_head.position = Vector3(head_rest.x, head_rest.y - bridge_height, 0.0)
	_bridge.position = Vector3(0.0, bridge_height, head_rest.z)
	_update_rod()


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
	match state:
		State.IDLE:
			return "Choose a blueprint."
		State.PREVIEW:
			var reason := _blueprint.get_unavailable_reason()
			if reason == "owned":
				return "Already made."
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
			return "Done: take it from the table."
	return ""


## Shows `blueprint` as a ghost on the plate (null clears). Only while not building or done.
func select(blueprint: Blueprint) -> bool:
	if state == State.BUILDING or state == State.DONE:
		return false
	if blueprint == _blueprint:
		return true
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


## The head goes over the voxel being printed (a little above it), along the bridge in x while
## the bridge rides the rails in z; it parks once nothing is printing.
func _update_head(delta: float) -> void:
	var printing := state == State.BUILDING and powered and not _waiting and _built < _positions.size()
	if not printing:
		_park_timer -= delta
	var target := head_rest
	if printing or (_park_timer > 0.0 and _built > 0 and _built <= _positions.size()):
		var i := mini(_built, _positions.size() - 1)
		target = _positions[i] + Vector3(0.0, _blueprint.voxel_size * 0.5 + 0.03, 0.0)
	var current := Vector3(_head.position.x, _head.position.y + bridge_height, _bridge.position.z)
	current = current.move_toward(target, head_speed * delta)
	_bridge.position = Vector3(0.0, bridge_height, current.z)
	_head.position = Vector3(current.x, current.y - bridge_height, 0.0)
	_update_rod()
	var working := printing and current.distance_to(target) < 0.02
	_spark.emitting = working
	_light.light_energy = randf_range(0.8, 1.4) if working else 0.0


## The carriage stays on the bridge; the rod runs from it down to the nozzle.
func _update_rod() -> void:
	var length := maxf(0.01, -_head.position.y)
	_rod.position = Vector3(0.0, length * 0.5, 0.0)
	_rod.scale = Vector3(1.0, length, 1.0)
	_carriage.position = Vector3(0.0, length, 0.0)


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
	select(blueprint)
	if was != State.BUILDING and was != State.DONE:
		return
	_built = clampi(saved.get("built", 0), 0, blueprint.get_slag_cost())
	_spent = _built
	_show_built(_built)
	_set_state(State.BUILDING)
	if was == State.DONE or _built >= blueprint.get_slag_cost():
		_finish()
