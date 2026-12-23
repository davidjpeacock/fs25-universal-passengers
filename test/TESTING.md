# Testing & interactive probe workflow

This is the low-cost verification workflow for Phase 2+ seat fitting. The goal is
one user-driven interactive A/B screening/refinement session per vehicle (or batch),
followed by one cold-load verification launch. Config authoring errors are caught
offline with zero game launches.

## Environment

| Item | Path |
|---|---|
| Game install | `/games/SteamLibrary/steamapps/common/Farming Simulator 25/` |
| Profile / savegames | `/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/` |
| Game log | `.../FarmingSimulator2025/log.txt` |
| Mod zip (`package.sh` target) | `.../FarmingSimulator2025/mods/FS25_UniversalPassengers.zip` |
| Probe screenshots (optional; user eyeballed after run) | `.../FarmingSimulator2025/modSettings/UniversalPassengers/probe_trial<NN>_A_<view>.png`, `..._B_...`, `probe_winner_<view>.png` (batch: `probe_<step>_<view>.png`; views `side`/`front`/`driver`) |

Launch command used in Phase 1:

```sh
steam -applaunch 2300320 autoStartSavegameId <slot>
```

The startup intro video and main menu can require input/click-through before the
save loads; the game window may appear on a different i3 window/workspace.

## Dedicated test save recipe

1. Pick a small save slot with an open field (e.g. a copy of `savegame2` as a
   dedicated test slot, not the active play save).
2. Back up both the test save directory and `gameSettings.xml` before editing.
3. Place the configured test vehicles in an open field at known coordinates,
   away from sheds/farm clutter (AI GOTO pathfinding fails in cluttered yards).
4. Make sure there is a known-good open-field AI GOTO target so SP passenger
   testing with a hired worker is repeatable.
5. Restore the save and `gameSettings.xml` from the backups after testing.
   (`Show Help Menu` must be enabled in `gameSettings.xml` to see the Help Menu
   and the vanilla passenger prompt.)

## Primary Phase 2 probe loop (interactive A/B screening + adaptive local refinement, Help Menu keys)

The user only starts the probe once and presses the grouped function keys; the
harness/agent handles candidate setup, inspect camera views, application,
alternation, and advancement. All probe/view state is session-only local
scene-graph state, pcall-guarded, never persisted or synced, and a no-op on
dedicated servers.

1. Package and drop the mod into `mods/`, launch the test save (e.g. slot 3).
2. Enable **Show Help Menu** in game settings, walk within ~5 m of the
   configured vehicle, and press **Ctrl+F5** once (or run console
   `upScaleProbe`). No other setup is required. Probe start logs
   `[UPPROBE] interactive start screening=<n> refinement=local views=<...> trials=<n>`
   and `[UPPROBE] config views=<selected capture subset>`.
3. Watch A and B automatically alternate on the inspect camera (`side` view by
   default) every `AB_SWITCH_MS=1500` ms. The widened Help Menu shows the trial
   controls plus minimal response rows (`THIS: A/B`, `Same`, `Neither`) with no
   candidate/geo names.
4. Before one full A→B cycle keys are ignored
   (`response ignored ... reason=not-ready`). Once ready, press one of the
   grouped response keys:
   - **Ctrl+F2** — `THIS: A` / `THIS: B`: picks whichever image is currently on
     screen (resolves to A or B at the moment of the press);
   - **Ctrl+F3** — `Same`: incumbent stays, logged as `choice=same`;
   - **Ctrl+F4** — `Neither`: incumbent stays, logged as `choice=neither`.
   Only the first response after ready is accepted. The probe stops switching,
   logs the trial result, resets/applies the winner as the next A, and advances
   automatically. There is no timeout; it keeps alternating until you respond.
5. Screening: incumbent starts at `V0 baseline` and is compared against the
   agent-defined screening list in `ScaleProbe.buildScreeningPlan()` (default
   reuses `buildInteractivePlan()`: V1..V22 plus V99 old nested control = 23
   opponents). Each trial logs
   `trial=<n> phase=screening view=<view> change=method:<spec> A="..." B="..." pair=A,B`,
   per-show lines `show=<view> trial=<n> side=A|B`, and completion
   `trial=<n> phase=screening view=<view> A=V0 B=V1 choice=B winner=V1`.
   The first accepted B immediately locks that method/pose and switches to
   local refinement; remaining unrelated screening candidates are not walked.
   If every screening candidate is rejected, local refinement runs around the
   surviving incumbent (baseline uses `REFINEMENT_BASE_SPEC = "geoRoot"`).
