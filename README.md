# FS25 Universal Passengers

A Farming Simulator 25 script mod that adds passenger seats to base-game
vehicles that have a passenger seat, using runtime seat injection, and unlocks
passenger seats in singleplayer.

## Scope

- Version `1.0.0.0`, `descVersion="117"`.
- `config/vehicles.xml` has 151 vehicle entries: 72 active vehicles in 64
  tuned clusters and 79 documented exclusions.
- 19 base-game vehicles with vanilla passenger seats are skipped automatically.
- Base-game cab vehicles only; DLC vehicles, trains, and a mod-vehicle API are
  not supported.
- Seats are always-on and free; the mod has no user-facing settings, store
  configuration, UI, persistence, or key bindings.
- CR11 Gold Edition is present as a config copy only; DLC support is out of
  scope.

## How it works

- `src/Main.lua` wraps the late-bound `EnterablePassenger.onLoad`. A pre-hook
  builds the rig and injects passenger-seat XML into the vehicle's in-memory
  `xmlFile`; the vanilla `onLoad` parses it unchanged. The pre-hook is
  protected via `UP.safeCall`, so a mod failure is logged and never prevents a
  vehicle from loading.
- A post-hook, also protected via `UP.safeCall`, enables passenger seats in
  singleplayer and logs any failure without breaking vehicle loading.
- `src/RigBuilder.lua` builds the passenger character, indoor camera, exit
  point, and IK targets. `src/SeatInjector.lua` validates eligibility and
  performs the injection.
- Vehicles with vanilla passenger data, excluded entries, and vehicles
  missing config entries are skipped. Runtime Lua failures are contained so a
  vehicle can still load.
- Seats are added at runtime only. Base-game files are not edited, and
  removing the mod leaves the savegame clean.

## Repository layout

- `src/` — runtime Lua implementation.
- `config/vehicles.xml` — authoritative per-vehicle configuration.
- `tools/` — offline Python validation and geometry tools.
- `test/TESTING.md` — verification workflow.
- `RELEASE.md` — packaging and ModHub submission checklist.
- `AGENTS.md` — agent operating rules and invariants.
- `LICENSE` — MIT license for the repository; not included in the mod package.
- `media/<version>/screenshots/` — release screenshots; not included in the
  mod package.

## Configuration

`config/vehicles.xml` is the authoritative per-vehicle record. Active entries
carry `cluster="cNN"` and their measured placement and tuning attributes.
Excluded entries document why a vehicle is not injected and carry no seats.

### Seat modes

- **Anchor mode** (default): the rig attaches to an existing node.
  `anchorMapping` names the node and `attach` accepts `deployedParent`,
  `anchorParent`, or `componentRoot`.
  - Valtra T-Series and S-Series anchor on `passengerSeat` with
    `attach="deployedParent"`.
  - Fendt 900 Vario anchors on `seatCoDriver` with
    `attach="componentRoot"`, keeping the rig at the static deployed position
    while `reverseDriving` animates the seat node.
- **Mirror mode**: `<vehicle mode="mirrorDriver">` with a `<seat>` that has
  `driverMapping` (default `playerSkin`) and a measured `seatOffset`.
  - `seatOffset` is measured from the driver anchor in component-root axes:
    `+X` left, `+Y` up, `+Z` forward.
  - If `seatOffset` is omitted, the fallback uses the left-side `+0.65 m`
    offset from the cab center.
  - Mirror rigs attach to the vehicle's first component root. This is static
    and accepts that the rig does not follow cabin suspension movement.

### Placement and tuning attributes

- `rootOffset` is applied after anchor or `seatOffset` placement and is the
  per-vehicle fine-tuning adjustment.
- Per-seat vector attributes tune character rotation, camera placement,
  camera rotation, and IK arm/foot offsets. `src/Tuning.lua` defines the full
  target list.
- `characterMinDistance` optionally overrides the injected passenger
  character's visibility cutoff (default `0.5`). The MF 7S (`c45`) sets `0.1`
  so the driver's indoor camera shows the passenger.

### Constraints

- Active entries must carry a cluster id. Members of a cluster must have
  identical tuning attributes; each member keeps its own measured
  `seatOffset`. `Config.lua` ignores `cluster` at runtime.
- Values are measured or tuned per cluster. Change tuned values only
  deliberately, update every member of the cluster, and re-run the validator.
- All 64 clusters carry tuned values. `c41` Krone BiG X 1180 has the
  intentional `rootOffset="0 -0.57 0"`.
