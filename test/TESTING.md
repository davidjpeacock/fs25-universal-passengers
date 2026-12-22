# Testing & live seat-tuning workflow

This is the low-cost verification workflow for Phase 2+ seat fitting. The goal is
one user-driven live tuning session per vehicle (or batch), followed by one
cold-load verification launch. Config authoring errors are caught offline with
zero game launches.

## Environment

| Item | Path |
|---|---|
| Game install | `/games/SteamLibrary/steamapps/common/Farming Simulator 25/` |
| Profile / savegames | `/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/` |
| Game log | `.../FarmingSimulator2025/log.txt` |
| Mod zip (`package.sh` target) | `.../FarmingSimulator2025/mods/FS25_UniversalPassengers.zip` |
| Probe screenshots (user eyeballed after run) | `.../FarmingSimulator2025/modSettings/UniversalPassengers/probe_<step>_<view>.png` (`side`/`front`/`driver`) |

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

## Primary Phase 2 tuning loop

1. Package and drop the mod into `mods/`, launch the test save.
2. Walk or drive to the configured vehicle and press **Ctrl+F7** to enable
   the preview character (or enable it before entering; `onEnterVehicle` also
   poses characters when preview is active).
3. Press **Ctrl+F8** to start tuning. The Help Menu shows `Tuning: ON`,
   the current mode, axis, and numeric value.
4. Press **Ctrl+F10** to cycle the mode (what you are adjusting), and
   **Ctrl+F11** to cycle the axis X → Y → Z for 3-axis modes.
5. Use **Ctrl+F2** (Up / plus) and **Ctrl+F3** (Down / minus) to
   adjust the selected value. Both directions are logged (`TUNE nudge ...`) and
   the Help Menu value updates immediately.
6. Press **Ctrl+F12** to switch between fine and coarse steps.
7. When it looks right, press **Ctrl+F9** (**Done**). This logs one
   `[UniversalPassengers] TUNE DONE <file> seat N: ...` line per seat.
8. Grep only the `TUNE DONE` line(s), transcribe the attributes into
   `config/vehicles.xml`, and validate offline:

   ```sh
   python3 tools/validate_config.py
   ```

9. Package once (`./package.sh`), relaunch once, and run `upTestRun` to verify
   the cold-loaded fleet. No further tweaks should be needed for that batch.

Tuning writes only local scene-graph state on runtime-created rig nodes. Nothing
is persisted or synced; `config/vehicles.xml` remains the single deterministic
source (MP clients still need identical mod/config versions). You do **not** need
to save and quit to commit tuning values — press **Done** so the agent can read
the `TUNE DONE` line from `log.txt`.

## Tuning keys

The debug preview and tuning controls are registered as visible action events in
the vanilla Help Menu; enable **Show Help Menu** in game settings to see them.
While tuning is active, the Help Menu shows the current mode/value, axis, step,
and Down/Up direction; it is also temporarily widened and enlarged so all tuning
controls and labels are readable, then restored when tuning stops.

| Keys | Action |
|---|---|
| **Ctrl+F7** | Toggle debug preview character(s) (on foot or in a vehicle; from outside, nearest vehicle with passenger seats within ~20 m) |
| **Ctrl+F5** | Dump the preview character node tree to log (`DEBUG CHAR`; depth 10; row visible only while preview is active) |
| **Ctrl+F4** | Run the scripted `characterScale` probe (`upScaleProbe`; logs `[UPPROBE]`) using the selected views |
| **Ctrl+F1** | Cycle probe views in Help Menu: `all` → `side+front` → `side` → `front` → `driver` → `side+driver` → `front+driver` (session-only) |
| **Ctrl+F6** | Next `characterScale` recipe: GEO → GEO+ROOT → GEO+SKEL → GEO+ANCHOR |
| **Ctrl+F8** | Toggle tuning mode on/off |
| **Ctrl+F9** | Done — dump `TUNE DONE` values to log |
| **Ctrl+F10** | Cycle mode/target |
| **Ctrl+F11** | Cycle axis X / Y / Z |
| **Ctrl+F12** | Toggle fine / coarse step |
| **Ctrl+F2** | `+ bigger` / `+ <axis>` (grow value) |
| **Ctrl+F3** | `− smaller` / `− <axis>` (shrink value) |

