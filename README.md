# FS25 Universal Passengers

A Farming Simulator 25 script mod that adds passenger seats to base-game
vehicles that have a passenger seat, using runtime seat injection, and unlocks
passenger seats in singleplayer.

## Status

- **Phase 1:** Valtra T-Series and S-Series runtime seat injection (rig, IK
  targets, indoor camera, exit point) plus singleplayer unlock.
- **Stage A:** Valtra T/S seat pose tuned in `config/vehicles.xml`
  (`rootOffset="-0.1 -0.1 0.07"`, IK arm offsets `y=0.21`, IK foot offsets
  `y=-0.43`, `characterRotation="0 0 0"` T-Series / `"5 0 0"` S-Series).
  Restored the Ctrl+F7 preview action/binding; preview IK/idle/visibility
  updates per frame; live tuning refreshes seat IK chains.
- **Stage B:** `src/SeatInjector.lua` lowers only the injected vehicle's driver
  `characterCameraMinDistance` to `0.1` while the local player is in the
  passenger seat (`spec_enterablePassenger.passengerEntered == true`) and
  restores the original value otherwise. Session-only, pcall-guarded, injected
  vehicles only, no-op on dedicated servers. Verified in multiplayer: vanilla
  Mack/Kubota/Škoda control vehicles were mutually visible; Valtra
  driver↔passenger were mutually visible; the driver camera regression was
  fixed; no near-plane clipping.
- **Stage C:** Removed the descoped scaling-experiment code, attributes,
  actions, translations, validator checks, and docs. Fixed Ctrl+F7 behavior
  outside target range. Kept the `upTune*` console loop, inspect camera,
  self-test, validator, debug character dump, and scripted batch capture, and
  added `tools/probe_diff.py`.
- **Phase 2 (seat-audit revision, 2026-12-23):** Added `mode="mirrorDriver"`
  vehicle config with per-seat `driverMapping` (default `playerSkin`) and an
  optional measured `seatOffset` from the driver anchor in component-root axes
  (`+X` left, `+Y` up, `+Z` forward). `RigBuilder.buildSeat` attaches mirror rigs
  to the static component root and places them at `driverAnchor + seatOffset`;
  without `seatOffset` the fallback center branch uses the left-side `+0.65 m`
  offset (offset drivers still mirror across the cab center). The 49 first-pass
  batch entries were statically audited against shipped geometry:
  36 mirror-mode vehicles have a modeled
  left-side passenger seat and an explicit measured `seatOffset`; Fendt 900
  Vario uses anchor mode on its explicit `seatCoDriver` node with
  `attach="componentRoot"` (static component-root attachment while
  `reverseDriving` animates the seat node); 11 vehicles have no passenger seat
  and are excluded; Patriot 4450's folded left jump seat is static merged mesh
  geometry with no node/animation to unfold and is excluded pending Phase 3
  asset work. The 20 prior exclusions are unchanged. Anchor-mode Valtra entries
  and `src/SeatInjector.lua` are unchanged (Stage B visibility applies to all
  injected vehicles). Offline validator covers mode values, mirror
  driver/indoor-camera/exit mappings through `parentFile` chains, `seatOffset`
  and other vector attributes, `componentRoot` attach, and warns on
  vanilla-passenger parent variants. Offline validation and a cold-load
  `upTestRun` in test save slot 3 passed for the present vehicles (Valtra
  T-Series, New Holland T7, Fendt 900 Vario, Claas Lexion 8900): 4 vehicles,
  0 failed; excluded MLT841/Patriot 4450 were not injected. In-game
  `upTuneDone` values were transcribed for T7/Puma, Fendt 900 Vario, Claas
  Lexion 8900, and Deutz-Fahr series8 (shared-geometry Puma and series7 given
  the same values); final tuned build packaged as `0.4.0.1`.
