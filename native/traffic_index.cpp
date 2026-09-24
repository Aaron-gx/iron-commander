#include "traffic_index.h"

#include <godot_cpp/classes/node3d.hpp>

#include <cmath>

using namespace godot;

namespace {
// Cell size of the traffic grid. MUST match the 64 used by
// tactical_formation.gd (`floori(point.x / 64)`), otherwise the searched cell
// box stops covering the same neighbours and separation decisions drift.
constexpr double TRAFFIC_CELL = 64.0;
/// Extra reach beyond the two radii, matching `_space_free`'s callers.
constexpr double TRAFFIC_REACH_PAD = 24.0;

// Hard safety caps on the searched cell box.
//
// Legitimate reach is at most radius(24) + pad(24) + travel(<=16) = 64, i.e. a
// 3x3 cell box (9 cells). These caps are ~30x the real value, so they never
// fire in a healthy run -- they exist purely so that a garbage input cannot
// turn the nested cell loop into an effectively infinite one.
//
// This is not theoretical: `static_cast<int64_t>(std::floor(NaN))` is undefined
// behaviour and commonly yields INT64_MIN, at which point
// `for (cz = INT64_MIN; cz <= last; cz++)` runs for 2^63 iterations. The
// GDScript version this replaces could not get stuck that way, because
// `floori(NaN)` raises an error instead. Same shape of bug, new blast radius.
constexpr double TRAFFIC_MAX_REACH = 256.0;
constexpr int64_t TRAFFIC_MAX_CELLS = 1024;
} // namespace

TrafficIndex::TrafficIndex() {}
TrafficIndex::~TrafficIndex() {}

void TrafficIndex::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "count"), &TrafficIndex::configure);
	ClassDB::bind_method(D_METHOD("clear"), &TrafficIndex::clear);
	ClassDB::bind_method(D_METHOD("sync_units", "xz", "radii", "active"), &TrafficIndex::sync_units);
	ClassDB::bind_method(D_METHOD("rebuild_from_squads", "squads", "radius_by_kind"),
			&TrafficIndex::rebuild_from_squads);
	ClassDB::bind_method(D_METHOD("unknown_kind_count"), &TrafficIndex::unknown_kind_count);
	ClassDB::bind_method(D_METHOD("set_position", "id", "x", "z"), &TrafficIndex::set_position);
	ClassDB::bind_method(D_METHOD("packed_positions"), &TrafficIndex::packed_positions);
	ClassDB::bind_method(D_METHOD("packed_radii"), &TrafficIndex::packed_radii);
	ClassDB::bind_method(D_METHOD("packed_active"), &TrafficIndex::packed_active);
	ClassDB::bind_method(D_METHOD("build_grid"), &TrafficIndex::build_grid);
	ClassDB::bind_method(D_METHOD("space_free", "id", "px", "pz", "nx", "nz", "travel"),
			&TrafficIndex::space_free);
	ClassDB::bind_method(D_METHOD("grid_cell_count"), &TrafficIndex::grid_cell_count);
	ClassDB::bind_method(D_METHOD("active_count"), &TrafficIndex::active_count);
	ClassDB::bind_method(D_METHOD("invalid_input_count"), &TrafficIndex::invalid_input_count);
	ClassDB::bind_method(D_METHOD("overflow_count"), &TrafficIndex::overflow_count);
}

void TrafficIndex::configure(int64_t count) {
	if (count < 0) {
		count = 0;
	}
	const size_t n = static_cast<size_t>(count);
	x_.resize(n, 0.0f);
	z_.resize(n, 0.0f);
	radii_.resize(n, 0.0f);
	active_.resize(n, 0);
	radius_known_.assign(n, 0);
	active_count_ = 0;
}

void TrafficIndex::clear() {
	std::fill(active_.begin(), active_.end(), 0);
	// Keep the bucket vectors alive: clearing each one retains capacity, while
	// clearing the map itself would free every allocation and force the next
	// build to reallocate ~500 vectors.
	for (auto &entry : grid_) {
		entry.second.clear();
	}
	active_count_ = 0;
}