6. Adaptive local refinement: each trial changes exactly one local parameter of
   the incumbent while keeping the same `spec`, `view`, and (when present)
   `verticalOffset`. Default preferred direction is `+1` with
   `REFINEMENT_SCALE_STEP = 0.05`, so repeated B wins progress
   `1.15 -> 1.20 -> 1.25` with only scale changing. Rejecting with `A`, `Same`,
   or `Neither` keeps the incumbent and tries the next untested neighbor:
   opposite direction first (`-0.05`), then larger ordered deltas from
   `REFINEMENT_SCALE_STEPS = {0.05, -0.05, 0.10, -0.10}`; after scale neighbors
   are exhausted, configured `REFINEMENT_VERTICAL_OFFSETS` deltas (default
   empty; one offset change at the same scale/spec) are tried. Evaluated
   candidate signatures (`spec`/scale/verticalOffset/view) are recorded in
   `interactive.evaluated` and skipped, so the same pair is never repeated;
   `INTERACTIVE_MAX_TRIALS = 200` guarantees finite termination. Logs include
   `phase=refinement`, `change=scale+0.05 from=1.15 to=1.2` (or
   `change=verticalOffset+0.05 from=0 to=0.05`), and `choice=neither` stays
   distinct while keeping the incumbent. `REFINEMENT_ENABLED = false` disables
   local refinement and finishes with the incumbent.
7. When no untested local neighbor remains, the probe logs the winner with full
   parameters (including `verticalOffset` when present) and a config-ready line,
   resets scale, stops the inspect camera/session, restores the previous
   preview state, removes its updateable, hides the response rows, and logs
   `done`:

   ```text
   [UPPROBE] interactive start screening=24 refinement=local views=side trials=23
   [UPPROBE] trial=1 phase=screening view=side change=method:geo A="V0 baseline s=1" B="V1 geo s=1.15" pair=V0,V1
   [UPPROBE] trial=1 phase=screening view=side A=V0 B=V1 choice=B winner=V1
   [UPPROBE] interactive refinement start base=V1 scale=1.15 method=geo view=side
   [UPPROBE] trial=2 phase=refinement view=side change=scale+0.05 from=1.15 to=1.2 A="V1 geo s=1.15" B="R1 geo s=1.2" pair=V1,R1
   [UPPROBE] trial=2 phase=refinement view=side A=V1 B=R1 choice=B winner=R1
   [UPPROBE] trial=3 phase=refinement view=side change=scale+0.05 from=1.2 to=1.25 A="R1 geo s=1.2" B="R2 geo s=1.25" pair=R1,R2
   [UPPROBE] trial=3 phase=refinement view=side A=R1 B=R2 choice=A winner=R1
   [UPPROBE] interactive winner: R1 geo s=1.2 scale=1.2 method=geo view=side
   [UPPROBE] final: characterScale="1.2" characterScaleMethod="geo" candidate=R1 label="geo s=1.2" view=side
   [UPPROBE] summary: screenshots=off (ok=0, failed=0)
   [UPPROBE] done screenshots=off (ok=0, failed=0)
   ```

8. Grep only `[UPPROBE]` and `TUNE inspect camera` lines from `log.txt`;
   transcribe `characterScale` + `characterScaleMethod` from the `final:` line
   into `config/vehicles.xml`, and validate offline:

   ```sh
   python3 tools/validate_config.py
   ```

9. Package once (`./package.sh`), relaunch once, and run `upTestRun` to verify
   the cold-loaded fleet. No further tweaks should be needed for that batch.

### Help Menu response keys

The Help Menu is temporarily widened/enlarged while the probe runs and shows
the probe controls plus minimal response rows during each trial. Selection keys
are grouped **Ctrl+F2 / Ctrl+F3 / Ctrl+F4**, with **Ctrl+F5** starting the probe
and **Ctrl+F1** cycling optional views. Old live-tuning/preview controls and
rows are no longer registered.

```text
Run Scale Probe              (Ctrl+F5)
Probe views: all             (Ctrl+F1)
THIS: A                      (Ctrl+F2)
Same                         (Ctrl+F3)
Neither                      (Ctrl+F4)
```

When B is on screen, only the `THIS` row changes to `THIS: B`. Candidate/geo
labels, method specs, trial numbers, and choices stay in the `[UPPROBE]` logs
for the agent, not in the user-facing Help Menu. Response rows are hidden when
no interactive trial is active.