Steps: translation `0.01 m` fine / `0.05 m` coarse; rotation `1°` fine / `5°`
coarse; character scale `0.01` fine / `0.05` coarse. Modes cycle through
`rootOffset`, `characterRotation`, `cameraOffset`, `cameraRotation`, then
`ikLeftArm`, `ikRightArm`, `ikLeftFoot`, `ikRightFoot` offset and rotation
attributes, then `characterScale`.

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

Hotkey recipes are therefore pruned to the four exactly-once candidates, with
**Ctrl+F6** cycling and wrapping: `GEO` (`geo`) → `GEO+ROOT` (`geoRoot`,
default) → `GEO+SKEL` (`geoSkel`) → `GEO+ANCHOR` (`geoAnchor`). Every recipe
change atomically resets applied targets and re-composes the stored scale so the
visible state always equals the current recipe × current value. Empty sets are
unreachable from hotkeys. The Help Menu shows `Recipe <i>/<n> <NAME>` only in
`characterScale` mode, with ` (no live target!)` appended if the last resolve
was empty; `+ bigger` is listed above `− smaller`, and `Axis` appears only for
vector modes. `combined` and `upScaleCombine` remain parseable but are
deprecated and unreachable from hotkeys.

**Acceptance expectation:** with exactly-once recipes **Ctrl+F2 must visibly
grow the whole character and Ctrl+F3 shrink it**. If a recipe does not do that,
it is not uniform.

### Scripted `upScaleProbe` v2 workflow (one launch, three views per variant)

1. User (3–6 min with all views; faster with a subset): optionally press
   **Ctrl+F1** (`UP_PROBE_VIEWS`) to cycle the Help Menu probe views
   `all` → `side+front` → `side` → `front` → `driver` → `side+driver` →
   `front+driver` (session-only; resets to `all` on restart). Launch save slot
   3, walk within ~5 m of the Valtra, press **Ctrl+F4** (or run
   `upScaleProbe`), wait for `[UniversalPassengers] [UPPROBE] done`, then quit.
   No eyeballing during the matrix. Probe start logs
   `[UPPROBE] config views=<side,front,...>`.
2. Probe matrix (24 variants at `s=1.15`; `perBone` is forced to always run):
   `V0 baseline`; `V1 geo` (best-so-far control); `V2 perBone`;
   `V3 geoPerBone`; combos `V4 perBone+styleRoots`, `V5 geo+attachments`,
   `V6 geo+styleRoots`, `V7 geo+styleRoots+perBone`, `V8 geo+characterLink`,
   `V9 geo+skeletonRoot`, `V10 geo+animationRoot`, `V11 geo+playerF`,
   `V12 geo+anchor`; singles `V13 attachments`, `V14 styleRoots`,
   `V15 characterLink`, `V16 animationRoot`, `V17 playerF`,
   `V18 skeletonRoot`, `V19 anchor`; combos `V20 styleRoots+characterLink`,
   `V21 geo+attachments+styleRoots`, `V22 geo+perBone+animationRoot`;
   `V99` old nested `ALL` combined control. New methods/selectors:
   `geoPerBone`, `attachments`, `styleRoots` (live HumanModel `faceNode`,
   `hairNode`, `headgearNode`, `glassesNode`, `facegearNode`, `beardNode`,
   `topNode`, `glovesNode`, `bottomNode`, `footwearNode`, `onepieceNode`),
   `characterLink`, `skeletonRoot`, `animationRoot`, `playerF`, and explicit
   `composite:<selector>+...`. Pivot compensation is not auto-queued in v2.
   It forces preview ON for the run, restores the pre-probe preview state, and
   stops the inspect camera/session it created.