void TrafficIndex::sync_units(const PackedFloat32Array &xz, const PackedFloat32Array &radii,
		const PackedByteArray &active) {
	const int64_t count = static_cast<int64_t>(active.size());
	if (count <= 0) {
		active_count_ = 0;
		return;
	}
	const size_t n = static_cast<size_t>(count);
	if (x_.size() != n) {
		configure(count);
	}

	const int64_t xz_count = static_cast<int64_t>(xz.size());
	const int64_t radius_count = static_cast<int64_t>(radii.size());
	const float *xz_ptr = xz_count > 0 ? xz.ptr() : nullptr;
	const float *radius_ptr = radius_count > 0 ? radii.ptr() : nullptr;
	const uint8_t *active_ptr = active.ptr();

	int64_t active_total = 0;
	for (int64_t id = 0; id < count; id++) {
		const bool usable = active_ptr[id] != 0;
		active_[static_cast<size_t>(id)] = usable ? 1 : 0;
		if (radius_ptr != nullptr && id < radius_count) {
			radii_[static_cast<size_t>(id)] = radius_ptr[id];
		} else {
			radii_[static_cast<size_t>(id)] = 0.0f;
		}
		// Skipped units keep stale coordinates, exactly like the GDScript
		// version: `bins` never contains them, so they are never read.
		if (usable && xz_ptr != nullptr && id * 2 + 1 < xz_count) {
			x_[static_cast<size_t>(id)] = xz_ptr[id * 2];
			z_[static_cast<size_t>(id)] = xz_ptr[id * 2 + 1];
			active_total++;
		}
	}
	active_count_ = active_total;
}

int64_t TrafficIndex::rebuild_from_squads(const Array &squads, const Dictionary &radius_by_kind) {
	const int64_t count = squads.size();
	if (count <= 0) {
		active_count_ = 0;
		unknown_kind_count_ = 0;
		return 0;
	}
	if (x_.size() != static_cast<size_t>(count)) {
		configure(count);
	}
	std::fill(active_.begin(), active_.end(), 0);

	// Key names cached as STRING_NAME `Variant`s, not `StringName`.
	//
	// Same reasoning as perf_kernels.cpp, and the same measurement drove it:
	// `Dictionary::get()` dispatches through the engine's built-in method table
	// and copies the result out, while a `StringName` would build a `Variant`
	// temporary on every access. Here that showed up as a native guard scan
	// costing more than the equivalent interpreted one. `operator[]` on a const
	// Dictionary returns a reference straight into its storage, and STRING_NAME is
	// the fastest key type inside Godot's own lookup. Missing keys still read as
	// nil, which is what `get(key, Variant())` returned.
	static const Variant key_alive(StringName("alive"));
	static const Variant key_kind(StringName("kind"));
	static const Variant key_node(StringName("node"));
	static const Variant key_traffic_index(StringName("traffic_index"));

	int64_t admitted = 0;
	int64_t unknown_kind = 0;
	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary unit = entry;

		// `unit` is a non-const local, so a plain `unit[key]` picks the NON-const
		// overload: it INSERTS the key when absent and may rehash, invalidating
		// references taken earlier in the same iteration. The cast forces the const
		// overload, which is a pure lookup returning a reference into storage.
		const Dictionary &ro = unit;

		const Variant *alive = ro.has(key_alive) ? &ro[key_alive] : nullptr;
		if (alive == nullptr || alive->get_type() != Variant::BOOL || !static_cast<bool>(*alive)) {
			continue;
		}

		const size_t index = static_cast<size_t>(id);
		if (radius_known_[index] == 0) {
			// First time this unit is seen alive: derive its immutable values
			// once. Kind never changes, and traffic_index is always the unit's
			// own index, so neither needs looking at again.
			const Variant *kind_value = ro.has(key_kind) ? &ro[key_kind] : nullptr;
			if (kind_value == nullptr || (kind_value->get_type() != Variant::STRING && kind_value->get_type() != Variant::STRING_NAME)) {
				unknown_kind++;
				continue;
			}
			const Variant *radius_value = radius_by_kind.has(*kind_value) ? &radius_by_kind[*kind_value] : nullptr;
			if (radius_value == nullptr || (radius_value->get_type() != Variant::FLOAT && radius_value->get_type() != Variant::INT)) {
				// A kind nobody mapped. Skipping is the safe choice, but it must
				// be visible: a silent skip means this unit stops colliding.
				unknown_kind++;
				continue;
			}
			// A negative radius marks "never enters the grid" (aircraft), which
			// the GDScript rebuild expressed as a `continue`.
			radii_[index] = static_cast<float>(static_cast<double>(*radius_value));
			radius_known_[index] = 1;
			// Written once, not once per step, so commit_step() keeps working.
			unit.set(key_traffic_index, id);
		}
		if (radii_[index] < 0.0f) {
			continue;
		}

		const Variant *node_value = ro.has(key_node) ? &ro[key_node] : nullptr;
		Object *object = node_value != nullptr ? static_cast<Object *>(*node_value) : nullptr;
		Node3D *node = Object::cast_to<Node3D>(object);
		if (node == nullptr) {
			continue;
		}
		// Node3D::get_position() is 32-bit real_t, exactly like the GDScript
		// `u.node.position` read it replaces.
		const Vector3 point = node->get_position();

		x_[index] = point.x;
		z_[index] = point.z;
		active_[index] = 1;
		admitted++;
	}

	active_count_ = admitted;
	unknown_kind_count_ = unknown_kind;
	build_grid();
	return admitted;
}

