# Testing & verification workflow

Low-cost verification for passenger-seat fitting: offline checks catch config
errors with zero game launches, the `upTune*` console loop tunes one vehicle
live, and one cold-load launch verifies the packaged config. All probe/preview
state is session-only local scene-graph state, pcall-guarded, never persisted
or synced, and a no-op on dedicated servers.

## Environment

| Item | Path |
|---|---|
| Game install | `/games/SteamLibrary/steamapps/common/Farming Simulator 25/` |
| Profile / savegames | `/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/` |
| Game log | `.../FarmingSimulator2025/log.txt` |
| Mod zip (`package.sh` target) | `.../FarmingSimulator2025/mods/FS25_UniversalPassengers.zip` |
| Batch captures | `.../FarmingSimulator2025/modSettings/UniversalPassengers/probe_<stepId>_<view>.png` (views `side`, `front`, `driver`) |

Launch command used in Phase 1:

```sh
steam -applaunch 2300320 autoStartSavegameId <slot>
```

The startup intro video and main menu can require input/click-through before
the save loads; the game window may appear on a different i3 window/workspace.

The developer console is enabled in the profile `game.xml`
(`<development><controls>true</controls></development>` — leave it enabled).
Open it with the key between `Esc` and `1`. `<console enable="true"/>` under
`<logging>` only echoes the log and is not the developer console.

## Dedicated test save recipe

1. Pick a small save slot with an open field (e.g. a copy of `savegame2` as a
   dedicated test slot, not the active play save).
2. Back up both the test save directory and `gameSettings.xml` before editing.
3. Place the configured test vehicles in an open field at known coordinates,
   away from sheds/farm clutter (AI GOTO pathfinding fails in cluttered yards).
4. Keep a known-good open-field AI GOTO target so singleplayer passenger
   testing with a hired worker is repeatable.
5. Restore the save and `gameSettings.xml` from backups after testing.
   `Show Help Menu` must be enabled in `gameSettings.xml` to see the vanilla
   Help Menu and passenger prompt.

## Offline checks before packaging

```sh
python3 tools/validate_config.py
./package.sh
```

`validate_config.py` checks vehicle XML existence/containment, mapping ids
(including `parentFile` chain resolution), `ikSet` template keys, vector
syntax (including `seatOffset`), `attach` values (`deployedParent`,
`anchorParent`, or `componentRoot`), duplicate filenames, redundant
vanilla-passenger entries, vehicle `mode` values, mirror-mode
driver/indoor-camera/exit mappings, active `<seat>` presence, excluded entries
without seats/cluster ids, cluster ids on active entries, identical tuning
attributes within each cluster (mixed attrs fail; unclustered tuned entries
warn), warnings (not failures) for vanilla-passenger parent variants, and
action l10n entries; every check must print `[OK]` and exit 0. A passing run
prints the cluster summary (`64 cluster(s), 72 active vehicle(s)`) and
`[OK] all checks passed (151 vehicle entries)`.
`./package.sh` writes only to the profile `mods/` folder
(`FS25_UniversalPassengers.zip`); do not copy the zip into the repository root
or commit binaries. Verify the packaged `modDesc.xml` version matches the
intended version and `descVersion="117"`.

Offline keeper tools (zero launches, read-only):

```sh
python3 tools/fleet_census.py
python3 tools/seat_audit.py --vehicle data/vehicles/fendt/vario300/vario300.xml
python3 tools/i3d_shapes.py "/games/.../<vehicle>.i3d.shapes" --names
```

`fleet_census.py` must print `[OK] census PASS` with 170 enterable (157 own +
13 parentFile children), 19 vanilla-passenger, 151 in-scope on 139 distinct i3d
rigs, 72 active + 79 excluded config entries, and 0 configured entries outside
the in-scope set. `seat_audit.py` prints candidate cushion/backrest patches in
the component-root frame; `i3d_shapes.py` decodes v10 geometry with 0 unread
shapes on known files. Per-vehicle cluster assignments live in
`config/vehicles.xml` (`cluster="cNN"`).

