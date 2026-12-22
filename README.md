# FS25 Universal Passengers

A Farming Simulator 25 script mod that enables multiplayer passenger seats on all
base-game vehicles that have a passenger seat, and unlocks passenger seats in
singleplayer.

## Status

Phase 1: Valtra T-Series and S-Series runtime seat injection (rig, IK targets,
indoor camera, exit point) plus singleplayer unlock. Pre-Phase 2 harness
included: live seat tuning hotkeys/console commands, per-chain IK config
overrides, offline config validator, self-test sweep, and inspect camera.

## Build / install

```sh
./package.sh
```

or manually:

```sh
zip -r "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/mods/FS25_UniversalPassengers.zip" \
    modDesc.xml icon.dds src config translations -x '*.DS_Store'
```

## Debug seat preview

Press **Left Ctrl + F7** in-game (on foot or in a vehicle) to toggle the
passenger-seat preview character(s). When you are on foot, it targets the
nearest vehicle with passenger seats within ~20 m; inside a vehicle with
passenger seats it toggles that vehicle. The character style falls back through
the vehicle's user style, the local player's own style, and a random helper
style.

## Live seat tuning (local-only cosmetics)

Tuning changes only the running vehicle's seat rig in memory; nothing is
persisted or synced. The shipped `config/vehicles.xml` remains the deterministic
source. The debug preview and tuning controls appear in the vanilla Help Menu
when **Show Help Menu** is enabled in game settings.

### How to tune a seat

1. Walk or drive to the configured vehicle and press **Ctrl+F7** to show
   the preview character.
2. Press **Ctrl+F8** to start tuning. The Help Menu shows `Tuning: ON` and
   the current mode/axis/value.
3. Press **Ctrl+F10** to cycle the mode (what is being adjusted:
   `rootOffset`, `characterRotation`, `cameraOffset`, `cameraRotation`, each IK
   arm/foot offset and rotation, or `characterScale`).
4. For 3-axis modes, press **Ctrl+F11** to cycle the axis X → Y → Z.
5. Press **Ctrl+F2** (Up / plus) or **Ctrl+F3** (Down / minus) to
   adjust the selected value. For `characterScale`, Up grows and Down shrinks the
   character uniformly.
6. Press **Ctrl+F12** to switch between fine steps (`0.01 m` / `1°` /
   `0.01` scale) and coarse steps (`0.05 m` / `5°` / `0.05` scale).
7. When it looks right, press **Ctrl+F9** (**Done**). This writes
   `[UniversalPassengers] TUNE DONE ...` line(s) to `log.txt` for the agent to
   transcribe into `config/vehicles.xml`. No save/quit is needed.

The Help Menu labels update live: they show the current mode and numeric value,
the selected axis, the current step, and whether Down/Up are moving `-X/+X` or
shrinking/growing the character. While tuning is active the Help Menu is
temporarily widened and enlarged so the labels and keys are easy to read, then
restored to normal when tuning stops.

`characterScale` scales the character via the active `CharacterScaler` method
(default `combined`). Earlier methods each moved a different partial piece of
the character: mesh/style-node scale is bypassed for skinned geometry (v0.2.5.0
moved only rigid hats); skeleton-only scale moves only rigid bone-attached parts
such as hats/hair while the skinned body and clothing stay frozen (v0.2.6.0);
`components` isolates the player i3d component roots that moved the skinned
body in v0.2.4.0. Because no single method was acceptable, `combined` applies
several methods' targets simultaneously at one consistent `characterScale`
value. Its initial membership is `skeleton+components`; **Ctrl+F4** toggles the
next member (toggle-then-advance over `skeleton` → `components` → `root` →
`anchor`), and every membership or method change atomically resets all applied
targets and re-composes the new full set so no stale scaling remains. The Help
Menu labels show `Scale Method: combined (<members>)` and
`Combine set: <members> (next: <member>)`. Membership edits are allowed while a
single method is active and take effect when you cycle back to `combined`.
**Ctrl+F6** cycles methods (`combined` → `skeleton` → `components` → `root` →
`anchor` → `link`; `link` is an experimental standalone diagnostic), or use
`upScaleMethod [combined|skeleton|components|root|anchor|link]` in the console.
The scale reapplies when a character model/style loads, and IK hand/foot target
offsets scale by the same factor so limbs stay proportional. Use **Ctrl+F2**
(`Up`) to grow (scale +) and **Ctrl+F3** (`Down`) to shrink (scale −).

