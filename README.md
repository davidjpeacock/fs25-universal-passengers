# FS25 Universal Passengers

A Farming Simulator 25 script mod that enables multiplayer passenger seats on all
base-game vehicles that have a passenger seat, and unlocks passenger seats in
singleplayer.

## Status

Phase 1: Valtra T-Series and S-Series runtime seat injection (rig, IK targets,
indoor camera, exit point) plus singleplayer unlock. Development tooling now
centers on the interactive A/B `characterScale` tournament probe (Ctrl+F4) with
a mouse-clickable probe HUD. Backend seat-tuning functions, the inspect camera,
`CharacterScaler`, the offline config validator, the self-test sweep, and
console-only diagnostics remain available to developers.

## Build / install

```sh
./package.sh
```

or manually:

```sh
zip -r "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/mods/FS25_UniversalPassengers.zip" \
    modDesc.xml icon.dds src config translations -x '*.DS_Store'
```

## Interactive A/B probe (Ctrl+F4)

The user-facing workflow requires only one start key and then clicking a button
in the on-screen probe HUD. No navigation, value editing, parameter selection,
or camera manipulation is needed. All probe/HUD/view state is local
scene-graph/session state, pcall-guarded, never persisted or synced, and a
no-op on dedicated servers.

1. Load a save and walk within ~5 m of the configured vehicle (e.g. the Valtra
   test tractor). The Help Menu is optional for the probe; the HUD appears
   automatically.
2. Press **Ctrl+F4** once (or run console `upScaleProbe`). The probe forces the
   preview character on, creates one verified inspect camera, starts trial 1 on
   the inspect camera's `side` view, opens the bottom-center probe HUD, and
   shows the mouse cursor automatically (restored on cleanup).
3. Watch **A** and **B** auto-alternate every `AB_SWITCH_MS` (1500 ms). The HUD
   shows the trial, a large `NOW SHOWING: A` or `B`, both candidate labels, and
   three large mouse-clickable buttons: **Pick A**, **Pick B**, and
   **Same / unsure**. The button matching the image currently on screen is
   highlighted green and labeled `>> PICK THIS IMAGE - A` / `- B`; the other
   candidate button says `Pick A/B instead`.
4. Responses unlock only after one full A→B cycle has been shown. Before that
   the HUD shows `WAIT: showing A -> B...` and the buttons are greyed out;
   clicks/keys are ignored and logged (`response ignored ... reason=not-ready`).
   Once ready the HUD shows `READY - click the green button to pick the image on
   screen` and the highlighted button becomes active. Click one of:
   - **Pick A** — keep the incumbent (keyboard fallback **Ctrl+F2**);
   - **Pick B** — candidate B becomes the new incumbent (fallback **Ctrl+F3**);
   - **Same / unsure** — keep the incumbent and log `choice=same` (fallback
     **Ctrl+F5**).
   After ready, the first response is accepted, switching stops, the choice is
   logged, and the probe advances automatically. There is no timeout; the probe
   keeps alternating until a response is given.