## Debug preview behavior (`upDebugPreview`)

No mod input actions/bindings are registered. Toggle the preview with the
`upDebugPreview` developer-console command. (`F7` is a GIANTS Engine
development-mode shortcut, Toggle camera; never bind the preview to F7 while
`game.xml` development controls are enabled.)

1. **Near the configured Valtra:** `upDebugPreview` logs
   `debug seat preview: ON -> <vehicle> (1 seat(s), style=<source>)` and shows
   the preview character. Running it again logs
   `debug seat preview: OFF -> <vehicle>` and clears it.
2. **Far from any configured vehicle:** `upDebugPreview` logs only
   `debug seat preview ignored: no vehicle with passenger seats within 20 m`.
   `DEBUG_ACTIVE`, `previewVehicle`, preview updateable, and camera/render state
   are unchanged; no camera weirdness or visual corruption should appear.
3. **Walk away while preview is ON, then run `upDebugPreview`:** the toggle
   turns OFF cleanly using the recorded `Debug.previewVehicle` (not a new range
   lookup), clears its seat characters, and logs
   `debug seat preview: OFF -> <vehicle>`.
4. **In a vehicle without passenger seats / outside range:** behaves like far
   on foot (warning only, no state change unless a recorded preview is on).
5. The preview style chain is vehicle user style → local player style → random
   helper style.

## Placement tuning loop (§3.1)

1. Package (`./package.sh`), launch the test save (e.g. slot 3), walk to the
   Valtra, and run `upDebugPreview` in the developer console to show the
   preview.
2. Console: `upTuneStart` (optionally `upTuneStart <seatIndex>`) binds to the
   occupied or nearest injected vehicle within 20 m.
3. Choose a config-attribute target: `upTuneTarget rootOffset`, then adjust
   with `upTuneNudge rootOffset 0 -0.05 0` or
   `upTuneSet rootOffset -0.1 -0.1 0.07`. Other vector targets:
   `characterRotation`, `cameraOffset`, `cameraRotation`, `ikLeftArmOffset`,
   `ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
   `ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
   `ikRightFootRotation`. Changes apply live and refresh seat IK chains.
4. Check the hat/roof clearance from driver indoor, passenger indoor, and
   exterior views; watch the trade-off that lowering `rootOffset` also lowers
   feet/legs. Compensate with IK foot/arm offsets if feet float.
5. `upTunePrint` (or `upTuneDone`) logs
   `TUNE DONE <vehicle> seat <n>: <attr>="..." ...`. Grep only `TUNE` lines.
6. Transcribe the tuned values into `config/vehicles.xml` (both Valtra entries
   as applicable) and run `python3 tools/validate_config.py`.
7. `./package.sh`, relaunch the save once (cold load), confirm the pose, and
   run `upTestRun`; the `[UPTEST]` blocks must report PASS.

Current tuned Valtra values in `config/vehicles.xml`:
`rootOffset="-0.1 -0.1 0.07"`, `ikLeftArmOffset="0.12 0.21 0.25"`,
`ikRightArmOffset="-0.12 0.21 0.25"`, `ikLeftFootOffset="0.16 -0.43 0.34"`,
`ikRightFootOffset="-0.11 -0.43 0.34"`, `characterRotation="0 0 0"` for T-Series
and `"5 0 0"` for S-Series.

Fast path when a user dictates values: run one `upTuneSet`/`upTuneNudge` and
read one log line. Tuning writes only local scene-graph state; nothing is
persisted or synced.

## Visibility loop (§3.2, Stage B)

Session-only behavior in `src/SeatInjector.lua`: for injected vehicles only,
while the local player is seated as a passenger
(`spec_enterablePassenger.passengerEntered == true`), the vehicle's driver
character `characterCameraMinDistance` is lowered to
`min(original, 0.1)`; it is restored to the original otherwise. Logs use
`driver visibility fallback: <role> view cameraMinDistance=<value> (session-only)
for <vehicle>`.