- **Phase 3 offline fleet pass (2026-12-24, zero launches):** census measured
  **170 enterable base-game vehicles** (157 own `<enterable>` + 13
  `parentFile` children), 19 vanilla-passenger (auto-skip), **151 in-scope on
  139 distinct i3d rigs**. Static geometry audit of the 80 unconfigured
  in-scope vehicles added **33 active entries**
  (26 unique rigs with measured `seatOffset` + 7 `parentFile` copies) and
  **47 documented exclusions**. `config/vehicles.xml` has **151 entries
  = 72 active + 79 excluded**, with `cluster="cNN"` annotations on active
  entries (`Config.lua` ignores the attribute); at offline completion this
  was 62 measured-coordinate clusters (7 carrying Stage A / Phase 2 tuned
  values, 55 pending representative in-game tuning). Keeper tools added offline:
  `tools/fleet_census.py` (census/parentFile/md5/config coverage),
  `tools/i3d_shapes.py` (read-only `.i3d.shapes` v10 decoder),
  `tools/seat_audit.py` (component-root seat patch auditor).
  `tools/validate_config.py` now checks active/excluded entry shape, cluster
  ids and identical tuning attributes within each cluster. `src/SeatInjector.lua`
  and all runtime Lua are unchanged; in-game tuning/cold-load verification for
  the new clusters (Work Items D/E) is pending.
- **Phase 3 Work Item D batch 1 (2026-12-24):** tractor representative tuning
  in save slot 3 covered 12 clusters (`c05` Magnum T4B, `c11` Arion 550,
  `c22` Vario 1000, `c25` Vario 700, `c31` 6R ExtraLarge, `c33` 7R, `c36`
  9R/9RX, `c42` Kubota M8, `c45` MF 7S, `c50` T8, plus new `c63` 8R and `c64`
  8RT split out of `c33` after in-game tuning differed per model). `c32`
  (6R Large) was not tuned in this session and remains pending. Transcriptions
  passed `validate_config.py` (**64 clusters, 72 active, 151 entries**; 19
  tuned, 45 pending); cold-load `upTestRun` reported **13 vehicles, 0 failed**
  and Ctrl+F7 spot-checks were completed for the tuned batch. Packaged as
  `0.4.1.0`. Driver-camera visibility defects noted on MF 7S and Arion
  550 (driver could not see passenger; reverse not tested) are deferred to
  end of Phase 3.
- **Phase 3 Work Item D batch 2 (2026-12-25):** tractor representative tuning
  in save slot 3 covered 10 more clusters (`c08` Quadtrac 715/Steiger,
  `c10` Arion 400, `c16` Deutz 6C with Same Virtus 135 RVShift copy,
  `c21` MT1100, `c23` Vario 300, `c24` Vario 500, `c30` 6M, `c32` 6R Large
  carryover, `c34` 8RX, `c37` 9RX830). `c16` tuning attrs were copied to
  the shared-rig Virtus member (own measured `seatOffset` kept). A live
  cold-load retune of `c32` (`rootOffset="-0.05 0 0"`) was transcribed and
  repackaged. Transcriptions passed `validate_config.py` (**64 clusters,
  72 active, 151 entries**; 29 tuned, 35 pending); cold-load `upTestRun`
  reported **10 vehicles, 0 failed** and Ctrl+F7 spot-checks passed after
  the `c32` retune (the Same Virtus copy target was not in the save, so it
  was not part of the 10-vehicle run). Packaged as `0.4.2.0`.
- **Phase 3 Work Item D batch 3 (2026-12-25):** the remaining 8 tractor
  clusters tuned in save slot 3 (`c09` Case IH Vestrum, `c15` CLAAS
  XERION 12, `c43` LINDNER Lintrac 130, `c46` Massey Ferguson MF 9S, `c56`
  Pfanzelt Pm Trac III, `c60` Zetor CRYSTAL HD, `c61` Zetor FORTERRA HSX,
  `c62` Zetor PROXIMA HS). All 8 are single-member clusters (no copy
  targets). `c60` is `zetor/crystal/crystal.xml` (in-game CRYSTAL HD,
  config CRYSTAL HD 170), distinct from the excluded Zetor Crystal 16045
  (`zetor/crystal16045`), which has no passenger seat. Transcriptions passed
  `validate_config.py` (**64 clusters, 72 active, 151 entries**; 37 tuned,
  27 pending); cold-load `upTestRun` reported **8 vehicles, 0 failed** and
  Ctrl+F7 spot-checks passed for all 8. Packaged as `0.4.3.0`.