3. Inspect camera views (one reused root-linked camera, verified linked and
   active by readback, refresh/re-assert every probe frame):
   - `side`: `{side * 2.2, 0.4, -0.5}` from the seat anchor, target seat,
     FOV 50;
   - `front`: `{0, 0.4, 2.5}` in front of the cab facing back at the seat,
     FOV 50;
   - `driver`: in-cab from driver eye/head looking at passenger torso
     (`target {0, 0.35, 0}`, FOV 68). Prefers `spec_enterable.cameras` indoor
     camera, then i3dMappings `indoorCamera1` / `indoorCamera`, then
     `playerSkin` + head offset, then fallback `{-side * 0.65, 0.9, -0.1}`.
     The source is logged (`source=`). View switches log
     `TUNE inspect camera view=<view> active=<name> expected=up_inspect_camera ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m> source=<...> fov=<...>`.
   Look direction follows the engine −Z convention (`dir=` = camera−target,
   `look=` = target−camera). A re-assert logs
   `[UPPROBE] <step> camera reasserted (active=<name>)`.
4. Capture queue: after `SCREENSHOT_DELAY_MS=1500` and `HOLD_MS=3000` hold,
   each variant captures the enabled views in canonical order (`side`, `front`,
   `driver` filtered to the selected subset) as
   `modSettings/UniversalPassengers/probe_<step>_<view>.png`. Each capture
   uses `renderScreenshot` (1920×1080 png args) with `saveScreenshot` fallback
   and validates asynchronously up to `SCREENSHOT_VALIDATE_MS=2500` before the
   next view/step; pending validation blocks step advance (`io.open` is never
   called; missing files fail via `fileExists`, optional `getFileSize` catches
   zero-byte files, otherwise `fileExists` acceptance applies). Per-capture
   logs include `view=`:
   `[UPPROBE] screenshot <step> view=<side|front|driver> result=ok|fail method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name> reason=...`.
   A per-view failure is logged and the remaining views/steps continue. Probe
   start logs
   `[UPPROBE] capture validation api: fileExists=<type> getFileSize=<type> io.open=disabled`.
   The `summary:` and `done` lines include
   `screenshots=OK|FAIL (ok=N, failed=M)` where N = steps × enabled views
   (72 for all-OK with all three views; 48 with `side+front`); `INVALID (no
   valid visual evidence)` only if zero valid captures overall.
5. Agent: grep only `[UPPROBE]` and `TUNE inspect camera` from `log.txt`; read
   the per-variant one-liners (`bone=`, `rigid=`, `body=`, `style=`, `nodes=`,
   `ancestry=`, `nest=`, `uniform=PASS|FAIL|FAIL(nested)`), the nested
   `double-scale candidate:` warnings, node local/world scales, identity/origin
   lines, `hierarchy:`/`hierarchy style(N):` baseline dump, per-view
   `screenshot ... view=... result=...` lines, `summary:`, `winner:`, and
   `done` / `INVALID` status. `uniform=PASS` requires bone, rigid, body and
   live style branches near `s` and no nested scaled-node pair.
6. User eyeball pass: open PNGs grouped per variant
   (`probe_<step>_side.png`, `_front.png`, `_driver.png`). Start with `V1` to
   judge body scale/hat/roof clipping from all three angles, then perBone/combo
   candidates. Report limbs connected, hat/hair/glasses/headgear attached and
   scaled, roof/seat clipping, and closest branch/combination.
7. Decision (no descope in this round):
   - **Good variant:** user confirms, sweeps 0.9 / 1.1 with **Ctrl+F3** /
     **Ctrl+F2** (`+` must grow the whole character), presses **Ctrl+F9**.
     Agent greps `TUNE DONE`, transcribes `characterScale` +
     `characterScaleMethod` into `config/vehicles.xml`, validates, packages,
     cold-load verifies.
   - **No good variant:** analyze branch metrics/`FAIL(nested)` flags and refine
     the matrix for the next launch (user decision; no automatic descope).
   - An INVALID run is not a completed verification: fix the test and re-run.

`upScaleCombine [skeleton|components|root|anchor]...` is deprecated dev-only
(set of the old combined method; no args prints current set + usage).
`upScaleMethod` usage includes the new methods:
`[combined[:members]|skeleton|components|root|anchor|link|geo|geoRoot|geoSkel|geoAnchor|perBone|geoPerBone|attachments|styleRoots|characterLink|skeletonRoot|animationRoot|playerF|composite:<selector>+...]`.

## Console commands (developer console)

