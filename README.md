# FS25 Universal Passengers

A Farming Simulator 25 script mod that enables multiplayer passenger seats on all
base-game vehicles that have a passenger seat, and unlocks passenger seats in
singleplayer.

## Status

Phase 0: skeleton + sanity checks (mod loads, EnterablePassenger.onLoad wrapper
fires for every drivable vehicle, debug seat preview key binding is registered).

## Build / install

```sh
zip -r "/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/mods/FS25_UniversalPassengers.zip" \
    modDesc.xml icon.dds src config translations -x '*.DS_Store'
```

## Debug seat preview

Press **Left Ctrl + F7** in-game (on foot or in a vehicle) to toggle the same
passenger-seat preview character used by the vanilla console command
`EnterablePassenger.consoleCommandDebugPassengerSeat`.
