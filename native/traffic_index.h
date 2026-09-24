#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

/// Native spatial index + separation test for unit traffic.
///
/// This mirrors, decision for decision, `tactical_formation.gd`'s
/// `rebuild_traffic` / `commit_step` / `_space_free`. It exists because the
/// separation test runs once per moving unit per simulation step (~1000 calls)
/// and each call scans every neighbour in a 64 m cell box: tens of thousands of
/// interpreted distance comparisons every step, which is the single largest
/// remaining block inside `_move_units`.
///
/// Two invariants are load-bearing and easy to break:
///
/// 1. **Ordering is preserved.** The GDScript version commits each mover's
///    position before the next mover is resolved, so later movers see earlier
///    movers' new positions. This class therefore exposes a per-unit
///    `set_position()` that GDScript calls from `commit_step()`; there is no
///    batched "resolve everything at once" entry point, because that would
///    silently change behaviour.
///
/// 2. **Float width is mirrored exactly.** GDScript `float` is 64-bit, but
///    `Vector2`/`Vector3` components are 32-bit `real_t`, and the comparisons
///    inside `_space_free` mix the two: distances come out of `Vector2` maths
///    (32-bit, then widened), while `clearance * clearance` and `before - 0.01`
///    are computed in 64-bit. Doing everything in `float` here, or letting the
///    compiler contract a multiply-add into an FMA, changes the last bit and can
///    flip a knife-edge separation decision. So: vector ops in `float`,
///    thresholds and comparisons in `double`, and `-ffp-contract=off`.
class TrafficIndex : public RefCounted {
	GDCLASS(TrafficIndex, RefCounted)

protected:
	static void _bind_methods();

public:
	TrafficIndex();
	~TrafficIndex();

	/// Resize the per-unit arrays. Count is the total number of units, alive or
	/// not: ids are unit indices, so the arrays must stay index-addressable.
	void configure(int64_t count);

	/// Zero the active flags and the grid, keeping capacity.
	void clear();

	/// Replace the whole per-unit snapshot in one call.
	///
	/// `xz` is [x0, z0, x1, z1, ...] with 2 * count entries, `radii` has count
	/// entries, and `active` has count bytes (0 = dead / aircraft, excluded from
	/// the grid exactly like `rebuild_traffic`'s `continue`).
	///
	/// Passing packed arrays instead of calling a setter per unit keeps the
	/// per-step GDScript cost to a few cheap packed writes per unit rather than
	/// a native call per unit.
	void sync_units(const PackedFloat32Array &xz, const PackedFloat32Array &radii,
			const PackedByteArray &active);

	/// Rebuild everything by walking the GDScript `squads` Array directly.
	///
	/// This is the pattern that actually pays off, and it is the opposite of what
	/// the first attempt did. Packing 2500 units into packed arrays from
	/// GDScript costs a full interpreted pass every step (~5 ms measured), which
	/// completely cancelled the native inner-loop saving. Walking the Array here
	/// instead means C++ hash lookups and direct Node3D calls replace interpreter
	/// overhead, with **no marshalling at all and no change to the data model**.
	///
	/// `radius_by_kind` maps every unit kind to its collision radius, with a
	/// negative value meaning "never enters the grid" (aircraft). Any kind
	/// missing from the map is also skipped, and counted in
	/// `unknown_kind_count()` so such a gap can never pass unnoticed.
	///
	/// Also refreshes each admitted unit's `traffic_index`, matching what the
	/// GDScript rebuild did.
	///
	/// Returns the number of units admitted to the grid.
	int64_t rebuild_from_squads(const Array &squads, const Dictionary &radius_by_kind);

	/// Live position update, called from `commit_step()`. Positions are live
	/// between grid rebuilds; grid membership is not -- showing the same
	/// staleness the GDScript version has.
	void set_position(int64_t id, float x, float z);