- **Phase 3 Work Item F — Ctrl+F7 "wonkiness" (2026-12-25, 0.4.3.1):** Root
  cause: `F7` is a hardcoded GIANTS Engine development-mode shortcut
  (`game.xml` development controls: **Toggle camera**), so the old Ctrl+F7
  preview binding also toggled the engine dev camera, producing a corrupted
  out-of-world view (C/TAB restore a gameplay camera). The preview is now the
  `upDebugPreview` developer-console command; the hotkey, mod action,
  translation entry, and `src/InputUtil.lua` are removed. Historical batch
  records below still quote the former Ctrl+F7 hotkey.
- **Phase 3 Work Item D batch 4 — combines (2026-12-25, 0.4.4.0):** 9
  combine/harvester clusters tuned in save slot 3 from user `TUNE DONE`
  transcriptions (`c04` Case IH Axial-Flow 7160, `c12` CLAAS EVION 450,
  `c13` CLAAS JAGUAR 990 TERRA TRAC, `c20` Fendt Katana, `c35` John Deere
  9000 Series, `c38` John Deere S7, `c39` John Deere X9 1100, `c41` Krone
  BiG X 1180 with `rootOffset="0 -0.57 0"` — the preview rig was through the
  cab roof, `c48` New Holland CR11). CR11 tuning copied to the two `c48`
  members (Case IH AF11, CR11 Gold Edition), each keeping its measured
  `seatOffset`. New Holland FR 780 (`c49`) was not tuned in this session and
  remains pending. Transcriptions passed `validate_config.py`
  (**64 clusters, 72 active, 151 entries**; 46 tuned, 18 pending); cold-load
  `upTestRun` reported **10 vehicles, 0 failed** (`upDebugPreview` spot
  checks logged for axialFlow150, evion450, cr11; no Lua errors). The `c48`
  config copies were not in the cold-load save (CR11 Gold Edition is a
  separate DLC not owned; AF11 was not present). Packaged as `0.4.4.0`.
- **Phase 3 Work Item D batch 5 — remaining combines (2026-12-25, 0.4.5.0):**
  5 combine clusters tuned in save slot 3 from user `TUNE DONE`
  transcriptions (`c49` New Holland FR 780 carryover, `c28` HOLMER Terra Dos
  5‑40, `c44` Massey Ferguson MF Beta 7360 AL4, `c47` New Holland CH7.70,
  `c57` Ropa Tiger 6S). MF Beta 7360 AL4 tuning copied to the shared-rig
  Fendt 5275 C SL config member (kept its measured `seatOffset`). All 5 now
  tuned. Transcriptions passed `validate_config.py` (**64 clusters, 72
  active, 151 entries**; 51 tuned, 13 pending); cold-load `upTestRun`
  reported **5 vehicles, 0 failed** (`upDebugPreview` spot-check log entry
  for fr780; no Lua errors; Fendt 5275 C SL copy target not in the save).
  Packaged as `0.4.5.0`.
- **Phase 3 Work Item D batch 6 — self-propelled (2026-12-26, 0.4.6.0):**
  7 self-propelled clusters tuned in save slot 3 from user `TUNE DONE`
  transcriptions (`c01` AGRIFAC Condor Endurance II, `c02` AGRIO DINO II,
  `c03` Case IH Austoft 8800 Multi-Row, `c06` Case IH Module Express 635,
  `c19` Dewulf ZKIVSE, `c27` Grimme Ventor 4150, `c29` John Deere CP690).
  All 7 are single-member clusters (no copy targets). Transcriptions passed
  `validate_config.py` (**64 clusters, 72 active, 151 entries**; 58 tuned,
  6 pending); cold-load `upTestRun` reported **7 vehicles, 0 failed**
  (`upDebugPreview` spot-checks for all 7; no Lua errors). Packaged as
  `0.4.6.0`.
- **Phase 3 Work Item D batch 7 — final 6 clusters (2026-12-26, 0.4.7.0):**
  6 remaining clusters tuned in save slot 3 from user `TUNE DONE`
  transcriptions (`c51` OXBO AT5105, `c52` OXBO BP2140e, `c53` OXBO EPD540e,
  `c54` OXBO MKB-4TR, `c40` KRONE BiG M 450, `c55` PFANZELT Felix). All 6 are
  single-member clusters (no copy targets). Transcriptions passed
  `validate_config.py` (**64 clusters, 72 active, 151 entries**; 64 tuned,
  0 pending); cold-load `upTestRun` reported **6 vehicles, 0 failed**
  (`upDebugPreview` spot-checks for all 6; no Lua errors). Packaged as
  `0.4.7.0`.
