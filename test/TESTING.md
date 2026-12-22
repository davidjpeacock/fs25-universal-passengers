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
   adjust the selected value. For `characterScale`, Up grows the character and
   Down shrinks it. Both directions are logged (`TUNE nudge ...`) and the
   Help Menu value updates immediately.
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
| **Ctrl+F6** | Next `characterScale` recipe: ALL → SKEL+COMP → SKELETON → COMPONENTS → ROOT → ANCHOR → LINK |
| **Ctrl+F4** | Previous `characterScale` recipe (wraps both ways) |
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
attributes, then `characterScale`. `characterScale` uses a fixed recipe cycle
(**Ctrl+F6** next / **Ctrl+F4** previous, wrapping): `ALL`
(`combined:skeleton+components+root+anchor`; default) → `SKEL+COMP`
(`combined:skeleton+components`) → `SKELETON` → `COMPONENTS` → `ROOT` →
`ANCHOR` → `LINK` (standalone diagnostic). Every recipe change atomically
resets applied targets and re-composes the stored scale so the visible state
always equals the current recipe × current value; empty sets are unreachable
from hotkeys (custom sets remain console-only via `upScaleCombine`). The Help
Menu shows `Recipe <i>/<n> <NAME>` only in `characterScale` mode, with
` (no live target!)` appended if the last resolve was empty; the previous-recipe
row points at the same live recipe. The `Axis` row appears only for vector
modes; the `+ bigger` / `+ <axis>` row is listed above `− smaller` / `− <axis>`.
Corrected rationale: mesh/style-node scale is bypassed for skinned geometry
(0.2.5.0 moved only rigid hats); skeleton-only scale moves only rigid
bone-attached parts such as hat/hair while the skinned body/clothing stays
frozen (0.2.6.0); `components` scales the player i3d component root nodes
(isolating the set that moved the skinned body in 0.2.4.0); `combined` applies
several methods' targets simultaneously at one consistent scale value. Because
the engine composes skinned geometry through scaled containers/bones/components,
the *visible* direction may appear inverted on some recipes (the character can
look smaller while the value grows) even though key wiring and labels are
consistent (`Ctrl+F2` = + grow, `Ctrl+F3` = − shrink); judge by eye per recipe.
IK target offsets scale proportionally.

## Console commands (developer console)

The console is optional for verification — **Ctrl+F6** cycles the scale method
and **Ctrl+F5** dumps the character tree. To enable the developer console:
quit the game, edit `game.xml` and set
`<development><controls>true</controls></development>` (leave
`openDevConsole` alone), launch, then press the key between `Esc` and `1` to open
the console. Run `upScaleMethod` / `upDebugDumpCharacter` / `upTestRun` there,
and revert `controls` to `false` afterwards. Note: `<console enable="true"/>`
under `<logging>` is only the in-game log echo — it is **not** the developer
console.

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
| `upScaleMethod [combined[:members]\|skeleton\|components\|root\|anchor\|link]` | Dev-only diagnostic: switch the characterScale target method/spec (never persisted, not a config attribute) |
| `upScaleCombine [skeleton\|components\|root\|anchor]...` | Dev-only diagnostic: set the exact combined membership (no args prints current set + usage) |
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
`characterScaleMethod` prints a `[WARN]` (inherits module default recipe `ALL`).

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
a deterministic framing. `upTuneInspect` creates a temporary camera on the cab
side looking at the seat, activates it, and deletes it on toggle-off. It is
never persisted and is disabled on dedicated servers. Optional `x y z` args
give a vehicle-local offset from the seat anchor; default is
`(side * 2.2, 0.4, -0.5)`, FOV 50°.

## Troubleshooting

- **No Help Menu entries:** enable **Show Help Menu** in game settings. The mod
  actions are only visible while the game is showing the input help overlay.
- **Missing l10n warnings:** rebuild the zip (`./package.sh`) after editing
  `translations/translation_en.xml`; the validator also checks every mod action
  has an `input_<action>` entry.
- **Old build loaded:** check `log.txt` for `Version: 0.2.9.0` and
  `tuning action registered: UP_TUNE_MODE`. If you see an older version, you
  copied the stale zip; run `./package.sh` and relaunch.
- **Character scaling:** `TUNE scale <value> (method=<method>) applied to node
  '<name>'` in the log shows which node(s) were actually scaled (default recipe
  `ALL`; use **Ctrl+F6** next recipe / **Ctrl+F4** previous recipe, or
  `upScaleMethod` / `upScaleCombine` in the console). `TUNE DONE` includes
  `scaleMethod="combined:<members>"` (or the single method name), and the
  optional `characterScaleMethod` config attribute reproduces it on cold load.
  If a recipe looks wrong, check that line and the `TUNE key UP_TUNE_...`
  direction log; **Ctrl+F5** / `upDebugDumpCharacter` dumps the node
  hierarchy/scale ground truth. Remember the visible effect can invert per
  recipe (judge by eye).
- **`Recipe i/n NAME (no live target!)`:** the active recipe resolved zero live
  targets on the last apply (for example a custom console-only set with no
  matching nodes); `+`/`−` presses have nothing to scale. Cycle to a built-in
  recipe (**Ctrl+F6** / **Ctrl+F4**) or fix membership with `upScaleCombine`.
- **Combined ancestry warning:** `TUNE combined ancestry warning: '<A>' is an
  ancestor of '<B>' (possible double-scale — judge visually)` means two
  selected combined targets are in the same parent/child chain (for example
  `anchor` is an ancestor of the model `root`, or the skeleton `root` shares its
  name with a component `root`). It is logged once per recipe change
  (deduplicated by method + sorted node names), never on every nudge, and never
  blocks the combination — judge the result by eye; the warning just flags a
  possible double-scale.
- **Only one direction appears to move:** watch the Help Menu numeric value and
  grep `TUNE nudge` in `log.txt`; both Down and Up log their resulting value.
  Camera offset/rotation changes are now synced into the live `VehicleCamera`
  cache, so they should visibly change the passenger camera view.

## Batch protocol

1. Decide all checks/offsets up front.
2. Package once and launch once.
3. Grep `log.txt` for `[UniversalPassengers]`, `[UPTEST]`, `TUNE DONE`, and
   `TUNE nudge` only; never dump the whole log.
4. Read screenshots only for agent-fallback verification, cropped to the
   inspect-camera framing.
5. Keep temporary probe instrumentation removable; verify the final zip without
   it.
