# Testing & verification workflow

Offline checks catch configuration errors without launching the game. Live
verification uses the `upTune*` console loop and one cold-load launch of the
packaged mod. Preview, tuning, and capture state is session-only local
scene-graph state, protected via `UP.safeCall`, never persisted or synced, and
a no-op on dedicated servers.

Related docs: [README.md](../README.md) for architecture, configuration, and
tools; [RELEASE.md](../RELEASE.md) for packaging and ModHub submission; and
[AGENTS.md](../AGENTS.md) for agent operating rules.

## Environment

All commands are run from the repository root. You need:

- Farming Simulator 25 installed, with the `<game-dir>` folder containing
  `data/vehicles/`.
- An FS25 profile folder `<profile>` containing `game.xml`, `log.txt`,
  `mods/`, `modSettings/`, and `savegameN/`.
- A dedicated test save slot, separate from active play saves.
- Python 3 for the offline tools. `seat_audit.py` requires `numpy`;
  `probe_diff.py` requires `Pillow` and `numpy` (`python3 -m pip install numpy
  Pillow`).
- Bash with `zip` and `unzip` for `package.sh`.

Typical locations:

- **Windows (Steam):** game install under
  `<Steam library>\steamapps\common\Farming Simulator 25`; profile at
  `%USERPROFILE%\Documents\My Games\FarmingSimulator2025`.
- **Linux / Steam Proton:** game install under
  `<Steam library>/steamapps/common/Farming Simulator 25`; profile under the
  game's compatibility prefix at
  `.../compatdata/<app-id>/pfx/drive_c/users/<account>/Documents/My Games/FarmingSimulator2025`.

Set these shell variables for the examples below:

```sh
export FS25_GAME_DIR="/path/to/Farming Simulator 25"
export FS25_PROFILE="/path/to/FarmingSimulator2025"
export FS25_MODS_DIR="$FS25_PROFILE/mods"
export TEST_SAVE="$FS25_PROFILE/savegameN"
```

Offline tools read `FS25_GAME_DIR` or accept `--game-dir`, and fail fast if
neither is set. `package.sh` reads
`FS25_MODS_DIR`. `inject_fleet.py` takes `--savegame "$TEST_SAVE"`. The
`FS25_PROFILE` and `TEST_SAVE` variables are conveniences used by the examples
in this file.

| Item | Path |
|---|---|
| Game install | `$FS25_GAME_DIR/` |
| Profile / savegames | `$FS25_PROFILE/` |
| Game log | `$FS25_PROFILE/log.txt` |
| Mod zip (`package.sh` target) | `$FS25_MODS_DIR/FS25_UniversalPassengers.zip` |
| Test save | `$TEST_SAVE/` |
| Batch captures | `$FS25_PROFILE/modSettings/UniversalPassengers/probe_<stepId>_<view>.png` (views `side`, `front`, `driver`) |

Launch FS25 through Steam or your preferred launcher and load the dedicated
test save. The intro video and main menu may require click-through, and the
game window may open on another desktop/workspace.

Enable the developer console in `$FS25_PROFILE/game.xml`:

```xml
<development><controls>true</controls></development>
```

Open it with the key between `Esc` and `1`. `<console enable="true"/>` under
`<logging>` only echoes the log and is not the developer console.

## Dedicated test save recipe

1. Pick a dedicated test save slot and set `TEST_SAVE` to its
   `savegameN` directory. Never use an active play save.
2. Back up both the test save directory and `gameSettings.xml` before editing.
3. Place the configured test vehicles in an open field at known coordinates,
   away from sheds and farm clutter; AI GOTO pathfinding fails in cluttered
   yards.
4. Keep a known-good open-field AI GOTO target so singleplayer passenger
   testing with a hired worker is repeatable.
5. To add configured vehicles to the test save, back it up first, then use:

   ```sh
   python3 tools/inject_fleet.py --game-dir "$FS25_GAME_DIR" --savegame "$TEST_SAVE" --keys <config-key> ...   # dry run
   python3 tools/inject_fleet.py --game-dir "$FS25_GAME_DIR" --savegame "$TEST_SAVE" --keys <config-key> ... --apply
   python3 tools/inject_fleet.py --game-dir "$FS25_GAME_DIR" --savegame "$TEST_SAVE" --remaining --apply
   ```

   `--remaining` selects all active configured vehicles not already present.
   Without `--apply` the tool only reports what it would change.
6. Restore the save and `gameSettings.xml` from backups after testing. Enable
   **Show Help Menu** in `gameSettings.xml` to see the vanilla Help Menu and
   passenger prompt.

## Offline checks before packaging

```sh
python3 tools/validate_config.py
./package.sh
```