- **Work Item E final pilot / MF 7S camera visibility (2026-12-26, 0.4.7.1):**
  save slot 3 backed up completely before edits
  (`modSettings/UniversalPassengers/savegame3_backup_e_final_20261226.tar.gz`);
  added `tools/inject_fleet.py` and pilot-injected MF 7S (`c45`) and
  CLAAS ARION 570-530 (`c11`) into save slot 3. Added the opt-in guarded
  `upTestRun` autorun to `SelfTest.lua` (only fires when
  `modSettings/UniversalPassengers/autorun_upTestRun` exists at mission load;
  off by default; exercised in the 0.5.0.0 full-fleet run). Added optional per-seat
  `characterMinDistance` (default 0.5) mapped to the injected passenger
  character `cameraMinDistance`; MF 7S configured with
  `characterMinDistance="0.1"` so the driver indoor camera shows the
  passenger (user-confirmed in game; pose/rootOffset unchanged). Arion
  570-530 driver indoor camera also confirmed showing the passenger
  (user-confirmed; pose unchanged). Validation: `validate_config.py` 64
  clusters, 72 active, 151 entries; cold-load `upTestRun` 8 vehicles, 0
  failed; no Lua errors. Packaged as `0.4.7.1`.
- **Work Item E final — full-fleet verification (2026-12-26, 0.5.0.0):**
  injected the remaining 64 active vehicles into save slot 3 with
  `tools/inject_fleet.py --remaining --apply` (save backups retained through
  verification, then removed after acceptance). Exercised the guarded
  `upTestRun` autorun on cold load: all 72 active vehicles loaded and injected
  (including Same Virtus 135 RVShift, Fendt 5275 C SL, Case IH AF11 and CR11
  Gold Edition copy targets); `[UPTEST] done: 72 vehicle(s), 0 failed`
  (`autorun done ... ok=true`; 504 PASS assertions, no Lua errors or missing
  l10n). The first launch's autoStart landed on the main menu; one controlled
  relaunch loaded save 3. Game stopped after result collection and the marker
  removed. `validate_config.py`: 64 clusters, 72 active, 151 entries. Packaged
  as `0.5.0.0`. Seat-audit docs removed; README and `test/TESTING.md` are the
  retained records.

## Build / install

```sh
./package.sh
```

`./package.sh` packages `modDesc.xml`, `icon.dds`, `src/`, `config/`, and
`translations/` directly to the profile mods folder:

`.../FarmingSimulator2025/mods/FS25_UniversalPassengers.zip`

It does not copy the zip into the repository root, and binaries are not
committed. Place the zip in the mods folder on every player's machine for
multiplayer.

## Debug seat preview (`upDebugPreview`)

`upDebugPreview` (developer console) toggles the passenger-seat preview
character. The preview works on foot and in a vehicle. On foot it targets the
nearest vehicle with passenger seats within 20 m. Style resolution tries the
vehicle's user style, then the local player's own graphics style, then a random
helper style.

Historical note: the preview was previously bound to Left Ctrl + F7. F7 is a
GIANTS Engine development-mode shortcut (`Toggle camera` while `game.xml`
development controls are enabled), so the binding also toggled the engine dev
camera; the hotkey/action was removed in 0.4.3.1.

- **Near a configured vehicle:** run `upDebugPreview` in the developer console
  → toggles ON
  (`debug seat preview: ON -> <vehicle> (<n> seat(s), style=<source>)`) and OFF
  (`debug seat preview: OFF -> <vehicle>`); the console echoes the result.
- **No suitable vehicle in range:** turning ON is ignored with
  `debug seat preview ignored: no vehicle with passenger seats within 20 m`.
  `DEBUG_ACTIVE`, `previewVehicle`, preview updateable, and camera/render state
  are not touched.
- **Turning OFF uses the recorded preview vehicle:** seat characters are cleared
  on `Debug.previewVehicle` even if the player has walked away from it.
- A vehicle without passenger seats is not a target; outside range (or in such a
  vehicle with no configured target nearby) `upDebugPreview` behaves as on foot.

