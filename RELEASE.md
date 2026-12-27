# Release checklist

This checklist covers packaging and the human-run ModHub submission. Keep
release zips, screenshots, TestRunner reports, and logs outside the
repository.

## Build and upload assets

1. **Confirm release scope and version.** The release version is `1.0.0.0`.
   A version bump, `src/` change, or config change requires explicit approval
   and re-verification. A first release has no changelog.
2. **Build the release zip.**
   ```sh
   FS25_MODS_DIR="<FarmingSimulator2025/mods folder>" ./package.sh
   ```
   Upload `FS25_UniversalPassengers.zip` from that mods folder; the zip
   contains `modDesc.xml`, `icon_UniversalPassengers.dds`, `src/`, and
   `config/`.
3. **Prepare metadata.**
   - Title: `Universal Passengers`
   - Author: `davidjpeacock`
   - Version: `1.0.0.0`
   - English and German descriptions: copy from `modDesc.xml`.
   - GitHub link: `https://github.com/davidjpeacock/fs25-universal-passengers`
     (if the form has the field).
   - Platform: **PC/Mac only** (Lua scripts; not console/crossplay).
4. **Prepare screenshots.** Use the four approved 1600×900 files in this order:
   1. Lexion front with driver and passenger
   2. Red tractor with Lexion in field
   3. Fendt interior harvesting
   4. Fendt exterior in field with passenger

   Do not upload raw 2560×1440 originals or old HUD shots. The first
   screenshot must have no UI and show machinery in actual fieldwork.

## ModHub submission (user-run)

The agent never submits or drives ModHub; the user performs these steps.

1. Sign in to GDN/ModHub and create a new mod submission for a first release
   (or an update for an existing release).
2. Upload `FS25_UniversalPassengers.zip` with the metadata and platform above.
3. Upload the four screenshots in the order listed above.
4. Submit and monitor ModHub status and messages.

## Updates and post-release

- If ModHub requests changes, report them for repository edits and approval,
  re-run verification, rebuild, and resubmit.
- Updates use `FS25_UniversalPassengers_update.zip` with a player-facing
  changelog. Minor updates wait at least four weeks per ModHub guidelines.
- After release, record the live version and release date in the project
  status and keep release assets outside the repository.
