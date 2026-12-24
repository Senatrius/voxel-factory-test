#pragma once
// Native hot paths of the voxel engine (res://voxel). Each method is a straight port of a
// GDScript function, which stays as the reference and the fallback when this module is missing
// (see res://voxel/core/voxel_native_bridge.gd and tests/cases/native_test.gd). Same inputs give
// the same results; float math uses the same precision as the GDScript (Vector3 is float32,
// scalar floats are double).

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_vector4_array.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector3i.hpp>

#include <vector>

namespace voxel {

using namespace godot;

class VoxelNative : public RefCounted {
	GDCLASS(VoxelNative, RefCounted)

public:
	// Version of the interface below; the bridge refuses a module with another one.
	static constexpr int API_VERSION = 5;

	int get_api_version() const { return API_VERSION; }

	// VoxelChunkMesher.build: [vertices, normals, centres] (PackedVector3Array x2,
	// PackedFloat32Array), or [] when nothing is visible.
	Array mesh_chunk(const PackedByteArray &cells, Vector3i size, Vector3i origin, Vector3i extent, double overlap) const;

	// VoxelBoxBuilder.build: [min_a, size_a, min_b, size_b, ...] as Vector3i.
	Array build_boxes(const PackedByteArray &cells, Vector3i size, Vector3i origin, Vector3i extent) const;

	// VoxelPaver.pave_all / pave_region. pave_region returns [out, changed indices].
	PackedByteArray pave_all(const PackedByteArray &cells, Vector3i size, int max_gap) const;
	Array pave_region(const PackedByteArray &cells, Vector3i size, const PackedByteArray &out, Vector3i lo, Vector3i hi, int max_gap) const;

	// VoxelSplitter, run to completion: the pieces that must leave the body.
	Array split(const PackedByteArray &cells, Vector3i size, const PackedInt32Array &seeds, bool anchor_mode, const PackedInt32Array &pins);

	// VoxelHeatField.add_heat / add_heat_sphere / add_bath_heat. `data` (chunk -> heat array)
	// is changed in place. Return [melted, touched chunks, peak per touched chunk]; the bath
	// returns [melted, submerged count, submerged sum, touched, peak].
	// parts + part_scale (one multiplier per part slot, empty = none): heat on a voxel of part
	// slot s is scaled by part_scale[s] (a gentle tool heats salvage less).
	// First solid cell along the segment a -> b (grid units), as VoxelRaycast.trace_grid:
	// [t (0..1), cell, normal], or empty.
	Array trace_grid(const PackedByteArray &cells, Vector3i size, Vector3 a, Vector3 b) const;
	Array heat_capsule(const PackedByteArray &cells, Vector3i size, const PackedByteArray &materials,
			const PackedFloat32Array &inv_resist, Dictionary data, Vector3 start, Vector3 direction, double depth,
			double radius, double spread, double gain, double t, double cool, const PackedByteArray &parts,
			const PackedFloat32Array &part_scale) const;
	Array heat_sphere(const PackedByteArray &cells, Vector3i size, const PackedInt32Array &chunk_counts,
			const PackedByteArray &materials, const PackedFloat32Array &inv_resist, Dictionary data, Vector3 center,
			double radius, double heat, double t, double cool) const;
	Array heat_bath(const PackedByteArray &cells, Vector3i size, const PackedByteArray &materials, Dictionary data,
			int ci, Vector3i origin, Vector3i extent, double base_y, Vector3 y_per_voxel, const PackedFloat64Array &bath,
			const PackedFloat32Array &sub_steps, const PackedFloat32Array &rad_steps, double t, double cool) const;

	// VoxelHeatField.transfer_to: the heat of a cut-off piece's voxels, read from the source's
	// chunk data (only chunks overlapping the piece). Returns [piece data (chunk -> heat array),
	// touched chunks, peak (h0, t0) per touched chunk as pairs, last heated per touched chunk].
	Array transfer_heat(const Dictionary &data, Vector3i size, const PackedByteArray &piece_cells, Vector3i piece_size,
			Vector3i lo, double t, double cool, double cold) const;

	// VoxelBody._count_cells as totals: {chunk_counts, sum, solid, material_counts, part_counts,
	// coarse_counts}.
	Dictionary count_cells(const PackedByteArray &cells, Vector3i size, const PackedByteArray &materials,
			const PackedByteArray &parts, int material_slots, int part_slots, int coarse_cell) const;

	// VoxelPieceBuild bounds + copy: {lo, hi, cells, materials, parts, chunk_delta, coarse_delta,
	// sum, count, material_delta, part_delta}. With coarse_cell > 1, lo is rounded down to the
	// block grid (VoxelPieceBuild.align).
	Dictionary copy_piece(const PackedByteArray &cells, Vector3i size, const PackedByteArray &materials,
			const PackedByteArray &parts, const PackedInt32Array &piece, int coarse_cell, int material_slots,
			int part_slots) const;

	// A copy of cells with these indices emptied.
	PackedByteArray cleared(const PackedByteArray &cells, const PackedInt32Array &indices) const;

	// VoxelBody._solid_neighbours: solid cells next to these, once per cell they are next to.
	PackedInt32Array solid_neighbours(const PackedByteArray &cells, Vector3i size, const PackedInt32Array &indices) const;

	// VoxelShatter.cells_in_spheres and chunks_of.
	PackedInt32Array cells_in_spheres(const PackedByteArray &cells, Vector3i size, const PackedVector4Array &spheres) const;
	Array shatter(const PackedByteArray &cells, Vector3i size, const PackedByteArray &materials, const PackedByteArray &brittle,
			Vector3 center, double radius, const PackedVector3Array &sites, double ragged) const;

protected:
	static void _bind_methods();

private:
	// Reused visit labels for split(), like VoxelSplitter._marks.
	std::vector<int32_t> marks;
	int32_t mark_base = 1;
};

} // namespace voxel
