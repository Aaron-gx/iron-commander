#pragma once

#include <cstdint>
#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace godot {

/// Native kernels for the large-battlefield simulation.
///
/// Why this class exists at all: the simulation keeps ~2500 units in GDScript
/// Dictionaries and touches each of them several times per tick. A GDScript
/// per-unit step costs roughly 8-10 microseconds, almost all of it interpreter
/// and Dictionary-hashing overhead rather than actual work. The same step in
/// native code costs a fraction of that, which is the only way left to move the
/// frame rate without changing gameplay behaviour.
///
/// **The load-bearing rule, learned the hard way by measurement:** native code
/// only pays off when it OWNS A WHOLE LOOP. One GDExtension call costs more than
/// the GDScript work for a single unit, so calling back into native per unit
/// (once per mover, ~1000 times a step) is a net loss -- it was measured making
/// `move_loop` 15% slower. Every kernel here therefore walks the `squads` Array
/// itself and crosses the language boundary a bounded number of times per step,
/// never once per unit.
///
/// Equally important: nothing here owns the data model. Units stay in GDScript
/// Dictionaries and the kernels read/write them through the Variant API, so no
/// game rule or value is duplicated and no caller had to change shape.
class PerfKernels : public RefCounted {
	GDCLASS(PerfKernels, RefCounted)

protected:
	static void _bind_methods();

public:
	PerfKernels();
	~PerfKernels();

	/// Build/handshake marker. Used by the acceptance script to prove the
	/// library actually loaded instead of silently falling back.
	String ping() const;

	/// Trivial arithmetic, so the loading test can distinguish "library loaded"
	/// from "library loaded but the binding table is broken".
	int64_t add(int64_t a, int64_t b) const;

	/// Batch simulation-tier classifier.
	///
	/// This is the first real kernel: the GDScript LOD pass has to decide, for
	/// every unit, how often it is allowed to be simulated, based on its
	/// distance to the camera. Doing it in one native pass over a packed array
	/// removes 2500 interpreted iterations plus their bounds checks.
	///
	/// Distances must be horizontal distances, matching `_flat_distance()` on
	/// the GDScript side. Tier encoding matches the enum used there:
	/// 0 = FULL, 1 = HALF, 2 = QUARTER, 3 = SLEEP.
	PackedInt32Array classify_tiers(const PackedFloat64Array &distances,
			double full_range, double half_range, double quarter_range) const;

	/// Advance weapon timers for every unit that needs it, and report which units
	/// are ready to attempt a shot.
	///
	/// `_step_weapons` was the second-largest block in a simulation step, and the
	/// bulk of it is pure guard evaluation: for each of 2532 units it reads
	/// `alive`, `cooldown`, `reload_remaining`, `target`, `building`, `bombard`
	/// and `possessed` only to conclude that the unit does nothing this tick.
	/// Seven interpreted Dictionary lookups per unit, ~18k per step, for units
	/// that mostly never fire.
	///
	/// The whole scan plus the timer advance moves here. Only the units that
	/// actually reach the shooting branch come back to GDScript, because that
	/// branch needs line-of-sight raycasts, the damage tables and scene-node work
	/// -- all of which stay in GDScript on purpose. The crossing count per step
	/// therefore drops from 2532 to the number of units genuinely firing.
	///
	/// `capacity_by_kind` maps a unit kind to its magazine size, which is all
	/// `Weapons.tick` needs to finish a reload (the rest of the profile is only
	/// used by `consume`, which stays in GDScript).
	///
	/// Returned Dictionary: `{"ticked": int, "candidates": PackedInt32Array}`.
	///
	/// Ordering contract: timers advance in ascending id order and `candidates`
	/// is in ascending id order, so the hit-roll sequence the caller runs
	/// afterwards is bit-identical to the original single-loop version. Moving
	/// "all ticks" ahead of "all shots" is safe because a unit's tick and its
	/// shots only ever touch that unit's own fields.
	Dictionary tick_weapons(const Array &squads, double dt, const Dictionary &capacity_by_kind,
			const PackedStringArray &logistics_kinds, const PackedStringArray &indirect_kinds);

	/// Read the whole "hot field set" of every unit once, and return a checksum.
	///
	/// **This exists to decide a project, not to run in the game.**
	///
	/// The sim keeps units in GDScript Dictionaries, and per simulated step it
	/// touches each unit roughly 46 times across `_move_units` (leading scan + the
	/// `guard_ok` expression), `_step_weapons`, `_combat_step` and the AI passes.
	/// A native SoA store would replace those Dictionary hits with flat-array
	/// reads, but only if the store can be *kept in sync* cheaply.
	///
	/// That is the number this returns. If one native pass over the hot field set
	/// costs about as much as the passes it would replace, then a
	/// "shadow store synced once per step" can never pay, and the only viable
	/// design is to migrate the *writers* too (AI, combat, weapons, movement) --
	/// a different order of magnitude of work. Measure first: guessing this wrong
	/// costs an entire refactor.
	///
	/// Returns `{"units": int, "reads": int, "checksum": float}`. The checksum
	/// folds every field so no read can be optimised away, and matches what the
	/// equivalent GDScript pass computes.
	Dictionary probe_field_pass(const Array &squads) const;

