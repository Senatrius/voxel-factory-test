#include "voxel_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <unordered_set>

namespace voxel {

namespace {

// VoxelChunkLayout.
constexpr int CHUNK = 16;
constexpr int SHIFT = 4;
constexpr int MASK = 15;
constexpr int CHUNK_VOLUME = CHUNK * CHUNK * CHUNK;
// VoxelHeatField.
constexpr double PREHEAT_BONUS = 1.5;
constexpr double DEPTH_FADE = 0.15;

inline Vector3i chunk_dims(Vector3i size) {
	return Vector3i((size.x + CHUNK - 1) / CHUNK, (size.y + CHUNK - 1) / CHUNK, (size.z + CHUNK - 1) / CHUNK);
}

inline int heat_local_index(int x, int y, int z) {
	return ((x & MASK) + ((y & MASK) << SHIFT) + ((z & MASK) << (SHIFT * 2))) * 2;
}

// VoxelHeatField._take: the chunk's array, removed from `data` so writes touch one copy.
PackedFloat32Array take_heat(Dictionary &data, int ci, bool *had = nullptr) {
	if (data.has(ci)) {
		PackedFloat32Array out = data[ci];
		data.erase(ci);
		if (had) {
			*had = true;
		}
		return out;
	}
	if (had) {
		*had = false;
	}
	PackedFloat32Array fresh;
	fresh.resize(CHUNK_VOLUME * 2);
	fresh.fill(0.0f);
	return fresh;
}

// VoxelPaver._scan: per cell of [lo, hi), one bit per axis along which it lies in an empty run of
// at most max_gap with solid cells at both ends.
std::vector<uint8_t> pave_scan(const uint8_t *cells, Vector3i size, Vector3i lo, Vector3i hi, int max_gap) {
	const Vector3i extent = hi - lo;
	const int strides[3] = { 1, size.x, size.x * size.y };
	const int local_strides[3] = { 1, extent.x, extent.x * extent.y };
	std::vector<uint8_t> mask((size_t)extent.x * extent.y * extent.z, 0);
	for (int axis = 0; axis < 3; axis++) {
		const int u = (axis + 1) % 3;
		const int v = (axis + 2) % 3;
		const int step = strides[axis];
		const int local_step = local_strides[axis];
		const uint8_t bit = (uint8_t)(1 << axis);
		const int a_lo = lo[axis];
		const int a_hi = hi[axis];
		const int scan_lo = std::max(0, a_lo - max_gap - 1);
		const int scan_hi = std::min(size[axis], a_hi + max_gap + 1);
		for (int j = lo[v]; j < hi[v]; j++) {
			for (int i = lo[u]; i < hi[u]; i++) {
				const int base = i * strides[u] + j * strides[v];
				const int local_base = (i - lo[u]) * local_strides[u] + (j - lo[v]) * local_strides[v];
				int last_solid = -1;
				int gi = base + scan_lo * step;
				for (int t = scan_lo; t < scan_hi; t++) {
					if (cells[gi] != 0) {
						const int gap = t - last_solid - 1;
						if (last_solid >= 0 && gap > 0 && gap <= max_gap) {
							const int s_end = std::min(t, a_hi);
							for (int s = std::max(last_solid + 1, a_lo); s < s_end; s++) {
								mask[local_base + (s - a_lo) * local_step] |= bit;
							}
						}
						last_solid = t;
					}
					gi += step;
				}
			}
		}
	}
	return mask;
}

inline bool is_paved_mask(uint8_t m) {
	return m == 3 || m >= 5;
}

} // namespace

void VoxelNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_api_version"), &VoxelNative::get_api_version);
	ClassDB::bind_method(D_METHOD("mesh_chunk", "cells", "size", "origin", "extent", "overlap"), &VoxelNative::mesh_chunk);
	ClassDB::bind_method(D_METHOD("build_boxes", "cells", "size", "origin", "extent"), &VoxelNative::build_boxes);
	ClassDB::bind_method(D_METHOD("pave_all", "cells", "size", "max_gap"), &VoxelNative::pave_all);
	ClassDB::bind_method(D_METHOD("pave_region", "cells", "size", "out", "lo", "hi", "max_gap"), &VoxelNative::pave_region);
	ClassDB::bind_method(D_METHOD("split", "cells", "size", "seeds", "anchor_mode", "pins"), &VoxelNative::split);
	ClassDB::bind_method(D_METHOD("trace_grid", "cells", "size", "a", "b"), &VoxelNative::trace_grid);
	ClassDB::bind_method(D_METHOD("heat_capsule", "cells", "size", "materials", "inv_resist", "data", "start",
								 "direction", "depth", "radius", "spread", "gain", "t", "cool", "parts", "part_scale"),
			&VoxelNative::heat_capsule);
	ClassDB::bind_method(D_METHOD("heat_sphere", "cells", "size", "chunk_counts", "materials", "inv_resist", "data",
								 "center", "radius", "heat", "t", "cool"),
			&VoxelNative::heat_sphere);
	ClassDB::bind_method(D_METHOD("heat_bath", "cells", "size", "materials", "data", "ci", "origin", "extent",
								 "base_y", "y_per_voxel", "bath", "sub_steps", "rad_steps", "t", "cool"),
			&VoxelNative::heat_bath);
	ClassDB::bind_method(D_METHOD("transfer_heat", "data", "size", "piece_cells", "piece_size", "lo", "t", "cool", "cold"),
			&VoxelNative::transfer_heat);
	ClassDB::bind_method(D_METHOD("count_cells", "cells", "size", "materials", "parts", "material_slots",
								 "part_slots", "coarse_cell"),
			&VoxelNative::count_cells);
	ClassDB::bind_method(D_METHOD("copy_piece", "cells", "size", "materials", "parts", "piece", "coarse_cell",
								 "material_slots", "part_slots"),
			&VoxelNative::copy_piece);
	ClassDB::bind_method(D_METHOD("cleared", "cells", "indices"), &VoxelNative::cleared);
	ClassDB::bind_method(D_METHOD("solid_neighbours", "cells", "size", "indices"), &VoxelNative::solid_neighbours);
	ClassDB::bind_method(D_METHOD("cells_in_spheres", "cells", "size", "spheres"), &VoxelNative::cells_in_spheres);
	ClassDB::bind_method(D_METHOD("shatter", "cells", "size", "materials", "brittle", "center", "radius", "sites", "ragged"),
			&VoxelNative::shatter);
}

// --- Meshing -------------------------------------------------------------------------------

