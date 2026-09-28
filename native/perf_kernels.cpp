#include "perf_kernels.h"

#include <godot_cpp/classes/node3d.hpp>

#include <cstdint>
#include <vector>

using namespace godot;

namespace {

/// Field names, interned once on first use.
///
/// **These MUST be function-local statics, never namespace-scope globals.**
/// A global `StringName` runs its constructor during `DllMain`, before the
/// GDExtension interface exists, and the load fails with Windows error 1114
/// ("DLL initialization routine failed"). That is exactly how this file was
/// first written, and it took the whole extension down with it -- every test in
/// the project failed at load time, not just the new one. Function-local statics
/// initialize lazily on first call, by which point the engine is live.
struct WeaponKeys {
	Variant alive;
	Variant kind;
	Variant cooldown;
	Variant reload;
	Variant ammo;
	Variant reserve;
	Variant target;
	Variant building;
	Variant bombard;
	Variant possessed;
	Variant resting;
	Variant moved;
	Variant sim_tier;
};

const WeaponKeys &weapon_keys() {
	// Keys are `Variant` (STRING_NAME typed), not `StringName`.
	//
	// `Dictionary::operator[]` and `set()` take `const Variant &`, so a StringName
	// member would construct a Variant temporary on *every* field access. Caching
	// the Variant once removes that from the per-unit inner loop, and a
	// STRING_NAME-typed key is also the fast path inside Godot's own lookup.
	static const WeaponKeys keys{
		Variant(StringName("alive")),
		Variant(StringName("kind")),
		Variant(StringName("cooldown")),
		Variant(StringName("reload_remaining")),
		Variant(StringName("ammo")),
		Variant(StringName("reserve")),
		Variant(StringName("target")),
		Variant(StringName("building")),
		Variant(StringName("bombard")),
		Variant(StringName("possessed")),
		Variant(StringName("resting")),
		Variant(StringName("moved")),
		Variant(StringName("sim_tier")),
	};
	return keys;
}

/// Zero-copy field read.
///
/// **Deliberately NOT `Dictionary::get()`.** That path dispatches through the
/// engine's built-in method table and constructs a `Variant` for the default
/// argument plus another for the return value. Measured, it made the weapons
/// guard scan cost **5.45 ms per step** over 2532 units (2.15 us/unit) -- while
/// the far simpler GDScript scan in `_move_units`, on the same units, costs
/// 2.68 ms. The native kernel was slower than the interpreter it replaced.
///
/// `operator[] const` calls `dictionary_operator_index_const` directly and hands
/// back a reference into the dictionary's own storage: no default argument, no
/// return copy, and with the key already a `Variant` there is nothing to
/// construct on either side.
///
/// **Missing keys MUST be checked first.** `operator[] const` does not yield nil
/// for an absent key -- it raises an engine-level error ("Bug: Dictionary::
/// operator[] used when there was no value for the given key ... Please report.").
/// With optional fields like `possessed` that is one error per unit per step,
/// thousands per frame, and the resulting flood makes the game look like it has
/// hung. That was measured here, not assumed.
///
/// `has()` is cheap enough for the check to be worth it: both it and the index
/// are single direct calls into the Variant, whereas `get()` goes through the
/// engine's built-in method table, builds a `Variant` for the default argument
/// and copies the result out.
_FORCE_INLINE_ const Variant *v_field(const Dictionary &source, const Variant &key) {
	if (!source.has(key)) {
		return nullptr;
	}
	return &source[key];
}

/// GDScript truthiness for a Dictionary field.
///
/// The original loop writes `if u.bombard` / `u.get("possessed",false)`, where a
/// missing key is null and null is falsy. Treating "missing" as false here keeps
/// that behaviour instead of inventing a default.
bool v_truthy(const Dictionary &source, const Variant &key) {
	const Variant *value = v_field(source, key);
	if (value == nullptr) {
		return false;
	}
	switch (value->get_type()) {
		case Variant::NIL:
			return false;
		case Variant::BOOL:
			return static_cast<bool>(*value);
		case Variant::INT:
			return static_cast<int64_t>(*value) != 0;
		case Variant::FLOAT:
			return static_cast<double>(*value) != 0.0;
		default:
			return true;
	}
}

/// Numeric field as double.
///
/// GDScript `float` is 64-bit, so everything these kernels compute stays in
/// double. That is the opposite of the traffic kernel, where Vector2/Vector3
/// components are 32-bit real_t and the mixed widths had to be mirrored exactly.
double v_num(const Dictionary &source, const Variant &key, double fallback = 0.0) {
	const Variant *value = v_field(source, key);
	if (value == nullptr) {
		return fallback;
	}
	switch (value->get_type()) {
		case Variant::INT:
			return static_cast<double>(static_cast<int64_t>(*value));
		case Variant::FLOAT:
			return static_cast<double>(*value);
		case Variant::BOOL:
			return static_cast<bool>(*value) ? 1.0 : 0.0;
		default:
			return fallback;
	}
}

/// Mirror of `Weapons.tick()` from weapon_profiles.gd.
void weapon_tick(Dictionary &unit, double dt, const Dictionary &capacity_by_kind) {
	const WeaponKeys &keys = weapon_keys();
	// Retain at most one frame of firing debt, never a backlog from idle time.
	unit.set(keys.cooldown, MAX(-dt, v_num(unit, keys.cooldown) - dt));
	const double reload = v_num(unit, keys.reload);
	if (reload <= 0.0) {
		return;
	}
	const double remaining = MAX(0.0, reload - dt);
	unit.set(keys.reload, remaining);
	if (remaining > 0.0) {
		return;
	}
	// Reload finished: top the magazine up from reserve, capped by capacity.
	const Variant kind = unit.get(keys.kind, Variant());
	const double capacity = v_num(capacity_by_kind, kind, 0.0);
	const int64_t ammo = static_cast<int64_t>(v_num(unit, keys.ammo));
	const int64_t reserve = static_cast<int64_t>(v_num(unit, keys.reserve));
	const int64_t amount = MIN(static_cast<int64_t>(capacity) - ammo, reserve);
	unit.set(keys.ammo, ammo + amount);
	unit.set(keys.reserve, reserve - amount);
}

/// Write one key into `squads[id]`, so the Dictionary stays the readable interface.
///
/// `Dictionary` is a reference type with no copy-on-write, so setting on a local
/// copy mutates the unit every GDScript reader sees. `tick_weapons` already relies
/// on exactly this (and its equivalence tests prove it), so the store mirrors
/// through the same mechanism rather than inventing a second one.
///
/// Deliberately a no-op when the entry is missing or not a Dictionary: the store
/// must never be the thing that creates a field GDScript then trips over.
_FORCE_INLINE_ void mirror_set(const Array &squads, int64_t id, const Variant &key,
		const Variant &value) {
	if (id < 0 || id >= squads.size()) {
		return;
	}
	const Variant entry = squads[id];
	if (entry.get_type() != Variant::DICTIONARY) {
		return;
	}
	Dictionary unit = entry;
	unit.set(key, value);
}

/// Field name of a Variant's type id, folded as a number.
///
/// Used by `probe_field_pass` so string-ish fields (kind/state/stance) are read and
/// folded without allocating: hashing a `String` there would add a heap operation
/// per unit and distort the very measurement this probe exists to take.
_FORCE_INLINE_ double v_type_id(const Dictionary &source, const Variant &key) {
	const Variant *value = v_field(source, key);
	return value == nullptr ? static_cast<double>(Variant::NIL)
							: static_cast<double>(value->get_type());
}

/// The union of fields the per-step loops read, for `probe_field_pass`.
///
/// Kept deliberately explicit rather than derived: the point is to measure a
/// specific, reviewable list. If a field is added here the probe's cost changes,
/// so the list is part of the measurement's definition.
struct HotKeys {
	// Read as booleans by the leading scans and the movement guard.
	Variant alive, possessed, bombard, resting, moved, hold, march, ai_retreat, detailed_ready;
	// Read as numbers.
	Variant sim_tier, cooldown, reload, target, building, waypoint, defend_pause, suppression,
			fuel, formation_pace;
	// Read as strings (folded by type id, see v_type_id).
	Variant kind, state, stance;
};

const HotKeys &hot_keys() {
	static const HotKeys keys{
		Variant(StringName("alive")),
		Variant(StringName("possessed")),
		Variant(StringName("bombard")),
		Variant(StringName("resting")),
		Variant(StringName("moved")),
		Variant(StringName("hold")),
		Variant(StringName("march")),
		Variant(StringName("ai_retreat")),
		Variant(StringName("detailed_ready")),
		Variant(StringName("sim_tier")),
		Variant(StringName("cooldown")),
		Variant(StringName("reload_remaining")),
		Variant(StringName("target")),
		Variant(StringName("building")),
		Variant(StringName("waypoint")),
		Variant(StringName("defend_pause")),
		Variant(StringName("suppression")),
		Variant(StringName("fuel")),
		Variant(StringName("formation_pace")),
		Variant(StringName("kind")),
		Variant(StringName("state")),
		Variant(StringName("stance")),
	};
	return keys;
}

/// Number of fields `probe_field_pass` reads per unit. Kept beside the struct so
/// the two cannot drift apart silently.
constexpr int64_t HOT_FIELD_COUNT = 22;

} // namespace