The console is optional for verification — **Ctrl+F4** runs the probe,
**Ctrl+F6** cycles recipes, and **Ctrl+F5** dumps the character tree. To enable
the developer console: quit the game, edit `game.xml` and set
`<development><controls>true</controls></development>` (leave `openDevConsole`
alone), launch, then press the key between `Esc` and `1` to open the console.
Run `upScaleProbe` / `upScaleMethod` / `upDebugDumpCharacter` / `upTestRun`
there, and revert `controls` to `false` afterwards. Note:
`<console enable="true"/>` under `<logging>` is only the in-game log echo — it
is **not** the developer console.

| Command | Purpose |
|---|---|
| `upTuneStart [seatIndex]` | Bind/rebind tuning to occupied or nearest injected vehicle (default seat 1) |
| `upTuneTarget <mode>` | Select mode by config attribute name (e.g. `rootOffset`, `ikLeftArmOffset`, `characterScale`) |
| `upTuneSet <mode> <x> <y> <z>` | Set vector mode to absolute config-space values |
| `upTuneSet characterScale <value>` | Set character uniform scale |
| `upTuneNudge <mode> <dx> <dy> <dz>` | Add config-space delta (translation m / rotation degrees) |
| `upTuneNudge characterScale <delta>` | Add uniform scale delta |
| `upTunePrint` | Log the `TUNE DONE` line(s) |
| `upTuneDone` | Alias for `upTunePrint` |
| `upTuneInspect [on\|off\|toggle] [x y z]` | Toggle deterministic inspect camera, optional vehicle-local seat offset |
| `upDebugDumpCharacter` | Dump the preview character node tree (name, translation, scale, visibility; depth 10) to log |
| `upScaleProbe` | Run the scripted characterScale probe (one launch; logs `[UPPROBE]` lines) |
| `upScaleMethod [combined[:members]\|skeleton\|components\|root\|anchor\|link\|geo\|geoRoot\|geoSkel\|geoAnchor\|perBone\|geoPerBone\|attachments\|styleRoots\|characterLink\|skeletonRoot\|animationRoot\|playerF\|composite:<selector>+...]` | Dev-only diagnostic: switch the characterScale target method/spec (never persisted, not a config attribute) |
| `upScaleCombine [skeleton\|components\|root\|anchor]...` | **Deprecated** dev-only diagnostic: set the exact combined membership (no args prints current set + usage) |
| `upTestRun` | Run self-test over configured vehicles in the mission |

Fast path when the user dictates a value: run one `upTuneSet`/`upTuneNudge`
command and read one console/log line. The tuning session auto-binds if needed.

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

## Inspect camera (agent fallback only)

The user judges visuals by eye; use the inspect camera only when an agent needs
a deterministic framing. `upTuneInspect` creates one temporary camera
(`up_inspect_camera`) linked directly under the scene root, verifies the
scene-root linkage and activates it only after active-camera readback
verification (raw `setCamera` fallback if needed), and deletes the camera on
toggle-off. It is never persisted and is disabled on dedicated servers.
Optional `x y z` args give a vehicle-local offset from the seat anchor; default
is the `side` view `{side * 2.2, 0.4, -0.5}`, FOV 50°. The probe reuses this
camera across named views `side`, `front`, `driver` (`Tuning.INSPECT_VIEWS` /
`Tuning.resolveInspectView` / `Tuning.setInspectView`), logs
`TUNE inspect camera view=<view> active=... expected=up_inspect_camera ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m> source=<...> fov=<...>`,
and refreshes pose/activation each probe frame during holds. FOV changes use
`setFovY`; `driver` resolves the vehicle indoor camera or fallback and logs its
source. See README for view offsets/targets.

## Troubleshooting

- **No Help Menu entries:** enable **Show Help Menu** in game settings. The mod
  actions are only visible while the game is showing the input help overlay.
- **Missing l10n warnings:** rebuild the zip (`./package.sh`) after editing
  `translations/translation_en.xml`; the validator also checks every mod action
  has an `input_<action>` entry.
- **Old build loaded:** check `log.txt` for `Version: 0.2.14.0` and
  `tuning action registered: UP_SCALE_METHOD`. If you see an older version, you
  copied the stale zip; run `./package.sh` and relaunch.