	/// Bulk exporters for the GDScript-side fallback queries.
	///
	/// These exist so the caller never has to call back in per unit: measured
	/// cost of a GDExtension call is larger than the GDScript work for a single
	/// unit, so per-unit callbacks lose money outright. Handing back two whole
	/// arrays once per step keeps the entire per-unit workload on whichever side
	/// owns the loop, and a Packed array assignment is a refcount move, not a
	/// copy, so the return trip is effectively free.
	PackedVector2Array packed_positions() const;
	PackedFloat32Array packed_radii() const;

	/// Which slots are actually in the grid (alive, mapped kind, on the ground).
	///
	/// Why the caller needs this: `packed_radii()` deliberately maps the internal
	/// "never enters the grid" marker to 0, but a unit that was admitted and then
	/// DIED keeps its positive radius, and its coordinates go stale. A caller
	/// rebuilding a cell index from the flat arrays alone would happily insert
	/// that corpse, and a phantom neighbour is not harmless -- it can block a
	/// live unit's move and make the native path disagree with the GDScript one,
	/// which skips dead units explicitly (`if not u.alive: continue`).
	///
	/// Handing back the predicate is far cheaper than letting the caller re-read
	/// `alive` out of 2500 Dictionaries to recover information this class
	/// already computed.
	PackedByteArray packed_active() const;

	/// Rebuild the uniform grid from the current positions. Cell size and the
	/// floor() rounding match `rebuild_traffic` (floor(v / 64)).
	void build_grid();

	/// The separation test itself: true when the move from (px,pz) to (nx,nz) is
	/// allowed for unit `id`.
	///
	/// `travel` must be the same value GDScript passed to `separated_step`,
	/// because it widens the searched cell box through
	/// `reach = radii[id] + 24 + travel`.
	bool space_free(int64_t id, float px, float pz, float nx, float nz, double travel) const;

	/// Diagnostics.
	int64_t grid_cell_count() const;
	int64_t active_count() const;
	/// Number of space_free() calls rejected because an input was NaN/inf.
	/// Must stay 0 in a healthy run; a non-zero value means something upstream
	/// produced bad coordinates and separation was skipped for those units.
	int64_t invalid_input_count() const;
	/// Number of space_free() calls whose searched cell box exceeded the safety
	/// cap. Must stay 0; a non-zero value means the loop bound was clamped
	/// instead of being allowed to run away.
	int64_t overflow_count() const;
	/// Units skipped by the last rebuild_from_squads() because their kind was
	/// absent from `radius_by_kind`. Must stay 0: a non-zero value means a unit
	/// silently stopped colliding with anything.
	int64_t unknown_kind_count() const;

private:
	/// floor(v / 64) in 64-bit, matching GDScript's floori(point.x / 64).
	static int64_t cell_of(double v);
	/// Pack a (cx, cz) cell pair into one key. Both may be negative.
	static int64_t cell_key(int64_t cx, int64_t cz);

	std::vector<float> x_;
	std::vector<float> z_;
	std::vector<float> radii_;
	/// Per-unit "radius_ and traffic_index_ are already final" flags.
	///
	/// Both values are immutable for a unit's lifetime (kind never changes, and
	/// traffic_index is always the unit's own array index), so they only need to
	/// be derived once. Without this, every rebuild paid a String hash per unit
	/// for the kind lookup plus a Dictionary write per unit for traffic_index --
	/// 2500 of each, every single step.
	std::vector<uint8_t> radius_known_;
	std::vector<uint8_t> active_;
	std::unordered_map<int64_t, std::vector<int32_t>> grid_;
	int64_t active_count_ = 0;
	// mutable: space_free() is const but still counts pathologies, so tests can
	// assert on these without giving up const-correctness on the query itself.
	mutable int64_t invalid_input_count_ = 0;
	mutable int64_t overflow_count_ = 0;
	int64_t unknown_kind_count_ = 0;
};

} // namespace godot