PerfKernels::PerfKernels() {}
PerfKernels::~PerfKernels() {}

void PerfKernels::_bind_methods() {
	ClassDB::bind_method(D_METHOD("ping"), &PerfKernels::ping);
	ClassDB::bind_method(D_METHOD("add", "a", "b"), &PerfKernels::add);
	ClassDB::bind_method(
			D_METHOD("classify_tiers", "distances", "full_range", "half_range", "quarter_range"),
			&PerfKernels::classify_tiers);
	ClassDB::bind_method(
			D_METHOD("tick_weapons", "squads", "dt", "capacity_by_kind", "logistics_kinds", "indirect_kinds"),
			&PerfKernels::tick_weapons);
	ClassDB::bind_method(D_METHOD("probe_field_pass", "squads"), &PerfKernels::probe_field_pass);

	ClassDB::bind_method(D_METHOD("configure_store", "count"), &PerfKernels::configure_store);
	ClassDB::bind_method(D_METHOD("store_size"), &PerfKernels::store_size);
	ClassDB::bind_method(D_METHOD("attach_squads", "squads"), &PerfKernels::attach_squads);
	ClassDB::bind_method(D_METHOD("store_ready"), &PerfKernels::store_ready);
	ClassDB::bind_method(D_METHOD("store_set_alive", "id", "value"), &PerfKernels::store_set_alive);
	ClassDB::bind_method(D_METHOD("store_set_possessed", "id", "value"), &PerfKernels::store_set_possessed);
	ClassDB::bind_method(D_METHOD("store_set_cooldown", "id", "value"), &PerfKernels::store_set_cooldown);
	ClassDB::bind_method(D_METHOD("store_set_reload", "id", "value"), &PerfKernels::store_set_reload);
	ClassDB::bind_method(D_METHOD("store_set_ammo", "id", "value"), &PerfKernels::store_set_ammo);
	ClassDB::bind_method(D_METHOD("store_set_reserve", "id", "value"), &PerfKernels::store_set_reserve);
	ClassDB::bind_method(D_METHOD("store_set_tier", "id", "value"), &PerfKernels::store_set_tier);
	ClassDB::bind_method(D_METHOD("store_set_tier_all", "tiers"), &PerfKernels::store_set_tier_all);
	ClassDB::bind_method(D_METHOD("store_tier", "id"), &PerfKernels::store_tier);
	ClassDB::bind_method(D_METHOD("store_is_alive", "id"), &PerfKernels::store_is_alive);
	ClassDB::bind_method(D_METHOD("store_is_possessed", "id"), &PerfKernels::store_is_possessed);
	ClassDB::bind_method(D_METHOD("store_cooldown", "id"), &PerfKernels::store_cooldown);
	ClassDB::bind_method(D_METHOD("store_reload", "id"), &PerfKernels::store_reload);
	ClassDB::bind_method(D_METHOD("store_ammo", "id"), &PerfKernels::store_ammo);
	ClassDB::bind_method(D_METHOD("store_reserve", "id"), &PerfKernels::store_reserve);
	ClassDB::bind_method(D_METHOD("store_refresh_unit", "id"), &PerfKernels::store_refresh_unit);
	ClassDB::bind_method(D_METHOD("store_sync_all"), &PerfKernels::store_sync_all);
	ClassDB::bind_method(D_METHOD("store_mismatch_count"), &PerfKernels::store_mismatch_count);
	ClassDB::bind_method(
			D_METHOD("tick_weapons_store", "squads", "dt", "capacity_by_kind", "logistics_kinds",
					"indirect_kinds", "step_index", "tier_divisors"),
			&PerfKernels::tick_weapons_store);
	ClassDB::bind_method(
			D_METHOD("move_scan", "squads", "dt", "step_index", "tier_divisors", "lod_active",
					"speed_by_kind", "infantry_kinds", "tank_kinds", "strings"),
			&PerfKernels::move_scan);
}