`upDebugDumpCharacter` logs the targeted preview character node tree (names,
translations, scales, visibility, depth up to 10).

## Placement tuning loop (`upTune*` console commands)

Tuning changes only the running vehicle's rig nodes in memory. Nothing is
persisted or synced; `config/vehicles.xml` remains the deterministic source.
The loop was used to tune the Valtra T/S values listed under Status.

Phase 2/3 config schema: anchor-mode vehicles use `<seat anchorMapping="..."
attach="..."/>` plus their overrides; `attach` accepts `deployedParent`,
`anchorParent`, or `componentRoot`. Mirror-mode vehicles use
`<vehicle mode="mirrorDriver">` and a `<seat driverMapping="playerSkin"
seatOffset="x y z" .../>`. `seatOffset` is the measured offset from the driver
anchor in component-root axes; `anchorMapping` and `attach` are unused in
mirror mode. If `seatOffset` is omitted, the fallback mirror rule is used.
`rootOffset` is applied after the anchor/seatOffset placement and remains the
per-vehicle fine-tuning knob. Active `<vehicle>` entries also carry
`cluster="<id>"` (measured driver-anchor + seat-coordinate cluster); the
runtime `Config.lua` reads only its named attributes and ignores `cluster`.
`characterMinDistance` optionally overrides the injected passenger
character's visibility cutoff (default `0.5`); MF 7S (`c45`) sets `0.1` so the
driver indoor camera shows the passenger. The offline validator requires
cluster ids on active entries and identical tuning attributes within each
cluster.

1. Load a save with the configured Valtra (or another configured injected
   vehicle), walk to it, and run `upDebugPreview` in the developer console to
   show the preview.
2. Open the developer console and run `upTuneStart` (or
   `upTuneStart <seatIndex>` for another seat). It binds to the occupied
   injected vehicle, or the nearest injected vehicle within 20 m.
3. Select a target by config attribute name: `upTuneTarget rootOffset`
   (valid targets: `rootOffset`, `characterRotation`, `cameraOffset`,
   `cameraRotation`, `ikLeftArmOffset`, `ikLeftArmRotation`,
   `ikRightArmOffset`, `ikRightArmRotation`, `ikLeftFootOffset`,
   `ikLeftFootRotation`, `ikRightFootOffset`, `ikRightFootRotation`).
4. Adjust in config-attribute space. Example downward root move:

   ```text
   upTuneNudge rootOffset 0 -0.05 0
   ```

   Or set absolute values:

   ```text
   upTuneSet rootOffset -0.1 -0.1 0.07
   ```

   `upTuneNudge` and `upTuneSet` update the rig node immediately; character
   rotation/IK targets refresh the seat `VehicleCharacter` IK chains and camera
   targets sync the `VehicleCamera` cache.
5. Check the hat/roof clearance from the indoor driver, indoor passenger, and
   exterior views. Dropping `rootOffset` also lowers feet; compensate with
   `ikLeftFootOffset` / `ikRightFootOffset` (or `ikLeftArmOffset` /
   `ikRightArmOffset`) if feet float.
6. Run `upTunePrint` (or `upTuneDone`) to log `TUNE DONE <vehicle> seat <n>:
   <attr>="..." ...` for every seat.
7. Transcribe the tuned attributes into `config/vehicles.xml`, validate offline:

   ```sh
   python3 tools/validate_config.py
   ```

8. Package (`./package.sh`), relaunch (cold load), confirm the pose and run
   `upTestRun`.

## Visibility loop (Stage B behavior)

For an injected vehicle, `src/SeatInjector.lua` records the vanilla driver
character's `characterCameraMinDistance`, uses
`math.min(original, 0.1)` while the local player is seated as a passenger
(`record.driverVisibilityRole` role `passenger`), and restores the original
value in the driver/default role. It runs from a mission updateable on injected
vehicles only; it is pcall-guarded, session-only, and skipped on dedicated
servers. Role changes log:

```text
driver visibility fallback: passenger view cameraMinDistance=0.1 (session-only) for <vehicle>
driver visibility fallback: driver/default view cameraMinDistance=<original> (session-only) for <vehicle>
```

Verification used two players: first ride vanilla passenger vehicles (Mack
Anthem, Kubota RTV, Škoda) as a no-mod control; then ride the configured Valtra
with one player in the driver seat and one passenger, checking that each can
see the other from indoor cameras and that the driver camera no longer clips
the driver's own character. No vanilla files are edited.