Measured multiplayer results:

- Vanilla control vehicles (Mack Anthem, Kubota RTV, Škoda) with two players
  were mutually visible.
- Valtra T/S with two players: driver and passenger were mutually visible from
  indoor cameras.
- Driver camera regression fixed; no near-plane clipping observed.
- Vanilla game files are untouched.

Verify by repeating: rider control in a vanilla passenger vehicle, then driver
and passenger in the Valtra, checking both indoor views and the driver's own
camera; grep `[UniversalPassengers]` for the visibility-role lines.

## Scripted batch capture (`upScaleProbeBatch`)

The console-only batch path in `src/ScaleProbe.lua` captures static PNGs from
the deterministic inspect camera.

1. Near the configured vehicle, open the console and run `upScaleProbeBatch`.
   The probe enables preview if needed and restores the previous preview state
   on finish.
2. It waits up to 15000 ms for a passenger character model (style-ready
   preferred; after `PREPARE_STYLE_GRACE_MS=5000` proceeds with model-only
   readiness).
3. For each `ScaleProbe.STEPS` entry (default `{{id = "baseline"}}`), optional
   `step.apply(step, ctx)` runs under pcall, then the probe holds for
   `HOLD_MS=3000` and captures fixed views `side`, `front`, `driver` after
   `SCREENSHOT_DELAY_MS=1500` each to
   `modSettings/UniversalPassengers/probe_<stepId>_<view>.png`.
4. Capture uses `renderScreenshot` (1920×1080 png) with `saveScreenshot`
   fallback; validation is asynchronous (`SCREENSHOT_VALIDATE_MS=2500`) using
   `fileExists` and optional `getFileSize`. `io.open` is never called.
5. Grep `[UPPROBE]` lines: start line (`start vehicle=... preview=...
   steps=... views=side,front,driver`), `capture <id> in 3..2..1`, per-shot
   `screenshot <id> view=<view> result=ok|fail method=... size=... path=...
   activeCam=...`, `summary: screenshots=OK|FAIL (ok=<n>, failed=<n>)`, and
   `done ...`. Zero valid captures logs `INVALID (no valid visual evidence)`.
   A capture run with zero valid PNGs is INVALID — fix the test and re-run; do
   not descope from an INVALID run.
6. For a new variant, edit `ScaleProbe.STEPS` (e.g. add an entry with `id` and
   an `apply(step, ctx)` callback that adjusts local scene-graph state);
   `ctx` carries `vehicle`, `seatIndex`, `seat`, `vehicleCharacter`,
   `playerModel`, `anchorNode`, `rig`, `stepIndex`, `views`.

If inspect camera preparation fails, the log has
`screenshots unavailable: inspect camera not verified active (...)`; check the
`TUNE inspect camera ...` line for active/expected/linked/camPos/dir/source/fov.

## Offline pixel diff (`tools/probe_diff.py`)

```sh
python3 tools/probe_diff.py <baseline.png> <candidate.png> [more.png ...]
```

Loads RGB, resizes to 320×180, computes per-pixel max-channel absolute
difference, thresholds at 12, and prints percent changed plus changed bounding
box per candidate (`bbox=none` when identical). Missing/unreadable files print
an error and exit nonzero. Example on existing evidence captures:

```sh
python3 tools/probe_diff.py \
  "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/modSettings/UniversalPassengers/probe_V0_side.png" \
  "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/modSettings/UniversalPassengers/probe_V1_side.png"
```

## Console commands (developer console)