String PerfKernels::ping() const {
	return String("perf_kernels ok");
}

int64_t PerfKernels::add(int64_t a, int64_t b) const {
	return a + b;
}

PackedInt32Array PerfKernels::classify_tiers(const PackedFloat64Array &distances,
		double full_range, double half_range, double quarter_range) const {
	const int64_t count = distances.size();
	PackedInt32Array tiers;
	tiers.resize(count);
	if (count == 0) {
		return tiers;
	}

	// Read/write once through raw pointers: indexing a Packed*Array through
	// operator[] would re-enter the same safety checks we are trying to avoid.
	const double *src = distances.ptr();
	int32_t *dst = tiers.ptrw();

	for (int64_t i = 0; i < count; i++) {
		const double distance = src[i];
		// Ordered from the farthest band down, so the common "close to the
		// camera" case costs exactly one comparison.
		int32_t tier = 0;
		if (distance > quarter_range) {
			tier = 3;
		} else if (distance > half_range) {
			tier = 2;
		} else if (distance > full_range) {
			tier = 1;
		}
		dst[i] = tier;
	}
	return tiers;
}

Dictionary PerfKernels::tick_weapons(const Array &squads, double dt,
		const Dictionary &capacity_by_kind, const PackedStringArray &logistics_kinds,
		const PackedStringArray &indirect_kinds) {
	const WeaponKeys &keys = weapon_keys();

	// Kind membership lists. Only ~5 entries each, rebuilt per call: a fraction of
	// a microsecond, and it keeps this method stateless and safe to call from
	// anywhere (including a scene whose kind tables changed at runtime).
	//
	// Deliberately a linear scan rather than a hash set: `std::hash<StringName>`
	// is not enabled, and with five entries a pointer-comparing loop beats
	// hashing anyway. (An earlier draft used std::unordered_set and failed to
	// compile for exactly that reason.)
	std::vector<StringName> logistics;
	logistics.reserve(static_cast<size_t>(logistics_kinds.size()));
	for (int64_t i = 0; i < logistics_kinds.size(); i++) {
		logistics.push_back(StringName(logistics_kinds[i]));
	}
	std::vector<StringName> indirect;
	indirect.reserve(static_cast<size_t>(indirect_kinds.size()));
	for (int64_t i = 0; i < indirect_kinds.size(); i++) {
		indirect.push_back(StringName(indirect_kinds[i]));
	}
	const auto contains = [](const std::vector<StringName> &list, const StringName &kind) {
		for (const StringName &candidate : list) {
			if (candidate == kind) {
				return true;
			}
		}
		return false;
	};

	const int64_t count = squads.size();
	PackedInt32Array candidates;
	int64_t ticked = 0;

	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary unit = entry;
		if (!v_truthy(unit, keys.alive)) {
			continue;
		}

		const bool possessed = v_truthy(unit, keys.possessed);
		// Read the gate fields ONCE instead of twice.
		//
		// The GDScript original reads cooldown/reload/target/building/bombard to
		// decide whether to advance the timers, and then reads cooldown/reload/
		// target/building/bombard AGAIN after the tick. Those five re-reads are
		// pure repetition: nothing between them can change the fields except
		// `weapon_tick`, and it runs only for units that took the first branch.
		// For the ~half of units that take no branch at all this was five
		// Dictionary hashes spent to learn nothing.
		//
		// This is common-subexpression elimination, not a behaviour change: the
		// `needs_tick` branch re-reads the two timers that weapon_tick can move,
		// and target/building/bombard provably cannot move (weapon_tick only
		// touches cooldown, reload_remaining, ammo and reserve).
		const double cooldown_before = v_num(unit, keys.cooldown);
		const double reload_before = v_num(unit, keys.reload);
		const double target = v_num(unit, keys.target, -1.0);
		const double building = v_num(unit, keys.building, -1.0);
		const bool bombard = v_truthy(unit, keys.bombard);
		double cooldown = cooldown_before;
		double reload = reload_before;
		if (cooldown_before > 0.0 || reload_before > 0.0 || target >= 0.0 ||
				building >= 0.0 || bombard || possessed) {
			weapon_tick(unit, dt, capacity_by_kind);
			cooldown = v_num(unit, keys.cooldown);
			reload = v_num(unit, keys.reload);
			ticked++;
		}

		if (possessed || v_truthy(unit, keys.resting)) {
			continue;
		}
		const StringName kind = unit.get(keys.kind, Variant());
		if (contains(logistics, kind)) {
			continue;
		}
		// Membership first: a unit whose kind is not indirect never reads `moved`
		// at all now. Both operands are side-effect free, so the swap is exact.
		if (contains(indirect, kind) && v_truthy(unit, keys.moved)) {
			continue;
		}
		// Checked AFTER the tick above, exactly like the original loop: a unit
		// whose cooldown just ran out must be allowed to fire on the same tick.
		if (cooldown > 0.0 || reload > 0.0) {
			continue;
		}
		if (!bombard && building < 0.0 && target < 0.0) {
			continue;
		}
		candidates.push_back(static_cast<int32_t>(id));
	}

	Dictionary result;
	result["ticked"] = ticked;
	result["candidates"] = candidates;
	return result;
}