| Keys | Action |
|---|---|
| **Ctrl+F5** | Run Scale Probe — start the interactive A/B screening + adaptive local refinement session (`upScaleProbe`) |
| **Ctrl+F1** | Probe Views — optional cycle `all` → `side+front` → `side` → `front` → `driver` → `side+driver` → `front+driver` (session-only; resets to `all` on restart) |
| **Ctrl+F2** | `THIS: A` / `THIS: B` — pick the image currently on screen (only the letter changes) |
| **Ctrl+F3** | `Same` — keep the incumbent, logged `choice=same` |
| **Ctrl+F4** | `Neither` — keep the incumbent, logged `choice=neither` |

`Ctrl+F1` remains an optional override for the probe view label and batch capture
view subset; the interactive trial schedule owns the actual comparison view from
each candidate's `view` field (default `side`), applied automatically through
`Tuning.setInspectView`. Never required for normal operation.

### Optional interactive snapshots and INVALID semantics

Snapshot capture in interactive mode is agent-configurable and off by default
(`ScaleProbe.INTERACTIVE_CAPTURE = false`). When enabled, each show queues a
non-blocking capture (`probe_trial<NN>_A_<view>.png` / `_B_...`) and a final
winner capture (`probe_winner_<view>.png`) using the existing sandbox-safe
queue: `renderScreenshot` (1920×1080 png editor args) with `saveScreenshot`
fallback, async validation up to `SCREENSHOT_VALIDATE_MS=2500` (missing files
fail via `fileExists`, optional `getFileSize` catches zero-byte files, otherwise
`fileExists` acceptance applies), and **zero `io.open` calls**. Capture
validation does not block A/B switching or response handling. With captures
disabled, interactive runs are not marked `INVALID` for having no PNGs; a
capture-enabled run that produces zero valid captures is marked
`INVALID (no valid visual evidence)`.

### characterScale: root cause, engine model, recipes

The earlier `ALL`/combined recipes scaled nested hierarchy levels at once
(anchor + model root + component roots + skeleton), so different parts received
s^k factors and no combination containing nested pairs could ever be uniform.
The corrected rule is **exactly-once-per-chain**:

- Skinned geometry is computed in skeleton-relative space and drawn through the
  skinned mesh component root (`GEO`), so only that component transform's scale
  reaches the skin, once.
- Rigid bone-attached parts (hat/hair/glasses) are drawn through bone-chain
  world transforms and follow scale on a single node of their parent chain.
- Container/anchor scale alone is bypassed for skinned vertices.

Backend recipes are the four exactly-once candidates (`GEO` = `geo`,
`GEO+ROOT` = `geoRoot` default, `GEO+SKEL` = `geoSkel`, `GEO+ANCHOR` =
`geoAnchor`); every recipe/method change atomically resets applied targets and
re-composes the stored scale. The hotkey recipe cycle and live-tuning Help Menu
rows were removed in 0.2.16.0; `combined`/`upScaleCombine` remain parseable but
deprecated and console-only. The interactive probe covers the broader v2
selectors/composites as well (`perBone`, `geoPerBone`, `attachments`,
`styleRoots`, `characterLink`, `skeletonRoot`, `animationRoot`, `playerF`,
`composite:<selector>+...`).

### Scripted batch matrix (console-only: `upScaleProbeBatch`)

The prior scripted batch path remains available internally via
`ScaleProbe.runBatch()` / console `upScaleProbeBatch` (not the user-facing F4
path). It runs the 24-variant v2 matrix (`V0 baseline`, `V1 geo`, `V2 perBone`,
`V3 geoPerBone`, combos `V4..V12`, singles `V13..V19`, combos `V20..V22`,
`V99 old nested ALL control`) at `s=1.15` with `HOLD_MS=3000`,
`SCREENSHOT_DELAY_MS=1500`, and per-view captures of the Ctrl+F1-selected view
subset (`side`/`front`/`driver`) into
`modSettings/UniversalPassengers/probe_<step>_<view>.png`. It logs the same
`[UPPROBE]` numeric diagnostics (`bone=`, `rigid=`, `body=`, `style=`, `nest=`,
`uniform=PASS|FAIL|FAIL(nested)`), `screenshot ... view=...` lines, `summary:`,
`winner:`, and `done`; a batch run with zero valid captures is `INVALID`.

## Console commands (developer console)

The console is optional for normal probe operation — **Ctrl+F5** starts the
interactive screening/refinement probe and **Ctrl+F2/F3/F4** respond (`THIS` / `Same` /
`Neither`). To enable the developer
console: quit the game, edit `game.xml` and set
`<development><controls>true</controls></development>` (leave `openDevConsole`
alone), launch, then press the key between `Esc` and `1` to open the console.
Run the dev commands there and revert `controls` to `false` afterwards. Note:
`<console enable="true"/>` under `<logging>` is only the in-game log echo — it
is **not** the developer console.

