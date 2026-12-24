class_name FabricatorSounds
extends Node3D
## Everything the fabricator is heard doing: being rebuilt, powering up, printing. Follows the
## fabricator's state; the moments come from its signals.

@export var fabricator: Fabricator
@export var hum: MachineSound
@export var printing: MachineSound
@export var gantry: MachineSound
@export var welding: MachineSound

@export_group("Moments")
@export var section_done: SoundCue
@export var lights: SoundCue
@export var power_up: SoundCue
@export var horn: SoundCue
@export var print_done: SoundCue

var _restoration: Restoration


func _ready() -> void:
	# The fabricator finds its restoration in its own _ready, after this.
	fabricator.ready.connect(_connect)


func _connect() -> void:
	_restoration = fabricator.get_restoration()
	if _restoration != null:
		_restoration.section_finished.connect(func(_index: int) -> void: _play(section_done))
	fabricator.waking.connect(_play.bind(power_up))
	fabricator.lights_flickered.connect(_play.bind(lights))
	fabricator.became_operational.connect(_play.bind(horn))
	fabricator.finished.connect(func(_blueprint: Blueprint) -> void: _play(print_done))


func _process(_delta: float) -> void:
	hum.running = fabricator.is_lit()
	printing.running = fabricator.is_printing()
	gantry.running = fabricator.is_gantry_moving() and not fabricator.is_printing()
	welding.running = is_instance_valid(_restoration) and _restoration.is_building()


func _play(cue: SoundCue) -> void:
	Sounds.play_at(cue, global_position)
