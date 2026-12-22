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
| Probe screenshots (user eyeballed after run) | `.../FarmingSimulator2025/modSettings/UniversalPassengers/probe_<step>.png` |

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
| **Ctrl+F4** | Run the scripted `characterScale` probe (`upScaleProbe`; logs `[UPPROBE]`) |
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

### Scripted `upScaleProbe` workflow (one launch)

1. User (about a minute): launch save slot 3, walk within ~5 m of the Valtra,
   press **Ctrl+F4** (or run `upScaleProbe`), wait for
   `[UniversalPassengers] [UPPROBE] done`, then quit. No eyeballing during the
   matrix.
2. Probe steps: `V0` baseline; `V1 geo`, `V2 geoRoot`, `V3 geoSkel`,
   `V4 geoAnchor` at `s=1.15`; each geo* variant repeated with pivot
   compensation (`V1c`…`V4c`) if skeleton/mesh origin drift exceeds 2 cm;
   `V4b` old nested `ALL` control at `1.15`; `V5 perBone` only if all geo*
   variants failed the uniformity ratio test. It forces preview ON for the run,
   restores the pre-probe preview state, and stops the H7 inspect camera it
   created. The probe inspect camera is linked directly under the scene root
   (ScreenshotStudio pattern, no intermediate base node), linkage verified by
   `getParent(camera) == getRootNode()`, verified active by active-camera
   readback (with a raw `setCamera` fallback), and refreshed/re-asserted every
   probe frame during holds. Look direction follows the engine's −Z convention:
   `setWorldDirection` receives `camera − seat`, logged as `dir=`, while
   `look=` logs the normalized seat-facing direction (`seat − camera`).
   Activation logs
   `TUNE inspect camera active=<name> expected=up_inspect_camera ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m>`;
   a re-assert logs `[UPPROBE] <step> camera reasserted (active=<name>)`.
   Each capture uses `renderScreenshot` (1920×1080 png, Screenshot Studio's
   proven editor args) with `saveScreenshot` fallback, logs
   `[UPPROBE] screenshot <step> result=ok|fail method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name>`,
   and validates the file asynchronously for up to 2.5 s without reading it
   (`io.open` is never called; missing files fail via `fileExists`, an optional
   `getFileSize` API catches zero-byte files when present, otherwise `fileExists`
   acceptance is used; `modSettings/UniversalPassengers/probe_<step>.png`).
   Probe start logs
   `[UPPROBE] capture validation api: fileExists=<type> getFileSize=<type> io.open=disabled`.
   Per-capture logs use `size=<n>` (`size=0` when no size API is available).
   Earlier 0-byte probe PNGs were caused by the old validation read-open
   clobbering the rendered files, not by the capture itself. The `summary:` and
   `done` lines include `screenshots=OK|FAIL (ok=N, failed=M)`. If no valid
   screenshot succeeded the run is marked `INVALID (no valid visual evidence)`;
   numeric `[UPPROBE]` lines still print for diagnostics. An INVALID run is
   **not** a completed verification — fix the test and re-run, do **not**
   descope from it.
3. Agent: grep only `[UPPROBE]` from `log.txt`; read the per-step one-liners
   (`bone=` / `rigid=` ratios, `nodes=`, `ancestry=`), node/local/world-scale
   and identity lines, pivot deltas, `screenshot ... result=... activeCam=...`
   lines, the `summary:` line, `winner:` line, and `done` / `INVALID` status.
4. User eyeball pass: open
   `modSettings/UniversalPassengers/probe_<step>.png` and confirm the character
   is clearly framed in each variant (the agent's evidence is the log lines;
   the user judges the pictures by eye).
5. Decision:
   - **Uniform winner:** user selects the winning recipe with **Ctrl+F6**
     (only the four exactly-once recipes), sweeps 0.9 / 1.1 with
     **Ctrl+F3** /**Ctrl+F2** (`+` must grow the whole character), picks the
     value, and presses **Ctrl+F9**. Agent greps `TUNE DONE`, transcribes
     `characterScale="..."` + `characterScaleMethod="<winner>"` into
     `config/vehicles.xml`, validates, packages, and does one cold-load
     verification launch.
   - **Uniform but drifting:** use the compensated variant as winner (the probe
     already captured both).
   - **No uniform variant:** hard auto-descope — remove `characterScale` from
     the user-facing tuning modes/hotkeys/Help rows, keep `CharacterScaler` +
     `upScaleProbe` inert behind dev console tooling with a doc note ("no
     supported engine path for HumanModel scaling; re-run `upScaleProbe` after
     game updates"), deprecate `characterScale` / `characterScaleMethod` in the
     validator with warnings, and fit seats at scale 1.0 via rootOffset/IK
     (Phase 1 style). No further scale iterations.

`upScaleCombine [skeleton|components|root|anchor]...` is deprecated dev-only
(set of the old combined method; no args prints current set + usage).
`upScaleMethod` usage includes the new methods:
`[combined[:members]|skeleton|components|root|anchor|link|geo|geoRoot|geoSkel|geoAnchor|perBone]`.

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
| `upScaleMethod [combined[:members]\|skeleton\|components\|root\|anchor\|link\|geo\|geoRoot\|geoSkel\|geoAnchor\|perBone]` | Dev-only diagnostic: switch the characterScale target method/spec (never persisted, not a config attribute) |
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
a deterministic framing. `upTuneInspect` creates a temporary camera linked
directly under the scene root on the cab side looking at the seat (engine −Z
convention: `setWorldDirection` receives `camera − seat`), verifies the
scene-root linkage and activates it only after active-camera readback
verification (raw `setCamera` fallback if needed), logs `TUNE inspect camera
active=... expected=up_inspect_camera ok=true linked=true ... dir=(...) look=(...) ...`,
and deletes the camera on toggle-off. It is never persisted and is disabled on
dedicated servers. Optional `x y z` args give a vehicle-local offset from the
seat anchor; default is `(side * 2.2, 0.4, -0.5)`, FOV 50°. The scale probe uses
this camera for its screenshots, refreshing pose/activation each probe frame
during holds.

## Troubleshooting

- **No Help Menu entries:** enable **Show Help Menu** in game settings. The mod
  actions are only visible while the game is showing the input help overlay.
- **Missing l10n warnings:** rebuild the zip (`./package.sh`) after editing
  `translations/translation_en.xml`; the validator also checks every mod action
  has an `input_<action>` entry.
- **Old build loaded:** check `log.txt` for `Version: 0.2.13.0` and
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
  Per-capture lines show `screenshot <step> result=ok|fail method=<render_png|saveScreenshot>
  size=<n> path=<path> activeCam=<name> reason=...`; `renderScreenshot` failures
  fall back to `saveScreenshot`; validation never calls `io.open` (missing file
  fails after the async validation window, and zero-byte is detected only when a
  `getFileSize` API exists; otherwise `fileExists` acceptance applies and the
  user's PNG eyeball is the final validation step). The `summary:` and `done` lines report
  `screenshots=OK|FAIL (ok=N, failed=M)`. If no screenshot succeeded the run is
  marked `INVALID (no valid visual evidence)` — numeric lines still print for
  diagnostics, but the run is not a completed verification: fix the test and
  re-run, do **not** descope from an INVALID run. `TUNE inspect camera active=...
  ok=true linked=true ... dir=(...) look=(...)` confirms root-linkage, pose,
  and look direction; `[UPPROBE] <step> camera reasserted (active=<name>)`
  means the camera had to be re-activated during the hold. Probe is disabled
  on dedicated servers and never persists or syncs anything.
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
