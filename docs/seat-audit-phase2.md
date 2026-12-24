# Phase 2 seat audit — batch 1 (2026-12-23)

Audit of all 49 vehicles configured as `mode="mirrorDriver"` in the first-pass
`0.4.0.0` config. Static inspection only: shipped vehicle XML + i3d XML + decoded
`.i3d.shapes` seat geometry (v1.26.0.0), no game launch.

## Method

- Resolved each vehicle XML and its `parentFile` chain, then parsed the referenced
  i3d scene graph, material ids, shape nodes, skinning / merge-group bindings and
  `animations` parts.
- Measured seat geometry in the component-root frame (+X left, +Y up, +Z forward).
  For every modeled passenger seat, compared passenger-seat cushion / backrest
  geometry against the driver seat geometry and the driver `playerSkin` anchor.
- `seatOffset` in `config/vehicles.xml` is the measured passenger-seat cushion
  translation relative to the driver anchor, rounded to 0.01 m. `rootOffset` remains
  the per-vehicle fine-tuning knob.
- Confirmed folded seats by missing upright backrest / stacked horizontal slabs, and
  searched for a dedicated node/animation that could unfold them.
- All 37 modeled passenger seats are on the left (+X); no right-side passenger seat
  was found in this batch. The four vehicles previously reported by the user as
  no-seat (`manitou/mlt841`, `newHolland/l318`, `johnDeere/harvester1270G`,
  `ponsse/bison`) were reconfirmed as single-seat cabs.

## Per-vehicle results

