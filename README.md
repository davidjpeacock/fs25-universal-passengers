# FS25 Universal Passengers

A Farming Simulator 25 script mod that enables multiplayer passenger seats on all
base-game vehicles that have a passenger seat, and unlocks passenger seats in
singleplayer.

## Status

Phase 1: Valtra T-Series and S-Series runtime seat injection (rig, IK targets,
indoor camera, exit point) plus singleplayer unlock. Pre-Phase 2 harness
included: live seat tuning hotkeys/console commands, per-chain IK config
overrides, offline config validator, self-test sweep, inspect camera, and the
scripted `characterScale` probe.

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
   adjust the selected value.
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

### characterScale: exactly-once recipes and the scripted probe

Earlier combined recipe attempts could never scale uniformly: scaling several
nested hierarchy levels at once (`ALL` = model anchor + model root + component
roots + skeleton) multiplies factors through the chain, so different parts
receive s, s² or s³ and the visible result contradicts the `+`/`−` label. That
"consistent scale on every member" rule was a composition math error; the
corrected rule is **exactly-once-per-chain**.

Engine model (consistent with all earlier observations; tested by the probe):

- Skinned body/clothing vertices are computed in skeleton-relative space and
  drawn through the skinned mesh's **component transform** (`GEO`), so only that
  component root's scale reaches the skin, exactly once.
- Rigid bone-attached parts (hat, hair, glasses) are drawn through their
  bone-chain world transforms, so they follow scale applied to a single node of
  their parent chain.
- Scaling a nested ancestor *and* descendant double-scales whatever composes
  through both; scale must enter each root→leaf render chain exactly once.

The hotkey cycle (**Ctrl+F6**, wrapping) is therefore pruned to the four
exactly-once candidates:

| # | Name | Spec | Target |
|---|---|---|---|
| 1 | `GEO` | `geo` | mesh component root only |
| 2 | `GEO+ROOT` | `geoRoot` | mesh component root + model `rootNode` (default) |
| 3 | `GEO+SKEL` | `geoSkel` | mesh component root + skeleton node |
| 4 | `GEO+ANCHOR` | `geoAnchor` | mesh component root + rig character anchor |

The default recipe is `GEO+ROOT`. Every recipe change atomically resets all
applied targets to base scale/translation and re-composes the stored scale on
the new full set. The Help Menu shows `Recipe <i>/<n> <NAME>` only in
`characterScale` mode (with ` (no live target!)` if the last resolve was empty),
`+ bigger` above `− smaller`, and `Axis` only for vector modes. The old
`combined` method and `upScaleCombine` console command remain parseable for
config/validator compatibility but are **deprecated** and unreachable from
hotkeys.

**Acceptance expectation for exactly-once recipes:** with these recipes
**Ctrl+F2 must visibly grow the whole character and Ctrl+F3 shrink it**. If a
variant does not do that, it is not uniform — do not accept it.

#### Scripted probe (one launch, no eyeballing during the matrix)

1. Launch, walk within ~5 m of the Valtra, press **Ctrl+F4** (or run
   `upScaleProbe`). Wait for `[UniversalPassengers] [UPPROBE] done` (~30 s;
   up to a couple of minutes if screenshots/loading are slow), then quit.
2. The probe forces the preview character on for its duration, creates the H7
   inspect camera for fixed seat-side framing (linked directly under the scene
   root, verified linked and active by readback), and runs:
   - `V0` baseline;
   - `V1 geo`, `V2 geoRoot`, `V3 geoSkel`, `V4 geoAnchor` at `s=1.15`, each
     held 4 s and captured without and (when chain-origin drift exceeds 2 cm)
     with automatic pivot compensation (`V1c`…`V4c`);
   - `V4b` control: the old nested `ALL` spec at `1.15`;
   - `V5 perBone` only if every `geo*` variant failed the uniformity ratio test
     (per-bone proportional local-translation scaling of the skeleton component
     subtree, with per-frame reapply if an idle animation is active).
   Screenshots go to `modSettings/UniversalPassengers/probe_<step>.png`.
   Capture uses `renderScreenshot` (1920×1080 png, the proven Screenshot
   Studio editor args) with `saveScreenshot` as fallback, then validates the
   file asynchronously for up to 2.5 s without reading it (`io.open` is never
   called; FS25 rejects read modes). Missing files fail via `fileExists`, an
   optional `getFileSize` API detects zero-byte files when present, and when no
   size API exists a present file is accepted via `fileExists`-only validation
   (ScreenshotStudio precedent). Probe start logs
   `[UPPROBE] capture validation api: fileExists=<type> getFileSize=<type> io.open=disabled`.
   Each capture is logged as
   `[UPPROBE] screenshot <step> result=ok|fail method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name>`;
   when no size API is available `size=0` is logged. Note: earlier 0-byte probe
   PNGs were caused by the old validation read-open clobbering the files, not by
   the capture itself. The inspect
   camera pose/activation is refreshed every probe frame during holds; an
   engine-direction note: GIANTS cameras look along local **−Z**, so the
   `setWorldDirection` argument is `camera − seat`; the log shows both
   `dir=` (engine argument) and `look=` (normalized seat−camera facing
   direction). If activation had to be re-asserted the log shows
   `<step> camera reasserted (active=<name>)`. Camera activation itself logs
   `TUNE inspect camera active=<name> expected=up_inspect_camera ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...) dist=<m>`.