Dictionary PerfKernels::probe_field_pass(const Array &squads) const {
	const HotKeys &k = hot_keys();
	const int64_t count = squads.size();
	double checksum = 0.0;
	int64_t units = 0;

	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		// Const so `v_field` takes the const index overload. The non-const one
		// INSERTS missing keys, which would both mutate the sim and make repeated
		// measurements of the same dictionaries incomparable.
		const Dictionary unit = entry;

		double acc = 0.0;
		// Booleans, folded as 1/0 -- the same thing the GDScript control pass does,
		// so the two checksums can be compared for correctness.
		acc += v_truthy(unit, k.alive) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.possessed) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.bombard) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.resting) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.moved) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.hold) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.march) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.ai_retreat) ? 1.0 : 0.0;
		acc += v_truthy(unit, k.detailed_ready) ? 1.0 : 0.0;
		// Numbers, with the same defaults the GDScript loops use.
		acc += v_num(unit, k.sim_tier);
		acc += v_num(unit, k.cooldown);
		acc += v_num(unit, k.reload);
		acc += v_num(unit, k.target, -1.0);
		acc += v_num(unit, k.building, -1.0);
		acc += v_num(unit, k.waypoint);
		acc += v_num(unit, k.defend_pause);
		acc += v_num(unit, k.suppression);
		acc += v_num(unit, k.fuel, 100.0);
		acc += v_num(unit, k.formation_pace, 1.0);
		// Strings, folded by type id (no allocation, see v_type_id).
		acc += v_type_id(unit, k.kind);
		acc += v_type_id(unit, k.state);
		acc += v_type_id(unit, k.stance);

		checksum += acc;
		units++;
	}

	Dictionary result;
	result["units"] = units;
	result["reads"] = units * HOT_FIELD_COUNT;
	result["checksum"] = checksum;
	return result;
}

// ---------------------------------------------------------------------------
// Flat unit store (SoA).
//
// Every setter mirrors into the Dictionary, so readers need no migration; only
// writers do. That asymmetry is the whole reason this stage is tractable: the 3D
// sim has thousands of reads of these fields and a handful of writes.
// ---------------------------------------------------------------------------

void PerfKernels::configure_store(int64_t count) {
	const size_t size = static_cast<size_t>(MAX(static_cast<int64_t>(0), count));
	alive_.assign(size, 0);
	possessed_.assign(size, 0);
	cooldown_.assign(size, 0.0);
	reload_.assign(size, 0.0);
	ammo_.assign(size, 0);
	reserve_.assign(size, 0);
	tier_.assign(size, 0);
}

int64_t PerfKernels::store_size() const {
	return static_cast<int64_t>(alive_.size());
}

void PerfKernels::attach_squads(const Array &squads) {
	squads_ = squads;
}

bool PerfKernels::store_ready() const {
	return !alive_.empty() && squads_.size() == static_cast<int64_t>(alive_.size());
}

void PerfKernels::store_set_alive(int64_t id, bool value) {
	if (id < 0 || id >= static_cast<int64_t>(alive_.size())) {
		return;
	}
	alive_[static_cast<size_t>(id)] = value ? 1 : 0;
	mirror_set(squads_, id, weapon_keys().alive, value);
}

void PerfKernels::store_set_possessed(int64_t id, bool value) {
	if (id < 0 || id >= static_cast<int64_t>(possessed_.size())) {
		return;
	}
	possessed_[static_cast<size_t>(id)] = value ? 1 : 0;
	mirror_set(squads_, id, weapon_keys().possessed, value);
}

void PerfKernels::store_set_cooldown(int64_t id, double value) {
	if (id < 0 || id >= static_cast<int64_t>(cooldown_.size())) {
		return;
	}
	cooldown_[static_cast<size_t>(id)] = value;
	mirror_set(squads_, id, weapon_keys().cooldown, value);
}

