class_name InputActions
extends RefCounted
## Names of the input actions defined in Project Settings > Input Map.

const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"
const MOVE_FORWARD := &"move_forward"
const MOVE_BACK := &"move_back"
const JUMP := &"jump"
const RUN := &"run"
## Ctrl or C (hold): crouch.
const CROUCH := &"crouch"
## Left mouse (hold): cut with the torch; click on a screen (ScreenPointer).
const TORCH := &"torch"
## Right mouse (hold): grab and drag; release to let go.
const GRAB := &"grab"
## E: use what is under the crosshair (switches, doors).
const INTERACT := &"interact"
## Mouse wheel: move a held thing closer or further away.
const HOLD_CLOSER := &"hold_closer"
const HOLD_FURTHER := &"hold_further"
## F: head torch on or off.
const FLASHLIGHT := &"flashlight"
## Tab: take out or put away the scanner.
const SCANNER := &"scanner"
## R: the next mode of the tool in hand (scanner modes, torch tips).
const TOOL_MODE := &"tool_mode"
## Q or middle mouse: turn the tool in hand (the torch's strip, horizontal or vertical).
const ROTATE_TOOL := &"rotate_tool"
## G: throw a charge; X: the next kind of charge.
const THROW := &"throw"
const NEXT_THROWABLE := &"next_throwable"
## F3: developer overlay.
const DEBUG := &"debug"
const CANCEL := &"ui_cancel"