| Command | Purpose |
|---|---|
| `upScaleProbe` | Run the interactive A/B screening + adaptive local refinement probe (same as Ctrl+F5) |
| `upScaleProbeBatch` | Run the scripted batch matrix probe (dev-only) |
| `upTuneStart [seatIndex]` | Bind/rebind backend tuning to occupied or nearest injected vehicle (default seat 1) |
| `upTuneTarget <mode>` | Select backend tuning mode by config attribute name (e.g. `rootOffset`, `ikLeftArmOffset`, `characterScale`) |
| `upTuneSet <mode> <x> <y> <z>` | Set vector mode to absolute config-space values |
| `upTuneSet characterScale <value>` | Set character uniform scale |
| `upTuneNudge <mode> <dx> <dy> <dz>` | Add config-space delta (translation m / rotation degrees) |
| `upTuneNudge characterScale <delta>` | Add uniform scale delta |
| `upTunePrint` | Log the `TUNE DONE` line(s) |
| `upTuneDone` | Alias for `upTunePrint` |
| `upTuneInspect [on\|off\|toggle] [x y z]` | Toggle deterministic inspect camera, optional vehicle-local seat offset |
| `upDebugDumpCharacter` | Dump the preview character node tree (name, translation, scale, visibility; depth 10) to log |
| `upScaleMethod [combined[:members]\|skeleton\|components\|root\|anchor\|link\|geo\|geoRoot\|geoSkel\|geoAnchor\|perBone\|geoPerBone\|attachments\|styleRoots\|characterLink\|skeletonRoot\|animationRoot\|playerF\|composite:<selector>+...]` | Dev-only diagnostic: switch the characterScale target method/spec (never persisted, not a config attribute) |
| `upScaleCombine [skeleton\|components\|root\|anchor]...` | **Deprecated** dev-only diagnostic: set the exact combined membership (no args prints current set + usage) |
| `upTestRun` | Run self-test over configured vehicles in the mission |

Fast path when the user dictates a value: run one `upTuneSet`/`upTuneNudge`
command and read one console/log line. The backend tuning session auto-binds if
needed. Backend tuning writes only local scene-graph state; nothing is persisted
or synced.

## Offline config validator

```sh
FS25_GAME_DIR="/games/SteamLibrary/steamapps/common/Farming Simulator 25" \
    python3 tools/validate_config.py
```

It checks vehicle XML existence, mapping ids, `ikSet` template keys, vector and
scalar syntax (`characterScale`), `characterScaleMethod` method/member names,
`attach` values, redundant vanilla-passenger entries, duplicate filenames, and
missing `input_<action>` l10n entries. It prints one `[OK]`/`[FAIL]` line per
check and exits nonzero on any failure; a `characterScale` without
`characterScaleMethod` prints a `[WARN]` (inherits module default `GEO+ROOT`),
and deprecated `combined:` usage prints a `[WARN]` (still accepted).

## Self-test (`upTestRun`)

Run `upTestRun` after loading the test save. It prints one compact
`[UniversalPassengers] [UPTEST]` block per configured vehicle found in the
mission:

- config entry matched and H1 registry entry exists
- seat count matches config and `spec.available == true`
- every rig mapping resolves and `entityExists` (character, camera, exit, IK)
- camera world position is within 3 m of the component root
- exit point lies within vehicle bounds + 2 m
- soft/log-only `interactionHelp` check when preview is active and the player is
  near the exit point

## Inspect camera

The interactive probe automatically creates one temporary inspect camera
(`up_inspect_camera`) linked directly under the scene root, verifies the
scene-root linkage and active-camera readback (raw `setCamera` fallback if
needed), and deletes it on cleanup. It is never persisted and is disabled on
dedicated servers. Developers can still toggle it with `upTuneInspect`; optional
`x y z` args give a vehicle-local offset from the seat anchor (default `side`
view `{side * 2.2, 0.4, -0.5}`, FOV 50°).

Named views: `side`, `front`, `driver` (`Tuning.INSPECT_VIEWS` /
`Tuning.resolveInspectView` / `Tuning.setInspectView`). `driver` resolves the
vehicle indoor camera (`spec_enterable.cameras` then i3dMappings
`indoorCamera1`/`indoorCamera`), falls back to `playerSkin` + head offset, and
finally to the opposite-side offset `{-side * 0.65, 0.9, -0.1}`; source/fov are
logged. Each switch logs `TUNE inspect camera view=<view> active=... expected=... ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m> source=<...> fov=<...>` and the probe refreshes pose/activation every frame during A/B holds.

## Troubleshooting