| Command | Purpose |
|---|---|
| `upTuneStart [seatIndex]` | Bind tuning to occupied or nearest injected vehicle (default seat 1) |
| `upTuneTarget <mode>` | Select tuning target by config attribute name |
| `upTuneSet <mode> <x> <y> <z>` | Set target to absolute config-space values |
| `upTuneNudge <mode> <dx> <dy> <dz>` | Add config-space deltas |
| `upTunePrint` | Log `TUNE DONE` line(s) |
| `upTuneDone` | Alias for `upTunePrint` |
| `upTuneInspect [on\|off\|toggle] [x y z]` | Toggle deterministic inspect camera, optional seat offset |
| `upDebugPreview` | Toggle the passenger seat debug preview character(s) |
| `upDebugDumpCharacter` | Dump targeted preview character node tree (name, translation, scale, visibility; depth 10) |
| `upTestRun` | Run self-test over configured vehicles in the mission |
| `upScaleProbeBatch` | Run scripted batch capture |

## Inspect camera

`upTuneInspect` (and internal capture preparation) creates one temporary
`up_inspect_camera` linked directly under the scene root, verifies the
scene-root linkage and active-camera readback (raw `setCamera` fallback if
needed), deletes it on stop, never persists it, and is disabled on dedicated
servers.

Named views (`Tuning.INSPECT_VIEWS` / `resolveInspectView` / `setInspectView`):

- `side`: offset `{side * 2.2, 0.4, -0.5}`, fov 50, source `profile:side`.
- `front`: offset `{0, 0.4, 2.5}`, fov 50, source `profile:front`.
- `driver`: fov 68; resolves `spec_enterable.cameras` indoor camera
  (`spec_enterable.cameras[index]:indoor`), then i3dMappings
  `indoorCamera1` / `indoorCamera` / `indoorCamera2`, then `playerSkin` + head
  offset (`i3dMappings:playerSkin+head`), then fallback offset
  `{-side * 0.65, 0.9, -0.1}` (`fallback:offset`).

Log line: `TUNE inspect camera view=<view> active=<name> expected=<name>
ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m>
source=<...> fov=<...>`; distance mismatch > 0.3 m warns. Capture refreshes the
pose and re-asserts activation per frame and logs `<stepId> camera reasserted
(active=<name>)` once per step when reassertion occurs.

## Offline config validator

```sh
FS25_GAME_DIR="/games/SteamLibrary/steamapps/common/Farming Simulator 25" \
  python3 tools/validate_config.py
```

Checks vehicle XML existence under `data/vehicles/`, containment in game
`data/vehicles/`, mapping ids in the vehicle or its `parentFile` chain,
`ikSet` template keys, vector syntax including `seatOffset` (3 finite
numbers), `attach` values (`deployedParent` / `anchorParent` /
`componentRoot`; skipped for mirror seats), duplicate filenames,
vanilla-passenger redundancy, vehicle `mode` values (`anchor` /
`mirrorDriver`), mirror-mode `driverMapping` (default `playerSkin`), indoor
camera, exit point and shadow-focus mappings, warnings (not failures) on
`parentFile` variants of vanilla-passenger vehicles, and `input_<action>` l10n
entries. Prints `[OK]`/`[FAIL]` per check and `[WARN]` for parent variants;
exits nonzero on failure.

## Phase 3 offline audit and cluster tuning loop

Offline status (2026-12-24, zero launches): `tools/fleet_census.py` reports 170
enterable vehicles = 157 own `<enterable>` + 13 `parentFile` children, 19
vanilla-passenger, 151 in-scope on 139 distinct i3d rigs, and
`config/vehicles.xml` coverage 151 = 72 active + 79 excluded.
`tools/validate_config.py` passes all checks with cluster summary
`64 cluster(s), 72 active vehicle(s)` and `151 vehicle entries`; all 64
clusters carry tuned values (7 Stage A / Phase 2 + 12 Work Item D batch 1 +
10 Work Item D batch 2 + 8 Work Item D batch 3 + 9 Work Item D batch 4 + 5
Work Item D batch 5 + 7 Work Item D batch 6 + 6 Work Item D batch 7) and
0 clusters are pending representative in-game tuning.
`c33` was split into `c33` (JD 7R), `c63` (JD 8R) and `c64` (JD 8RT) after
batch-1 in-game tuning differed per model. `config/vehicles.xml` is the
authoritative per-vehicle entry/config record. `src/SeatInjector.lua` is
unchanged by tuning; `Config.lua` ignores `cluster` (it reads only named
attributes).