5. The tournament starts with incumbent `V0 baseline` and compares it against
   the agent-defined candidate list (`V1`..`V22` plus the `V99` old nested
   control, 23 trials). After the tournament, a refinement phase around the
   winner runs the same A/B/Same flow (default: four scale deltas ±0.05 / ±0.10
   using the winner's method/spec). The plan and refinement builders live in
   `src/ScaleProbe.lua` (`buildInteractivePlan`, `buildRefinementPlan`,
   `REFINEMENT_ENABLED`, `REFINEMENT_SCALE_STEPS`,
   `REFINEMENT_VERTICAL_OFFSETS`) for the next experiment.
6. After the last refinement trial, the probe logs the winner and config-ready
   parameters, resets the probe scale, stops the inspect camera/session, restores
   the previous preview state, closes the HUD and restores the previous mouse
   cursor state, and logs `done`. Grep `log.txt` for `[UPPROBE]` lines such as:

```text
[UPPROBE] interactive start candidates=24 refinement=4 views=side trials=23
[UPPROBE] trial=1/23 view=side A="V0 baseline s=1" B="V1 geo s=1.15" pair=V0,V1
[UPPROBE] show=side trial=1 side=A
[UPPROBE] show=side trial=1 side=B
[UPPROBE] trial=1 view=side A=V0 B=V1 choice=B winner=V1
[UPPROBE] trial=2 view=side A=V1 B=V2 choice=same winner=V1
[UPPROBE] interactive refinement start candidates=4 base=V7 scale=1.15 method=composite:geo+styleRoots+perBone
[UPPROBE] interactive winner: V7 geo+styleRoots+perBone s=1.15 scale=1.15 method=composite:geo+styleRoots+perBone view=side
[UPPROBE] final: characterScale="1.15" characterScaleMethod="composite:geo+styleRoots+perBone" candidate=V7 label="geo+styleRoots+perBone s=1.15" view=side
[UPPROBE] done screenshots=off (ok=0, failed=0)
```

7. Transcribe `characterScale` and `characterScaleMethod` from the `final:` line
   into `config/vehicles.xml` and validate offline:

   ```sh
   python3 tools/validate_config.py
   ```

**Optional views override (Ctrl+F1):** `UP_PROBE_VIEWS` still cycles the Help
Menu probe view presets `all` → `side+front` → `side` → `front` → `driver` →
`side+driver` → `front+driver` (session-only, resets to `all` on restart). The
interactive trial schedule owns the actual comparison view from each candidate's
`view` field (default `side`), applied automatically through
`Tuning.setInspectView`; Ctrl+F1 is an optional override/label and controls the
batch capture view subset.

**Optional interactive snapshots:** snapshot capture is agent-configurable and
off by default (`ScaleProbe.INTERACTIVE_CAPTURE = false`). When enabled, A/B and
winner snapshots use the existing sandbox-safe async queue/filenames
(`modSettings/UniversalPassengers/probe_trial<NN>_A_<view>.png`,
`..._B_...`, `probe_winner_<view>.png`) without blocking the response loop.
`io.open` is never called; validation uses `fileExists`/`getFileSize`. An
interactive run with captures disabled is **not** marked `INVALID` for having no
PNGs; a capture-enabled run that produces zero valid captures is marked
`INVALID (no valid visual evidence)`.

### Probe and response keys

| Input | Action |
|---|---|
| **Ctrl+F4** | Run Scale Probe — start the interactive A/B tournament/refinement session (`upScaleProbe`) |
| **Ctrl+F1** | Probe Views — optional view-preset cycle (`all`, `side+front`, `side`, `front`, `driver`, `side+driver`, `front+driver`; session-only) |
| **HUD button / Ctrl+F2** | Pick A — keep the incumbent (keyboard is a hidden fallback) |
| **HUD button / Ctrl+F3** | Pick B — promote candidate B (keyboard is a hidden fallback) |
| **HUD button / Ctrl+F5** | Same / unsure — keep the incumbent and log `choice=same` (keyboard is a hidden fallback) |

The old live-tuning controls, scale-recipe cycling, and debug preview/dump
hotkeys are no longer registered in the Help Menu or default bindings. Response
rows are no longer shown in the Help Menu (only `Run Scale Probe` and
`Probe Views` remain visible there); the HUD is the primary response UI, with
the Ctrl+F2/F3/F5 bindings kept as fallbacks. Backend `Tuning`/`CharacterScaler`
functions, the inspect camera, and developer console commands remain available
for diagnostics (console is optional; see
[test/TESTING.md](test/TESTING.md) for enabling it).

### Probe HUD

While the interactive probe runs, a bottom-center HUD panel is drawn over the
game view. The mouse cursor is shown automatically while it is active and
restored to its previous state when the probe finishes or aborts. Clicks inside
the HUD panel are consumed so they do not trigger world interactions.

```text
Trial 1/23                     NOW SHOWING: B
A: V0 baseline                                  B: V1 geo

[ Pick A instead - A ]  [ >> PICK THIS IMAGE - B ]  [ SAME / UNSURE ]
  V0 baseline             V1 geo                       keep current winner

WAIT: showing A -> B... buttons unlock after one full A/B cycle
```

When ready, the status changes to
`READY - click the green button to pick the image on screen (A|B), or choose the
other / Same`, the current side's button turns green and reads
`>> PICK THIS IMAGE - A/B`, and the other candidate button reads
`Pick A/B instead`. Hovered buttons brighten, pressed buttons darken, and the
HUD updates on every A/B switch and trial advance. The panel uses reference
pixel sizing so it stays readable across resolutions/UI scales. All HUD state is
session-only and deleted/cleared on cleanup; dedicated servers are a no-op.

## Debug seat preview (internal / console)

The passenger-seat preview character is toggled internally by the scale probe.
There is no preview hotkey in the default UI. Developers can still dump the
preview character node tree with the console command `upDebugDumpCharacter`.
The preview works both on foot and in a vehicle; when on foot it targets the
nearest vehicle with passenger seats within ~20 m. Its style falls back through
the vehicle's user style, the local player's own style, and a random helper
style.

## Backend tuning and `characterScale` (developer/console)

Tuning changes only the running vehicle's seat rig in memory; nothing is
persisted or synced. The shipped `config/vehicles.xml` remains the deterministic
source. The old live-tuning hotkeys and Help Menu rows have been removed, but
the backend remains testable/usable through the developer console:

- `upTuneStart [seatIndex]`, `upTuneTarget <mode>`,
  `upTuneSet <mode> <x> <y> <z>` (or `upTuneSet characterScale <value>`),
  `upTuneNudge <mode> <dx> <dy> <dz>` (or `upTuneNudge characterScale <delta>`),
  `upTunePrint` / `upTuneDone`, and `upTuneInspect [on|off|toggle] [x y z]`.
- `upScaleMethod [combined[:members]|skeleton|components|root|anchor|link|geo|geoRoot|geoSkel|geoAnchor|perBone|geoPerBone|attachments|styleRoots|characterLink|skeletonRoot|animationRoot|playerF|composite:<selector>+...]`
  switches the characterScale target method/spec and re-applies the current scale.
- `upScaleCombine [skeleton|components|root|anchor]...` is deprecated dev-only
  combined-membership diagnostic.
- `upScaleProbe` runs the interactive A/B probe; `upScaleProbeBatch` runs the
  old scripted batch matrix (V0–V22 + V99, selected views, async PNG capture) for
  prior diagnostics.
- `upDebugDumpCharacter` dumps the preview character node tree; `upTestRun` runs
  the fleet self-test.

### characterScale: exactly-once recipes and engine model

Earlier combined recipe attempts could never scale uniformly: scaling several
nested hierarchy levels at once multiplies factors through the chain, so
different parts receive s, s² or s³. The corrected rule is
**exactly-once-per-chain**.

- Skinned body/clothing vertices are computed in skeleton-relative space and
  drawn through the skinned mesh's **component transform** (`GEO`), so only that
  component root's scale reaches the skin, exactly once.
- Rigid bone-attached parts (hat, hair, glasses) are drawn through their
  bone-chain world transforms, so they follow scale applied to a single node of
  their parent chain.
- Scaling a nested ancestor *and* descendant double-scales whatever composes
  through both; scale must enter each root→leaf render chain exactly once.

The backend recipes are the four exactly-once candidates (`GEO` = `geo`,
`GEO+ROOT` = `geoRoot` default, `GEO+SKEL` = `geoSkel`, `GEO+ANCHOR` =
`geoAnchor`). Every recipe/method change atomically resets all applied targets to
base scale/translation and re-composes the stored scale on the new full set. The
old `combined` method and `upScaleCombine` remain parseable for config/validator
compatibility but are deprecated. The interactive probe compares the broader
agent-defined candidate matrix (including v2 selectors/composites such as
`perBone`, `attachments`, `styleRoots`, `characterLink`, `skeletonRoot`,
`animationRoot`, `playerF`, `geoPerBone`, and `composite:<selectors>`).

Config `<seat>` supports optional per-chain IK overrides (`ikLeftArmOffset`,
`ikLeftArmRotation`, `ikRightArmOffset`, `ikRightArmRotation`,
`ikLeftFootOffset`, `ikLeftFootRotation`, `ikRightFootOffset`,
`ikRightFootRotation`), `characterScale` (default `1.0`), and
`characterScaleMethod` (optional; a single method name such as `geoRoot`,
`geoSkel`, `geoAnchor`, `geo`, `perBone`, `geoPerBone`, `attachments`,
`styleRoots`, `characterLink`, `skeletonRoot`, `animationRoot`, `playerF`, or
`composite:<selector>+...`; `combined:<member>+...` remains parseable but
deprecated; absent inherits the module default recipe `GEO+ROOT` / `geoRoot`).
The config attribute is deterministic and shipped with the mod, so cold loads
reproduce the tuned scale recipe exactly. If `characterScale` is set without
`characterScaleMethod`, the offline validator prints a warning because the seat
inherits the default recipe; it also warns (not fails) on deprecated
`combined:` usage.

Validate config offline (no game launch):

```sh
python3 tools/validate_config.py
```

See [test/TESTING.md](test/TESTING.md) for the test-save recipe and probe
workflow.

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
3. Press **Ctrl+F4** to start the interactive scale probe (preview character is
   spawned internally; see the probe workflow above), or use the vanilla
   passenger entry prompt.
4. Press Ctrl + G to switch to the passenger seat.
5. Press C — you should switch to the passenger cab camera.

### Multiplayer test
1. Host a game where the save uses a Valtra T-Series or S-Series.
2. Player 1 gets in the driver seat.
3. Player 2 walks up to the tractor, gets “Enter vehicle (Passenger)”, press E.
4. Passenger presses C to switch cameras, E to exit.
5. Check log.txt for errors if anything fails.