- **No Help Menu entries:** enable **Show Help Menu** in game settings. The mod
  actions are only visible while the game is showing the input help overlay.
  Response rows appear during an active interactive trial; if they are missing,
  check `log.txt` for probe start/trial lines and make sure the probe is still
  running.
- **Missing l10n warnings:** rebuild the zip (`./package.sh`) after editing
  `translations/translation_en.xml`; the validator also checks every mod action
  has an `input_<action>` entry. Only `UP_COMBINE_MEMBER`, `UP_PROBE_VIEWS`,
  `UP_PROBE_PICK_A`, `UP_PROBE_PICK_B`, and `UP_PROBE_PICK_SAME` are registered.
- **Old build loaded:** check `log.txt` for `Version: 0.2.20.0` and
  `tuning action registered: UP_COMBINE_MEMBER` (old `UP_TUNE_*` /
  `UP_SCALE_METHOD` / `UP_DEBUG_DUMP_CHAR` / `UP_TOGGLE_DEBUG_SEATS` actions are
  gone). If you see an older version, you copied the stale zip; run
  `./package.sh` and relaunch.
- **Response keys do nothing:** responses are ignored until both A and B have
  been shown once (`abSwitches >= 2`); wait for a full A→B cycle, then press
  Ctrl+F2 (`THIS`), Ctrl+F3 (`Same`), or Ctrl+F4 (`Neither`). Check for
  `[UPPROBE] response ignored ... reason=not-ready` in `log.txt`. Only the first
  response per trial is accepted; the next trial starts automatically.
- **Trial does not advance / no timeout:** by design the probe alternates until a
  response key is pressed. Press Ctrl+F2 (`THIS`), Ctrl+F3 (`Same`), or Ctrl+F4
  (`Neither`).
- **Character scaling:** backend `TUNE scale <value> (method=<method>) applied to
  node '<name>'` in the log shows which node(s) were actually scaled (default
  recipe `GEO+ROOT` / `geoRoot`). `TUNE DONE` includes `scaleMethod="<method>"`
  (or `scaleMethod="combined:<members>"` for deprecated combined), and the
  optional `characterScaleMethod` config attribute reproduces it on cold load.
  Use console `upScaleMethod` / `upTuneSet` / `upTuneNudge` for backend
  diagnostics; the old Ctrl+F6/F2/F3 live-tuning controls are no longer bound.
- **Deprecated combined:** old `ALL`/`SKEL+COMP` recipes and `upScaleCombine`
  scale multiple nested levels and are mathematically non-uniform. They remain
  parseable/console-accessible only for compatibility; the validator warns on
  `combined:` in config. V99 in the probe is kept as that control.
- **Probe errors / screenshots invalid:** the probe logs `[UPPROBE] aborted` if
  loading/style fails, or `[UPPROBE] screenshots unavailable: inspect camera not
  verified active (...)` if the inspect camera cannot be verified active.
  Interactive no-capture runs report `screenshots=off (ok=0, failed=0)` and are
  **not** INVALID. Capture-enabled/batch runs log per-capture
  `screenshot <step> view=<side|front|driver> result=ok|fail method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name> reason=...`;
  `renderScreenshot` failures fall back to `saveScreenshot`; validation never
  calls `io.open` (missing file fails after the async validation window,
  zero-byte is detected only when a `getFileSize` API exists; otherwise
  `fileExists` acceptance applies). A capture run with zero valid captures is
  marked `INVALID (no valid visual evidence)` — fix the test and re-run; do not
  descope from an INVALID run. `TUNE inspect camera view=<view> ... source=...
  fov=...` confirms view/source/root-linkage/pose/look direction.
- **No style roots / driver view fallback:** `V0` in the batch matrix emits
  `hierarchy style(N):` (N=0 means the HumanModel style fields are not loaded
  yet/not exposed); candidates targeting `styleRoots` then log
  `candidate ... apply failed: selector 'styleRoots' resolved 0 live nodes` and
  are skipped clearly while screening/refinement/batch continues. The driver view log
  line includes `source=spec_enterable.cameras[...]`,
  `source=i3dMappings:indoorCamera1`, `source=i3dMappings:playerSkin+head`, or
  `source=fallback:offset`. If an individual capture view fails, check that line;
  only zero total valid captures in a capture-enabled run makes it INVALID.
- **Batch protocol:** package once and launch once per experiment; grep
  `log.txt` for `[UniversalPassengers]`, `[UPTEST]`, `[UPPROBE]`, and
  `TUNE DONE` only; never dump the whole log. Keep temporary probe
  instrumentation removable; verify the final zip without it.