void PerfKernels::store_set_reload(int64_t id, double value) {
	if (id < 0 || id >= static_cast<int64_t>(reload_.size())) {
		return;
	}
	reload_[static_cast<size_t>(id)] = value;
	mirror_set(squads_, id, weapon_keys().reload, value);
}

void PerfKernels::store_set_ammo(int64_t id, int64_t value) {
	if (id < 0 || id >= static_cast<int64_t>(ammo_.size())) {
		return;
	}
	ammo_[static_cast<size_t>(id)] = value;
	mirror_set(squads_, id, weapon_keys().ammo, value);
}

void PerfKernels::store_set_reserve(int64_t id, int64_t value) {
	if (id < 0 || id >= static_cast<int64_t>(reserve_.size())) {
		return;
	}
	reserve_[static_cast<size_t>(id)] = value;
	mirror_set(squads_, id, weapon_keys().reserve, value);
}

void PerfKernels::store_set_tier(int64_t id, int64_t value) {
	if (id < 0 || id >= static_cast<int64_t>(tier_.size())) {
		return;
	}
	tier_[static_cast<size_t>(id)] = value;
	mirror_set(squads_, id, weapon_keys().sim_tier, value);
}

void PerfKernels::store_set_tier_all(const PackedInt32Array &tiers) {
	// Deliberately does NOT mirror into the Dictionaries: the GDScript LOD pass
	// has already written `u.sim_tier` for every unit it classified this pass.
	// Mirror-writing 2532 dictionaries here would reintroduce the cost this
	// batch call exists to remove.
	const int64_t count = MIN(tiers.size(), static_cast<int64_t>(tier_.size()));
	const int32_t *src = tiers.ptr();
	for (int64_t i = 0; i < count; i++) {
		tier_[static_cast<size_t>(i)] = static_cast<int64_t>(src[i]);
	}
}

int64_t PerfKernels::store_tier(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(tier_.size()) ? tier_[static_cast<size_t>(id)] : 0;
}

bool PerfKernels::store_is_alive(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(alive_.size()) && alive_[static_cast<size_t>(id)] != 0;
}

bool PerfKernels::store_is_possessed(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(possessed_.size()) &&
			possessed_[static_cast<size_t>(id)] != 0;
}

double PerfKernels::store_cooldown(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(cooldown_.size()) ? cooldown_[static_cast<size_t>(id)] : 0.0;
}

double PerfKernels::store_reload(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(reload_.size()) ? reload_[static_cast<size_t>(id)] : 0.0;
}

int64_t PerfKernels::store_ammo(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(ammo_.size()) ? ammo_[static_cast<size_t>(id)] : 0;
}

int64_t PerfKernels::store_reserve(int64_t id) const {
	return id >= 0 && id < static_cast<int64_t>(reserve_.size()) ? reserve_[static_cast<size_t>(id)] : 0;
}

void PerfKernels::store_refresh_unit(int64_t id) {
	if (id < 0 || id >= static_cast<int64_t>(alive_.size()) || id >= squads_.size()) {
		return;
	}
	const Variant entry = squads_[id];
	if (entry.get_type() != Variant::DICTIONARY) {
		return;
	}
	const Dictionary unit = entry;
	const WeaponKeys &keys = weapon_keys();
	const size_t index = static_cast<size_t>(id);
	alive_[index] = v_truthy(unit, keys.alive) ? 1 : 0;
	possessed_[index] = v_truthy(unit, keys.possessed) ? 1 : 0;
	cooldown_[index] = v_num(unit, keys.cooldown);
	reload_[index] = v_num(unit, keys.reload);
	ammo_[index] = static_cast<int64_t>(v_num(unit, keys.ammo));
	reserve_[index] = static_cast<int64_t>(v_num(unit, keys.reserve));
	tier_[index] = static_cast<int64_t>(v_num(unit, keys.sim_tier));
}

void PerfKernels::store_sync_all() {
	const int64_t count = MIN(squads_.size(), static_cast<int64_t>(alive_.size()));
	for (int64_t id = 0; id < count; id++) {
		store_refresh_unit(id);
	}
}

int64_t PerfKernels::store_mismatch_count() const {
	const WeaponKeys &keys = weapon_keys();
	const int64_t count = MIN(squads_.size(), static_cast<int64_t>(alive_.size()));
	int64_t mismatches = 0;
	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads_[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		const Dictionary unit = entry;
		const size_t index = static_cast<size_t>(id);
		if ((alive_[index] != 0) != v_truthy(unit, keys.alive)) {
			mismatches++;
		}
		if ((possessed_[index] != 0) != v_truthy(unit, keys.possessed)) {
			mismatches++;
		}
		if (cooldown_[index] != v_num(unit, keys.cooldown)) {
			mismatches++;
		}
		if (reload_[index] != v_num(unit, keys.reload)) {
			mismatches++;
		}
		if (ammo_[index] != static_cast<int64_t>(v_num(unit, keys.ammo))) {
			mismatches++;
		}
		if (reserve_[index] != static_cast<int64_t>(v_num(unit, keys.reserve))) {
			mismatches++;
		}
		if (tier_[index] != static_cast<int64_t>(v_num(unit, keys.sim_tier))) {
			mismatches++;
		}
	}
	return mismatches;
}

