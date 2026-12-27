# Release checklist

This checklist covers packaging and the human-run ModHub submission. Release
screenshots live in `media/<version>/screenshots/`, which is not included in
the mod package. Keep release zips, TestRunner reports, and logs outside the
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
   `config/`, and excludes `media/`.
3. **Prepare metadata.**
   - Title: `Universal Passengers`
   - Author: `davidjpeacock`
   - Version: `1.0.0.0`
   - English and German descriptions: copy from `modDesc.xml`.
   - GitHub link: `https://github.com/davidjpeacock/fs25-universal-passengers`
     (if the form has the field).
   - Platform: **PC/Mac only** (Lua scripts; not console/crossplay).
4. **Prepare screenshots.** Use the four approved 1600×900 files in
   `media/1.0.0.0/screenshots/` in this order:
   1. `1_screenshot_27-Dec-2026_09-11-34_1600x900.png` — Lexion front with
      driver and passenger
   2. `2_screenshot_27-Dec-2026_09-12-02_1600x900.png` — red tractor with
      Lexion in field
   3. `3_screenshot_27-Dec-2026_09-12-14_1600x900.png` — Fendt interior
      harvesting
   4. `4_screenshot_27-Dec-2026_09-12-35_1600x900.png` — Fendt exterior in
      field with passenger

   The first screenshot has no UI and shows machinery in actual fieldwork.

## ModHub submission (user-run)

The agent never submits or drives ModHub; the user performs these steps.

1. Sign in to GDN/ModHub and create a new mod submission for a first release
   (or an update for an existing release).
2. Upload `FS25_UniversalPassengers.zip` with the metadata and platform above.
3. Upload the four screenshots from `media/1.0.0.0/screenshots/` in the order
   listed above.
4. Submit and monitor ModHub status and messages.

## Updates and post-release

- If ModHub requests changes, report them for repository edits and approval,
  re-run verification, rebuild, and resubmit.
- Updates use `FS25_UniversalPassengers_update.zip` with a player-facing
  changelog. Minor updates wait at least four weeks per ModHub guidelines.
- After release, record the live version and release date in the project
  status and keep release zips and reports outside the repository.
