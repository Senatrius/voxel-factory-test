# Voxel native module (GDExtension)

C++ versions of the voxel engine's hot paths: chunk meshing, collision boxes, paving, the split
search, heat (flame, sphere, bath, and moving heat into cut-off pieces), piece copies, cell
counting and clearing. Built into `voxel/native/bin/`, loaded through
`voxel/native/voxel_native.gdextension`, and used through `VoxelNativeBridge`
(`voxel/core/voxel_native_bridge.gd`).

Every ported function keeps its GDScript version, which is the reference and the fallback: on a
platform without a library here (macOS for now), or if the library fails to load, the game runs
the same code in GDScript. `tests/cases/native_test.gd` checks the two give the same results.
`VOXEL_NATIVE=0` in the environment (or `VoxelNativeBridge.enabled = false`) runs GDScript, for
comparisons.

## Layout

- `src/voxel_native.h/.cpp`: the `VoxelNative` class (one method per ported function);
  `src/register_types.cpp`: the entry point.
- `godot-cpp/`: the C++ bindings, a git submodule pinned to the 4.8-stable sync. After cloning or
  pulling: `git submodule update --init`.
- `build_profile.json`: only the engine classes the module uses get bindings (fast builds).
- `.gdignore`: Godot does not scan this folder.

## Building

Needs Python 3 with SCons (`pip install scons`) and a C++17 compiler.

```
cd native
scons platform=linux target=template_debug        # editor and debug runs
scons platform=linux target=template_release      # exports
scons platform=windows target=template_debug      # with MSVC (Visual Studio Build Tools)
scons platform=windows use_mingw=yes target=template_release   # or MinGW, also from Linux
```

`-j<cores>` speeds it up. Each build writes one library to `voxel/native/bin/`. The editor
loads the `template_debug` library; restart the editor after rebuilding (or rely on
`reloadable = true` for small changes).

## Changing the interface

1. Change `VoxelNative` and bump `API_VERSION` in `voxel_native.h` when a method's signature
   changes; bump `VoxelNativeBridge.API_VERSION` to match (a module of another version is
   ignored, and the GDScript runs instead).
2. Keep the GDScript version in step and add a case to `native_test.gd`.
3. Rebuild every platform's library.