With the environment variables above exported, `validate_config.py` uses
`FS25_GAME_DIR` and `package.sh` writes to `FS25_MODS_DIR`.
`validate_config.py` must print `[OK]` for every check, end with
`64 cluster(s), 72 active vehicle(s)`, and print
`[OK] all checks passed (151 vehicle entries)`. The validator checks are
documented in `README.md`.

`./package.sh` writes only to the configured mods folder
(`FS25_UniversalPassengers.zip`); do not copy the zip into the repository root
or commit binaries. Verify the packaged `modDesc.xml` version matches the
intended version and `descVersion="117"`.

Offline keeper tools (zero launches, read-only):

```sh
python3 tools/fleet_census.py --game-dir "$FS25_GAME_DIR"
python3 tools/seat_audit.py --game-dir "$FS25_GAME_DIR" --vehicle data/vehicles/fendt/vario300/vario300.xml
python3 tools/i3d_shapes.py "$FS25_GAME_DIR/data/vehicles/<path>/<file>.i3d.shapes" --names
```

`fleet_census.py` must print `[OK] census PASS` with 170 enterable vehicles
(157 own + 13 `parentFile` children), 19 vanilla-passenger vehicles, 151
in-scope vehicles on 139 distinct i3d rigs, 72 active + 79 excluded config
entries, and 0 configured entries outside the in-scope set. `seat_audit.py`
prints candidate cushion/backrest patches in the component-root frame;
`i3d_shapes.py` decodes v10 geometry with 0 unread shapes on known files.
Per-vehicle cluster assignments live in `config/vehicles.xml`
(`cluster="cNN"`).

## Cold-load and self-test

1. Package with `./package.sh`.
2. Cold-load the test save.
3. Grep `[UniversalPassengers]` for injection lines and
   `singleplayer unlock active` lines for the configured vehicles present in
   the mission. Excluded vehicles and vehicles with vanilla passenger data
   must not be injected.
4. Run `upTestRun` in the developer console, or create the optional autorun
   marker before loading:

   ```text
   $FS25_PROFILE/modSettings/UniversalPassengers/autorun_upTestRun
   ```

   When the marker exists at mission load, the self-test schedules itself
   after the mission loads and logs `[UPTEST] autorun marker detected`,
   `[UPTEST] done: ...`, and `[UPTEST] autorun done: ...`. Remove the marker
   after collecting results.
5. Check the `[UPTEST]` output and that the log contains no Lua errors or
   missing-l10n errors.

`upTestRun` reports one `[UPTEST]` block per configured vehicle present in
the mission:

- config entry matched and injection registry entry exists;
- seat count matches config and `spec.available == true`;
- every rig mapping resolves and `entityExists` (character, camera, exit, IK);
- camera world position lies within vehicle bounds + 2 m;
- exit point lies within vehicle bounds + 2 m;
- soft/log-only `interactionHelp` check when preview is active and the player
  is near the exit point.

Full-fleet self-test result: 72 active vehicles, 0 failed, 504 PASS
assertions, and 72 log-only `interactionHelp` SKIP lines, including the Same
Virtus 135 RVShift, Fendt 5275 C SL, Case IH AF11, and CR11 Gold Edition
configs.

## Debug preview behavior (`upDebugPreview`)

Toggle the preview with the `upDebugPreview` developer-console command. No
mod input actions or bindings are registered.

1. **Near a configured vehicle:** `upDebugPreview` logs
   `debug seat preview: ON -> <vehicle> (1 seat(s), style=<source>)` and shows
   the preview character. Running it again logs
   `debug seat preview: OFF -> <vehicle>` and clears it.
2. **Far from any configured vehicle:** `upDebugPreview` logs only
   `debug seat preview ignored: no vehicle with passenger seats within 20 m`.
   `DEBUG_ACTIVE`, `previewVehicle`, preview updateable, and camera/render
   state are unchanged; no camera weirdness or visual corruption should
   appear.
3. **Walk away while preview is ON, then run `upDebugPreview`:** the toggle
   turns OFF cleanly using the recorded `Debug.previewVehicle` not a new range
   lookup, clears its seat characters, and logs
   `debug seat preview: OFF -> <vehicle>`.
4. **In a vehicle without passenger seats or outside range:** behaves like far
   on foot: warning only, no state change unless a recorded preview is on.
5. Preview style resolution tries the vehicle's user style, then the local
   player's own graphics style, then a random helper style.

## Placement tuning loop

1. Package (`./package.sh`), launch the test save, and walk to a configured
   vehicle. Run `upDebugPreview` in the developer console to show the preview.
2. Run `upTuneStart` (or `upTuneStart <seatIndex>` for another seat). It binds
   to the occupied injected vehicle, or the nearest injected vehicle within
   20 m.
3. Select a target by config attribute name with
   `upTuneTarget <attr>`. Targets: `rootOffset`, `characterRotation`,
   `cameraOffset`, `cameraRotation`, `ikLeftArmOffset`,
   `ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
   `ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
   `ikRightFootRotation`.
