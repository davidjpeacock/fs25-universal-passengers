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

`characterScale` scales the character via the active `CharacterScaler` recipe
(default recipe 1 = `ALL`: `combined:skeleton+components+root+anchor`). Earlier
single methods each moved a different partial piece of the character:
mesh/style-node scale is bypassed for skinned geometry (v0.2.5.0 moved only
rigid hats); skeleton-only scale moves only rigid bone-attached parts such as
hats/hair while the skinned body and clothing stay frozen (v0.2.6.0);
`components` isolates the player i3d component roots that moved the skinned
body in v0.2.4.0. Because no single method was acceptable and manual layering
was impossible under reset-on-switch, one hotkey pair now cycles a fixed list
of seven named recipes:

| # | Name | Spec |
|---|---|---|
| 1 | `ALL` | `combined:skeleton+components+root+anchor` |
| 2 | `SKEL+COMP` | `combined:skeleton+components` |
| 3 | `SKELETON` | `skeleton` |
| 4 | `COMPONENTS` | `components` |
| 5 | `ROOT` | `root` |
| 6 | `ANCHOR` | `anchor` |
| 7 | `LINK` | `link` |

**Ctrl+F6** selects the next recipe, **Ctrl+F4** the previous recipe (both
wrap). Every recipe/membership change atomically resets all applied targets to
base scale and re-composes the stored scale on the new full set, so the visible
state always equals the current recipe × current value. The Help Menu shows
`Recipe <i>/<n> <NAME>` (only in `characterScale` mode) and the previous-recipe
row points at it; if a recipe resolves no live target the row appends
` (no live target!)`. Custom combined sets remain console-only via
`upScaleCombine [skeleton|components|root|anchor]...`. The Help Menu is
temporarily widened/enlarged (800 px lines, larger text) and rows are
mode-gated: `Axis` appears only for vector modes, and the `+ bigger` / `+ axis`
row is listed above the `− smaller` / `− axis` row. The character dump row is
visible only while the preview character is active.

**Note on visible direction:** the keys and labels are consistent (`Ctrl+F2`
grows the value, `Ctrl+F3` shrinks it), but due to how the engine composes
skinned geometry through scaled containers/bones/components, the *visible*
character may appear to shrink while the value grows under some recipes — judge
by eye per recipe. The scale reapplies when a character model/style loads, and
IK hand/foot target offsets scale by the same factor so limbs stay proportional.

### Tuning keys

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

Console commands (developer console): `upTuneStart [seat]`, `upTuneTarget <mode>`,
`upTuneSet <mode> <x> <y> <z>` (or `upTuneSet characterScale <value>`),
`upTuneNudge <mode> <dx> <dy> <dz>` (or `upTuneNudge characterScale <delta>`),
`upTunePrint`, `upTuneDone`, `upTuneInspect [on|off|toggle] [x y z]`,
`upDebugDumpCharacter` (dump the preview character node tree to log),
`upTestRun` (fleet self-test),
`upScaleMethod [combined[:members]|skeleton|components|root|anchor|link]`
(dev-only diagnostic: switches the characterScale target method/spec and
re-applies the current scale; never persisted and not a config attribute), and
`upScaleCombine [skeleton|components|root|anchor]...` (dev-only diagnostic:
sets the exact combined membership; no args prints the current set and usage).
The console is optional — the recipe cycle and dump are available on
**Ctrl+F6** / **Ctrl+F4** / **Ctrl+F5**. See [test/TESTING.md](test/TESTING.md)
for how to enable the developer console if you want it.

Config `<seat>` supports optional per-chain IK overrides (`ikLeftArmOffset`,
`ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
`ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
`ikRightFootRotation`), `characterScale` (default `1.0`), and
`characterScaleMethod` (optional; a single method name or
`combined:<member>+<member>...`, e.g. `combined:skeleton+components+root+anchor`;
absent inherits the module default recipe 1 `ALL`). The config attribute is
deterministic and shipped with the mod, so cold loads reproduce the tuned scale
recipe exactly. If `characterScale` is set without `characterScaleMethod`, the
offline validator prints a warning because the seat inherits the default recipe.

Combined sets containing an ancestor/descendant node pair (for example
`anchor` and `root`, or the skeleton `root` and a component named `root`) log
`TUNE combined ancestry warning: '<A>' is an ancestor of '<B>' (possible
double-scale — judge visually)`. The warning is informational only — it is never
blocked, because which transforms compose for skinned geometry is exactly what
the eye test determines. It is logged once per recipe change (deduplicated by
method + sorted node names), never on every nudge.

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