	// ---------------------------------------------------------------------
	// Flat unit store (SoA) for the hot weapon/state fields.
	//
	// Why only these six fields: `probe_field_pass` measured a native read of the
	// 22-field hot set at 7.86 ms per step vs 26.48 ms for the whole simulated
	// step, i.e. the dictionary lookup itself is the cost and a "sync once per
	// step" design eats most of the prize. The store only pays for fields whose
	// *writers* can be routed, so that no per-step sync is ever needed.
	//
	//   alive / possessed     one and two write sites in the whole 3D sim
	//   cooldown / reload / ammo / reserve
	//                         written by the weapon tick (already native) plus four
	//                         event sites outside it
	//
	// Everything else stays in the Dictionary. `resting` has twelve write sites;
	// `moved`, `defend_pause` and `sim_tier` are written per unit inside the hot
	// movement loop, where routing each write through a native call was already
	// measured to cost 15% more than it saves. Those keep being read from the
	// Dictionary -- about twelve of the scan's twenty-two lookups -- which caps
	// this stage's win and is the honest reason the plan is staged at all.
	//
	// The Dictionary stays the interface: every store write also writes the
	// mirrored key, so the thousands of existing GDScript readers need no change
	// at all. Only the handful of writers are routed.
	// ---------------------------------------------------------------------

	/// Allocate the store for `count` units. Safe to call again on scene reload.
	void configure_store(int64_t count);

	int64_t store_size() const;

	/// Hold the `squads` array so store writes can mirror into the Dictionaries.
	void attach_squads(const Array &squads);

	/// True when the store has been configured and attached.
	bool store_ready() const;

	void store_set_alive(int64_t id, bool value);
	void store_set_possessed(int64_t id, bool value);
	void store_set_cooldown(int64_t id, double value);
	void store_set_reload(int64_t id, double value);
	void store_set_ammo(int64_t id, int64_t value);
	void store_set_reserve(int64_t id, int64_t value);

	/// Simulation tier of a unit (0 = full rate .. 3 = sleep), mirroring the
	/// `SimTier` enum on the GDScript side.
	void store_set_tier(int64_t id, int64_t value);
	/// Batch variant for the LOD pass: one crossing for the whole force.
	///
	/// `_update_sim_tier` used to call `store_set_tier` once per unit -- 2532
	/// GDExtension crossings per LOD pass (~3 ms, the very per-unit-call
	/// antipattern the kernels exist to avoid). The pass now fills a
	/// PackedInt32Array and hands it over once.
	void store_set_tier_all(const PackedInt32Array &tiers);
	int64_t store_tier(int64_t id) const;

	bool store_is_alive(int64_t id) const;
	bool store_is_possessed(int64_t id) const;
	double store_cooldown(int64_t id) const;
	double store_reload(int64_t id) const;
	int64_t store_ammo(int64_t id) const;
	int64_t store_reserve(int64_t id) const;

	/// Re-read this unit's store-owned fields from its Dictionary.
	///
	/// The migration's safety valve. A GDScript site that writes one of these
	/// fields directly is a bug the moment the store exists, and finding every
	/// such site by hand is exactly the kind of audit that misses one. Instead the
	/// four known event sites call this, and `store_mismatch_count()` exists so a
	/// missed site shows up as a number rather than as a silent behaviour change.
	void store_refresh_unit(int64_t id);

	/// `store_refresh_unit` for every unit, in one crossing.
	///
	/// Used when the store is (re)built -- at the first simulated step, and again if
	/// the force grows, since reinforcements appended to `squads` would otherwise be
	/// missing from the store. Because the Dictionary is kept current on every store
	/// write, resyncing from it is always safe.
	void store_sync_all();

	/// Number of (unit, field) pairs where store and Dictionary disagree.
	/// Diagnostic only; walks everything, so it is for tests and soak runs.
	int64_t store_mismatch_count() const;

	/// `tick_weapons`, but reading and writing the store instead of the Dictionary
	/// for the six migrated fields.
	///
	/// Kept as a sibling rather than a flag inside `tick_weapons` so the reference
	/// implementation stays intact and the two can be compared in one process --
	/// the only comparison this machine's noise level permits.
	///
	/// `tier_divisors` extends the movement simulation's tiering to weapon timers:
	/// entry `t` is the divisor for tier `t`, and a unit whose tier divisor does not
	/// divide `step_index` is skipped entirely (no timer advance, no firing). Skipped
	/// steps are repaid with `dt * divisor`, so the average cooldown and reload rate
	/// is unchanged -- exactly how `_move_units` keeps average speed while refreshing
	/// positions in batches.
	///
	/// Pass an **empty** `tier_divisors` (or a negative `step_index`) to disable
	/// gating. That is the equivalence switch: with all divisors equal to 1 the gated
	/// and ungated paths must agree step for step, which is what the verification
	/// script asserts.
	///
	/// Why this is safe for gameplay: `_sim_tier_pinned` already forces every unit
	/// with a live target, a building target, or a hit in the last three seconds to
	/// full rate. Distant idle units are the only ones affected, and they are the
	/// half of the force that costs a full scan every step without firing.
	Dictionary tick_weapons_store(const Array &squads, double dt, const Dictionary &capacity_by_kind,
			const PackedStringArray &logistics_kinds, const PackedStringArray &indirect_kinds,
			int64_t step_index, const PackedInt32Array &tier_divisors);

