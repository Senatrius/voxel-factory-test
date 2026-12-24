@tool
class_name VoxelNativeBridge
extends RefCounted
## The voxel engine's native module (res://voxel/native, C++ GDExtension, source in res://native),
## when it is loaded: meshing, collision boxes, paving, split search, heat, piece copies and cell
## counting in C++. Every ported function keeps its GDScript version as the reference and the
## fallback, used where the module is missing (no build for the platform, a failed load) or
## switched off; tests/cases/native_test.gd checks the two give the same results.

## The interface version this code expects (VoxelNative::API_VERSION).
const API_VERSION := 5

## Off: everything runs in GDScript (for tests and comparisons). The environment variable
## VOXEL_NATIVE=0 starts the game with it off.
static var enabled := true

static var _native: Object
static var _checked := false


## The native module's VoxelNative object, or null when it is missing, switched off, or of
## another version.
static func get_native() -> Object:
	if not enabled:
		return null
	if not _checked:
		_checked = true
		if OS.get_environment("VOXEL_NATIVE") == "0":
			# For comparisons: VOXEL_NATIVE=0 runs everything in GDScript.
			enabled = false
			return null
		if ClassDB.class_exists(&"VoxelNative"):
			var native: Object = ClassDB.instantiate(&"VoxelNative")
			var version: int = native.call(&"get_api_version") if native != null else -1
			if version == API_VERSION:
				_native = native
			else:
				push_warning("VoxelNative interface %d, expected %d: running voxel code in GDScript" % [version, API_VERSION])
	return _native


static func is_available() -> bool:
	return get_native() != null
