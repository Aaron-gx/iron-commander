# V5: Intelligence, Holographic Command and Direct Control

## Changes

- Tablet: native Godot 3D terrain projection with building outlines, live unit markers, objective rings, UAV coverage, English telemetry, drag rotation and wheel zoom. This is a lightweight separate scene, not another copy of the battle. Rendering stops when closed.
- Intelligence: undiscovered enemies are hidden from world models, distant unit instances, picking, minimap and tablet. Enemy total strength is unknown. Sight is local; UAV reveals a 1,100 m area for 45 seconds, costs 15 credits and has a 35 second cooldown. Indirect target fire now needs observation; blind area bombardment remains available.
- Resources: support credits stay in the top bar; every support option displays price and cooldown and is disabled when unavailable. South bridge still generates supplies after capture.
- Ownership: all 21 ground vehicles/guns belong to companies 1-5. Company 1 includes a tank, recon vehicle, mortar and supply truck. Company 6 remains the specialist infantry reserve. Selecting a company includes its attached equipment.
- Staging area: removed seven obsolete decorative bunker cubes and legacy non-navigable fort props. Functional player-built engineer works remain available.
- Rule AI: initial reconnaissance attack after 8 seconds; subsequent company attacks/flanks at 28 second planning intervals, low-health retreat/rest, reserve response to South Bridge capture. Six path requests per simulation tick. No machine-learning training required. This is a deterministic rules-based opponent, not a learned strategist.
- Roster: separate task-group and company tabs, collapsible companies, vehicle counts, additive selection and per-formation rest/resume. Cross-company preset groups start with leader following disabled. Enabling following supports regrouping and target sharing after a group order; live status shows the leader and recent coordination count. Manual orders, rest, holding artillery and direct control take priority.
- Direct control: every one of the 23 ground-unit roles supports first-person entry. Infantry weapons, gunner optics and support tools share the real unit's health/reload/armor rules. Shots trace terrain/building/unit bounds and use the existing projectile system. Medic/repair/logistics roles perform service actions, not firearm attacks. Death immediately restores the RTS camera and pointer.

## Controls

- Launch the existing root `启动大战场.bat`; restart an already-running old battle to load changes.
- Select one friendly unit, click `接管 / F` or press F. WASD moves infantry. Vehicles use W/S drive and A/D steering. Mouse aims; left mouse fires or services an eligible friendly; right mouse zooms the sight. Esc, Tab or F returns to tactical view. Space pauses.
- Medics require a living, injured, resting infantry target within 150 m and five seconds without damage. Repair vehicles work on resting vehicles; logistics reduces suppression. Dead units cannot be revived.
- Tablet map: drag to rotate, wheel to zoom. Its input cannot move the battlefield camera.

## Verification (2026-09-19)

- `test_command_v5.tscn`: 85 checks passed with the real renderer, including all 23 roles, hidden distant instances, UAV expiry, projectile damage, building obstruction, medic eligibility, shared reload and death recovery.
- `play_command_v5.tscn`: 14 viewport keyboard/mouse interaction checks passed. Captures at 1280x720 and 1920x1080; sampled hologram pixels contain terrain and contacts, projection rotation changes over time, and hidden projection stops rendering.
- Regression suites: V4 26, V3 35, command upgrade 73 and detail acceptance 62 passed. Two old expectations were updated for intentional changes: English limited-intelligence tablet and expanded company attachments.
- `stress_command_v5.tscn`: 120 simulated seconds with no friendly orders. Four enemy waves; 156 enemies crossed into the friendly side; 435 shots, 13 friendly losses, 101 enemy losses. No premature victory. Projectile/particle caps remain respected.
- Stress process peak working set: 770,756,608 bytes, approximately 735 MiB. This is a short-run measurement, not a guarantee for long sessions or other graphics drivers.
- `benchmark_detail.tscn`: approximately 20.3 FPS, worst sampled frame 150 ms, 786 units at the default 1280x720 window. Frame rate still needs optimization.
- Evidence: `build/v5_*.log`; `build/shots/v5_tablet_720.png`, `v5_tablet_1080.png`, `v5_companies.png`, `v5_rifle.png`, `v5_tank.png`.

## Limits

- This is still a procedural-asset prototype, not photorealistic infantry or a finished first-person shooter. Vehicles use optics views, not complete modeled interiors. Aircraft remain support missions, not directly piloted aircraft.
- Fog conceals unit intelligence, not terrain. The current design removes lost contacts rather than maintaining last-known ghost markers. Terrain and building outlines on the tablet are briefing-map data.
- Direct control uses navigation-grid clearance and existing unit bounds, not full rigid-body vehicle physics or a human skeletal hitbox system. Weapons retain the existing reload model rather than an inventory/ammunition economy.
- Verification includes scripted native-window play and accelerated combat, not a human full-campaign playthrough. The legacy detail suite still emits an ObjectDB cleanup warning in headless mode; real-renderer V5 rule/input runs exit cleanly. Headless rendering cannot validate MultiMesh pixel/transform state, so V5 rendering assertions must run without `--headless`.