int64_t TrafficIndex::unknown_kind_count() const {
	return unknown_kind_count_;
}

PackedVector2Array TrafficIndex::packed_positions() const {
	const int64_t count = static_cast<int64_t>(x_.size());
	PackedVector2Array out;
	out.resize(count);
	if (count == 0) {
		return out;
	}
	Vector2 *dst = out.ptrw();
	for (int64_t i = 0; i < count; i++) {
		dst[i] = Vector2(x_[i], z_[i]);
	}
	return out;
}

PackedFloat32Array TrafficIndex::packed_radii() const {
	const int64_t count = static_cast<int64_t>(radii_.size());
	PackedFloat32Array out;
	out.resize(count);
	if (count == 0) {
		return out;
	}
	float *dst = out.ptrw();
	for (int64_t i = 0; i < count; i++) {
		// Negative is this class's internal "never enters the grid" marker for
		// aircraft. The GDScript side expects 0 for those (it never reads them,
		// but returning the marker would leak an internal convention).
		dst[i] = radii_[i] < 0.0f ? 0.0f : radii_[i];
	}
	return out;
}

PackedByteArray TrafficIndex::packed_active() const {
	const int64_t count = static_cast<int64_t>(active_.size());
	PackedByteArray out;
	out.resize(count);
	if (count == 0) {
		return out;
	}
	uint8_t *dst = out.ptrw();
	for (int64_t i = 0; i < count; i++) {
		dst[i] = active_[static_cast<size_t>(i)];
	}
	return out;
}


void TrafficIndex::set_position(int64_t id, float x, float z) {
	const size_t index = static_cast<size_t>(id);
	if (id < 0 || index >= x_.size()) {
		return;
	}
	if (active_[index] == 0) {
		return;
	}
	x_[index] = x;
	z_[index] = z;
}

void TrafficIndex::build_grid() {
	// Clear first so stale memberships cannot survive a unit moving cells.
	for (auto &entry : grid_) {
		entry.second.clear();
	}
	for (size_t id = 0; id < active_.size(); id++) {
		if (active_[id] == 0) {
			continue;
		}
		const int64_t key = cell_key(
				cell_of(static_cast<double>(x_[id])),
				cell_of(static_cast<double>(z_[id])));
		grid_[key].push_back(static_cast<int32_t>(id));
	}
}