	/// Batch scan + integration for the front half of `_move_units`.
	///
	/// `_move_units` was the single largest block in a simulation step. Its cost
	/// splits into three very different populations:
	///
	///   1. Units tier-skipped this step (simulation LOD): pure `continue`, but
	///      still one interpreted iteration each.
	///   2. "Lite" movers (tier > 1, marching): straight-line integration with
	///      separation / cover / multi-point ground fitting deliberately skipped
	///      -- pure arithmetic on Dictionary-read fields.
	///   3. Full-rate units: the guard expression calls back into GDScript
	///      helpers (`_can_engage`, LOS caches), so their per-unit work stays
	///      in GDScript.
	///
	/// This kernel owns the WHOLE loop for populations 1 and 2 and hands
	/// population 3 back as an id list plus its per-unit `udt` (delta * divisor,
	/// which differs per tier). The caller then runs the existing per-unit
	/// GDScript block for exactly those ids. Crossing count per step: one call
	/// in, one result out -- never per unit.
	///
	/// Behaviour contracts kept:
	///   * Tier gating happens BEFORE the attack-plane check, exactly like the
	///     GDScript loop (skipped planes do not autopilot this step).
	///   * `moved` is written false for every non-skipped non-plane unit before
	///     any branch, `defend_pause` decays unconditionally -- both match the
	///     interpreter's observable dictionary state bit for bit.
	///   * Arrival / queue-pop branches are decided here with the same
	///     conditions; the queue POP itself (it mutates an Array and requests a
	///     route) returns to GDScript as an id list.
	///   * With `lod_active == false` every unit is full-rate, so the returned
	///     `full` list plus the caller's unchanged GDScript block reproduces the
	///     reference loop exactly -- that equivalence is what
	///     tests/verify_move_kernel.gd asserts over 120 steps.
	///
	/// With `lod_active == true` there is ONE accepted, documented deviation:
	/// lite commits are batched before the full-rate pass instead of being
	/// interleaved in id order, so a full-rate mover may see a lite unit's new
	/// traffic position one resolution earlier than before. Tier batching
	/// already changes when units move; this only widens that window inside a
	/// single step, and only for units that skip separation entirely anyway.
	///
	/// `strings` must carry the state strings written by the arrival branch:
	///   "arrived" ("已到达"), "retreat" ("撤退休整"),
	///   "arrived_states" (Array: "移动", "遇敌展开", "推进并还击").
	/// They come from the caller so this file stays ASCII-only (a mismatched
	/// execution charset in the compiler would silently corrupt them).
	///
	/// Returns:
	///   flight     PackedInt32Array  attack_plane ids (caller runs autopilot)
	///   queue      PackedInt32Array  ids whose queued order must be popped
	///   full       PackedInt32Array  ids deferred to the GDScript per-unit block
	///   full_udt   PackedFloat64Array  delta * tier divisor, parallel to `full`
	///   lite       PackedInt32Array  ids that moved on the lite path
	///   lite_xz    PackedFloat32Array  next x,z per lite mover (2 entries each)
	///   lite_h     PackedFloat32Array  heading x,z per lite mover (2 entries each)
	///   lite_udt   PackedFloat64Array  delta * divisor per lite mover
	///   lite_inf   PackedByteArray   1 when the lite mover is infantry
	///   lite_tank  PackedByteArray   1 when the lite mover is a tank kind
	///   gated      int64             units skipped by tier gating (diagnostics)
	///   scanned    int64             units walked (diagnostics)
	Dictionary move_scan(const Array &squads, double dt, int64_t step_index,
			const PackedInt32Array &tier_divisors, bool lod_active,
			const Dictionary &speed_by_kind, const Dictionary &infantry_kinds,
			const Dictionary &tank_kinds, const Dictionary &strings);

private:
	void weapon_tick_store(int64_t id, const Dictionary &unit, double dt,
			const Dictionary &capacity_by_kind);

	Array squads_;
	std::vector<uint8_t> alive_;
	std::vector<uint8_t> possessed_;
	std::vector<double> cooldown_;
	std::vector<double> reload_;
	std::vector<int64_t> ammo_;
	std::vector<int64_t> reserve_;
	std::vector<int64_t> tier_;
};

} // namespace godot
