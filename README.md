# FS25 Universal Passengers

A Farming Simulator 25 script mod that enables multiplayer passenger seats on all
base-game vehicles that have a passenger seat, and unlocks passenger seats in
singleplayer.

## Status

Phase 1: Valtra T-Series and S-Series runtime seat injection (rig, IK targets,
indoor camera, exit point) plus singleplayer unlock. Development tooling now
centers on the interactive A/B `characterScale` screening and adaptive local
refinement probe (Ctrl+F5) with a simplified Help Menu using grouped
function-key response rows. Backend
seat-tuning functions, the inspect camera, `CharacterScaler`, the offline config
validator, the self-test sweep, and console-only diagnostics remain available to
developers.

## Build / install

```sh
./package.sh
```

or manually:

```sh
zip -r "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/mods/FS25_UniversalPassengers.zip" \
    modDesc.xml icon.dds src config translations -x '*.DS_Store'
```

## Interactive A/B probe (Ctrl+F5)

The user-facing workflow requires only one start key and then the grouped
response keys. No navigation, value editing, parameter selection, or camera
manipulation is needed. All probe/view state is local scene-graph/session state,
pcall-guarded, never persisted or synced, and a no-op on dedicated servers.

1. Enable **Show Help Menu** in game settings, load a save, and walk within
   ~5 m of the configured vehicle (e.g. the Valtra test tractor).
2. Press **Ctrl+F5** once (or run console `upScaleProbe`). The probe forces the
   preview character on, creates one verified inspect camera, and starts trial 1
   on the inspect camera's `side` view.
3. Watch **A** and **B** auto-alternate every `AB_SWITCH_MS` (1500 ms). The
   widened Help Menu shows a deliberately minimal set of rows (no candidate or
   geo names; those stay in the `[UPPROBE]` logs for the agent):
   - **Ctrl+F2 — `THIS: A` / `THIS: B`**: one button row where only the letter
     changes to match the image currently on screen; pressing it picks that
     image;
   - **Ctrl+F3 — `Same`**: keep the incumbent (logged as `choice=same`);
   - **Ctrl+F4 — `Neither`**: keep the incumbent and log `choice=neither`.
4. Responses are accepted only after one full A→B cycle has been shown. Before
   that, keys are ignored/logged (`response ignored ... reason=not-ready`).
   Once ready, the first response is accepted, switching stops, the choice is
   logged, and the probe advances automatically. Pressing `THIS` resolves to A
   when A is showing and B when B is showing. There is no timeout; the probe
   keeps alternating until a response is pressed.
5. Screening starts with incumbent `V0 baseline` and compares it against the
   agent-defined screening list (`ScaleProbe.buildScreeningPlan()`, default
   reusing `buildInteractivePlan()` / `buildInitialSteps()`: `V1`..`V22` plus
   the `V99` old nested control). The first accepted candidate B immediately
   locks that method/pose and switches to **adaptive local refinement**; the
   remaining unrelated screening candidates are skipped. If every screening
   candidate is rejected, local refinement runs around the surviving incumbent
   (baseline uses `REFINEMENT_BASE_SPEC = "geoRoot"`).
6. Local refinement changes exactly one parameter of the incumbent at a time,
   keeping the same `spec`, `view`, and `verticalOffset` during scale trials.
   Default progression: preferred direction `+1` by
   `REFINEMENT_SCALE_STEP = 0.05` (`1.15 -> 1.20 -> 1.25` when B keeps
   winning). Rejecting with `A`, `Same`, or `Neither` keeps the incumbent and
   tries the next untested neighbor: opposite direction first (`-0.05`), then
   the larger ordered deltas in `REFINEMENT_SCALE_STEPS = {0.05, -0.05, 0.10,
   -0.10}`. Once scale neighbors are exhausted, configured
   `REFINEMENT_VERTICAL_OFFSETS` deltas (default empty) are tried one offset at
   a time at the same scale/spec. Evaluated candidate signatures
   (`spec`/scale/verticalOffset/view) are recorded in `interactive.evaluated`
   and skipped, so previous pairs never repeat; `INTERACTIVE_MAX_TRIALS = 200`
   guarantees finite termination. `REFINEMENT_ENABLED = false` disables local
   refinement and finishes with the incumbent. Builders/constants live in
   `src/ScaleProbe.lua` (`buildScreeningPlan`, `buildNextRefinementCandidate`,
   `buildRefinementPlan`, `REFINEMENT_*`, `INTERACTIVE_MAX_TRIALS`).