4. Adjust in config-attribute space:

   ```text
   upTuneNudge rootOffset 0 -0.05 0
   upTuneSet rootOffset -0.1 -0.1 0.07
   ```

   Changes apply immediately and refresh seat IK chains and camera targets.
5. Check hat/roof clearance from the driver indoor, passenger indoor, and
   exterior views. Lowering `rootOffset` also lowers feet; compensate with IK
   foot or arm offsets if feet float.
6. Run `upTunePrint` (or `upTuneDone`) to log
   `TUNE DONE <vehicle> seat <n>: <attr>="..." ...`. Grep only `TUNE` lines.
7. Transcribe the tuned attributes into `config/vehicles.xml` for the matched
   cluster, then run `python3 tools/validate_config.py`.
8. Package (`./package.sh`), relaunch once (cold load), confirm the pose, and
   run `upTestRun`; the `[UPTEST]` blocks must report PASS.

Tuning writes only local scene-graph state; nothing is persisted or synced.
To apply externally provided values, one `upTuneSet` or `upTuneNudge` command
followed by one log line is enough.

## Fleet audit and cluster tuning

The offline audit covers 170 enterable base-game vehicles: 157
with their own `<enterable>` data and 13 `parentFile` children. Of those, 19
already have vanilla passenger seats and auto-skip, leaving 151 in-scope
vehicles on 139 distinct i3d rigs. `config/vehicles.xml` has 151 entries: 72
active in 64 tuned clusters and 79 documented exclusions. All 64 clusters
carry tuned values.

`config/vehicles.xml` is the authoritative per-vehicle record. Cluster tuning
uses one representative per cluster, preferring the base model over
`parentFile` children:

1. Package and cold-load the dedicated test save containing the batch
   representatives. Use only the test save; do not edit active play saves.
2. For each representative, show `upDebugPreview`, tune with the `upTune*`
   console loop, and log values with `upTuneDone`. Grep only `TUNE DONE`
   lines.
3. Transcribe tuned attributes to the representative `<seat>`, copy the exact
   tuning attributes to every member of that cluster, and keep each member's
   own `seatOffset` and `cluster="cNN"`.
4. Run `python3 tools/validate_config.py`. Mixed tuning attributes inside a
   cluster must fail; active entries without a cluster id are rejected.
5. Package, cold-load verify the batch, run `upTestRun`, and spot-check
   `upDebugPreview` for each tuned cluster. Do not use timed A/B
   alternation or ad-hoc scaling probes.

## Mirror-mode and anchor-mode regression checks

1. `python3 tools/validate_config.py` must pass with exit code 0. Active
   mirror entries use `mode="mirrorDriver"` with explicit measured
   `seatOffset` values and `driverMapping="playerSkin"`; Valtra T/S and Fendt
   900 Vario use anchor mode. Excluded entries must not carry seats.
2. Package and cold-load the test save. Grep `[UniversalPassengers]` for
   `injected ... passenger seat(s) into <vehicle>` for configured vehicles in
   the mission and for `singleplayer unlock active`; anchor and mirror entries
   must both log injection.
3. Run `upTestRun`: each configured vehicle in the mission must log `[UPTEST]`
   PASS for `configEntry`, `registry`, `seatCount`, `available`,
   `rigMappings`, `cameraDistance` (inside vehicle bounds + 2 m), and
   `exitBounds` (+2 m).
4. Use confirmed real-seat representatives for visual review: `caseIH/puma`
   or `newHolland/t7`, `johnDeere/series8R`, `claas/lexion8900`,
   `fendt/vario900` (anchor + `reverseDriving` fold check), `krone/bigM450`,
   and `ropa/tiger6S`. Do not use no-seat entries
   (`manitou/mlt841`, `newHolland/l318`, `johnDeere/harvester1270G`,
   `ponsse/bison`) as positive controls.
5. Confirm the anchor-mode Valtra T/S entries inject and pass the same
   self-test. Confirm Fendt 900 Vario stays at the deployed position while
   its seat node animates.

## Visibility verification (multiplayer)

Session-only behavior in `src/SeatInjector.lua`: for injected vehicles only,
while the local player is seated as a passenger
(`spec_enterablePassenger.passengerEntered == true`), the vehicle's driver
character `characterCameraMinDistance` is lowered to
`min(original, 0.1)`; it is restored to the original otherwise. Logs use
`driver visibility fallback: <role> view cameraMinDistance=<value> (session-only)
for <vehicle>`.

Verify with two players:

1. Ride vanilla passenger vehicles (Mack Anthem, Kubota RTV, Škoda) as a
   no-mod control; both players must be mutually visible.
2. Ride an injected Valtra with one player in the driver seat and one in the
   passenger seat; check both indoor views for mutual visibility and confirm
   the driver's own camera does not clip the driver's character.
