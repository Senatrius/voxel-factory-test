class_name SupplyCrate
extends Node3D
## A crate the player fills their pockets with charges from (E), as often as they like.

@export var gives: Array[ThrowableDef] = []
@export var sound: SoundCue

@onready var _handle: Interactable = $Body/Handle


func _ready() -> void:
	_handle.interacted.connect(_on_used)


func _on_used(by: Node) -> void:
	var player := by as Player
	if player == null:
		return
	var taken := 0
	for kind in gives:
		taken += player.thrower.give(kind, kind.most_carried)
	if taken > 0:
		Sounds.play_at(sound, global_position)