| Vehicle | Category | Seat | Side | Deploy state | Anchor / measured offset | Action |
|---|---|---|---|---|---|---|
| `data/vehicles/fendt/vario300/vario300.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.57 -0.03 +0.22 | mirrorDriver with explicit seatOffset |
| `data/vehicles/fendt/vario500/vario500.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 +0.04 +0.18 | mirrorDriver with explicit seatOffset |
| `data/vehicles/fendt/vario700/vario700.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.53 +0.02 +0.21 | mirrorDriver with explicit seatOffset |
| `data/vehicles/fendt/vario900/vario900.xml` | Tractor | yes | left (+X) | deployed at rest; seatCoDriver animated by reverseDriving | anchor node seatCoDriver (rel driver +0.60 +0.01 +0.12) | anchor mode, attach componentRoot |
| `data/vehicles/fendt/vario1000/vario1000.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.61 -0.01 +0.20 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series6M/series6M.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.54 -0.02 +0.27 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series6R/series6RLarge.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 -0.02 +0.26 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series6R/series6RExtraLarge.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 +0.01 +0.24 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series7R/series7R.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 -0.02 +0.14 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series8R/series8R.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 0.00 +0.13 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series8RT/series8RT.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 +0.01 +0.14 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series8RX/series8RX.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 -0.02 +0.14 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series9R/series9R.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.56 -0.03 +0.24 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series9RX830/series9RX830.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.57 +0.02 +0.15 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/puma/puma.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.61 +0.05 +0.04 | mirrorDriver with explicit seatOffset |
| `data/vehicles/newHolland/t7/t7.xml` | Tractor (puma parentFile) | yes | left (+X) | deployed static mesh (shared puma.i3d) | +0.61 +0.05 +0.04 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/magnumT4B/magnumT4B.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.56 -0.02 +0.10 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/quadtrac715/quadtrac715.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.55 -0.07 -0.09 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/vestrum130/vestrum130.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.54 +0.02 +0.16 | mirrorDriver with explicit seatOffset |
| `data/vehicles/newHolland/t8/t8.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.56 -0.02 +0.10 | mirrorDriver with explicit seatOffset |
| `data/vehicles/deutzFahr/series6C/series6C.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.49 -0.03 +0.30 | mirrorDriver with explicit seatOffset |
| `data/vehicles/deutzFahr/series7/series7.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.54 0.00 +0.37 | mirrorDriver with explicit seatOffset |
| `data/vehicles/deutzFahr/series8/series8.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.54 0.00 +0.37 | mirrorDriver with explicit seatOffset |
| `data/vehicles/claas/arion400/arion400.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.53 -0.03 +0.27 | mirrorDriver with explicit seatOffset |
| `data/vehicles/claas/arion550/arion550.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.54 -0.01 +0.13 | mirrorDriver with explicit seatOffset |
| `data/vehicles/claas/xerion12/xerion12.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.56 -0.05 -0.15 | mirrorDriver with explicit seatOffset |
| `data/vehicles/kubota/seriesM8/seriesM8.xml` | Tractor | yes | left (+X) | deployed static mesh | +0.59 -0.11 +0.31 | mirrorDriver with explicit seatOffset |
| `data/vehicles/kubota/r640/r640.xml` | Tractor | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/johnDeere/seriesX9/seriesX9.xml` | Combine | yes | left (+X) | deployed static mesh | +0.58 -0.02 -0.02 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/seriesS7/seriesS7.xml` | Combine | yes | left (+X) | deployed static mesh | +0.58 -0.03 -0.05 | mirrorDriver with explicit seatOffset |
| `data/vehicles/johnDeere/series9000/series9000.xml` | Combine | yes | left (+X) | deployed static mesh | +0.56 -0.02 -0.03 | mirrorDriver with explicit seatOffset |
| `data/vehicles/newHolland/cr11/cr11.xml` | Combine | yes | left (+X) | deployed static mesh | +0.58 -0.08 -0.07 | mirrorDriver with explicit seatOffset |
| `data/vehicles/newHolland/fr780/fr780.xml` | Combine | yes | left (+X) | deployed static mesh | +0.58 -0.04 -0.03 | mirrorDriver with explicit seatOffset |
| `data/vehicles/newHolland/chSeries/chSeries.xml` | Combine | yes | left (+X) | deployed static mesh | +0.59 +0.03 -0.11 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/axialFlow150/axialFlow150.xml` | Combine | yes | left (+X) | deployed static mesh | +0.57 -0.05 -0.15 | mirrorDriver with explicit seatOffset |
| `data/vehicles/claas/lexion8900/lexion8900.xml` | Combine | yes | left (+X) | deployed static mesh | +0.60 -0.05 -0.11 | mirrorDriver with explicit seatOffset |
| `data/vehicles/manitou/mlt841/mlt841.xml` | Telehandler | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/jcb/series547/series547.xml` | Telehandler | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/merlo/multifarmer449/multifarmer449.xml` | Telehandler | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/newHolland/l318/l318.xml` | Telehandler (skid steer) | no | - | - | - | excluded: skid steer, no passenger seat geometry in cab |
| `data/vehicles/kramer/kt557/kt557.xml` | Telehandler | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/ponsse/bison/bison.xml` | Forestry | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/johnDeere/series848L/series848L.xml` | Forestry | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/rottne/f20D/f20D.xml` | Forestry | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/johnDeere/harvester1270G/harvester1270G.xml` | Forestry | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/komatsu/harvester951/harvester951.xml` | Forestry | no | - | - | - | excluded: no passenger seat geometry in cab |
| `data/vehicles/krone/bigM450/bigM450.xml` | Self-propelled | yes | left (+X) | deployed static mesh (helper seat; cushion + backrest separate from driver seat) | +0.49 -0.15 -0.21 | mirrorDriver with explicit seatOffset |
| `data/vehicles/ropa/tiger6S/tiger6S.xml` | Self-propelled | yes | left (+X, behind driver) | deployed static mesh (foldable seat modeled deployed) | +0.50 -0.03 -0.48 | mirrorDriver with explicit seatOffset |
| `data/vehicles/caseIH/patriot50/patriot50.xml` | Self-propelled | yes | left (+X) | folded (two horizontal slabs; no upright backrest) | - | excluded: folded seat geometry merged into static interior_vis mesh; no node/animation to unfold (needs Phase 3 asset split) |

## Folded / animated seats

- **Fendt 900 Vario (`fendt/vario900`)**: explicit `seatCoDriver` node; geometry is
  deployed at rest. Its `reverseDriving` animation rotates `seatCoDriver` and related
  parts (startRot/endRot parts, not translation). Config uses anchor mode with
  `anchorMapping="seatCoDriver"` and `attach="componentRoot"` so the rig root stays on
  the static component root instead of inheriting the animated seat node transform.
  In-game pose and reverse-driving fold behavior still need verification.