Cluster tuning batch loop (one representative per cluster, base model preferred
over `parentFile` children; ask before editing save/money for vehicles not
already present):

1. Package (`./package.sh`) and cold-load a test save containing the batch
   representatives. For the base-game test slot, buy/lease only the batch
   vehicles; existing Phase 2 representative vehicles (Valtra T, T7/Puma,
   Vario900, Lexion 8900, Deutz series7/8) are already tuned.
2. For each representative, run `upDebugPreview` preview + `upTuneStart`/`upTuneTarget`/
   `upTuneNudge`/`upTuneSet` (or the user's console tuning loop), then
   `upTuneDone`; grep only `TUNE DONE` lines.
3. Transcribe tuned attributes to the representative `<seat>` in
   `config/vehicles.xml`, copy the exact tuning attrs to every member of that
   cluster (keep each member's measured `seatOffset`), and keep `cluster="cNN"`
   on all active entries.
4. Run `python3 tools/validate_config.py` — mixed tuning attrs inside a cluster
   must fail; unclustered active entries are rejected. Package and cold-load
   verify the batch; run `upTestRun` and expect `[UPTEST]` PASS for present
   representatives.
5. Spot-check `upDebugPreview` preview per newly tuned cluster; do not do timed A/B
   alternation or ad-hoc scaling probes (plan §7 rules 1, 2, 11.1).

## Phase 2 mirror-mode test loop

1. `python3 tools/validate_config.py` must end with all checks passed and exit
   0. Config now has 36 `mode="mirrorDriver"` entries with explicit measured
   `seatOffset` values and `ikSet="tractorCab"` / `driverMapping="playerSkin"`,
   plus anchor-mode Valtra T/S and Fendt 900 Vario (`seatCoDriver`,
   `attach="componentRoot"`). Excluded entries must not carry seats.
2. Package and cold-load the test save. Grep `[UniversalPassengers]` for
   `injected ... passenger seat(s) into <vehicle>` for configured vehicles in
   the mission and for `singleplayer unlock active`; anchor and mirror entries
   should both log injection.
3. Run `upTestRun`: each configured vehicle in the mission must log `[UPTEST]`
   PASS for `configEntry`, `registry`, `seatCount`, `available`,
   `rigMappings`, `cameraDistance` (inside vehicle bounds + 2 m) and
   `exitBounds` (+2 m).
4. Use only verified real-seat representatives for visual review, e.g.
   `caseIH/puma` / `newHolland/t7`, `johnDeere/series8R`,
   `claas/lexion8900`, `fendt/vario900` (anchor + `reverseDriving` fold check),
   `krone/bigM450`, and `ropa/tiger6S`. Do not use the rejected no-seat batch
   entries (`manitou/mlt841`, `newHolland/l318`,
   `johnDeere/harvester1270G`, `ponsse/bison`). Use `upDebugPreview` and the
   `upTune*` loop with `rootOffset` (fine-tuning after `seatOffset`) and IK
   offsets, then transcribe tuned `rootOffset`/IK values to
   `config/vehicles.xml`, re-validate, package, and cold-load verify.
5. Confirm the anchor-mode Valtra T/S entries still inject and pass the same
   self-test; `src/SeatInjector.lua` is unchanged.

Cold-load result (2026-12-23, `0.4.0.0` seat-audit revision, save slot 3):
the game logged `Load mod: FS25_UniversalPassengers (Version: 0.4.0.0)`,
`config loaded: 71 vehicle entries`, injection + singleplayer unlock for
`valtra/tSeries`, `newHolland/t7` (mirrorDriver + seatOffset),
`fendt/vario900` (anchor seatCoDriver + componentRoot), and
`claas/lexion8900` (mirrorDriver + seatOffset); excluded no-seat
`manitou/mlt841` and folded-seat `caseIH/patriot50` logged no injection.
`upTestRun` reported all PASS assertions for all 4 present vehicles
(`done: 4 vehicle(s), 0 failed`), including `rigMappings`, `cameraDistance`
(now checked inside vehicle bounds + 2 m; tall combine/tractor cabs legitimately
exceed 3 m from the component root), and `exitBounds`. No mod warnings or
missing-l10n errors were logged.

In-game tuning (2026-12-23, save slot 3): `upTuneDone` values were logged for
`t7.xml`, `vario900.xml`, `lexion8900.xml`, and `series8.xml`.
`manitou/mlt841` and `caseIH/patriot50` were confirmed to have no passenger
injected. The tuned values were transcribed into `config/vehicles.xml`
(`puma`/`t7` and `series7`/`series8` share their respective geometry and tuned
values), with the final Lexion 8900 update (`rootOffset="-0.01 0 0"` and foot
offsets) included in packaged version `0.4.0.1`. See `config/vehicles.xml`
for the configured offsets and tuned values.

## Self-test (`upTestRun`)

Run `upTestRun` after loading the test save. Logs one compact `[UPTEST]` block
per configured vehicle found in the mission:

- config entry matched and H1 registry entry exists;
- seat count matches config and `spec.available == true`;
- every rig mapping resolves and `entityExists` (character, camera, exit, IK);
- camera world position lies within vehicle bounds + 2 m;
- exit point lies within vehicle bounds + 2 m;
- soft/log-only `interactionHelp` check when preview is active and the player
  is near the exit point.

Phase 3 Work Item D batch 1 (2026-12-24) was cold-load verified in save slot 3
(`upTestRun`: 13 vehicles, 0 failed; Ctrl+F7 spot-checks for the 12 tuned
clusters). Batch 2 (2026-12-25) was cold-load verified in save slot 3
(`upTestRun`: 10 vehicles, 0 failed; Ctrl+F7 spot-checks passed after a live
`c32` retune `rootOffset="-0.05 0 0"`, repackaged; the Same Virtus copy target
was not in the save). Batch 3 (2026-12-25) was cold-load verified in save slot
3 (`upTestRun`: 8 vehicles, 0 failed; Ctrl+F7 spot-checks passed for all 8;
`c60` is Zetor CRYSTAL HD, distinct from excluded Crystal 16045). Batch 4
(2026-12-25, combines) was cold-load verified in save slot 3 (`upTestRun`:
10 vehicles, 0 failed; `upDebugPreview` spot-check log entries for
axialFlow150, evion450, cr11; CR11 Gold Edition DLC not owned and AF11 not in
the save, so the `c48` config copies were not in-game spot-checked; `c49`
FR 780 was not tuned). Batch 5 (2026-12-25, remaining combines) was cold-load
verified in save slot 3 (`upTestRun`: 5 vehicles, 0 failed; `upDebugPreview`
spot-check log entry for fr780; MF Beta 7360 AL4 tuning copied to the Fendt
5275 C SL config member, which was not in the save). Batch 6 (2026-12-26,
self-propelled) was cold-load verified in save slot 3 (`upTestRun`: 7
vehicles, 0 failed; `upDebugPreview` spot-checks for all 7). Batch 7
(2026-12-26, final 6 clusters: OXBO AT5105, OXBO BP2140e, OXBO EPD540e, OXBO
MKB-4TR, KRONE BiG M 450, PFANZELT Felix) was cold-load verified in save slot 3
(`upTestRun`: 6 vehicles, 0 failed; `upDebugPreview` spot-checks for all 6).
- **Work Item E final — full-fleet verification (2026-12-26, 0.5.0.0):**
  injected the remaining 64 active vehicles into save slot 3 with
  `tools/inject_fleet.py --remaining --apply` (total 79 vehicle entries:
  72 active + trains/pallet). With the autorun marker present, cold-load
  autorun logged `[UPTEST] autorun marker detected; self-test scheduled after
  mission load`, `[UPTEST] done: 72 vehicle(s), 0 failed`, and `[UPTEST]
  autorun done: done: 72 vehicle(s), 0 failed (ok=true)`: 72 injection lines,
  504 PASS assertions, 0 FAIL lines, 72 log-only `interactionHelp` SKIP lines.
  All 72 active vehicles loaded, including Same Virtus 135 RVShift, Fendt
  5275 C SL, Case IH AF11 and CR11 Gold Edition. No Lua errors or missing
  l10n. The first launch's autoStart landed on the main menu; one controlled
  relaunch loaded save 3; game stopped after result collection and the marker
  removed. `validate_config.py`: 64 clusters, 72 active, 151 entries.
  Packaged as `0.5.0.0`. Seat-audit docs removed; README and this file are the
  retained records.

Historical note: the batch 1-3 records above quote the former Ctrl+F7 preview
hotkey; the preview is now the `upDebugPreview` console command (0.4.3.1,
see Troubleshooting).

## Troubleshooting

- **No Help Menu rows:** enable **Show Help Menu** in game settings. No mod
  input actions are registered in modDesc (the preview is the `upDebugPreview`
  console command); no probe or tuning rows are shown.
- **Missing l10n warnings:** rebuild the zip (`./package.sh`) after editing
  `translations/translation_en.xml`; the validator checks every action has an
  `input_<action>` entry.
- **Old build loaded:** check `log.txt` for the expected `Version:` (0.4.7.0+).
  Builds 0.4.3.0-and-earlier log `debug action registered:
  UP_TOGGLE_DEBUG_SEATS`; 0.4.3.1+ must not log it.
- **Camera jumps to an out-of-world/aerial view on F7:** F7 is the GIANTS
  Engine development-mode `Toggle camera` shortcut while `game.xml`
  development controls are enabled; the mod registers no key binding. Press C
  or TAB to restore a gameplay camera. The preview must not be bound to F7.
- **`upDebugPreview` is ignored:** grep for
  `debug seat preview ignored: no vehicle with passenger seats within 20 m` or
  `no player style available`; move within 20 m of a configured injected
  vehicle with passenger seats. No camera/render state should change when
  ignored.
- **`upDebugPreview` OFF after walking away:** uses the recorded
  `Debug.previewVehicle`; check `debug seat preview: OFF -> <vehicle>`.
- **`upTune*` command reports no session/target:** run `upTuneStart` near the
  injected vehicle; grep `TUNE session bound`; `mode '<attr>' is not available
  on this rig` means the seat has no such target node (e.g. missing IK chain).
- **No `TUNE DONE`:** run `upTunePrint`/`upTuneDone` after binding and grep
  `TUNE DONE`.
- **Preview error:** `debug seat preview failed: ...` indicates seat character
  application threw; applied seats are rolled back and `DEBUG_ACTIVE` restored.
  Character node dump is via `upDebugDumpCharacter`.
- **Batch capture INVALID / screenshots fail:** grep `[UPPROBE]` for
  `screenshots unavailable: inspect camera not verified active`,
  `screenshot <id> view=<view> result=fail ... reason=...`, and
  `done ... INVALID (no valid visual evidence)`. `renderScreenshot` failures
  fall back to `saveScreenshot`. Validation never uses `io.open`; missing
  files fail after the async window and zero-byte detection needs a
  `getFileSize` API. Check `TUNE inspect camera ...` for active/linked/pose.
- **Log discipline:** package once and launch once per experiment; grep
  `log.txt` for `[UniversalPassengers]`, `[UPTEST]`, `TUNE`, and `[UPPROBE]`
  lines only; never dump the whole log. Keep temporary instrumentation
  removable; verify the final zip without it.
