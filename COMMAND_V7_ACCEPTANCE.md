# Command V7 acceptance

2026-09-19. This pass addresses the requested battlefield behaviors.

## Implemented

- Health markers moved into `unit_markers.gd`, a per-frame camera projection layer. Distance hysteresis keeps bars stable at the detail boundary; the slow roster/minimap refresh no longer controls moving markers.
- `weapon_profiles.gd` separates cyclic rate, magazine capacity, reserve ammunition, reload time and AI burst behavior. Possession and AI use the same clock. Automatic weapons are no longer rendered as one slow shot or an artificial three-round hit.
- Close-range defensive acquisition runs independently of a stale focus target and wakes resting units when an enemy is near. Targeting uses line of sight, armor penetration and a bounded hit-probability model.
- Possession profiles differ for infantry, tank, APC/recon, logistics truck, artillery, AA and aircraft. Readouts include platform health, ammunition, reserve ammunition, reload state and role-specific optics. Aircraft use an assisted `CharacterBody3D` flight controller with takeoff, terrain look-ahead and controllable pitch/yaw/throttle.
- World area is 15.2 x 11.6 km, approximately five times the former area. Both sides now use mirrored 422-unit rosters with identical equipment/specialist composition. Two bases include runways, runway markings and hangars. Villages use curved lanes, randomized setbacks and rotated collision footprints.
- Added CC0 Poly Haven foliage maps, terrain normal maps, an alpha-cutout foliage shader, profiled weapon meshes and sculpted low-poly character parts. Sources and MD5 verification are recorded in `assets/textures/battlefield/SOURCES.md` and `tests/fetch_v7_assets.ps1`.

## Verification

- `tests/check_project_scene.tscn`: project scripts compile successfully.
- `tests/test_command_v7.tscn`: 52 checks passed in the rendered run, including cyclic-rate checks at 20/30/60/144 FPS, reload behavior, equal forces, airfields, organic village rotations, local return fire, possession readouts, aircraft control, nonblank screenshots and per-frame marker redraw.
- Rendered evidence: `build/shots/v7_strategic.png`, `v7_assault.png`, `v7_apc.png`, `v7_attack_plane.png`, `v7_march_markers.png`.
- `tests/benchmark_v7.tscn` on AMD Radeon integrated graphics: paused 33.0 FPS, march 23.4 FPS, full battle 20.6 FPS at 1920x1080 logical viewport. Full battle produced 4,056 shots and 409 confirmed unit losses/kills in 45 seconds. The scene is heavier after the five-times area expansion; the benchmark remains a known performance target rather than a claim of high-end frame rate.

## Scope note

The damage numbers are a calibrated game scale tied to caliber/role/penetration, not literal real-world injury measurements. The visual assets are coherent game-ready procedural/CC0 assets, not a claim of photogrammetric AAA production quality.