### Tuning keys

| Keys | Action |
|---|---|
| **Ctrl+F7** | Toggle debug preview character(s) (on foot or in a vehicle; from outside, nearest vehicle with passenger seats within ~20 m) |
| **Ctrl+F5** | Dump the preview character node tree to log (`DEBUG CHAR`; depth 10) |
| **Ctrl+F6** | Cycle `characterScale` method: combined → skeleton → components → root → anchor → link |
| **Ctrl+F4** | Toggle the next `combined` member (set label shows members + next) |
| **Ctrl+F8** | Toggle tuning mode on/off |
| **Ctrl+F9** | Done — dump `TUNE DONE` values to log |
| **Ctrl+F10** | Cycle mode/target |
| **Ctrl+F11** | Cycle axis X / Y / Z |
| **Ctrl+F12** | Toggle fine / coarse step |
| **Ctrl+F2** | Up / plus current mode + axis |
| **Ctrl+F3** | Down / minus current mode + axis |

Console commands (developer console): `upTuneStart [seat]`, `upTuneTarget <mode>`,
`upTuneSet <mode> <x> <y> <z>` (or `upTuneSet characterScale <value>`),
`upTuneNudge <mode> <dx> <dy> <dz>` (or `upTuneNudge characterScale <delta>`),
`upTunePrint`, `upTuneDone`, `upTuneInspect [on|off|toggle] [x y z]`,
`upDebugDumpCharacter` (dump the preview character node tree to log),
`upTestRun` (fleet self-test),
`upScaleMethod [combined|skeleton|components|root|anchor|link]` (dev-only
diagnostic: switches the characterScale target method and re-applies the current
scale; never persisted and not a config attribute), and
`upScaleCombine [skeleton|components|root|anchor]...` (dev-only diagnostic:
sets the exact combined membership; no args prints the current set and usage).
The console is optional — the same methods and dump are available on **Ctrl+F6**
/ **Ctrl+F4** / **Ctrl+F5**. See [test/TESTING.md](test/TESTING.md) for how to
enable the developer console if you want it.

Config `<seat>` supports optional per-chain IK overrides (`ikLeftArmOffset`,
`ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
`ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
`ikRightFootRotation`), `characterScale` (default `1.0`), and
`characterScaleMethod` (optional; a single method name or
`combined:<member>+<member>...`, e.g. `combined:skeleton+components`; absent
inherits the module default `combined`). The config attribute is deterministic
and shipped with the mod, so cold loads reproduce the tuned scale method exactly.
If `characterScale` is set without `characterScaleMethod`, the offline validator
prints a warning because the seat inherits the default method.

Combined sets containing an ancestor/descendant node pair (for example
`anchor` and `root`, or the skeleton `root` and a component named `root`) log
`TUNE combined ancestry warning: '<A>' is an ancestor of '<B>' (possible
double-scale — judge visually)`. The warning is informational only — it is never
blocked, because which transforms compose for skinned geometry is exactly what
the eye test determines.

Validate config offline (no game launch):

```sh
python3 tools/validate_config.py
```

See [test/TESTING.md](test/TESTING.md) for the test-save recipe and primary
Phase 2 tuning loop.

## Prompts

The "Enter vehicle (Passenger)" prompt uses the vanilla HUD help menu. If prompts
are not visible, enable **Show Help Menu** in the game settings.


## Testing

### Install (both players)
1. Drop FS25_UniversalPassengers.zip into your FS25 mods/ folder.
2. Start FS25 and enable the mod.

### Singleplayer
1. Load a save with a Valtra T-Series or S-Series.
2. Enter the tractor.
3. Press Ctrl+F7 — a second person should appear in the instructor seat.
4. Press Ctrl + G to switch to the passenger seat.
5. Press C — you should switch to the passenger cab camera.

### Multiplayer test
1. Host a game where the save uses a Valtra T-Series or S-Series.
2. Player 1 gets in the driver seat.
3. Player 2 walks up to the tractor, gets “Enter vehicle (Passenger)”, press E.
4. Passenger presses C to switch cameras, E to exit.
5. Check log.txt for errors if anything fails.