3. Grep `log.txt` only for `[UPPROBE]` lines: each step logs resolved nodes,
   local/world scales, node-identity facts, ancestry pairs, pivot deltas, and a
   one-liner such as
   `[UPPROBE] V2 geoRoot s=1.15: bone=1.150 rigid=1.150 nodes='GEO, playerF' ancestry=none`;
   a `summary:` line (including `screenshots=OK|FAIL (ok=N, failed=M)`) and a
   `winner:` line close the run. If no screenshot succeeded (or the inspect
   camera could not be verified active), the run is marked
   `INVALID (no valid visual evidence)` — that is **not** a completed
   verification: fix the test and re-run, do **not** descope from an INVALID run.
4. User eyeball pass: open
   `modSettings/UniversalPassengers/probe_<step>.png` after the run to confirm
   the character is clearly framed in each variant (the agent's evidence is the
   log lines; the user judges the pictures by eye).
5. If there is a uniform winner, select it with **Ctrl+F6**, sweep 0.9 / 1.1
   with **Ctrl+F3** / **Ctrl+F2** (`+` must grow the whole character), press
   **Ctrl+F9**, and transcribe `characterScale="..."` +
   `characterScaleMethod="<winner>"` into `config/vehicles.xml`.
6. If no variant is uniform: descope `characterScale` (fit seats at scale 1.0
   via `rootOffset`/IK only), per the plan's hard auto-descope exit. No further
   scale iterations after that.

`upScaleCombine` is deprecated dev-only and kept only for compatibility; use
the four hotkey recipes or `upScaleMethod geo|geoRoot|geoSkel|geoAnchor|perBone`
for individual diagnostics. `CharacterScaler` / `upScaleProbe` remain inert
behind console/hotkey tooling if `characterScale` is descoped.

### Tuning keys

| Keys | Action |
|---|---|
| **Ctrl+F7** | Toggle debug preview character(s) (on foot or in a vehicle; from outside, nearest vehicle with passenger seats within ~20 m) |
| **Ctrl+F5** | Dump the preview character node tree to log (`DEBUG CHAR`; depth 10; row visible only while preview is active) |
| **Ctrl+F4** | Run the scripted `characterScale` probe (`upScaleProbe`; one run, logs `[UPPROBE]`) |
| **Ctrl+F6** | Next `characterScale` recipe: GEO → GEO+ROOT → GEO+SKEL → GEO+ANCHOR |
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
`upScaleProbe` (run the scripted `characterScale` probe),
`upScaleMethod [combined[:members]|skeleton|components|root|anchor|link|geo|geoRoot|geoSkel|geoAnchor|perBone]`
(dev-only diagnostic: switches the characterScale target method/spec and
re-applies the current scale; never persisted), and
`upScaleCombine [skeleton|components|root|anchor]...` (**deprecated** dev-only
combined membership diagnostic; no args prints the current set and usage).
The console is optional — the probe, recipe cycle, and dump are available on
**Ctrl+F4** / **Ctrl+F6** / **Ctrl+F5**. See
[test/TESTING.md](test/TESTING.md) for how to enable the developer console if
you want it.

Config `<seat>` supports optional per-chain IK overrides (`ikLeftArmOffset`,
`ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
`ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
`ikRightFootRotation`), `characterScale` (default `1.0`), and
`characterScaleMethod` (optional; a single method name such as `geoRoot`,
`geoSkel`, `geoAnchor`, `geo`, `perBone`; `combined:<member>+...` remains
parseable but deprecated; absent inherits the module default recipe
`GEO+ROOT` / `geoRoot`). The config attribute is deterministic and shipped with
the mod, so cold loads reproduce the tuned scale recipe exactly. If
`characterScale` is set without `characterScaleMethod`, the offline validator
prints a warning because the seat inherits the default recipe; it also warns
(not fails) on deprecated `combined:` usage.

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