7. When no untested local neighbor remains, the probe logs the winner and
   config-ready parameters, resets the probe scale, stops the inspect
   camera/session, restores the previous preview state, and logs `done`. Grep
   `log.txt` for `[UPPROBE]` lines such as:

```text
[UPPROBE] interactive start screening=24 refinement=local views=side trials=23
[UPPROBE] trial=1 phase=screening view=side change=method:geo A="V0 baseline s=1" B="V1 geo s=1.15" pair=V0,V1
[UPPROBE] show=side trial=1 side=A
[UPPROBE] show=side trial=1 side=B
[UPPROBE] trial=1 phase=screening view=side A=V0 B=V1 choice=B winner=V1
[UPPROBE] interactive refinement start base=V1 scale=1.15 method=geo view=side
[UPPROBE] trial=2 phase=refinement view=side change=scale+0.05 from=1.15 to=1.2 A="V1 geo s=1.15" B="R1 geo s=1.2" pair=V1,R1
[UPPROBE] trial=2 phase=refinement view=side A=V1 B=R1 choice=B winner=R1
[UPPROBE] trial=3 phase=refinement view=side change=scale+0.05 from=1.2 to=1.25 A="R1 geo s=1.2" B="R2 geo s=1.25" pair=R1,R2
[UPPROBE] trial=3 phase=refinement view=side A=R1 B=R2 choice=A winner=R1
[UPPROBE] interactive winner: R1 geo s=1.2 scale=1.2 method=geo view=side
[UPPROBE] final: characterScale="1.2" characterScaleMethod="geo" candidate=R1 label="geo s=1.2" view=side
[UPPROBE] done screenshots=off (ok=0, failed=0)
```

8. Transcribe `characterScale` and `characterScaleMethod` from the `final:` line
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

| Keys | Action |
|---|---|
| **Ctrl+F5** | Run Scale Probe — start the interactive A/B screening + adaptive local refinement session (`upScaleProbe`) |
| **Ctrl+F1** | Probe Views — optional view-preset cycle (`all`, `side+front`, `side`, `front`, `driver`, `side+driver`, `front+driver`; session-only) |
| **Ctrl+F2** | `THIS: A` / `THIS: B` — pick the image currently on screen (only the letter changes) |
| **Ctrl+F3** | `Same` — keep the incumbent, logged as `choice=same` |
| **Ctrl+F4** | `Neither` — keep the incumbent, logged as `choice=neither` |

The selection keys are grouped **Ctrl+F2 / Ctrl+F3 / Ctrl+F4**, with **Ctrl+F5**
starting the probe and **Ctrl+F1** cycling optional views. The old live-tuning
controls, scale-recipe cycling, and debug preview/dump hotkeys are no longer
registered in the Help Menu or default bindings. Backend
`Tuning`/`CharacterScaler` functions, the inspect camera, and developer console
commands remain available for diagnostics (console is optional; see
[test/TESTING.md](test/TESTING.md) for enabling it).

### Help Menu labels

While the interactive probe runs, the Help Menu is temporarily widened/enlarged
and the response rows appear during each trial. The user-facing rows are kept
minimal and contain no candidate/geo labels:

```text
Run Scale Probe              (Ctrl+F5)
Probe views: all             (Ctrl+F1)
THIS: A                      (Ctrl+F2)
Same                         (Ctrl+F3)
Neither                      (Ctrl+F4)
```

When B is on screen, only the `THIS` row changes to `THIS: B`. Candidate names,
method specs, trial numbers, and choices remain in the `[UPPROBE]` log lines for
the agent. Response rows are hidden when no interactive trial is active. All
state is session-only; dedicated servers are a no-op.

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
3. Press **Ctrl+F5** to start the interactive scale probe (preview character is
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
