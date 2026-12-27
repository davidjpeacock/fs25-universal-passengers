# Agent rules

Operating rules for coding agents working in this repository. The detailed
workflow lives in [README.md](README.md), [test/TESTING.md](test/TESTING.md),
and [RELEASE.md](RELEASE.md).

## Scope and locked decisions

- Seats are always-on and free, not a purchasable store configuration.
- Scope is base-game cab vehicles only; DLC vehicles, trains, and mod-vehicle
  support are out of scope.
- Singleplayer unlock is included because vanilla gates passenger seats to
  multiplayer.
- No user-facing settings, settings UI, persistence, or new settings console
  commands. Existing `up*` developer-console commands stay unchanged.
- No key bindings or hotkeys. Mod controls are developer-console commands only.
- The user launches the game, drives game UI, and captures in-game screenshots
  unless explicitly delegated for a task.
- Version bumps and pushes require explicit user approval.
- Agent never submits to or drives ModHub; the user performs all ModHub steps.
- `CR11 Gold Edition` is a config copy only; DLC support is out of scope.

## Runtime invariants

- All protected runtime calls use `UP.safeCall`. Do not introduce literal
  `pcall`/`xpcall` in `src/*.lua`, and do not alias, wrap, or obfuscate them.
  Callers remain responsible for logging context on failure.
- Preserve multiple-return behavior of `UP.safeCall` where used.
- Stage B driver visibility in `src/SeatInjector.lua`: for injected vehicles
  only, while the local player is a passenger
  (`spec_enterablePassenger.passengerEntered == true`), set the vanilla driver
  character's `characterCameraMinDistance` to `min(original, 0.1)`; restore the
  original otherwise. The behavior is session-only, dedicated-server safe,
  and errors are logged with `UP.warn`. Re-run the multiplayer visibility check
  when shared paths in that file change.
- Do not alter dedicated-server behavior; developer tools and visibility logic
  are no-ops or skipped on dedicated servers.
- `src/*.lua` changes require explicit user direction and full verification.
  Docs-only work leaves `src/` untouched.

## Configuration invariants

- Keep `config/vehicles.xml` at 151 entries = 72 active vehicles in 64
  clusters + 79 documented exclusions. Active entries carry a validator-valid
  `cluster="cNN"`.
- Cluster members share identical tuning attributes; each member keeps its own
  measured `seatOffset`. Never blind-copy or mirror placements without static
  geometry or measurement evidence.
- Do not retune or copy cluster values without user direction. All 64 clusters
  carry tuned values. `c41` Krone BiG X 1180 `rootOffset="0 -0.57 0"` is
  intentional.
- Anchor entries keep their structure and values:
  - Valtra T/S (`anchorMapping="passengerSeat"`, `attach="deployedParent"`)
  - Fendt 900 Vario (`anchorMapping="seatCoDriver"`, `attach="componentRoot"`)
- Mirror fallback is LEFT `+0.65 m` (+X). Do not restore the rejected right-side
  branch.
- Keep passenger character scale at shipped `1.0` unless the user directs a
  change based on measured evidence for a specific cluster.
- Keep excluded entries documented; never re-add excluded no-seat vehicles
  without static geometry evidence.
- Keep every seat's `seatOffset` measured per vehicle; `Config.lua` derives
  runtime behavior from the config and ignores `cluster` at runtime.

## Verification gates

Before claiming a runtime or config change is done:

- `luaparse` every changed `src/*.lua`; keep source lines at or below 200
  characters and no literal `pcall`/`xpcall`.
- `FS25_GAME_DIR="<game dir>" python3 tools/validate_config.py`: all checks
  `[OK]`, ending with `64 cluster(s), 72 active vehicle(s)` and
  `[OK] all checks passed (151 vehicle entries)`.
- `FS25_GAME_DIR="<game dir>" python3 tools/fleet_census.py`: `[OK] census
  PASS`.
- Package preflight with `FS25_MODS_DIR`: zip contains only `modDesc.xml`,
  `icon_UniversalPassengers.dds`, `src/`, and `config/`; `media/` is excluded;
  no zip in the repository root.
- Required runtime checks follow `test/TESTING.md`: cold-load/self-test for
  runtime or visual changes, multiplayer visibility for `SeatInjector.lua`
  shared-path changes, and the relevant dev-tool smoke tests. The user runs
  in-game checks unless explicitly authorized.
- Use grep-only log discipline with
  `'\[UniversalPassengers\]|\[UPTEST\]|TUNE|\[UPPROBE\]'`; never dump whole
  logs.

## Documentation and repository hygiene

- Repo docs and source comments are present-state and portable: no personal
  paths, fixed save slots, closed phase/batch/version history, or obsolete
  hotkey history.
- Keep measured statements only; do not document engine theory as fact.
- Read only relevant log lines. Do not leave temporary instrumentation in
  shipped source; verify the final zip without it.
- Do not edit active play saves. Use only a dedicated test save with backups.
- Keep release zips and TestRunner reports outside the repository. Release
  screenshots live under `media/<version>/screenshots/` and are not packaged.
- Leave the developer console enabled in the test profile `game.xml`.
- Do not commit until the user has reviewed, and do not push without approval.
- Follow [RELEASE.md](RELEASE.md) for releases; the user performs ModHub
  submission.