- **Character scaling:** `TUNE scale <value> (method=<method>) applied to node
  '<name>'` in the log shows which node(s) were actually scaled (default recipe
  `GEO+ROOT` / `geoRoot`; **Ctrl+F6** cycles the four exactly-once recipes).
  `TUNE DONE` includes `scaleMethod="<method>"` (or
  `scaleMethod="combined:<members>"` for the deprecated combined method), and
  the optional `characterScaleMethod` config attribute reproduces it on cold
  load. If a recipe looks wrong, check that line and the `TUNE key UP_TUNE_...`
  direction log; **Ctrl+F5** / `upDebugDumpCharacter` dumps the node
  hierarchy/scale ground truth. With exactly-once recipes `+` must grow the
  whole character; if not, the variant is not uniform.
- **`Recipe i/n NAME (no live target!)`:** the active recipe resolved zero live
  targets on the last apply (for example a mesh component root could not be
  resolved); `+`/`−` presses have nothing to scale. Cycle to another recipe
  (**Ctrl+F6**) or use `upScaleProbe` / `upScaleMethod` diagnostics.
- **Deprecated combined:** old `ALL`/`SKEL+COMP` recipes and `upScaleCombine`
  scale multiple nested levels and are mathematically non-uniform. They remain
  parseable/console-accessible only for compatibility; the validator warns on
  `combined:` in config.
- **Probe errors / screenshots invalid:** `upScaleProbe` logs `[UPPROBE] aborted`
  if loading/style fails, or `[UPPROBE] screenshots unavailable: inspect camera
  not verified active (...)` if the inspect camera cannot be verified active.
  Per-capture lines show `screenshot <step> view=<side|front|driver> result=ok|fail
  method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name>
  reason=...`; `renderScreenshot` failures fall back to `saveScreenshot`;
  validation never calls `io.open` (missing file fails after the async
  validation window, zero-byte is detected only when a `getFileSize` API
  exists; otherwise `fileExists` acceptance applies and the user's PNG eyeball
  is the final validation step). A failed view logs a per-view failure and the
  probe continues remaining views/steps. The `summary:` and `done` lines report
  `screenshots=OK|FAIL (ok=N, failed=M)` where N = variants × 3. If no capture
  succeeded the run is marked `INVALID (no valid visual evidence)` — numeric
  lines still print for diagnostics, but the run is not a completed
  verification: fix the test and re-run, do **not** descope from an INVALID
  run. `TUNE inspect camera view=<view> ... source=... fov=...` confirms
  view/source/root-linkage/pose/look direction; `[UPPROBE] <step> camera
  reasserted (active=<name>)` means the camera had to be re-activated during
  the hold. `uniform=FAIL(nested)` / `double-scale candidate:` indicate an
  ancestor scaled together with a descendant target. Probe is disabled on
  dedicated servers and never persists or syncs anything.
- **No style roots / driver view fallback:** `V0` emits `hierarchy style(N):`
  (N=0 means the HumanModel style fields are not loaded yet/not exposed);
  variants targeting `styleRoots` then log `apply failed: selector 'styleRoots'
  resolved 0 live nodes` and are skipped clearly while the matrix continues.
  The driver view log line includes `source=spec_enterable.cameras[...]`,
  `source=i3dMappings:indoorCamera1`, `source=i3dMappings:playerSkin+head`, or
  `source=fallback:offset` (no indoor camera/mapping in the mock/test vehicle).
  If an individual view fails (`screenshot <step> view=<view> result=fail
  reason=inspect view ... unavailable`), check that line and the other two
  views; only zero total valid captures makes the run INVALID.
- **Only one direction appears to move:** watch the Help Menu numeric value and
  grep `TUNE nudge` in `log.txt`; both Down and Up log their resulting value.
  Camera offset/rotation changes are synced into the live `VehicleCamera`
  cache, so they visibly change the passenger camera view.

## Batch protocol

1. Decide all checks/offsets up front.
2. Package once and launch once.
3. Grep `log.txt` for `[UniversalPassengers]`, `[UPTEST]`, `[UPPROBE]`,
   `TUNE DONE`, and `TUNE nudge` only; never dump the whole log.
4. Read screenshots only for agent-fallback verification, cropped to the
   inspect-camera framing.
5. Keep temporary probe instrumentation removable; verify the final zip without
   it.