- **Case IH Patriot 4450 (`caseIH/patriot50`)**: left jump seat is modeled folded
  (two horizontal slabs; no upright backrest) as part of the static merge-group slot 0
  of `interior_vis` (shape 20). No passenger-seat node, bone, or animation exists to
  unfold it at runtime; excluded pending Phase 3 asset work.
- **Ropa Tiger 6S (`ropa/tiger6S`)**: the real machine has a foldable passenger seat;
  the shipped mesh is modeled deployed (cushion + vertical backrest) and static, with
  no seat fold node/animation. Configured with its measured offset.
- **Krone Big M 450 (`krone/bigM450`)**: helper seat is modeled deployed as separate
  cushion and backrest geometry on the left side of the cab; static, no seat node.
- **Other audited seats**: modeled deployed (cushion + upright backrest) in merged
  static interior meshes or separate static shape nodes; no fold animation found.

## Result

- 39 active entries: 2 Valtra anchor entries (unchanged) + 1 Fendt 900 Vario anchor
  entry + 36 `mirrorDriver` entries with explicit `seatOffset`.
- 12 new exclusions: 11 no-seat vehicles + Patriot 4450 folded-seat exclusion.
- 20 pre-existing exclusions unchanged.

## In-game tuning values (2026-12-23, save slot 3)

Transcribed from `upTuneDone` (`TUNE DONE`) log lines; all other attributes stay
at their configured/template defaults.

- **New Holland T7 / Case IH Puma** (shared `puma.i3d`): `rootOffset="-0.09 -0.1 0.09"`,
  `ikLeftArmOffset="0.12 0.21 0.25"`, `ikRightArmOffset="-0.12 0.21 0.25"`,
  `ikLeftFootOffset="0.16 -0.41 0.34"`, `ikRightFootOffset="-0.11 -0.41 0.34"`.
  Tuned on T7; applied to Puma as well because both entries share the same
  `puma.i3d` seat geometry.
- **Fendt 900 Vario**: `rootOffset="-0.12 -0.1 0.07"`,
  `ikLeftArmOffset="0.12 0.23 0.25"`, `ikRightArmOffset="-0.12 0.23 0.25"`,
  `ikLeftFootOffset="0.16 -0.38 0.34"`, `ikRightFootOffset="-0.11 -0.38 0.34"`.
- **Claas Lexion 8900**: `rootOffset="-0.01 0 0"`,
  `ikLeftArmOffset="0.12 0.22 0.25"`, `ikRightArmOffset="-0.12 0.22 0.25"`,
  `ikLeftFootOffset="0.16 -0.4 0.34"`, `ikRightFootOffset="-0.11 -0.4 0.34"`.
  Final tuning session (21:48:37) superseded earlier exploratory Lexion values.
- **Deutz-Fahr series8**: `rootOffset="-0.1 -0.07 -0.01"`,
  `ikLeftArmOffset="0.12 0.2 0.25"`, `ikRightArmOffset="-0.12 0.18 0.25"`,
  `ikLeftFootOffset="0.16 -0.44 0.31"`, `ikRightFootOffset="-0.11 -0.44 0.31"`.
  Tuned on series8; applied to series7 as well because both entries share the
  same audited cab/seat geometry.
- Excluded `manitou/mlt841` (no seat) and `caseIH/patriot50` (folded seat)
  confirmed in game to have no passenger injected. Released in packaged
  `0.4.0.1`.

## Cold-load verification (2026-12-23, save slot 3)

- Packaged `0.4.0.0`; game logged `config loaded: 71 vehicle entries`.
- Injected: `valtra/tSeries` (unchanged anchor path), `newHolland/t7`,
  `fendt/vario900` (anchor `seatCoDriver`, `componentRoot`), and
  `claas/lexion8900` (mirrorDriver + `seatOffset`).
- Excluded `manitou/mlt841` (no seat) and `caseIH/patriot50` (folded) logged no
  injection.
- `upTestRun`: all assertions PASS, `done: 4 vehicle(s), 0 failed`.
- No mod warnings or missing-l10n errors. In-game tuning was completed for
  T7/Puma, Vario900, Lexion 8900 and series8 (transcribed above); final
  Lexion update packaged in `0.4.0.1`.