3. Repeat with other active vehicles when visibility-related code changes.
4. Grep `[UniversalPassengers]` for the visibility-role lines.

## Scripted batch capture (`upScaleProbeBatch`)

The console-only batch path in `src/ScaleProbe.lua` captures static PNGs from
the deterministic inspect camera.

1. Near the configured vehicle, open the console and run `upScaleProbeBatch`.
   If preview is off, the probe enables it and restores the previous preview
   state on finish.
2. It waits up to 15000 ms for a passenger character model (style-ready
   preferred; after `PREPARE_STYLE_GRACE_MS=5000` it proceeds with model-only
   readiness).
3. For each `ScaleProbe.STEPS` entry (default `{{id = "baseline"}}`), optional
   `step.apply(step, ctx)` runs protected via `UP.safeCall`, then the probe holds for
   `HOLD_MS=3000` and captures fixed views `side`, `front`, and `driver` after
   `SCREENSHOT_DELAY_MS=1500` each to
   `modSettings/UniversalPassengers/probe_<stepId>_<view>.png`.
4. Capture uses `renderScreenshot` (1920×1080 png) with `saveScreenshot`
   fallback; validation is asynchronous (`SCREENSHOT_VALIDATE_MS=2500`) using
   `fileExists` and optional `getFileSize`. `io.open` is never called.
5. Grep `[UPPROBE]` lines: the start line (`start vehicle=... preview=...
   steps=... views=side,front,driver`), `capture <id> in 3..2..1`, per-shot
   `screenshot <id> view=<view> result=ok|fail method=... size=... path=...
   activeCam=...`, `summary: screenshots=OK|FAIL (ok=<n>, failed=<n>)`, and
   `done ...`. Zero valid captures logs `INVALID (no valid visual evidence)`.
   A capture run with zero valid PNGs is INVALID; fix the test and re-run.
6. For a new variant, edit `ScaleProbe.STEPS` (for example add an entry with
   `id` and an `apply(step, ctx)` callback that adjusts local scene-graph
   state). `ctx` carries `vehicle`, `seatIndex`, `seat`, `vehicleCharacter`,
   `playerModel`, `anchorNode`, `rig`, `stepIndex`, and `views`.

If inspect-camera preparation fails, the log has
`screenshots unavailable: inspect camera not verified active (...)`; check
the `TUNE inspect camera ...` line for active/expected/linked/camPos/dir/
source/fov.

## Offline pixel diff (`tools/probe_diff.py`)

```sh
python3 tools/probe_diff.py <baseline.png> <candidate.png> [more.png ...]
```

Loads RGB, resizes to 320×180, computes per-pixel max-channel absolute
difference, thresholds at 12, and prints percent changed plus changed bounding
box per candidate (`bbox=none` when identical). Missing or unreadable files
print an error and exit nonzero. Example:

```sh
python3 tools/probe_diff.py \
  "$FS25_PROFILE/modSettings/UniversalPassengers/probe_baseline_side.png" \
  "$FS25_PROFILE/modSettings/UniversalPassengers/probe_candidate_side.png"
```

## Inspect camera

`upTuneInspect` (and internal capture preparation) creates one temporary
`up_inspect_camera` linked directly under the scene root, verifies the
scene-root linkage and active-camera readback (raw `setCamera` fallback if
needed), deletes it on stop, never persists it, and is disabled on dedicated
servers.

Named views (`Tuning.INSPECT_VIEWS` / `resolveInspectView` / `setInspectView`):

- `side`: offset `{side * 2.2, 0.4, -0.5}`, fov 50, source `profile:side`.
- `front`: offset `{0, 0.4, 2.5}`, fov 50, source `profile:front`.
- `driver`: fov 68; resolves the vehicle's indoor camera from
  `spec_enterable.cameras` (`spec_enterable.cameras[index]:indoor`), then
  i3dMappings `indoorCamera1` / `indoorCamera` / `indoorCamera2`, then
  `playerSkin` + head offset (`i3dMappings:playerSkin+head`), then fallback
  offset `{-side * 0.65, 0.9, -0.1}` (`fallback:offset`).

Log line: `TUNE inspect camera view=<view> active=<name> expected=<name>
ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m>
source=<...> fov=<...>`; distance mismatch greater than 0.3 m warns. Capture
refreshes the pose and re-asserts activation per frame and logs
`<stepId> camera reasserted (active=<name>)` once per step when reassertion
occurs.

## Log discipline

Package once and launch once per experiment. Grep only the relevant lines
from `log.txt`:

```sh
grep -E '\[UniversalPassengers\]|\[UPTEST\]|TUNE|\[UPPROBE\]' log.txt
```

Never dump the whole log. Do not ship temporary instrumentation; verify the
final zip without it.