bool TrafficIndex::space_free(int64_t id, float px, float pz, float nx, float nz, double travel) const {
	const size_t index = static_cast<size_t>(id);
	if (id < 0 || index >= x_.size()) {
		return true;
	}

	// Widen the 32-bit stored radius into 64-bit before adding: GDScript also
	// computes `radii[id] + 24 + travel` in 64-bit.
	const double radius = static_cast<double>(radii_[index]);

	// Input hygiene before anything is fed to floor()/static_cast. A single NaN
	// must not be able to define a loop bound; see the caps above.
	const bool sane = std::isfinite(px) && std::isfinite(pz) && std::isfinite(nx) &&
			std::isfinite(nz) && std::isfinite(travel) && std::isfinite(radius);
	if (!sane) {
		invalid_input_count_++;
		return true; // Treat bad data as "no obstruction" so units cannot freeze.
	}

	const double reach = radius + TRAFFIC_REACH_PAD + travel;
	if (reach < 0.0 || reach > TRAFFIC_MAX_REACH) {
		overflow_count_++;
		return true;
	}

	const int64_t cx_first = cell_of(static_cast<double>(px) - reach);
	const int64_t cx_last = cell_of(static_cast<double>(px) + reach);
	const int64_t cz_first = cell_of(static_cast<double>(pz) - reach);
	const int64_t cz_last = cell_of(static_cast<double>(pz) + reach);

	const int64_t span_x = cx_last - cx_first + 1;
	const int64_t span_z = cz_last - cz_first + 1;
	if (span_x <= 0 || span_z <= 0 || span_x * span_z > TRAFFIC_MAX_CELLS) {
		overflow_count_++;
		return true;
	}

	for (int64_t cz = cz_first; cz <= cz_last; cz++) {
		for (int64_t cx = cx_first; cx <= cx_last; cx++) {
			const auto entry = grid_.find(cell_key(cx, cz));
			if (entry == grid_.end()) {
				continue;
			}
			for (const int32_t other : entry->second) {
				if (other == id) {
					continue;
				}
				const size_t other_index = static_cast<size_t>(other);
				// `clearance` and its square are 64-bit in GDScript, and the
				// square is an exact product rather than a rounded float.
				const double clearance = radius + static_cast<double>(radii_[other_index]);
				const double clearance_sq = clearance * clearance;

				// Vector2::distance_squared_to() is 32-bit real_t in Godot's
				// standard builds, then widened into GDScript's 64-bit float.
				const float dx = nx - x_[other_index];
				const float dz = nz - z_[other_index];
				const double after = static_cast<double>(dx * dx + dz * dz);
				if (after >= clearance_sq) {
					continue;
				}
				const float bx = px - x_[other_index];
				const float bz = pz - z_[other_index];
				const double before = static_cast<double>(bx * bx + bz * bz);
				if (after < before - 0.01) {
					return false;
				}
			}
		}
	}
	return true;
}

int64_t TrafficIndex::grid_cell_count() const {
	int64_t occupied = 0;
	for (const auto &entry : grid_) {
		if (!entry.second.empty()) {
			occupied++;
		}
	}
	return occupied;
}

int64_t TrafficIndex::active_count() const {
	return active_count_;
}

int64_t TrafficIndex::invalid_input_count() const {
	return invalid_input_count_;
}

int64_t TrafficIndex::overflow_count() const {
	return overflow_count_;
}

int64_t TrafficIndex::cell_of(double v) {
	return static_cast<int64_t>(std::floor(v / TRAFFIC_CELL));
}

int64_t TrafficIndex::cell_key(int64_t cx, int64_t cz) {
	return (cx << 32) ^ (cz & 0xffffffffLL);
}