/// `Weapons.tick`, minus the Dictionary, plus the mirror.
///
/// Byte-for-byte the same arithmetic as `weapon_tick` -- that kernel's equivalence
/// test (`verify_native_weapons`) is what makes this one trustworthy, so any change
/// to the timing rules here has to be made in both places together.
void PerfKernels::weapon_tick_store(int64_t id, const Dictionary &unit, double dt,
		const Dictionary &capacity_by_kind) {
	const WeaponKeys &keys = weapon_keys();
	const size_t index = static_cast<size_t>(id);
	// Retain at most one frame of firing debt, never a backlog from idle time.
	store_set_cooldown(id, MAX(-dt, cooldown_[index] - dt));
	const double reload = reload_[index];
	if (reload <= 0.0) {
		return;
	}
	const double remaining = MAX(0.0, reload - dt);
	store_set_reload(id, remaining);
	if (remaining > 0.0) {
		return;
	}
	// Reload finished: top the magazine up from reserve, capped by capacity.
	const Variant kind = unit.get(keys.kind, Variant());
	const double capacity = v_num(capacity_by_kind, kind, 0.0);
	const int64_t amount = MIN(static_cast<int64_t>(capacity) - ammo_[index], reserve_[index]);
	store_set_ammo(id, ammo_[index] + amount);
	store_set_reserve(id, reserve_[index] - amount);
}

Dictionary PerfKernels::tick_weapons_store(const Array &squads, double dt,
		const Dictionary &capacity_by_kind, const PackedStringArray &logistics_kinds,
		const PackedStringArray &indirect_kinds, int64_t step_index,
		const PackedInt32Array &tier_divisors) {
	const WeaponKeys &keys = weapon_keys();
	const int64_t tier_count = tier_divisors.size();
	const int32_t *divisor_ptr = tier_count > 0 ? tier_divisors.ptr() : nullptr;

	std::vector<StringName> logistics;
	logistics.reserve(static_cast<size_t>(logistics_kinds.size()));
	for (int64_t i = 0; i < logistics_kinds.size(); i++) {
		logistics.push_back(StringName(logistics_kinds[i]));
	}
	std::vector<StringName> indirect;
	indirect.reserve(static_cast<size_t>(indirect_kinds.size()));
	for (int64_t i = 0; i < indirect_kinds.size(); i++) {
		indirect.push_back(StringName(indirect_kinds[i]));
	}
	const auto contains = [](const std::vector<StringName> &list, const StringName &kind) {
		for (const StringName &candidate : list) {
			if (candidate == kind) {
				return true;
			}
		}
		return false;
	};

	const int64_t count = MIN(squads.size(), static_cast<int64_t>(alive_.size()));
	PackedInt32Array candidates;
	int64_t ticked = 0;
	// Reported so the verification script can prove the gate actually skipped work,
	// instead of trusting that a speed-up came from the gate.
	int64_t gated = 0;

	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		// Six fields now come from the flat arrays: alive, possessed, cooldown,
		// reload, ammo, reserve. The rest (`target`, `building`, `bombard`, `kind`,
		// `resting`, `moved`) stay in the Dictionary because their writers are
		// scattered across the AI, and reading six of twenty-two fields is the
		// measured ceiling of this stage.
		if (alive_[static_cast<size_t>(id)] == 0) {
			continue;
		}
		// Tier gating. A skipped unit is not ticked and cannot fire this step; the
		// steps it skipped are repaid by `step_dt` below, so its cooldown and reload
		// advance at the same average rate as a full-rate unit -- the same bargain
		// `_move_units` makes with position batches. `_sim_tier_pinned` keeps every
		// engaged unit at divisor 1, so nothing that is actually fighting is gated.
		int64_t divisor = 1;
		if (divisor_ptr != nullptr && step_index >= 0) {
			const int64_t tier = CLAMP(tier_[static_cast<size_t>(id)],
					static_cast<int64_t>(0), tier_count - 1);
			divisor = divisor_ptr[tier];
			if (divisor > 1 && (step_index % divisor) != 0) {
				gated++;
				continue;
			}
		}
		const double step_dt = dt * static_cast<double>(divisor);
		const Dictionary unit = entry;
		const bool possessed = possessed_[static_cast<size_t>(id)] != 0;
		const double cooldown_before = cooldown_[static_cast<size_t>(id)];
		const double reload_before = reload_[static_cast<size_t>(id)];
		const double target = v_num(unit, keys.target, -1.0);
		const double building = v_num(unit, keys.building, -1.0);
		const bool bombard = v_truthy(unit, keys.bombard);
		double cooldown = cooldown_before;
		double reload = reload_before;
		if (cooldown_before > 0.0 || reload_before > 0.0 || target >= 0.0 ||
				building >= 0.0 || bombard || possessed) {
			weapon_tick_store(id, unit, step_dt, capacity_by_kind);
			cooldown = cooldown_[static_cast<size_t>(id)];
			reload = reload_[static_cast<size_t>(id)];
			ticked++;
		}
		// (result fields assembled below, including the `gated` counter)

		if (possessed || v_truthy(unit, keys.resting)) {
			continue;
		}
		const StringName kind = unit.get(keys.kind, Variant());
		if (contains(logistics, kind)) {
			continue;
		}
		if (contains(indirect, kind) && v_truthy(unit, keys.moved)) {
			continue;
		}
		if (cooldown > 0.0 || reload > 0.0) {
			continue;
		}
		if (!bombard && building < 0.0 && target < 0.0) {
			continue;
		}
		candidates.push_back(static_cast<int32_t>(id));
	}

	Dictionary result;
	result["ticked"] = ticked;
	result["gated"] = gated;
	result["candidates"] = candidates;
	return result;
}

// ---------------------------------------------------------------------------
// move_scan
// ---------------------------------------------------------------------------