- Excluded entries document their exclusion reason; change an exclusion only
  with static geometry evidence.
- The Valtra T/S and Fendt 900 Vario anchor entries have fixed structure and
  values.

## In-game behavior

- Passenger seats are available in all active vehicles without a store
  purchase.
- Singleplayer unlocks passenger seats after `EnterablePassenger.onLoad` sets
  up the vehicle. The mod subscribes the vehicle's passenger-style listener
  when it enables seats that vanilla gated off in singleplayer.
- **Driver visibility:** for injected vehicles, `src/SeatInjector.lua` records
  the vanilla driver character's `characterCameraMinDistance` and uses
  `min(original, 0.1)` while the local player is a passenger
  (`spec_enterablePassenger.passengerEntered == true`). It restores the
  original value otherwise. The behavior is session-only, protected via
  `UP.safeCall`, and skipped on dedicated servers.
- **Passenger prompt:** the "Enter vehicle (Passenger)" prompt uses the
  vanilla HUD help menu.
- **Controls:** no mod input actions or key bindings are registered. All mod
  controls are developer-console commands.

## Developer console commands

Enable the developer console in the FS25 profile folder's `game.xml`:

```xml
<development><controls>true</controls></development>
```

Open the console with the key between `Esc` and `1`.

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

Tuning, preview, and capture state is session-only and local. Nothing is
persisted or synced, and all developer tools are no-ops on dedicated servers.

## Offline validation and development tools

Offline tools that read game data require the game install directory containing
`data/vehicles/`. Set it with `FS25_GAME_DIR` or pass `--game-dir`; the tools
exit with an error if neither is provided.

Validate the configuration without launching the game:

```sh
FS25_GAME_DIR="/path/to/Farming Simulator 25" python3 tools/validate_config.py
```

Expected result: all checks pass with `64 cluster(s), 72 active vehicle(s)`
and `151 vehicle entries`. The validator checks vehicle XML existence and
containment under `data/vehicles/`, mapping ids including `parentFile` chains,
`ikSet` template keys, vector syntax including `seatOffset`, `attach` values,
duplicate normalized filenames, redundant vanilla-passenger entries, seat
modes and mappings, active/excluded entry rules, cluster ids, identical
tuning attributes within each cluster, optional action l10n entries, and warns
on `parentFile` variants of vanilla-passenger vehicles.

Offline development tools:

- `tools/fleet_census.py` — scans base-game vehicles, resolves `parentFile`
  chains, and reports config coverage. Census: 170 enterable vehicles
  (157 own `<enterable>` + 13 `parentFile` children), 19 vanilla-passenger,
  151 in-scope vehicles on 139 distinct i3d rigs.
- `tools/i3d_shapes.py` — read-only `.i3d.shapes` v10 geometry decoder.
- `tools/seat_audit.py` — reports candidate cushion/backrest surface patches
  relative to the driver anchor.
- `tools/inject_fleet.py` — injects configured vehicles into a test savegame
  for full-fleet verification. Requires `--savegame <profile>/savegameN`;
  dry-run by default, and `--apply` writes changes. Back up the save first.
- `tools/probe_diff.py` — offline pixel-diff comparison of batch captures.

The scripted capture uses `upScaleProbeBatch` and writes PNGs under
`<profile>/modSettings/UniversalPassengers/`.

Build and install the mod package by pointing `FS25_MODS_DIR` at a Farming
Simulator 2025 mods folder:

```sh
FS25_MODS_DIR="/path/to/FarmingSimulator2025/mods" ./package.sh
```

`package.sh` writes `FS25_UniversalPassengers.zip` into that folder. The zip
contains `modDesc.xml`, `icon_UniversalPassengers.dds`, `src/`, and `config/`.
It never copies the zip into the repository root.

## Testing and releasing

See [test/TESTING.md](test/TESTING.md) for environment setup, verification
procedures, the tuning workflow, cluster audit loop, capture procedure,
self-test, and multiplayer visibility checks.

See [RELEASE.md](RELEASE.md) for the package build, ModHub submission
metadata, screenshot order, and post-release follow-up.

Agent working rules and invariants are in [AGENTS.md](AGENTS.md).

## License

This repository is licensed under the [MIT License](LICENSE). The vendored
I3DShapesTool file keeps its own MIT notice in
`tools/vendor/LICENSE-I3DShapesTool` (see `tools/THIRD_PARTY.md`).

The root `LICENSE` file is not included in the mod package; `package.sh` zips
only `modDesc.xml`, `icon_UniversalPassengers.dds`, `src/`, and `config/`.
