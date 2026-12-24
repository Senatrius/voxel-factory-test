class_name SignalSound
extends Node3D
## Plays a cue here whenever a node emits a signal: a switch clicks when it is used, a screen
## when it comes on. Add it under the node (or anywhere, with `source` set) in the scene.

@export var cue: SoundCue
## Who emits; the parent if empty.
@export var source: Node
@export var signal_name: StringName


func _ready() -> void:
	var from := source if source != null else get_parent()
	for info in from.get_signal_list():
		if info.name == signal_name:
			var arguments: int = info.args.size()
			from.connect(signal_name, _play.unbind(arguments) if arguments > 0 else _play)
			return
	push_warning("SignalSound '%s': %s has no signal '%s'." % [get_path(), from.name, signal_name])


func _play() -> void:
	Sounds.play_at(cue, global_position)