Array VoxelNative::mesh_chunk(const PackedByteArray &p_cells, Vector3i size, Vector3i origin, Vector3i extent, double overlap) const {
	const uint8_t *cells = p_cells.ptr();
	const int sx = size.x, sy = size.y, sz = size.z;
	const int stride_y = sx, stride_z = sx * sy;
	const int ex = extent.x, ey = extent.y, ez = extent.z;
	const int chunk_volume = ex * ey * ez;
	const int max_layers = std::max(ex, std::max(ey, ez));

	// Direction order: 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z; masks laid out [layer][v][u] with
	// (d, u, v) = (axis, (axis + 1) % 3, (axis + 2) % 3), as VoxelChunkMesher.
	std::vector<uint8_t> mask((size_t)6 * chunk_volume, 0);
	std::vector<uint8_t> layer_used((size_t)6 * max_layers, 0);
	bool any_face = false;

	for (int lz = 0; lz < ez; lz++) {
		const int gz = origin.z + lz;
		for (int ly = 0; ly < ey; ly++) {
			const int gy = origin.y + ly;
			const int row = origin.x + gy * stride_y + gz * stride_z;
			for (int lx = 0; lx < ex; lx++) {
				const int idx = row + lx;
				if (cells[idx] == 0) {
					continue;
				}
				const int gx = origin.x + lx;
				if (gx + 1 >= sx || cells[idx + 1] == 0) {
					mask[lx * ey * ez + lz * ey + ly] = 1;
					layer_used[0 * max_layers + lx] = 1;
					any_face = true;
				}
				if (gx == 0 || cells[idx - 1] == 0) {
					mask[chunk_volume + lx * ey * ez + lz * ey + ly] = 1;
					layer_used[1 * max_layers + lx] = 1;
					any_face = true;
				}
				if (gy + 1 >= sy || cells[idx + stride_y] == 0) {
					mask[2 * chunk_volume + ly * ez * ex + lx * ez + lz] = 1;
					layer_used[2 * max_layers + ly] = 1;
					any_face = true;
				}
				if (gy == 0 || cells[idx - stride_y] == 0) {
					mask[3 * chunk_volume + ly * ez * ex + lx * ez + lz] = 1;
					layer_used[3 * max_layers + ly] = 1;
					any_face = true;
				}
				if (gz + 1 >= sz || cells[idx + stride_z] == 0) {
					mask[4 * chunk_volume + lz * ex * ey + ly * ex + lx] = 1;
					layer_used[4 * max_layers + lz] = 1;
					any_face = true;
				}
				if (gz == 0 || cells[idx - stride_z] == 0) {
					mask[5 * chunk_volume + lz * ex * ey + ly * ex + lx] = 1;
					layer_used[5 * max_layers + lz] = 1;
					any_face = true;
				}
			}
		}
	}
	if (!any_face) {
		return Array();
	}

	PackedVector3Array vertices;
	PackedVector3Array normals;
	PackedFloat32Array centers;
	const Vector3 axes[3] = { Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	const int ext[3] = { ex, ey, ez };
	const int org[3] = { origin.x, origin.y, origin.z };

	for (int dir = 0; dir < 6; dir++) {
		const int d = dir >> 1;
		const bool positive = (dir & 1) == 0;
		const int u = (d + 1) % 3;
		const int v = (d + 2) % 3;
		const int eu = ext[u], ev = ext[v], ed = ext[d];
		const int plane_size = eu * ev;
		const Vector3 axis_d = axes[d], axis_u = axes[u], axis_v = axes[v];
		const Vector3 normal = positive ? axis_d : -axis_d;
		const int dir_base = dir * chunk_volume;
		const int od = org[d], ou = org[u], ov = org[v];

		for (int layer = 0; layer < ed; layer++) {
			if (layer_used[dir * max_layers + layer] == 0) {
				continue;
			}
			const int lb = dir_base + layer * plane_size;
			const double plane = (double)(od + layer + (positive ? 1 : 0));
			for (int vv = 0; vv < ev; vv++) {
				int uu = 0;
				while (uu < eu) {
					if (mask[lb + vv * eu + uu] == 0) {
						uu++;
						continue;
					}
					int w = 1;
					while (uu + w < eu && mask[lb + vv * eu + uu + w] != 0) {
						w++;
					}
					int h = 1;
					while (vv + h < ev) {
						const int r = lb + (vv + h) * eu + uu;
						bool blocked = false;
						for (int k = 0; k < w; k++) {
							if (mask[r + k] == 0) {
								blocked = true;
								break;
							}
						}
						if (blocked) {
							break;
						}
						h++;
					}
					for (int hh = 0; hh < h; hh++) {
						const int r = lb + (vv + hh) * eu + uu;
						for (int k = 0; k < w; k++) {
							mask[r + k] = 0;
						}
					}
					const Vector3 a = axis_d * (real_t)plane + axis_u * (real_t)((double)(ou + uu) - overlap) + axis_v * (real_t)((double)(ov + vv) - overlap);
					const Vector3 du = axis_u * (real_t)((double)w + 2.0 * overlap);
					const Vector3 dv = axis_v * (real_t)((double)h + 2.0 * overlap);
					const Vector3 p1 = a + du;
					const Vector3 p2 = a + du + dv;
					const Vector3 p3 = a + dv;
					// Godot treats clockwise as front-facing.
					vertices.push_back(a);
					if (positive) {
						vertices.push_back(p2);
						vertices.push_back(p1);
						vertices.push_back(a);
						vertices.push_back(p3);
						vertices.push_back(p2);
					} else {
						vertices.push_back(p1);
						vertices.push_back(p2);
						vertices.push_back(a);
						vertices.push_back(p2);
						vertices.push_back(p3);
					}
					const Vector3 center = a + (du + dv) * (real_t)0.5;
					for (int i = 0; i < 6; i++) {
						normals.push_back(normal);
						centers.push_back(center.x);
						centers.push_back(center.y);
						centers.push_back(center.z);
						centers.push_back(0.0f);
					}
					uu += w;
				}
			}
		}
	}
	Array out;
	out.push_back(vertices);
	out.push_back(normals);
	out.push_back(centers);
	return out;
}

Array VoxelNative::build_boxes(const PackedByteArray &p_cells, Vector3i size, Vector3i origin, Vector3i extent) const {
	const uint8_t *cells = p_cells.ptr();
	const int stride_y = size.x, stride_z = size.x * size.y;
	const int ex = extent.x, ey = extent.y, ez = extent.z;
	std::vector<uint8_t> used((size_t)ex * ey * ez, 0);
	Array boxes;
	const int base = origin.x + origin.y * stride_y + origin.z * stride_z;
	for (int lz = 0; lz < ez; lz++) {
		for (int ly = 0; ly < ey; ly++) {
			for (int lx = 0; lx < ex; lx++) {
				const int li = lx + ly * ex + lz * ex * ey;
				if (used[li] != 0) {
					continue;
				}
				const int gi = base + lx + ly * stride_y + lz * stride_z;
				if (cells[gi] == 0) {
					continue;
				}
				int w = 1;
				while (lx + w < ex && used[li + w] == 0 && cells[gi + w] != 0) {
					w++;
				}
				int h = 1;
				while (ly + h < ey) {
					bool ok = true;
					for (int k = 0; k < w; k++) {
						if (used[li + h * ex + k] != 0 || cells[gi + h * stride_y + k] == 0) {
							ok = false;
							break;
						}
					}
					if (!ok) {
						break;
					}
					h++;
				}
				int dpt = 1;
				while (lz + dpt < ez) {
					bool ok = true;
					for (int j = 0; j < h && ok; j++) {
						for (int k = 0; k < w; k++) {
							if (used[li + dpt * ex * ey + j * ex + k] != 0 || cells[gi + dpt * stride_z + j * stride_y + k] == 0) {
								ok = false;
								break;
							}
						}
					}
					if (!ok) {
						break;
					}
					dpt++;
				}
				for (int kz = 0; kz < dpt; kz++) {
					for (int ky = 0; ky < h; ky++) {
						const int r = li + kz * ex * ey + ky * ex;
						for (int kx = 0; kx < w; kx++) {
							used[r + kx] = 1;
						}
					}
				}
				boxes.push_back(origin + Vector3i(lx, ly, lz));
				boxes.push_back(Vector3i(w, h, dpt));
			}
		}
	}
	return boxes;
}

// --- Paving --------------------------------------------------------------------------------

PackedByteArray VoxelNative::pave_all(const PackedByteArray &cells, Vector3i size, int max_gap) const {
	PackedByteArray out = cells.duplicate();
	if (size.x <= 0 || size.y <= 0 || size.z <= 0) {
		return out;
	}
	const std::vector<uint8_t> mask = pave_scan(cells.ptr(), size, Vector3i(), size, max_gap);
	uint8_t *o = out.ptrw();
	for (size_t i = 0; i < mask.size(); i++) {
		if (is_paved_mask(mask[i])) {
			o[i] = 1;
		}
	}
	return out;
}

Array VoxelNative::pave_region(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_out, Vector3i lo, Vector3i hi, int max_gap) const {
	PackedInt32Array changed;
	PackedByteArray out = p_out;
	lo = Vector3i(std::max(lo.x, 0), std::max(lo.y, 0), std::max(lo.z, 0));
	hi = Vector3i(std::min(hi.x, size.x), std::min(hi.y, size.y), std::min(hi.z, size.z));
	const Vector3i extent = hi - lo;
	Array result;
	if (extent.x <= 0 || extent.y <= 0 || extent.z <= 0) {
		result.push_back(out);
		result.push_back(changed);
		return result;
	}
	const uint8_t *cells = p_cells.ptr();
	const std::vector<uint8_t> mask = pave_scan(cells, size, lo, hi, max_gap);
	uint8_t *o = out.ptrw();
	int li = 0;
	for (int z = lo.z; z < hi.z; z++) {
		for (int y = lo.y; y < hi.y; y++) {
			int gi = lo.x + y * size.x + z * size.x * size.y;
			for (int x = lo.x; x < hi.x; x++) {
				uint8_t value = cells[gi];
				if (value == 0 && is_paved_mask(mask[li])) {
					value = 1;
				}
				if ((o[gi] != 0) != (value != 0)) {
					changed.push_back(gi);
				}
				o[gi] = value;
				gi++;
				li++;
			}
		}
	}
	result.push_back(out);
	result.push_back(changed);
	return result;
}

// --- Splitting -----------------------------------------------------------------------------

Array VoxelNative::split(const PackedByteArray &p_cells, Vector3i size, const PackedInt32Array &seeds, bool anchor_mode, const PackedInt32Array &pins) {
	Array result;
	const uint8_t *cells = p_cells.ptr();
	const int volume = (int)p_cells.size();
	const int sx = size.x, sy = size.y, sz = size.z;
	const int stride_y = sx, stride_z = sx * sy;
	if ((int)marks.size() != volume) {
		marks.assign(volume, 0);
		mark_base = 1;
	}
	const int seed_count = (int)seeds.size();
	if (mark_base > 0x7fffffff - seed_count - 1) {
		std::fill(marks.begin(), marks.end(), 0);
		mark_base = 1;
	}
	const int job_base = mark_base;
	mark_base += seed_count;

	std::vector<int32_t> parent(seed_count);
	std::vector<int32_t> pending(seed_count, 0);
	std::vector<uint8_t> anchored(seed_count, 0);
	std::vector<int32_t> queue;
	queue.reserve(1024);
	int live = 0;
	for (int g = 0; g < seed_count; g++) {
		parent[g] = g;
		const int s = seeds[g];
		if (cells[s] == 0 || marks[s] >= job_base) {
			continue;
		}
		marks[s] = job_base + g;
		queue.push_back(s);
		pending[g] = 1;
		live++;
	}
	if (live < 2) {
		return result;
	}

	auto find = [&parent](int i) {
		int root = i;
		while (parent[root] != root) {
			root = parent[root];
		}
		while (parent[i] != root) {
			const int next = parent[i];
			parent[i] = root;
			i = next;
		}
		return root;
	};

	std::unordered_set<int32_t> pin_set;
	for (int i = 0; i < pins.size(); i++) {
		pin_set.insert(pins[i]);
	}
	const bool pinned = !pin_set.empty();
	bool finished_anchored = false;
	int live_root = -1;
	auto should_continue = [&]() {
		if (live >= 2) {
			return true;
		}
		if (live == 0 || !anchor_mode || !finished_anchored) {
			return false;
		}
		if (live_root < 0) {
			for (int g = 0; g < seed_count; g++) {
				if (parent[g] == g && pending[g] > 0) {
					live_root = g;
					break;
				}
			}
		}
		return anchored[live_root] == 0;
	};

	size_t head = 0;
	while (head < queue.size() && should_continue()) {
		const int cell = queue[head];
		head++;
		const int g = find(marks[cell] - job_base);
		pending[g] -= 1;
		if (cells[cell] != 0) {
			const int z = cell / stride_z;
			const int rem = cell - z * stride_z;
			const int y = rem / stride_y;
			const int x = rem - y * stride_y;
			if (anchor_mode && (pinned ? pin_set.count(cell) > 0 : y == 0)) {
				anchored[g] = 1;
			}
			int neighbours[6];
			int n = 0;
			if (x > 0) {
				neighbours[n++] = cell - 1;
			}
			if (x + 1 < sx) {
				neighbours[n++] = cell + 1;
			}
			if (y > 0) {
				neighbours[n++] = cell - stride_y;
			}
			if (y + 1 < sy) {
				neighbours[n++] = cell + stride_y;
			}
			if (z > 0) {
				neighbours[n++] = cell - stride_z;
			}
			if (z + 1 < sz) {
				neighbours[n++] = cell + stride_z;
			}
			for (int k = 0; k < n; k++) {
				const int nb = neighbours[k];
				if (cells[nb] == 0) {
					continue;
				}
				const int m = marks[nb];
				if (m < job_base) {
					marks[nb] = job_base + g;
					queue.push_back(nb);
					pending[g] += 1;
					continue;
				}
				const int h = find(m - job_base);
				if (h != g) {
					parent[h] = g;
					pending[g] += pending[h];
					pending[h] = 0;
					anchored[g] = anchored[g] | anchored[h];
					live--;
				}
			}
		}
		if (pending[g] == 0) {
			live--;
			if (anchored[g] != 0) {
				finished_anchored = true;
			}
			live_root = -1;
		}
	}

	// Grouping (VoxelSplitter._start_grouping, _count, _collect).
	int keep_root = -1;
	bool any_live = false;
	bool any_anchored = false;
	for (int g = 0; g < seed_count; g++) {
		if (parent[g] == g) {
			if (pending[g] > 0) {
				keep_root = g;
				any_live = true;
			}
			if (anchored[g] != 0) {
				any_anchored = true;
			}
		}
	}
	if (!any_live && !any_anchored) {
		// Everything finished: keep the largest (the first of equals, in order of appearance).
		std::vector<int32_t> sizes(seed_count, 0);
		std::vector<int32_t> order;
		for (size_t i = 0; i < queue.size(); i++) {
			const int root = find(marks[queue[i]] - job_base);
			if (sizes[root] == 0) {
				order.push_back(root);
			}
			sizes[root]++;
		}
		int keep_size = -1;
		for (int root : order) {
			if (sizes[root] > keep_size) {
				keep_size = sizes[root];
				keep_root = root;
			}
		}
	}
	std::vector<int32_t> group_of(seed_count, -1);
	std::vector<PackedInt32Array> groups;
	for (size_t i = 0; i < queue.size(); i++) {
		const int cell = queue[i];
		if (cells[cell] == 0) {
			continue;
		}
		const int root = find(marks[cell] - job_base);
		if (root == keep_root || anchored[root] != 0) {
			continue;
		}
		if (group_of[root] < 0) {
			group_of[root] = (int)groups.size();
			groups.emplace_back();
		}
		groups[group_of[root]].push_back(cell);
	}
	for (const PackedInt32Array &group : groups) {
		if (!group.is_empty()) {
			result.push_back(group);
		}
	}
	return result;
}

// --- Heat ----------------------------------------------------------------------------------

Array VoxelNative::trace_grid(const PackedByteArray &p_cells, Vector3i size, Vector3 a, Vector3 b) const {
	Array out;
	const uint8_t *cells = p_cells.ptr();
	// Mirrors the GDScript version's precision: its Vector3s are 32-bit, its floats 64-bit.
	const Vector3 dv = b - a;
	const double d[3] = { (double)dv.x, (double)dv.y, (double)dv.z };
	const double pa[3] = { (double)a.x, (double)a.y, (double)a.z };
	const int sz[3] = { size.x, size.y, size.z };
	double t_enter = 0.0, t_exit = 1.0;
	int enter_axis = -1;
	for (int axis = 0; axis < 3; axis++) {
		if (std::abs(d[axis]) < 1e-12) {
			if (pa[axis] < 0.0 || pa[axis] >= (double)sz[axis]) {
				return out;
			}
			continue;
		}
		double t0 = (0.0 - pa[axis]) / d[axis];
		double t1 = ((double)sz[axis] - pa[axis]) / d[axis];
		if (t0 > t1) {
			std::swap(t0, t1);
		}
		if (t0 > t_enter) {
			t_enter = t0;
			enter_axis = axis;
		}
		t_exit = std::min(t_exit, t1);
		if (t_enter > t_exit) {
			return out;
		}
	}
	float p[3];
	int cell[3], step[3];
	float t_max[3], t_delta[3];
	const Vector3 pv = a + dv * (real_t)t_enter;
	for (int axis = 0; axis < 3; axis++) {
		p[axis] = (float)pv[axis];
		cell[axis] = std::clamp((int)std::floor(p[axis]), 0, sz[axis] - 1);
		step[axis] = 0;
		t_max[axis] = INFINITY;
		t_delta[axis] = INFINITY;
		if (d[axis] > 0.0) {
			step[axis] = 1;
			t_delta[axis] = (float)(1.0 / d[axis]);
			t_max[axis] = (float)(t_enter + ((double)(cell[axis] + 1) - (double)p[axis]) / d[axis]);
		} else if (d[axis] < 0.0) {
			step[axis] = -1;
			t_delta[axis] = (float)(-1.0 / d[axis]);
			t_max[axis] = (float)(t_enter + ((double)cell[axis] - (double)p[axis]) / d[axis]);
		}
	}
	const int stride_y = sz[0], stride_z = sz[0] * sz[1];
	double t = t_enter;
	int axis = enter_axis;
	while (true) {
		if (cells[cell[0] + cell[1] * stride_y + cell[2] * stride_z] != 0) {
			Vector3 normal;
			if (axis >= 0) {
				normal[axis] = step[axis] != 0 ? -(real_t)step[axis] : -(real_t)(d[axis] > 0.0 ? 1.0 : (d[axis] < 0.0 ? -1.0 : 0.0));
			} else {
				normal = -Vector3((real_t)d[0], (real_t)d[1], (real_t)d[2]).normalized();
			}
			out.push_back(t);
			out.push_back(Vector3i(cell[0], cell[1], cell[2]));
			out.push_back(normal);
			return out;
		}
		if (t_max[0] <= t_max[1] && t_max[0] <= t_max[2]) {
			axis = 0;
		} else if (t_max[1] <= t_max[2]) {
			axis = 1;
		} else {
			axis = 2;
		}
		t = (double)t_max[axis];
		if (t > t_exit) {
			return out;
		}
		cell[axis] += step[axis];
		if (cell[axis] < 0 || cell[axis] >= sz[axis]) {
			return out;
		}
		t_max[axis] += t_delta[axis];
	}
}


Array VoxelNative::heat_capsule(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_materials,
		const PackedFloat32Array &inv_resist, Dictionary data, Vector3 start, Vector3 direction, double depth,
		double radius, double spread, double gain, double t, double cool, const PackedByteArray &p_parts,
		const PackedFloat32Array &p_part_scale) const {
	PackedInt32Array melted;
	PackedInt32Array touched;
	PackedFloat32Array peaks;
	const uint8_t *cells = p_cells.ptr();
	const bool tagged = !p_materials.is_empty();
	const uint8_t *mats = tagged ? p_materials.ptr() : nullptr;
	const bool scaled = tagged && p_part_scale.size() >= 256 && p_parts.size() == p_cells.size();
	const uint8_t *part_of = scaled ? p_parts.ptr() : nullptr;
	const float *part_scale = scaled ? p_part_scale.ptr() : nullptr;
	const Vector3 end = start + direction * (real_t)depth;
	const Vector3 lo_f = (start.min(end) - Vector3(1, 1, 1) * (real_t)radius).floor();
	const Vector3 hi_f = (start.max(end) + Vector3(1, 1, 1) * (real_t)radius).ceil();
	const Vector3i lo = Vector3i(lo_f).max(Vector3i());
	const Vector3i hi = Vector3i(hi_f).min(size - Vector3i(1, 1, 1));
	const double r2 = radius * radius;
	const double inv_spread2 = 1.0 / (spread * spread);
	const Vector3i dims = chunk_dims(size);
	const int stride_y = size.x, stride_z = size.x * size.y;

	int cur_ci = -1;
	PackedFloat32Array cur;
	float *curp = nullptr;
	double cur_peak = 0.0;
	std::vector<int32_t> touched_index; // per chunk -> slot in touched/peaks
	touched_index.assign((size_t)dims.x * dims.y * dims.z, -1);
	auto store = [&]() {
		if (cur_ci < 0) {
			return;
		}
		data[cur_ci] = cur;
		const int slot = touched_index[cur_ci];
		peaks.set(slot, std::max(peaks[slot], (float)cur_peak));
	};

	for (int z = lo.z; z <= hi.z; z++) {
		for (int y = lo.y; y <= hi.y; y++) {
			const int row = y * stride_y + z * stride_z;
			for (int x = lo.x; x <= hi.x; x++) {
				const int idx = row + x;
				if (cells[idx] == 0) {
					continue;
				}
				const Vector3 v = Vector3((real_t)((double)x + 0.5), (real_t)((double)y + 0.5), (real_t)((double)z + 0.5)) - start;
				const double along = std::clamp((double)v.dot(direction), 0.0, depth);
				const double d2 = (double)(v - direction * (real_t)along).length_squared();
				if (d2 > r2) {
					continue;
				}
				const int ci = (x >> SHIFT) + (y >> SHIFT) * dims.x + (z >> SHIFT) * dims.x * dims.y;
				if (ci != cur_ci) {
					store();
					cur_peak = 0.0;
					cur_ci = ci;
					cur = take_heat(data, ci);
					curp = cur.ptrw();
					if (touched_index[ci] < 0) {
						touched_index[ci] = (int)touched.size();
						touched.push_back(ci);
						peaks.push_back(0.0f);
					}
				}
				const int li = heat_local_index(x, y, z);
				double h = (double)curp[li] * std::exp(-cool * (t - (double)curp[li + 1]));
				double w = std::exp(-d2 * inv_spread2) * std::exp(-along * DEPTH_FADE);
				if (tagged) {
					w *= (double)inv_resist[mats[idx]];
				}
				if (scaled) {
					w *= (double)part_scale[part_of[idx]];
				}
				h += gain * w * (1.0 + PREHEAT_BONUS * h);
				if (h >= 1.0) {
					melted.push_back(idx);
					h = 1.0;
				}
				cur_peak = std::max(cur_peak, h);
				curp[li] = (float)h;
				curp[li + 1] = (float)t;
			}
		}
	}
	store();
	Array out;
	out.push_back(melted);
	out.push_back(touched);
	out.push_back(peaks);
	return out;
}

Array VoxelNative::heat_sphere(const PackedByteArray &p_cells, Vector3i size, const PackedInt32Array &chunk_counts,
		const PackedByteArray &p_materials, const PackedFloat32Array &inv_resist, Dictionary data, Vector3 center,
		double radius, double heat, double t, double cool) const {
	PackedInt32Array melted;
	PackedInt32Array touched;
	PackedFloat32Array peaks;
	Array out;
	const uint8_t *cells = p_cells.ptr();
	const bool tagged = !p_materials.is_empty();
	const uint8_t *mats = tagged ? p_materials.ptr() : nullptr;
	const Vector3i lo = Vector3i((center - Vector3(1, 1, 1) * (real_t)radius).floor()).max(Vector3i());
	const Vector3i hi = Vector3i((center + Vector3(1, 1, 1) * (real_t)radius).ceil()).min(size - Vector3i(1, 1, 1));
	if (lo.x > hi.x || lo.y > hi.y || lo.z > hi.z) {
		out.push_back(melted);
		out.push_back(touched);
		out.push_back(peaks);
		return out;
	}
	const Vector3i dims = chunk_dims(size);
	const int stride_y = size.x, stride_z = size.x * size.y;
	for (int cz = lo.z >> SHIFT; cz <= (hi.z >> SHIFT); cz++) {
		for (int cy = lo.y >> SHIFT; cy <= (hi.y >> SHIFT); cy++) {
			for (int cx = lo.x >> SHIFT; cx <= (hi.x >> SHIFT); cx++) {
				const int ci = cx + cy * dims.x + cz * dims.x * dims.y;
				if (ci >= chunk_counts.size() || chunk_counts[ci] == 0) {
					continue;
				}
				const Vector3i origin = Vector3i(cx, cy, cz) * CHUNK;
				const Vector3i c_lo = origin.max(lo);
				const Vector3i c_hi = (origin + Vector3i(CHUNK - 1, CHUNK - 1, CHUNK - 1)).min(hi);
				bool had_data = false;
				PackedFloat32Array arr = take_heat(data, ci, &had_data);
				float *d = arr.ptrw();
				double peak = 0.0;
				bool any = false;
				for (int z = c_lo.z; z <= c_hi.z; z++) {
					for (int y = c_lo.y; y <= c_hi.y; y++) {
						const int row = y * stride_y + z * stride_z;
						for (int x = c_lo.x; x <= c_hi.x; x++) {
							const int idx = row + x;
							if (cells[idx] == 0) {
								continue;
							}
							const double dist = (double)(Vector3((real_t)((double)x + 0.5), (real_t)((double)y + 0.5), (real_t)((double)z + 0.5)) - center).length();
							if (dist >= radius) {
								continue;
							}
							const int li = heat_local_index(x, y, z);
							double h = (double)d[li] * std::exp(-cool * (t - (double)d[li + 1]));
							const double g = heat * (1.0 - dist / radius) * (tagged ? (double)inv_resist[mats[idx]] : 1.0);
							h += g * (1.0 + PREHEAT_BONUS * h);
							if (h >= 1.0) {
								melted.push_back(idx);
								h = 1.0;
							}
							d[li] = (float)h;
							d[li + 1] = (float)t;
							peak = std::max(peak, h);
							any = true;
						}
					}
				}
				if (had_data || any) {
					data[ci] = arr;
				}
				if (any) {
					touched.push_back(ci);
					peaks.push_back((float)peak);
				}
			}
		}
	}
	out.push_back(melted);
	out.push_back(touched);
	out.push_back(peaks);
	return out;
}

Array VoxelNative::heat_bath(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_materials, Dictionary data,
		int ci, Vector3i origin, Vector3i extent, double base_y, Vector3 y_per_voxel, const PackedFloat64Array &bath,
		const PackedFloat32Array &sub_steps, const PackedFloat32Array &rad_steps, double t, double cool) const {
	const uint8_t *cells = p_cells.ptr();
	const bool tagged = !p_materials.is_empty();
	const uint8_t *mats = tagged ? p_materials.ptr() : nullptr;
	const double surface_y = bath[0];
	const double wetted = bath[1];
	const double submerged_target = bath[2];
	const double depth_target = bath[3];
	const double radiant_target = bath[4];
	const double inv_falloff = bath[5];
	const int stride_y = size.x, stride_z = size.x * size.y;
	const double dx = (double)y_per_voxel.x;
	PackedFloat32Array arr = take_heat(data, ci);
	float *d = arr.ptrw();
	bool any = false;
	double peak = 0.0;
	int submerged_count = 0;
	Vector3i submerged_sum;
	PackedInt32Array melted;
	for (int lz = 0; lz < extent.z; lz++) {
		const int z = origin.z + lz;
		const int lz_bits = lz << (SHIFT * 2);
		for (int ly = 0; ly < extent.y; ly++) {
			const int y = origin.y + ly;
			const int row = y * stride_y + z * stride_z;
			const double row_y = base_y + (double)y_per_voxel.y * ((double)y + 0.5) + (double)y_per_voxel.z * ((double)z + 0.5);
			const int li_row = (ly << SHIFT) + lz_bits;
			for (int lx = 0; lx < extent.x; lx++) {
				const int x = origin.x + lx;
				const int idx = row + x;
				if (cells[idx] == 0) {
					continue;
				}
				const double depth = surface_y - (row_y + dx * ((double)x + 0.5));
				const int li = (lx + li_row) * 2;
				const double stored = (double)d[li];
				const double elapsed = t - (double)d[li + 1];
				double h = elapsed < 1.0 ? stored : stored * std::exp(-cool * elapsed);
				if (depth > 0.0) {
					submerged_count++;
					submerged_sum += Vector3i(x, y, z);
				}
				const int slot = tagged ? mats[idx] : 0;
				if (depth > wetted) {
					h += (submerged_target + depth_target * std::max(depth, 0.0) - h) * (double)sub_steps[slot];
				} else {
					const double target = radiant_target * std::exp(depth * inv_falloff);
					if (target > h) {
						h += (target - h) * (double)rad_steps[slot];
					} else {
						h = stored * std::exp(-cool * elapsed);
					}
				}
				if (h >= 1.0) {
					melted.push_back(idx);
					h = 1.0;
				}
				peak = std::max(peak, h);
				d[li] = (float)h;
				d[li + 1] = (float)t;
				any = true;
			}
		}
	}
	data[ci] = arr;
	Array out;
	out.push_back(melted);
	out.push_back(submerged_count);
	out.push_back(submerged_sum);
	out.push_back(any);
	out.push_back(peak);
	return out;
}

Array VoxelNative::transfer_heat(const Dictionary &data, Vector3i size, const PackedByteArray &p_piece_cells,
		Vector3i piece_size, Vector3i lo, double t, double cool, double cold) const {
	const Vector3i dims = chunk_dims(size);
	const Vector3i piece_dims = chunk_dims(piece_size);
	const uint8_t *piece_cells = p_piece_cells.ptr();
	const Vector3i hi = lo + piece_size; // exclusive
	Dictionary out_data;
	PackedInt32Array touched;
	PackedFloat32Array peaks;
	PackedFloat32Array last;
	std::vector<int32_t> slot_of((size_t)piece_dims.x * piece_dims.y * piece_dims.z, -1);
	std::vector<PackedFloat32Array> arrays;
	std::vector<double> best_heat;
	const Array keys = data.keys();
	for (int k = 0; k < keys.size(); k++) {
		const int ci = keys[k];
		const int plane = dims.x * dims.y;
		const int cz = ci / plane;
		const int rem = ci - cz * plane;
		const int cy = rem / dims.x;
		const int cx = rem - cy * dims.x;
		const Vector3i origin(cx * CHUNK, cy * CHUNK, cz * CHUNK);
		if (origin.x >= hi.x || origin.y >= hi.y || origin.z >= hi.z || origin.x + CHUNK <= lo.x || origin.y + CHUNK <= lo.y || origin.z + CHUNK <= lo.z) {
			continue;
		}
		const PackedFloat32Array src = data[ci];
		const float *s = src.ptr();
		for (int i = 0; i < CHUNK_VOLUME; i++) {
			const double h0 = (double)s[i * 2];
			const double t0 = (double)s[i * 2 + 1];
			if (h0 * std::exp(-cool * (t - t0)) < cold) {
				continue;
			}
			const Vector3i local = origin + Vector3i(i & MASK, (i >> SHIFT) & MASK, i >> (SHIFT * 2)) - lo;
			if (local.x < 0 || local.y < 0 || local.z < 0 || local.x >= piece_size.x || local.y >= piece_size.y || local.z >= piece_size.z) {
				continue;
			}
			if (piece_cells[local.x + local.y * piece_size.x + local.z * piece_size.x * piece_size.y] == 0) {
				continue;
			}
			const int pci = (local.x >> SHIFT) + (local.y >> SHIFT) * piece_dims.x + (local.z >> SHIFT) * piece_dims.x * piece_dims.y;
			if (slot_of[pci] < 0) {
				slot_of[pci] = (int)arrays.size();
				PackedFloat32Array fresh;
				fresh.resize(CHUNK_VOLUME * 2);
				fresh.fill(0.0f);
				arrays.push_back(fresh);
				touched.push_back(pci);
				peaks.push_back(0.0f);
				peaks.push_back(0.0f);
				last.push_back(0.0f);
				best_heat.push_back(-1.0);
			}
			const int slot = slot_of[pci];
			float *d = arrays[slot].ptrw();
			const int li = heat_local_index(local.x, local.y, local.z);
			d[li] = (float)h0;
			d[li + 1] = (float)t0;
			last.set(slot, std::max(last[slot], (float)t0));
			const double now_heat = h0 * std::exp(-cool * (t - t0));
			if (now_heat > best_heat[slot]) {
				best_heat[slot] = now_heat;
				peaks.set(slot * 2, (float)h0);
				peaks.set(slot * 2 + 1, (float)t0);
			}
		}
	}
	for (size_t i = 0; i < arrays.size(); i++) {
		out_data[touched[i]] = arrays[i];
	}
	Array out;
	out.push_back(out_data);
	out.push_back(touched);
	out.push_back(peaks);
	out.push_back(last);
	return out;
}

// --- Bookkeeping ---------------------------------------------------------------------------

Dictionary VoxelNative::count_cells(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_materials,
		const PackedByteArray &p_parts, int material_slots, int part_slots, int coarse_cell) const {
	const uint8_t *cells = p_cells.ptr();
	const bool tagged = material_slots > 0 && !p_materials.is_empty();
	const uint8_t *mats = tagged ? p_materials.ptr() : nullptr;
	const uint8_t *parts = tagged ? p_parts.ptr() : nullptr;
	const Vector3i dims = chunk_dims(size);
	PackedInt32Array chunk_counts;
	chunk_counts.resize((int64_t)dims.x * dims.y * dims.z);
	chunk_counts.fill(0);
	PackedInt32Array material_counts;
	PackedInt32Array part_counts;
	if (tagged) {
		material_counts.resize(material_slots);
		material_counts.fill(0);
		part_counts.resize(part_slots);
		part_counts.fill(0);
	}
	// Bytes, like VoxelBody._coarse_counts: a block holds at most 4^3 voxels.
	PackedByteArray coarse_counts;
	Vector3i coarse_size;
	if (coarse_cell > 1) {
		coarse_size = (size + Vector3i(1, 1, 1) * (coarse_cell - 1)) / coarse_cell;
		coarse_counts.resize((int64_t)coarse_size.x * coarse_size.y * coarse_size.z);
		coarse_counts.fill(0);
	}
	int32_t *cc = chunk_counts.ptrw();
	int32_t *mc = tagged ? material_counts.ptrw() : nullptr;
	int32_t *pc = tagged ? part_counts.ptrw() : nullptr;
	uint8_t *kc = coarse_cell > 1 ? coarse_counts.ptrw() : nullptr;
	int64_t sx = 0, sy = 0, sz = 0;
	int solid = 0;
	int i = 0;
	for (int z = 0; z < size.z; z++) {
		for (int y = 0; y < size.y; y++) {
			for (int x = 0; x < size.x; x++, i++) {
				if (cells[i] == 0) {
					continue;
				}
				cc[(x >> SHIFT) + (y >> SHIFT) * dims.x + (z >> SHIFT) * dims.x * dims.y]++;
				sx += x;
				sy += y;
				sz += z;
				solid++;
				if (tagged) {
					if (mats[i] < material_slots) {
						mc[mats[i]]++;
					}
					if (parts[i] < part_slots) {
						pc[parts[i]]++;
					}
				}
				if (kc) {
					kc[(x / coarse_cell) + (y / coarse_cell) * coarse_size.x + (z / coarse_cell) * coarse_size.x * coarse_size.y]++;
				}
			}
		}
	}
	Dictionary out;
	out["chunk_counts"] = chunk_counts;
	out["sum"] = Vector3i((int32_t)sx, (int32_t)sy, (int32_t)sz);
	out["solid"] = solid;
	out["material_counts"] = material_counts;
	out["part_counts"] = part_counts;
	out["coarse_counts"] = coarse_counts;
	return out;
}

Dictionary VoxelNative::copy_piece(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_materials,
		const PackedByteArray &p_parts, const PackedInt32Array &piece, int coarse_cell, int material_slots,
		int part_slots) const {
	const uint8_t *cells = p_cells.ptr();
	const int stride_y = size.x, stride_z = size.x * size.y;
	Vector3i lo(1 << 30, 1 << 30, 1 << 30);
	Vector3i hi = -lo;
	const int n = (int)piece.size();
	const int32_t *pp = piece.ptr();
	for (int k = 0; k < n; k++) {
		const int idx = pp[k];
		const int z = idx / stride_z;
		const int rem = idx - z * stride_z;
		const int y = rem / stride_y;
		const Vector3i p(rem - y * stride_y, y, z);
		lo = lo.min(p);
		hi = hi.max(p);
	}
	if (coarse_cell > 1 && n > 0) {
		// On the source's block grid, so the piece's blocks line up with the source's.
		lo = Vector3i(lo.x / coarse_cell, lo.y / coarse_cell, lo.z / coarse_cell) * coarse_cell;
	}
	Dictionary out;
	out["lo"] = lo;
	out["hi"] = hi;
	if (n == 0) {
		return out;
	}
	const Vector3i new_size = hi - lo + Vector3i(1, 1, 1);
	const int64_t volume = (int64_t)new_size.x * new_size.y * new_size.z;
	const bool tagged = material_slots > 0 && !p_materials.is_empty();
	PackedByteArray new_cells;
	new_cells.resize(volume);
	new_cells.fill(0);
	PackedByteArray new_materials;
	PackedByteArray new_parts;
	PackedInt32Array material_delta;
	PackedInt32Array part_delta;
	if (tagged) {
		new_materials.resize(volume);
		new_materials.fill(0);
		new_parts.resize(volume);
		new_parts.fill(0);
		material_delta.resize(material_slots);
		material_delta.fill(0);
		part_delta.resize(part_slots);
		part_delta.fill(0);
	}
	uint8_t *nc = new_cells.ptrw();
	uint8_t *nm = tagged ? new_materials.ptrw() : nullptr;
	uint8_t *np = tagged ? new_parts.ptrw() : nullptr;
	const uint8_t *mats = tagged ? p_materials.ptr() : nullptr;
	const uint8_t *parts = tagged ? p_parts.ptr() : nullptr;
	const Vector3i dims = chunk_dims(size);
	Vector3i coarse_size;
	if (coarse_cell > 1) {
		coarse_size = (size + Vector3i(1, 1, 1) * (coarse_cell - 1)) / coarse_cell;
	}
	// Chunk and block deltas in order of first appearance, like the GDScript dictionaries.
	Dictionary chunk_delta;
	Dictionary coarse_delta;
	int64_t sx = 0, sy = 0, sz = 0;
	int count = 0;
	const int dst_stride_y = new_size.x, dst_stride_z = new_size.x * new_size.y;
	for (int k = 0; k < n; k++) {
		const int idx = pp[k];
		const uint8_t value = cells[idx];
		if (value == 0) {
			continue;
		}
		const int z = idx / stride_z;
		const int rem = idx - z * stride_z;
		const int y = rem / stride_y;
		const int x = rem - y * stride_y;
		const int dst = (x - lo.x) + (y - lo.y) * dst_stride_y + (z - lo.z) * dst_stride_z;
		nc[dst] = value;
		if (tagged) {
			nm[dst] = mats[idx];
			np[dst] = parts[idx];
			if (mats[idx] < material_slots) {
				material_delta.set(mats[idx], material_delta[mats[idx]] + 1);
			}
			if (parts[idx] < part_slots) {
				part_delta.set(parts[idx], part_delta[parts[idx]] + 1);
			}
		}
		const int ci = (x >> SHIFT) + (y >> SHIFT) * dims.x + (z >> SHIFT) * dims.x * dims.y;
		chunk_delta[ci] = (int)chunk_delta.get(ci, 0) + 1;
		if (coarse_cell > 1) {
			const int kk = (x / coarse_cell) + (y / coarse_cell) * coarse_size.x + (z / coarse_cell) * coarse_size.x * coarse_size.y;
			coarse_delta[kk] = (int)coarse_delta.get(kk, 0) + 1;
		}
		sx += x;
		sy += y;
		sz += z;
		count++;
	}
	out["cells"] = new_cells;
	out["materials"] = new_materials;
	out["parts"] = new_parts;
	out["chunk_delta"] = chunk_delta;
	out["coarse_delta"] = coarse_delta;
	out["sum"] = Vector3i((int32_t)sx, (int32_t)sy, (int32_t)sz);
	out["count"] = count;
	out["material_delta"] = material_delta;
	out["part_delta"] = part_delta;
	return out;
}

PackedByteArray VoxelNative::cleared(const PackedByteArray &cells, const PackedInt32Array &indices) const {
	PackedByteArray out = cells.duplicate();
	uint8_t *o = out.ptrw();
	const int size = (int)out.size();
	for (int i = 0; i < indices.size(); i++) {
		const int idx = indices[i];
		if (idx >= 0 && idx < size) {
			o[idx] = 0;
		}
	}
	return out;
}

// --- Blasts ----------------------------------------------------------------------------------

PackedInt32Array VoxelNative::solid_neighbours(const PackedByteArray &p_cells, Vector3i size, const PackedInt32Array &indices) const {
	const uint8_t *cells = p_cells.ptr();
	const int stride_z = size.x * size.y;
	std::vector<int32_t> found;
	for (int i = 0; i < indices.size(); i++) {
		const int at = indices[i];
		const int x = at % size.x, y = (at / size.x) % size.y, z = at / stride_z;
		// In the order of VoxelBody._NEIGHBOURS.
		if (x < size.x - 1 && cells[at + 1] != 0) found.push_back(at + 1);
		if (x > 0 && cells[at - 1] != 0) found.push_back(at - 1);
		if (y < size.y - 1 && cells[at + size.x] != 0) found.push_back(at + size.x);
		if (y > 0 && cells[at - size.x] != 0) found.push_back(at - size.x);
		if (z < size.z - 1 && cells[at + stride_z] != 0) found.push_back(at + stride_z);
		if (z > 0 && cells[at - stride_z] != 0) found.push_back(at - stride_z);
	}
	PackedInt32Array out;
	out.resize((int64_t)found.size());
	std::copy(found.begin(), found.end(), out.ptrw());
	return out;
}

PackedInt32Array VoxelNative::cells_in_spheres(const PackedByteArray &p_cells, Vector3i size, const PackedVector4Array &spheres) const {
	const uint8_t *cells = p_cells.ptr();
	std::vector<int32_t> found;
	for (int i = 0; i < spheres.size(); i++) {
		const Vector4 s = spheres[i];
		const double r = s.w, r2 = r * r;
		const int x0 = std::max(0, (int)std::floor(s.x - r)), x1 = std::min(size.x - 1, (int)std::ceil(s.x + r));
		const int y0 = std::max(0, (int)std::floor(s.y - r)), y1 = std::min(size.y - 1, (int)std::ceil(s.y + r));
		const int z0 = std::max(0, (int)std::floor(s.z - r)), z1 = std::min(size.z - 1, (int)std::ceil(s.z + r));
		for (int z = z0; z <= z1; z++) {
			const double dz = z + 0.5 - s.z;
			for (int y = y0; y <= y1; y++) {
				const double dy = y + 0.5 - s.y;
				const int row = size.x * (y + size.y * z);
				for (int x = x0; x <= x1; x++) {
					const double dx = x + 0.5 - s.x;
					if (cells[row + x] != 0 && dx * dx + dy * dy + dz * dz <= r2) {
						found.push_back(row + x);
					}
				}
			}
		}
	}
	std::sort(found.begin(), found.end());
	found.erase(std::unique(found.begin(), found.end()), found.end());
	PackedInt32Array out;
	out.resize((int64_t)found.size());
	std::copy(found.begin(), found.end(), out.ptrw());
	return out;
}

Array VoxelNative::shatter(const PackedByteArray &p_cells, Vector3i size, const PackedByteArray &p_materials,
		const PackedByteArray &p_brittle, Vector3 center, double radius, const PackedVector3Array &sites, double ragged) const {
	Array out;
	if (p_materials.size() != p_cells.size() || p_brittle.size() < 256) {
		out.append(PackedInt32Array());
		return out;
	}
	const uint8_t *cells = p_cells.ptr();
	const uint8_t *materials = p_materials.ptr();
	const uint8_t *brittle = p_brittle.ptr();
	const int x0 = std::max(0, (int)std::floor(center.x - radius)), x1 = std::min(size.x - 1, (int)std::ceil(center.x + radius));
	const int y0 = std::max(0, (int)std::floor(center.y - radius)), y1 = std::min(size.y - 1, (int)std::ceil(center.y + radius));
	const int z0 = std::max(0, (int)std::floor(center.z - radius)), z1 = std::min(size.z - 1, (int)std::ceil(center.z + radius));
	if (x1 < x0 || y1 < y0 || z1 < z0) {
		out.append(PackedInt32Array());
		return out;
	}
	// Labels of the box around the sphere only; -1: in no chunk (or already taken).
	const int w = x1 - x0 + 1, h = y1 - y0 + 1, d = z1 - z0 + 1;
	std::vector<int32_t> label((size_t)w * h * d, -1);
	const auto square = [](double v) { return v * v; };
	for (int z = z0; z <= z1; z++) {
		for (int y = y0; y <= y1; y++) {
			for (int x = x0; x <= x1; x++) {
				const int index = x + size.x * (y + size.y * z);
				if (cells[index] == 0 || brittle[materials[index]] == 0) {
					continue;
				}
				const int64_t hash = ((int64_t)(x >> 1) * 73856093) ^ ((int64_t)(y >> 1) * 19349663) ^ ((int64_t)(z >> 1) * 83492791);
				const double px = x + 0.5 + ((hash & 255) / 255.0 - 0.5) * ragged;
				const double py = y + 0.5 + (((hash >> 8) & 255) / 255.0 - 0.5) * ragged;
				const double pz = z + 0.5 + (((hash >> 16) & 255) / 255.0 - 0.5) * ragged;
				if (square(px - center.x) + square(py - center.y) + square(pz - center.z) > radius * radius) {
					continue;
				}
				int best = -1;
				double best_distance = INFINITY;
				for (int i = 0; i < sites.size(); i++) {
					const Vector3 s = sites[i];
					const double distance = square(px - s.x) + square(py - s.y) + square(pz - s.z);
					if (distance < best_distance) {
						best_distance = distance;
						best = i;
					}
				}
				label[(x - x0) + (size_t)w * ((y - y0) + (size_t)h * (z - z0))] = best;
			}
		}
	}
	const int steps[6] = { -1, 1, -w, w, -w * h, w * h };
	const int global[6] = { -1, 1, -size.x, size.x, -size.x * size.y, size.x * size.y };
	std::vector<uint8_t> member(label.size());
	for (size_t i = 0; i < label.size(); i++) {
		member[i] = label[i] >= 0;
	}
	std::vector<int32_t> chunk;
	std::vector<int32_t> border;
	for (int start = 0; start < (int)label.size(); start++) {
		const int mine = label[start];
		if (mine < 0) {
			continue;
		}
		chunk.clear();
		chunk.push_back(start);
		label[start] = -1;
		for (size_t head = 0; head < chunk.size(); head++) {
			const int at = chunk[head];
			const int x = at % w, y = (at / w) % h, z = at / (w * h);
			const int gx = x0 + x, gy = y0 + y, gz = z0 + z;
			const int index = gx + size.x * (gy + size.y * gz);
			const bool in_grid[6] = { gx > 0, gx < size.x - 1, gy > 0, gy < size.y - 1, gz > 0, gz < size.z - 1 };
			const bool open[6] = { x > 0, x < w - 1, y > 0, y < h - 1, z > 0, z < d - 1 };
			for (int k = 0; k < 6; k++) {
				if (in_grid[k] && cells[index + global[k]] != 0 && !(open[k] && member[at + steps[k]])) {
					border.push_back(index + global[k]);
				}
				if (open[k] && label[at + steps[k]] == mine) {
					label[at + steps[k]] = -1;
					chunk.push_back(at + steps[k]);
				}
			}
		}
		PackedInt32Array indices;
		indices.resize((int64_t)chunk.size());
		int32_t *o = indices.ptrw();
		for (size_t i = 0; i < chunk.size(); i++) {
			const int at = chunk[i];
			o[i] = (x0 + at % w) + size.x * ((y0 + (at / w) % h) + size.y * (z0 + at / (w * h)));
		}
		out.append(indices);
	}
	PackedInt32Array edge;
	edge.resize((int64_t)border.size());
	std::copy(border.begin(), border.end(), edge.ptrw());
	out.append(edge);
	return out;
}

} // namespace voxel