## Scripted batch capture (`upScaleProbeBatch`)

`upScaleProbeBatch` runs the console-only batch capture in `src/ScaleProbe.lua`.
Tuning/capture state is local and session-only; dedicated servers are a no-op.

1. Stand near the configured target vehicle and run `upScaleProbeBatch` in the
   developer console.
2. If preview is off, the probe enables it and restores the previous preview
   state on finish. It waits up to 15 s for a passenger character model
   (`model ready`); style-ready is preferred, with a 5 s grace timeout for
   model-only readiness.
3. It prepares the deterministic inspect camera, then for each entry in
   `ScaleProbe.STEPS` (default `{{id = "baseline"}}`) runs optional
   `step.apply(step, ctx)` under `pcall`, holds for `HOLD_MS=3000`, and captures
   each view in `CAPTURE_VIEWS = {"side", "front", "driver"}` after
   `SCREENSHOT_DELAY_MS=1500`.
4. Output files: `modSettings/UniversalPassengers/probe_<stepId>_<view>.png`.
   Capture uses `renderScreenshot` (1920×1080 png) with `saveScreenshot`
   fallback, then asynchronous validation (`fileExists` and optional
   `getFileSize`, validation window `SCREENSHOT_VALIDATE_MS=2500`). `io.open`
   is never called.
5. `[UPPROBE]` logs per-capture `screenshot <id> view=<view> result=ok|fail
   method=<render_png|saveScreenshot> size=<n> path=<path> activeCam=<name>`,
   `summary: screenshots=OK|FAIL (ok=<n>, failed=<n>)`, and `done ...`. Zero
   valid captures logs `INVALID (no valid visual evidence)`.

`ScaleProbe.STEPS` is agent-editable for future scripted variants; `ctx`
carries `vehicle`, `seatIndex`, `seat`, `vehicleCharacter`, `playerModel`,
`anchorNode`, `rig`, `stepIndex`, and `views`.

## Offline pixel diff (`tools/probe_diff.py`)

```sh
python3 tools/probe_diff.py <baseline.png> <candidate.png> [more.png ...]
```

Uses PIL + numpy. Each image is converted to RGB, resized to 320×180, and
compared to the baseline with per-pixel max-channel absolute difference.
Pixels with difference > 12 are counted as changed; output reports percent
changed and the changed bounding box (`bbox=none` when identical). Missing or
unreadable files produce an error and nonzero exit.

Existing evidence PNGs can be compared offline, for example:

```sh
python3 tools/probe_diff.py \
  "/games/.../modSettings/UniversalPassengers/probe_V0_side.png" \
  "/games/.../modSettings/UniversalPassengers/probe_V1_side.png"
```

## Console commands

The developer console is enabled in the profile `game.xml`
(`<development><controls>true</controls></development>` — leave it enabled).
Open it with the key between `Esc` and `1`.

| Command | Purpose |
|---|---|
| `upTuneStart [seatIndex]` | Bind tuning to the occupied or nearest injected vehicle (default seat 1) |
| `upTuneTarget <attr>` | Select tuning target by config attribute name |
| `upTuneSet <attr> <x> <y> <z>` | Set target to absolute config-space values |
| `upTuneNudge <attr> <dx> <dy> <dz>` | Add config-space deltas (m / rotation degrees) |
| `upTunePrint` | Log `TUNE DONE` line(s) for the bound vehicle |
| `upTuneDone` | Alias for `upTunePrint` |
| `upTuneInspect [on\|off\|toggle] [x y z]` | Toggle the deterministic inspect camera, optional vehicle-local offset |
| `upDebugPreview` | Toggle the passenger seat debug preview character(s) |
| `upDebugDumpCharacter` | Dump the targeted preview character node tree to the log |
| `upTestRun` | Run the self-test over configured vehicles in the mission |
| `upScaleProbeBatch` | Run the scripted batch capture |

## Inspect camera

The inspect camera (`up_inspect_camera`) is created under the scene root,
verified active by active-camera readback (raw `setCamera` fallback if needed),
and deleted on stop. It is temporary session state, never persisted, and
disabled on dedicated servers. `upTuneInspect` toggles it; optional `x y z`
args give a vehicle-local seat offset.