namespace {

struct MoveKeys {
	Variant alive;
	Variant possessed;
	Variant sim_tier;
	Variant kind;
	Variant moved;
	Variant defend_pause;
	Variant waypoint;
	Variant path;
	Variant hold;
	Variant march;
	Variant bombard;
	Variant queue;
	Variant pending_route;
	Variant detailed_ready;
	Variant model;
	Variant node;
	Variant ai_retreat;
	Variant resting;
	Variant state;
	Variant formation_pace;
	Variant suppression;
	Variant fuel;
	Variant heading;
};

const MoveKeys &move_keys() {
	// Function-local statics, never namespace-scope globals: a global StringName
	// would construct during DllMain and take the whole extension down (see the
	// WeaponKeys comment at the top of this file).
	static const MoveKeys keys{
		Variant(StringName("alive")),
		Variant(StringName("possessed")),
		Variant(StringName("sim_tier")),
		Variant(StringName("kind")),
		Variant(StringName("moved")),
		Variant(StringName("defend_pause")),
		Variant(StringName("waypoint")),
		Variant(StringName("path")),
		Variant(StringName("hold")),
		Variant(StringName("march")),
		Variant(StringName("bombard")),
		Variant(StringName("queue")),
		Variant(StringName("pending_route")),
		Variant(StringName("detailed_ready")),
		Variant(StringName("model")),
		Variant(StringName("node")),
		Variant(StringName("ai_retreat")),
		Variant(StringName("resting")),
		Variant(StringName("state")),
		Variant(StringName("formation_pace")),
		Variant(StringName("suppression")),
		Variant(StringName("fuel")),
		Variant(StringName("heading")),
	};
	return keys;
}

Node3D *node_of(const Dictionary &unit, const Variant &key) {
	const Variant *value = v_field(unit, key);
	if (value == nullptr) {
		return nullptr;
	}
	Object *object = value->get_type() == Variant::OBJECT ? static_cast<Object *>(*value) : nullptr;
	return Object::cast_to<Node3D>(object);
}

/// The arrival-state writes shared by the early-continue branch and the
/// post-movement check. Mirrors `_move_units` exactly:
///   if u.state in ARRIVED_STATES: u.state = arrived
///   if u.get("ai_retreat", false): resting = hold = true; u.state = retreat
void write_arrival_states(Dictionary &unit, const MoveKeys &keys,
		const Array &arrived_states, const String &arrived_state,
		const String &retreat_state) {
	const Variant *state_value = v_field(unit, keys.state);
	if (state_value != nullptr && arrived_states.has(*state_value)) {
		unit.set(keys.state, arrived_state);
	}
	if (v_truthy(unit, keys.ai_retreat)) {
		unit.set(keys.resting, true);
		unit.set(keys.hold, true);
		unit.set(keys.state, retreat_state);
	}
}

} // namespace