Named views (`Tuning.INSPECT_VIEWS`):

- `side`: offset `{side * 2.2, 0.4, -0.5}`, fov 50, source `profile:side`.
- `front`: offset `{0, 0.4, 2.5}`, fov 50, source `profile:front`.
- `driver`: fov 68. Resolves the vehicle's indoor camera from
  `spec_enterable.cameras` (`isInside`, `spec_enterable.cameras[index]:indoor`),
  then i3dMappings `indoorCamera1` / `indoorCamera` / `indoorCamera2`, then
  `playerSkin` + head offset (`i3dMappings:playerSkin+head`), then fallback
  offset `{-side * 0.65, 0.9, -0.1}` (`fallback:offset`).

Each switch/refresh logs `TUNE inspect camera view=<view> active=<name>
expected=<name> ok=true linked=true camPos=(...) seatPos=(...) dir=(...) look=(...)
dist=<m> source=<...> fov=<...>` and warns on distance mismatch > 0.3 m.
Per-frame refresh updates the pose and re-asserts activation during capture.

## Self-test and offline validator

`upTestRun` logs one `[UPTEST]` block per configured vehicle in the mission:

- config entry matches and H1 registry entry exists;
- seat count matches config and `spec.available == true`;
- all rig mappings resolve and exist (character, camera, exit, IK targets);
- camera world position lies within vehicle bounds + 2 m;
- exit point lies within vehicle bounds + 2 m;
- soft/log-only `interactionHelp` check when preview is active and the player is
  near the exit point.

Offline validator (no game launch):

```sh
python3 tools/validate_config.py
```

Checks vehicle XML existence/containment under `data/vehicles/`, mapping ids
in the vehicle `<i3dMapping>` list or its `parentFile` chain, `ikSet` template
keys in `RigBuilder.TEMPLATES`, vector syntax including `seatOffset` (3 finite
numbers), `attach` values (`deployedParent` / `anchorParent` /
`componentRoot`; skipped for mirror seats), duplicate normalized filenames,
redundant vanilla-passenger entries, vehicle `mode` values (`anchor` /
`mirrorDriver`), mirror-mode `driverMapping` (default `playerSkin`), indoor
camera, exit point and shadow-focus mappings, active `<seat>` presence /
excluded-no-seat / cluster-id rules, identical tuning attributes within each
cluster, warnings (not failures) for `parentFile` variants of vanilla-passenger
vehicles, and `input_<action>` l10n entries. It prints `[OK]`/`[FAIL]` per
check, a `cluster summary` line, `[WARN]` for parent variants, and exits
nonzero on failure. Current config: 151 entries, 72 active (64 clusters), 79
excluded.

Offline keeper tools (zero launches, read-only):

```sh
python3 tools/fleet_census.py --list-unconfigured
python3 tools/seat_audit.py --vehicle data/vehicles/fendt/vario300/vario300.xml
python3 tools/i3d_shapes.py <path>/<file>.i3d.shapes --names
```

- `fleet_census.py` scans 612 vehicle roots (765 XMLs total; 143 sound XMLs of
  which 122 contain `<enterable`), resolves `parentFile` chains + i3d/md5,
  reports 170 enterable = 157 own + 13 children, 19 vanilla-passenger, 151
  in-scope on 139 distinct i3d rigs, and config coverage.
- `i3d_shapes.py` decodes `.i3d.shapes` v10 geometry (numpy cipher path with
  pure fallback; MIT key table vendored — `tools/THIRD_PARTY.md`).
- `seat_audit.py` reports cushion/backrest surface patches in the
  component-root frame relative to the driver anchor.

## Log discipline

Grep only the relevant lines from `log.txt`:

```sh
grep -E '\[UniversalPassengers\]|\[UPTEST\]|TUNE|\[UPPROBE\]' log.txt
```

Do not dump the whole log file. See [test/TESTING.md](test/TESTING.md) for the
test-save recipe and verification workflow.

## Prompts

The "Enter vehicle (Passenger)" prompt uses the vanilla HUD help menu. Enable
**Show Help Menu** in game settings if prompts are not visible. No mod input
actions are registered in modDesc (the debug preview is the `upDebugPreview`
developer-console command), so the Help Menu shows only vanilla rows.