Dictionary PerfKernels::move_scan(const Array &squads, double dt, int64_t step_index,
		const PackedInt32Array &tier_divisors, bool lod_active,
		const Dictionary &speed_by_kind, const Dictionary &infantry_kinds,
		const Dictionary &tank_kinds, const Dictionary &strings) {
	const MoveKeys &keys = move_keys();
	const int64_t tier_count = tier_divisors.size();
	const int32_t *divisor_ptr = tier_count > 0 ? tier_divisors.ptr() : nullptr;

	const String arrived_state = strings.get("arrived", String());
	const String retreat_state = strings.get("retreat", String());
	const Array arrived_states = strings.get("arrived_states", Array());
	static const String plane_kind("attack_plane");

	PackedInt32Array flight_ids;
	PackedInt32Array queue_ids;
	PackedInt32Array full_ids;
	PackedFloat64Array full_udts;
	PackedInt32Array lite_ids;
	PackedFloat32Array lite_xz;
	PackedFloat32Array lite_h;
	PackedFloat64Array lite_udts;
	PackedByteArray lite_inf;
	PackedByteArray lite_tank;
	PackedInt32Array lite_stop_ids;
	PackedFloat64Array lite_stop_udts;

	int64_t gated = 0;
	int64_t scanned = 0;
	const int64_t count = squads.size();

	for (int64_t id = 0; id < count; id++) {
		const Variant entry = squads[id];
		if (entry.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary unit = entry;
		const Dictionary &ro = unit;
		scanned++;

		if (!v_truthy(ro, keys.alive) || v_truthy(ro, keys.possessed)) {
			continue;
		}

		// Tier gating BEFORE the plane check, exactly like the GDScript loop.
		int64_t divisor = 1;
		if (lod_active && divisor_ptr != nullptr) {
			const int64_t tier = static_cast<int64_t>(v_num(ro, keys.sim_tier, 0.0));
			if (tier >= 0 && tier < tier_count) {
				divisor = divisor_ptr[tier];
			}
		}
		if (divisor > 1 && step_index % divisor != 0) {
			gated++;
			continue;
		}

		const Variant *kind_value = v_field(ro, keys.kind);
		if (kind_value == nullptr) {
			// A unit without a kind cannot be classified; defer it whole to
			// GDScript instead of guessing (the interpreter would error there,
			// which is the correct visibility for a data bug).
			full_ids.push_back(static_cast<int32_t>(id));
			full_udts.push_back(dt * static_cast<double>(divisor));
			continue;
		}
		if (*kind_value == plane_kind) {
			flight_ids.push_back(static_cast<int32_t>(id));
			continue;
		}

		unit.set(keys.moved, false);

		// Unconditional write mirrors `u.defend_pause = defense`: the first
		// pass INSERTS the key for every unit, and downstream readers rely on
		// the key existing.
		double defense = v_num(ro, keys.defend_pause, 0.0);
		const double udt = dt * static_cast<double>(divisor);
		defense = MAX(0.0, defense - udt);
		unit.set(keys.defend_pause, defense);

		const int64_t waypoint = static_cast<int64_t>(v_num(ro, keys.waypoint, 0.0));
		PackedVector3Array path;
		const Variant *path_value = v_field(ro, keys.path);
		if (path_value != nullptr && path_value->get_type() == Variant::PACKED_VECTOR3_ARRAY) {
			path = *path_value;
		}
		const int64_t path_size = path.size();

		if (waypoint >= path_size) {
			bool detailed = v_truthy(ro, keys.detailed_ready);
			if (detailed) {
				const Node3D *model = node_of(ro, keys.model);
				detailed = model != nullptr && model->is_visible();
			}
			bool queue_empty = true;
			Array queue_array;
			const Variant *queue_value = v_field(ro, keys.queue);
			if (queue_value != nullptr && queue_value->get_type() == Variant::ARRAY) {
				queue_array = *queue_value;
				queue_empty = queue_array.is_empty();
			}
			if (queue_empty) {
				if (!detailed) {
					// Early-continue arrival branch.
					write_arrival_states(unit, keys, arrived_states, arrived_state, retreat_state);
					continue;
				}
				// Detailed unit: falls through to the guard expression (which
				// fails on waypoint >= path_size) and the post steps. Deferred.
			} else if (!ro.has(keys.pending_route)) {
				// Queued order: the pop mutates an Array and requests a route,
				// both of which stay in GDScript.
				queue_ids.push_back(static_cast<int32_t>(id));
				continue;
			}
			// (queue empty && detailed) or (queue busy && route pending):
			// both land on the post steps in the reference loop.
			full_ids.push_back(static_cast<int32_t>(id));
			full_udts.push_back(udt);
			continue;
		}

		const bool infantry = infantry_kinds.has(*kind_value);
		const bool lite = lod_active && divisor > 1 && !v_truthy(ro, keys.hold) &&
				defense <= 0.0 && v_truthy(ro, keys.march) && !v_truthy(ro, keys.bombard);
		if (!lite) {
			full_ids.push_back(static_cast<int32_t>(id));
			full_udts.push_back(udt);
			continue;
		}

		// ---- lite integration (straight line; separation / cover / multi-point
		// ground fitting are deliberately skipped for non-full tiers, as before).
		const Node3D *node = node_of(ro, keys.node);
		if (node == nullptr) {
			full_ids.push_back(static_cast<int32_t>(id));
			full_udts.push_back(udt);
			continue;
		}
		const Vector3 p = node->get_position();
		Vector3 diff = path[static_cast<int>(waypoint)] - p;
		diff.y = 0;
		// Vector3 maths in 32-bit real_t, widened to double for the scalar
		// comparisons -- the same mixed width the GDScript version produces.
		const double distance = diff.length();
		if (distance < 3.0) {
			unit.set(keys.waypoint, waypoint + 1);
			// The reference loop falls through to the post steps here: the
			// arrival-state check plus the tank turret nudge. States are cheap
			// enough to do here; the nudge needs GDScript node access.
			if (waypoint + 1 >= path_size) {
				write_arrival_states(unit, keys, arrived_states, arrived_state, retreat_state);
			}
			if (tank_kinds.has(*kind_value)) {
				lite_stop_ids.push_back(static_cast<int32_t>(id));
				lite_stop_udts.push_back(udt);
			}
			continue;
		}
		const Vector3 heading = diff / static_cast<real_t>(distance);
		const Variant *speed_value = speed_by_kind.has(*kind_value) ? &speed_by_kind[*kind_value] : nullptr;
		double speed = speed_value != nullptr ? static_cast<double>(*speed_value) : 0.0;
		speed *= v_num(ro, keys.formation_pace, 1.0);
		double travel = speed * (1.0 - v_num(ro, keys.suppression, 0.0) * 0.45) * udt;
		travel = MIN(travel, MIN(distance, 16.0));
		const Vector3 next = p + heading * static_cast<real_t>(travel);
		const double travel_flat = static_cast<double>(Vector2(p.x - next.x, p.z - next.z).length());
		if (travel_flat < 0.01) {
			// The reference loop `continue`s here, skipping the post steps.
			continue;
		}
		if (!infantry) {
			const double fuel = MAX(0.0, v_num(ro, keys.fuel, 100.0) - travel_flat * 0.0005);
			unit.set(keys.fuel, fuel);
		}
		unit.set(keys.heading, heading);
		unit.set(keys.moved, true);
		lite_ids.push_back(static_cast<int32_t>(id));
		lite_xz.push_back(next.x);
		lite_xz.push_back(next.z);
		lite_h.push_back(heading.x);
		lite_h.push_back(heading.z);
		lite_udts.push_back(udt);
		lite_inf.push_back(infantry ? 1 : 0);
		lite_tank.push_back(tank_kinds.has(*kind_value) ? 1 : 0);
	}

	Dictionary result;
	result["flight"] = flight_ids;
	result["queue"] = queue_ids;
	result["full"] = full_ids;
	result["full_udt"] = full_udts;
	result["lite"] = lite_ids;
	result["lite_xz"] = lite_xz;
	result["lite_h"] = lite_h;
	result["lite_udt"] = lite_udts;
	result["lite_inf"] = lite_inf;
	result["lite_tank"] = lite_tank;
	result["lite_stop"] = lite_stop_ids;
	result["lite_stop_udt"] = lite_stop_udts;
	result["gated"] = gated;
	result["scanned"] = scanned;
	return result;
}
