# Phase 3 seat audit and fleet completion — offline static record (2026-12-24)

Static inspection only: shipped vehicle XML/i3d/`.i3d.shapes` geometry at
game version `1.26.0.0`, zero game launches. This record covers the 80
in-scope vehicles not configured after Phase 2, the updated fleet census,
the 151-entry config shape, and the measured-coordinate cluster table.
In-game representative tuning (Work Item D) ran tractor batch 1 on
2026-12-24 (12 clusters tuned; `c33` split into `c33`/`c63`/`c64`),
tractor batch 2 on 2026-12-25 (10 clusters tuned), tractor batch 3 on
2026-12-25 (8 clusters tuned), and combine batch 4 on 2026-12-25 (9 clusters
tuned: `c04`, `c12`, `c13`, `c20`, `c35`, `c38`, `c39`, `c41`, `c48`; `c48`
tuning copied to the AF11 and CR11 Gold Edition configs; `c49` FR 780 was not
tuned in that session). Remaining combine batch 5 on 2026-12-25 tuned 5
clusters (`c28`, `c44`, `c47`, `c49`, `c57`; `c44` tuning copied to the
Fendt 5275 C SL config member). Self-propelled batch 6 on 2026-12-26 tuned 7
clusters (`c01`, `c02`, `c03`, `c06`, `c19`, `c27`, `c29`; all single-member).
Final batch 7 on 2026-12-26 tuned the last 6 clusters (`c40`, `c51`, `c52`,
`c53`, `c54`, `c55`; all single-member). All 64 of 64 clusters are tuned;
0 clusters remain pending (see the cluster tuning column).

## Tools and method

- `tools/fleet_census.py` — BOM-tolerant vehicle root scan under
  `data/vehicles` (excluding `sounds/`), `parentFile` chain resolution,
  vanilla-passenger flag, i3d/`.i3d.shapes` resolution + md5 duplicate report,
  config coverage check.
- `tools/i3d_shapes.py` — pure-Python/NumPy read-only `.i3d.shapes` v10
  decoder (cipher key table vendored from MIT I3DShapesTool; see
  `tools/THIRD_PARTY.md`).
- `tools/seat_audit.py` — component-root-frame geometry auditor: decodes
  i3d scene transforms, MergeGroup skin bindings and shape geometry, then
  reports horizontal cushion-top patches and upright backrest patches
  relative to the driver character anchor. For the 80-entry batch, surface
  patches plus static orthographic geometry projections were used to classify
  each cab; verification renders were kept temporary (not committed).
- `tools/validate_config.py` — offline config validator, now also enforces
  cluster ids on active entries and identical tuning attributes within each
  cluster; reports cluster summary.

## Census (measured 2026-12-24, v1.26.0.0)

| Measure | Count |
|---|---:|
| XML files under `data/vehicles` (total) | 765 |
| Sound-definition XML files under `sounds/` (122 contain `<enterable`) | 143 |
| Non-sounds XML files (612 vehicle roots + 7 dashboardCompounds + 3 beaconLight) | 622 |
| Vehicle root XML files | 612 |
| Enterable vehicles | 170 = 157 own `<enterable>` + 13 `parentFile` children |
| Vanilla-passenger vehicles (auto-skip) | 19 (17 wired + `anthemBlack` + `fhElectric` children) |
| In-scope vehicles | 151 on 139 distinct i3d rigs (139 distinct `.i3d.shapes`) |
| Config entries after Phase 3 offline pass | 151 = 72 active + 79 excluded |
| Active clusters (driver-anchor + seat-position key, ±0.02 m) | 64 |
| Tuned clusters carried from Stage A / Phase 2 | 7 |
| Tuned clusters added by Work Item D batch 1 (2026-12-24) | 12 |
| Tuned clusters added by Work Item D batch 2 (2026-12-25) | 10 |
| Tuned clusters added by Work Item D batch 3 (2026-12-25) | 8 |
| Tuned clusters added by Work Item D batch 4 (2026-12-25) | 9 |
| Tuned clusters added by Work Item D batch 5 (2026-12-25) | 5 |
| Tuned clusters added by Work Item D batch 6 (2026-12-26) | 7 |
| Tuned clusters added by Work Item D batch 7 (2026-12-26) | 6 |
| Clusters pending Work Item D in-game tuning | 0 |

`parentFile` enterable children (13): 11 in-scope (`newHolland/t7`,
`steyr/absolut`, `caseIH/af11`, `newHolland/cr11GoldEdition`,
`claas/lexion6900`, `fendt/cargoT740`, `fendt/series5275csl`,
`same/virtus135RVShift`, `johnDeere/series9RX`, `agco/series8000`,
`volvo/l120HElectric`) + 2 vanilla-passenger children (`mack/anthemBlack`,
`volvo/fhElectric`). `ropa/maus5/nawaRoMaus` is an independent XML sharing
`maus5.i3d` (not a `parentFile` child).

## Newly audited batch — 80 entries

### Active additions (33: 26 unique rigs + 7 parentFile copies)

`seatOffset` is measured in the component-root frame relative to the live
driver anchor (`+X` left, `+Y` up, `+Z` forward), rounded to 0.01 m. Evidence
coordinates are cushion-top/backrest patch centers relative to the driver
anchor from `tools/seat_audit.py`.

| Vehicle | Type | Mode / placement | Measured evidence | Cluster | Tuning |
|---|---|---|---|---|---|
| `data/vehicles/fendt/mt1100/mt1100.xml` | tractor | mirrorDriver, seatOffset `0.56 -0.07 0.00` | cushion top at d=(+0.57,-0.08,+0.04); backrest at (+0.56,+0.12,-0.14) | `c21` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/lindner/lintrac130/lintrac130.xml` | tractor | mirrorDriver, seatOffset `0.53 -0.01 0.28` | cushion top at d=(+0.54,-0.02,+0.32); backrest at (+0.53,+0.13,+0.06) | `c43` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/masseyFerguson/series7S/series7S.xml` | tractor | mirrorDriver, seatOffset `0.58 0.01 0.07` | cushion top at d=(+0.59,0.00,+0.11); backrest section at (+0.63,+0.09,-0.06) | `c45` | tuned (batch 1, 2026-12-24; driver-camera visibility fixed via `characterMinDistance="0.1"` 2026-12-26, user-confirmed; reverse not tested) |
| `data/vehicles/masseyFerguson/series9S/series9S.xml` | tractor | mirrorDriver, seatOffset `0.55 0.05 0.18` | cushion top at d=(+0.56,+0.04,+0.22); backrest at (+0.56,+0.22,+0.07) | `c46` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/zetor/crystal/crystal.xml` | tractor | mirrorDriver, seatOffset `0.49 -0.03 0.37` | cushion top at d=(+0.50,-0.04,+0.41); backrest at (+0.57,+0.09,+0.18) | `c60` | tuned (batch 3, 2026-12-25; in-game name CRYSTAL HD) |
| `data/vehicles/zetor/forterraHSX140/forterraHSX140.xml` | tractor | mirrorDriver, seatOffset `0.48 0.03 0.45` | cushion top at d=(+0.49,+0.02,+0.49); backrest at (+0.51,+0.15,+0.28) | `c61` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/zetor/proximaHS120/proximaHS120.xml` | tractor | mirrorDriver, seatOffset `0.52 0.04 0.31` | cushion top at d=(+0.53,+0.03,+0.35); backrest at (+0.56,+0.16,+0.18) | `c62` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/same/virtus135RVShift/virtus135RVShift.xml` | tractor | mirrorDriver, seatOffset `0.49 -0.03 0.30` | parentFile child of data/vehicles/deutzfahr/series6c/series6c.xml | `c16` | tuned (batch 2, 2026-12-25; identical tuning to 6C copy) |
| `data/vehicles/steyr/absolut/absolut.xml` | tractor | mirrorDriver, seatOffset `0.61 0.05 0.04` | parentFile child of data/vehicles/caseih/puma/puma.xml | `c07` | tuned (T7/Puma 2026-12-23; Absolut parentFile copy) |
| `data/vehicles/johnDeere/series9RX/series9RX.xml` | tractor | mirrorDriver, seatOffset `0.56 -0.03 0.24` | parentFile child of data/vehicles/johndeere/series9r/series9r.xml | `c36` | tuned (batch 1, 2026-12-24; identical tuning to 9R) |
| `data/vehicles/claas/jaguar990TT/jaguar990TT.xml` | combineDrivable | mirrorDriver, seatOffset `0.53 -0.06 -0.20` | cushion top at d=(+0.54,-0.07,-0.16); backrest at (+0.55,+0.32,-0.25) | `c13` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/claas/evion450/evion450.xml` | combineDrivable | mirrorDriver, seatOffset `0.60 -0.01 -0.08` | cushion top at d=(+0.61,-0.02,-0.04); seat backrest against cabin rear wall (+0.43,+0.11,-0.27) | `c12` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/fendt/katana/katana.xml` | combineDrivable | mirrorDriver, seatOffset `0.44 -0.06 -0.11` | cushion top at d=(+0.45,-0.07,-0.07); backrest at (+0.44,+0.17,-0.40) | `c20` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/krone/bigX1180/bigX1180.xml` | combineDrivable | mirrorDriver, seatOffset `0.53 -0.05 -0.21` | cushion top at d=(+0.54,-0.06,-0.17); backrest at (+0.56,+0.15,-0.31) | `c41` | tuned (batch 4, 2026-12-25; `rootOffset="0 -0.57 0"` drops the preview rig down from the roof) |
| `data/vehicles/masseyFerguson/beta7360AL4/beta7360AL4.xml` | combineDrivable | mirrorDriver, seatOffset `0.50 -0.15 -0.21` | cushion top at d=(+0.51,-0.16,-0.17); backrest at (+0.55,+0.14,-0.34) | `c44` | tuned (batch 5, 2026-12-25) |
| `data/vehicles/fendt/series5275csl/series5275csl.xml` | tractor | mirrorDriver, seatOffset `0.50 -0.15 -0.21` | parentFile child of data/vehicles/masseyFerguson/beta7360AL4/beta7360AL4.xml | `c44` | tuned (batch 5, 2026-12-25; identical tuning to MF Beta 7360 AL4 copy) |
| `data/vehicles/claas/lexion6900/lexion6900.xml` | tractor | mirrorDriver, seatOffset `0.60 -0.05 -0.11` | parentFile child of data/vehicles/claas/lexion8900/lexion8900.xml | `c14` | tuned (Lexion 8900 2026-12-23; Lexion 6900 parentFile copy) |
| `data/vehicles/newHolland/cr11/cr11GoldEdition.xml` | combineDrivable | mirrorDriver, seatOffset `0.58 -0.08 -0.07` | parentFile child of data/vehicles/newholland/cr11/cr11.xml | `c48` | tuned (batch 4, 2026-12-25; identical tuning to CR11 copy) |
| `data/vehicles/caseIH/af11/af11.xml` | combineDrivable | mirrorDriver, seatOffset `0.58 -0.08 -0.07` | parentFile child of data/vehicles/newholland/cr11/cr11.xml | `c48` | tuned (batch 4, 2026-12-25; identical tuning to CR11 copy) |
| `data/vehicles/holmer/terraDosT540/terraDosT540.xml` | combineDrivable | mirrorDriver, seatOffset `0.58 -0.05 -0.06` | cushion top at d=(+0.59,-0.06,-0.02); seat backrest/headrest visible in cab geometry | `c28` | tuned (batch 5, 2026-12-25) |
| `data/vehicles/grimme/ventor4150/ventor4150.xml` | combineCutterFruitPreparer | mirrorDriver, seatOffset `0.52 0.05 -0.15` | cushion top at d=(+0.54,+0.04,-0.11); seat backrest/headrest at (+0.46,-0.01,-0.52) | `c27` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/dewulf/zkivSe/zkivSe.xml` | combineCutter | mirrorDriver, seatOffset `0.60 -0.08 -0.03` | cushion top at d=(+0.605,-0.09,+0.01); backrest at (+0.54,+0.18,-0.31) | `c19` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/johnDeere/cp690/cp690.xml` | cottonHarvester | mirrorDriver, seatOffset `0.48 0.11 0.10` | cushion top at d=(+0.49,+0.10,+0.14); backrest at (+0.59,+0.17,-0.16) | `c29` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/caseIH/moduleExpress635/moduleExpress635.xml` | cottonHarvester | mirrorDriver, seatOffset `0.53 -0.04 -0.16` | cushion top at d=(+0.54,-0.05,-0.12); backrest at (+0.56,+0.22,-0.20) | `c06` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/caseIH/a8800MR/a8800MR.xml` | combineCutterFruitPreparer | mirrorDriver, seatOffset `0.48 0.07 -0.13` | cushion top at d=(+0.49,+0.06,-0.09); backrest at (+0.45,+0.17,-0.32) | `c03` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/oxbo/at5105/at5105.xml` | selfPropelledManureBarrel | mirrorDriver, seatOffset `0.49 -0.07 -0.05` | cushion top at d=(+0.50,-0.08,-0.01); backrest at (+0.49,-0.03,-0.25) | `c51` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/oxbo/bp2140e/bp2140e.xml` | combineCutter | mirrorDriver, seatOffset `0.54 -0.07 -0.12` | cushion top at d=(+0.55,-0.08,-0.08); backrest at (+0.46,+0.03,-0.31) | `c52` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/oxbo/epd540E/epd540E.xml` | combineCutter | mirrorDriver, seatOffset `0.55 0.00 -0.23` | cushion top at d=(+0.56,-0.01,-0.19); backrest at (+0.55,+0.06,-0.31) | `c53` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/oxbo/mkb4TR/mkb4TR.xml` | combineCutter | mirrorDriver, seatOffset `0.56 0.00 -0.31` | cushion top at d=(+0.57,-0.01,-0.27); backrest at (+0.52,+0.01,-0.38) | `c54` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/agrifac/condorEndurance2/condorEndurance2.xml` | selfPropelledSprayer | mirrorDriver, seatOffset `0.53 0.00 -0.22` | cushion top surface at d=(+0.54,-0.02,-0.22); backrest at (+0.59,-0.01,-0.51) | `c01` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/agrio/dinoII/dinoII.xml` | selfPropelledSprayer | mirrorDriver, seatOffset `0.49 -0.13 -0.17` | cushion top at d=(+0.50,-0.14,-0.13); passenger seat backrest at (+0.50,+0.20,-0.30) | `c02` | tuned (batch 6, 2026-12-26) |
| `data/vehicles/pfanzelt/felix/felix.xml` | forwarder | mirrorDriver, seatOffset `0.59 0.00 -0.22` | cushion top at d=(+0.60,-0.01,-0.18); backrest at (+0.53,+0.19,-0.32) | `c55` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/pfanzelt/pmTraclll/pmTraclll.xml` | tractorForestry | mirrorDriver, seatOffset `0.57 0.01 -0.15` | cushion top at d=(+0.58,0.00,-0.11); backrest at (+0.56,+0.14,-0.28) | `c56` | tuned (batch 3, 2026-12-25) |

### Exclusions (47)

| Vehicle | Type | Reason (measured/static) |
|---|---|---|
| `data/vehicles/agco/series8000/series8000.xml` | combineDrivable | parentFile child of challenger/mt655 (single-seat cab, no modeled passenger seat) |
| `data/vehicles/agi/bcx3/bcx3.xml` | conveyorBelt | conveyor; no <characterNode> driver rig (open controls/platform) |
| `data/vehicles/agi/stormFX/stormFX.xml` | seedTreater | seed treater; no <characterNode> driver rig |
| `data/vehicles/agi/stx2/stx2.xml` | pickupConveyorBelt | pickup conveyor; no <characterNode> driver rig |
| `data/vehicles/agi/utx44/utx44.xml` | conveyorBelt | conveyor; no <characterNode> driver rig |
| `data/vehicles/agrifac/lightOptitraxx/lightOptitraxx.xml` | combineCutterFruitPreparer | shipped cab geometry: one seat only; no passenger cushion/backrest pair |
| `data/vehicles/andersonGroup/hybridX/hybridX.xml` | inlineWrapper | inline wrapper; no <characterNode> driver rig |
| `data/vehicles/antonioCarraro/tigrecar3200/tigrecar3200.xml` | carFillable | open low-volume transporter cab/rollbar: driver seat only, no passenger seat |
| `data/vehicles/brielmaier/motorMower29EFI/motorMower29EFI.xml` | handToolMower | handheld walk-behind mower; skeleton animation rig, no cab/passenger seat |
| `data/vehicles/caseIH/farmall120C/farmall120C.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/challenger/mt655/mt655.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/deutzFahr/agroStar831/agroStar831.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/faresin/pf226/pf226.xml` | drivableMixerWagon | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/fendt/cargoT740/cargoT740.xml` | teleHandler | parentFile child of sennebogen/g340 (rotating-cab exclusion, single seat) |
| `data/vehicles/fendt/vario200/vario200.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/fiat/series90/series90.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/grimme/rh2460/rh2460.xml` | receivingHopper | receiving hopper; no <characterNode> driver rig |
| `data/vehicles/grimme/sl8022/sl8022.xml` | conveyorBelt | conveyor; no <characterNode> driver rig |
| `data/vehicles/grimme/tc816/tc816.xml` | conveyorBelt | conveyor; no <characterNode> driver rig |
| `data/vehicles/iseki/seriesTJW/seriesTJW.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/jcb/wheelLoader435S/wheelLoader435S.xml` | tractor | wheel-loader cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/johnDeere/fellerBuncher843L/fellerBuncher843L.xml` | selfPropelledFellerBuncher | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/johnDeere/series3650/series3650.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/kaercher/hds9184M/hds9184M.xml` | highPressureWasher | handheld pressure washer; skeleton animation rig, no cab/passenger seat |
| `data/vehicles/kuhn/spwIntense/spwIntense.xml` | drivableMixerWagon | shipped cab geometry: driver seat only; no passenger seat (narrow console patch) |
| `data/vehicles/landini/seriesREX4/seriesREX4.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/lizard/s710/s710.xml` | pickupConveyorBelt | pickup conveyor; no <characterNode> driver rig |
| `data/vehicles/masseyFerguson/mf8570/mf8570.xml` | combineDrivable | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/masseyFerguson/series5700S/series5700S.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/mcCormick/x8VTDrive/x8VTDrive.xml` | tractor | shipped cab geometry: driver seat only; raised shelf on left, no passenger seat |
| `data/vehicles/meridian/conveyAll1690/conveyAll1690.xml` | conveyorBelt | conveyor; no <characterNode> driver rig |
| `data/vehicles/meridian/tl1239/tl1239.xml` | conveyorBelt | conveyor; no <characterNode> driver rig |
| `data/vehicles/newHolland/tk4/tk4.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/pfanzelt/rwgP13/rwgP13.xml` | forwarderTrailer | forwarder trailer; geometry has crane/trailer only, no passenger cab |
| `data/vehicles/rigitrac/skh60/skh60.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/ropa/maus5/nawaRoMaus.xml` | loaderVehicle | shares maus5.i3d with excluded ropa/maus5; same cab geometry, no modeled passenger seat (player_skin driver rig) |
| `data/vehicles/schaeffer/loader23E/loader23E.xml` | tractor | wheel-loader cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/schaeffer/loader9660T/loader9660T.xml` | tractor | wheel-loader cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/sennebogen/series835G/series835G.xml` | forestryExcavatorGrapple | material-handler cab: driver seat only, no passenger seat; rotating upper works |
| `data/vehicles/train/locomotiveAS/locomotiveAS.xml` | locomotive | locomotive; no <characterNode> (playerFrontSkin rig), out of v1 scope |
| `data/vehicles/train/locomotiveEU/locomotiveEU.xml` | locomotive | locomotive; playerFrontSkin rig, out of v1 scope |
| `data/vehicles/train/locomotiveUS/forestryLocomotive.xml` | locomotive | locomotive; no <characterNode> (playerFrontSkin rig), out of v1 scope |
| `data/vehicles/volvo/l120H/l120H.xml` | tractor | wheel-loader cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/volvo/l120H/l120HElectric.xml` | tractor | parentFile child of volvo/l120h (single-seat wheel-loader cab) |
| `data/vehicles/volvo/l180H/l180H.xml` | tractorReverseDriving | wheel-loader cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/volvo/l200H/l200H.xml` | forwarder | forwarder cab: driver seat only; no passenger cushion/backrest pair |
| `data/vehicles/zetor/crystal16045/crystal16045.xml` | tractor | shipped cab geometry: driver seat only; no passenger cushion/backrest pair |

## Existing Phase 2 / Stage A entries (71: 39 active + 32 excluded)

These entries keep their Phase 2 / Stage A values; each active entry now
carries its measured-coordinate cluster id. `docs/seat-audit-phase2.md` is
the per-vehicle audit record for the 49-entry Phase 2 batch and tuned poses.

| Vehicle | Action | Detail | Cluster | Tuning status |
|---|---|---|---|---|
| `data/vehicles/valtra/tSeries/tSeries.xml` | active | anchor mode (`anchorMapping=passengerSeat`, `attach=deployedParent`) | `c59` | tuned (Valtra T-Series, Stage A) |
| `data/vehicles/valtra/sSeries/sSeries.xml` | active | anchor mode (`anchorMapping=passengerSeat`, `attach=deployedParent`) | `c58` | tuned (Valtra S-Series, Stage A) |
| `data/vehicles/fendt/vario900/vario900.xml` | active | anchor mode (`anchorMapping=seatCoDriver`, `attach=componentRoot`) | `c26` | tuned (Fendt 900 Vario 2026-12-23) |
| `data/vehicles/fendt/vario300/vario300.xml` | active | mirrorDriver, seatOffset `0.57 -0.03 0.22` | `c23` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/fendt/vario500/vario500.xml` | active | mirrorDriver, seatOffset `0.55 0.04 0.18` | `c24` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/fendt/vario700/vario700.xml` | active | mirrorDriver, seatOffset `0.53 0.02 0.21` | `c25` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/fendt/vario1000/vario1000.xml` | active | mirrorDriver, seatOffset `0.61 -0.01 0.20` | `c22` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/johnDeere/series6M/series6M.xml` | active | mirrorDriver, seatOffset `0.54 -0.02 0.27` | `c30` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/johnDeere/series6R/series6RLarge.xml` | active | mirrorDriver, seatOffset `0.55 -0.02 0.26` | `c32` | tuned (batch 2, 2026-12-25; cold-load retune applied) |
| `data/vehicles/johnDeere/series6R/series6RExtraLarge.xml` | active | mirrorDriver, seatOffset `0.55 0.01 0.24` | `c31` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/johnDeere/series7R/series7R.xml` | active | mirrorDriver, seatOffset `0.55 -0.02 0.14` | `c33` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/johnDeere/series8R/series8R.xml` | active | mirrorDriver, seatOffset `0.55 0.00 0.13` | `c63` | tuned (batch 1, 2026-12-24; split from c33) |
| `data/vehicles/johnDeere/series8RT/series8RT.xml` | active | mirrorDriver, seatOffset `0.55 0.01 0.14` | `c64` | tuned (batch 1, 2026-12-24; split from c33) |
| `data/vehicles/johnDeere/series8RX/series8RX.xml` | active | mirrorDriver, seatOffset `0.55 -0.02 0.14` | `c34` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/johnDeere/series9R/series9R.xml` | active | mirrorDriver, seatOffset `0.56 -0.03 0.24` | `c36` | tuned (batch 1, 2026-12-24; identical tuning to 9RX) |
| `data/vehicles/johnDeere/series9RX830/series9RX830.xml` | active | mirrorDriver, seatOffset `0.57 0.02 0.15` | `c37` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/caseIH/puma/puma.xml` | active | mirrorDriver, seatOffset `0.61 0.05 0.04` | `c07` | tuned (T7/Puma 2026-12-23; Absolut parentFile copy) |
| `data/vehicles/newHolland/t7/t7.xml` | active | mirrorDriver, seatOffset `0.61 0.05 0.04` | `c07` | tuned (T7/Puma 2026-12-23; Absolut parentFile copy) |
| `data/vehicles/caseIH/magnumT4B/magnumT4B.xml` | active | mirrorDriver, seatOffset `0.56 -0.02 0.10` | `c05` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/caseIH/quadtrac715/quadtrac715.xml` | active | mirrorDriver, seatOffset `0.55 -0.07 -0.09` | `c08` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/caseIH/vestrum130/vestrum130.xml` | active | mirrorDriver, seatOffset `0.54 0.02 0.16` | `c09` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/newHolland/t8/t8.xml` | active | mirrorDriver, seatOffset `0.56 -0.02 0.10` | `c50` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/deutzFahr/series6C/series6C.xml` | active | mirrorDriver, seatOffset `0.49 -0.03 0.30` | `c16` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/deutzFahr/series7/series7.xml` | active | mirrorDriver, seatOffset `0.54 0.00 0.37` | `c17` | tuned (Deutz-Fahr series8 values applied to shared-geometry series7) |
| `data/vehicles/deutzFahr/series8/series8.xml` | active | mirrorDriver, seatOffset `0.54 0.00 0.37` | `c18` | tuned (Deutz-Fahr series8 2026-12-23) |
| `data/vehicles/claas/arion400/arion400.xml` | active | mirrorDriver, seatOffset `0.53 -0.03 0.27` | `c10` | tuned (batch 2, 2026-12-25) |
| `data/vehicles/claas/arion550/arion550.xml` | active | mirrorDriver, seatOffset `0.54 -0.01 0.13` | `c11` | tuned (batch 1, 2026-12-24; driver-camera visibility verified 2026-12-26, user-confirmed; reverse not tested) |
| `data/vehicles/claas/xerion12/xerion12.xml` | active | mirrorDriver, seatOffset `0.56 -0.05 -0.15` | `c15` | tuned (batch 3, 2026-12-25) |
| `data/vehicles/kubota/seriesM8/seriesM8.xml` | active | mirrorDriver, seatOffset `0.59 -0.11 0.31` | `c42` | tuned (batch 1, 2026-12-24) |
| `data/vehicles/johnDeere/seriesX9/seriesX9.xml` | active | mirrorDriver, seatOffset `0.58 -0.02 -0.02` | `c39` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/johnDeere/seriesS7/seriesS7.xml` | active | mirrorDriver, seatOffset `0.58 -0.03 -0.05` | `c38` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/johnDeere/series9000/series9000.xml` | active | mirrorDriver, seatOffset `0.56 -0.02 -0.03` | `c35` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/newHolland/cr11/cr11.xml` | active | mirrorDriver, seatOffset `0.58 -0.08 -0.07` | `c48` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/newHolland/fr780/fr780.xml` | active | mirrorDriver, seatOffset `0.58 -0.04 -0.03` | `c49` | tuned (batch 5, 2026-12-25; batch-4 carryover) |
| `data/vehicles/newHolland/chSeries/chSeries.xml` | active | mirrorDriver, seatOffset `0.59 0.03 -0.11` | `c47` | tuned (batch 5, 2026-12-25) |
| `data/vehicles/caseIH/axialFlow150/axialFlow150.xml` | active | mirrorDriver, seatOffset `0.57 -0.05 -0.15` | `c04` | tuned (batch 4, 2026-12-25) |
| `data/vehicles/claas/lexion8900/lexion8900.xml` | active | mirrorDriver, seatOffset `0.60 -0.05 -0.11` | `c14` | tuned (Lexion 8900 2026-12-23; Lexion 6900 parentFile copy) |
| `data/vehicles/krone/bigM450/bigM450.xml` | active | mirrorDriver, seatOffset `0.49 -0.15 -0.21` | `c40` | tuned (batch 7, 2026-12-26) |
| `data/vehicles/ropa/tiger6S/tiger6S.xml` | active | mirrorDriver, seatOffset `0.50 -0.03 -0.48` | `c57` | tuned (batch 5, 2026-12-25) |
| `data/vehicles/antonioCarraro/mach4R/mach4R.xml` | excluded | Excluded: cramped / reverse-articulated tiny cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/antonioCarraro/tony10900TTR/tony10900TTR.xml` | excluded | Excluded: cramped / reverse-articulated tiny cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/manitou/m504/m504.xml` | excluded | Excluded: rotating cab, deferred until rotation behavior understood (prior Phase 2 exclusion). | — | — |
| `data/vehicles/merlo/ew25/ew25.xml` | excluded | Excluded: rotating cab, deferred until rotation behavior understood (prior Phase 2 exclusion). | — | — |
| `data/vehicles/sennebogen/g340/g340.xml` | excluded | Excluded: rotating cab, deferred until rotation behavior understood (prior Phase 2 exclusion). | — | — |
| `data/vehicles/piaggio/ape50/ape50.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/jungheinrich/efgS50S/efgS50S.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/kubota/svl972/svl972.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/vermeer/zr5/zr5.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/jenz/cobraHybrid/cobraHybrid.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/impex/hannibalT50/hannibalT50.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/ropa/maus5/maus5.xml` | excluded | Excluded: no real second seat (prior Phase 2 exclusion). | — | — |
| `data/vehicles/ero/grapeliner7000/grapeliner7000.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/gregoire/gl86/gl86.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/newHolland/braud9070L/braud9070L.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/newHolland/braud9090X/braud9090X.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/iseki/hj6130/hj6130.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/iseki/prj8d/prj8d.xml` | excluded | Excluded: narrow vineyard/rice cab (prior Phase 2 exclusion). | — | — |
| `data/vehicles/volvo/ec250DL/ec250DL.xml` | excluded | Excluded: excavator (prior Phase 2 exclusion). | — | — |
| `data/vehicles/volvo/ec380DL/ec380DL.xml` | excluded | Excluded: excavator (prior Phase 2 exclusion). | — | — |
| `data/vehicles/manitou/mlt841/mlt841.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/jcb/series547/series547.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/merlo/multifarmer449/multifarmer449.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/newHolland/l318/l318.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/kramer/kt557/kt557.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/ponsse/bison/bison.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/johnDeere/series848L/series848L.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/rottne/f20D/f20D.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/johnDeere/harvester1270G/harvester1270G.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/komatsu/harvester951/harvester951.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/kubota/r640/r640.xml` | excluded | Excluded: no modeled passenger seat in shipped cab geometry (Phase 2 audit). | — | — |
| `data/vehicles/caseIH/patriot50/patriot50.xml` | excluded | Excluded: folded left jump seat is static merged interior_vis geometry, no node/animation to unfold (Phase 2 audit; asset split deferred). | — | — |

## Cluster table (64 clusters / 72 active entries)

Cluster key: driver-character-anchor position + seat position in the
component-root frame (metres, 6-vector Euclidean distance), grouped within
±0.02 m; multi-member clusters were reviewed for matching seat/cab geometry
class. Coordinates below are the representative member; `max Δ` is the
maximum representative-to-member 6-vector distance in the cluster.

| Cluster | Representative | Members | Driver anchor (x,y,z) | Seat position (x,y,z) | max Δ (m) | Geometry class | Tuning |
|---|---|---|---|---|---:|---|---|
| `c01` | `agrifac/condorEndurance2/condorEndurance2.xml` | `agrifac/condorEndurance2/condorEndurance2.xml` | (-0.040, +2.717, +4.220) | (+0.490, +2.717, +4.000) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c02` | `agrio/dinoII/dinoII.xml` | `agrio/dinoII/dinoII.xml` | (+0.000, +2.294, +2.678) | (+0.490, +2.164, +2.508) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c03` | `caseIH/a8800MR/a8800MR.xml` | `caseIH/a8800MR/a8800MR.xml` | (+0.000, +2.468, +1.413) | (+0.480, +2.538, +1.283) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c04` | `caseIH/axialFlow150/axialFlow150.xml` | `caseIH/axialFlow150/axialFlow150.xml` | (-0.000, +2.716, +2.598) | (+0.570, +2.666, +2.448) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c05` | `caseIH/magnumT4B/magnumT4B.xml` | `caseIH/magnumT4B/magnumT4B.xml` | (+0.000, +2.374, -1.171) | (+0.560, +2.354, -1.071) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c06` | `caseIH/moduleExpress635/moduleExpress635.xml` | `caseIH/moduleExpress635/moduleExpress635.xml` | (-0.072, +2.735, +2.556) | (+0.458, +2.695, +2.396) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c07` | `caseIH/puma/puma.xml` | `caseIH/puma/puma.xml`, `newHolland/t7/t7.xml`, `steyr/absolut/absolut.xml` | (-0.001, +2.193, -0.988) | (+0.609, +2.243, -0.948) | 0.000 | shared rig (`puma.i3d.shapes`) | tuned (T7/Puma 2026-12-23; Absolut parentFile copy) |
| `c08` | `caseIH/quadtrac715/quadtrac715.xml` | `caseIH/quadtrac715/quadtrac715.xml` | (+0.000, +2.643, +0.309) | (+0.550, +2.573, +0.219) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c09` | `caseIH/vestrum130/vestrum130.xml` | `caseIH/vestrum130/vestrum130.xml` | (-0.000, +1.693, -0.752) | (+0.540, +1.713, -0.592) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c10` | `claas/arion400/arion400.xml` | `claas/arion400/arion400.xml` | (-0.012, +1.660, -0.822) | (+0.518, +1.630, -0.552) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c11` | `claas/arion550/arion550.xml` | `claas/arion550/arion550.xml` | (+0.000, +2.075, -0.945) | (+0.540, +2.065, -0.815) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24; driver-camera visibility verified 2026-12-26, user-confirmed; reverse not tested) |
| `c12` | `claas/evion450/evion450.xml` | `claas/evion450/evion450.xml` | (-0.049, +2.776, +2.426) | (+0.551, +2.766, +2.346) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c13` | `claas/jaguar990TT/jaguar990TT.xml` | `claas/jaguar990TT/jaguar990TT.xml` | (-0.040, +2.734, +2.207) | (+0.490, +2.674, +2.007) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c14` | `claas/lexion8900/lexion8900.xml` | `claas/lexion8900/lexion8900.xml`, `claas/lexion6900/lexion6900.xml` | (-0.049, +2.827, +2.275) | (+0.551, +2.777, +2.165) | 0.000 | shared rig (`lexion8900.i3d.shapes`) | tuned (Lexion 8900 2026-12-23; Lexion 6900 parentFile copy) |
| `c15` | `claas/xerion12/xerion12.xml` | `claas/xerion12/xerion12.xml` | (-0.025, +2.717, -0.608) | (+0.535, +2.667, -0.758) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c16` | `deutzFahr/series6C/series6C.xml` | `deutzFahr/series6C/series6C.xml`, `same/virtus135RVShift/virtus135RVShift.xml` | (-0.009, +1.740, -0.696) | (+0.481, +1.710, -0.396) | 0.000 | shared rig (`series6C.i3d.shapes`) | tuned (batch 2, 2026-12-25; identical tuning on series6C/Virtus) |
| `c17` | `deutzFahr/series7/series7.xml` | `deutzFahr/series7/series7.xml` | (-0.000, +2.237, -1.022) | (+0.540, +2.237, -0.652) | 0.000 | unique measured cab/seat geometry class | tuned (Deutz-Fahr series8 values applied to shared-geometry series7) |
| `c18` | `deutzFahr/series8/series8.xml` | `deutzFahr/series8/series8.xml` | (-0.000, +2.204, -1.056) | (+0.540, +2.204, -0.686) | 0.000 | unique measured cab/seat geometry class | tuned (Deutz-Fahr series8 2026-12-23) |
| `c19` | `dewulf/zkivSe/zkivSe.xml` | `dewulf/zkivSe/zkivSe.xml` | (-0.050, +2.783, +3.112) | (+0.550, +2.703, +3.082) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c20` | `fendt/katana/katana.xml` | `fendt/katana/katana.xml` | (+0.000, +2.748, +2.158) | (+0.440, +2.688, +2.048) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c21` | `fendt/mt1100/mt1100.xml` | `fendt/mt1100/mt1100.xml` | (+0.000, +2.290, -0.789) | (+0.560, +2.220, -0.789) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c22` | `fendt/vario1000/vario1000.xml` | `fendt/vario1000/vario1000.xml` | (+0.005, +2.403, -0.749) | (+0.615, +2.393, -0.549) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c23` | `fendt/vario300/vario300.xml` | `fendt/vario300/vario300.xml` | (-0.030, +1.771, -0.667) | (+0.540, +1.741, -0.447) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c24` | `fendt/vario500/vario500.xml` | `fendt/vario500/vario500.xml` | (+0.020, +1.876, -1.005) | (+0.570, +1.916, -0.825) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c25` | `fendt/vario700/vario700.xml` | `fendt/vario700/vario700.xml` | (+0.032, +2.170, -0.803) | (+0.562, +2.190, -0.593) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c26` | `fendt/vario900/vario900.xml` | `fendt/vario900/vario900.xml` | (+0.017, +2.312, -1.080) | (+0.616, +2.323, -0.959) | 0.000 | unique measured cab/seat geometry class | tuned (Fendt 900 Vario 2026-12-23) |
| `c27` | `grimme/ventor4150/ventor4150.xml` | `grimme/ventor4150/ventor4150.xml` | (-0.042, +2.872, +3.474) | (+0.478, +2.922, +3.324) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c28` | `holmer/terraDosT540/terraDosT540.xml` | `holmer/terraDosT540/terraDosT540.xml` | (+0.000, +2.806, +5.424) | (+0.580, +2.756, +5.364) | 0.000 | unique measured cab/seat geometry class | tuned (batch 5, 2026-12-25) |
| `c29` | `johnDeere/cp690/cp690.xml` | `johnDeere/cp690/cp690.xml` | (-0.137, +2.809, +1.559) | (+0.343, +2.919, +1.659) | 0.000 | unique measured cab/seat geometry class | tuned (batch 6, 2026-12-26) |
| `c30` | `johnDeere/series6M/series6M.xml` | `johnDeere/series6M/series6M.xml` | (+0.025, +1.836, -0.864) | (+0.565, +1.816, -0.594) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c31` | `johnDeere/series6R/series6RExtraLarge.xml` | `johnDeere/series6R/series6RExtraLarge.xml` | (-0.001, +2.204, -0.856) | (+0.549, +2.214, -0.616) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c32` | `johnDeere/series6R/series6RLarge.xml` | `johnDeere/series6R/series6RLarge.xml` | (-0.001, +2.045, -0.885) | (+0.549, +2.025, -0.625) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25; cold-load retune applied) |
| `c33` | `johnDeere/series7R/series7R.xml` | `johnDeere/series7R/series7R.xml` | (+0.000, +2.239, -1.450) | (+0.550, +2.219, -1.310) | 0.000 | facsimile cab class (split from original c33 after batch-1 tuning) | tuned (batch 1, 2026-12-24) |
| `c34` | `johnDeere/series8RX/series8RX.xml` | `johnDeere/series8RX/series8RX.xml` | (+0.000, +2.302, -1.451) | (+0.550, +2.282, -1.311) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c35` | `johnDeere/series9000/series9000.xml` | `johnDeere/series9000/series9000.xml` | (+0.045, +2.795, +2.476) | (+0.605, +2.775, +2.446) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c36` | `johnDeere/series9R/series9R.xml` | `johnDeere/series9R/series9R.xml`, `johnDeere/series9RX/series9RX.xml` | (+0.000, +2.659, +0.171) | (+0.560, +2.629, +0.411) | 0.000 | shared rig (`series9R.i3d.shapes`) | tuned (batch 1, 2026-12-24; identical tuning on 9R/9RX) |
| `c37` | `johnDeere/series9RX830/series9RX830.xml` | `johnDeere/series9RX830/series9RX830.xml` | (+0.000, +2.662, -0.105) | (+0.570, +2.682, +0.045) | 0.000 | unique measured cab/seat geometry class | tuned (batch 2, 2026-12-25) |
| `c38` | `johnDeere/seriesS7/seriesS7.xml` | `johnDeere/seriesS7/seriesS7.xml` | (-0.000, +2.757, +2.424) | (+0.580, +2.727, +2.374) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c39` | `johnDeere/seriesX9/seriesX9.xml` | `johnDeere/seriesX9/seriesX9.xml` | (+0.000, +2.878, +2.608) | (+0.580, +2.858, +2.588) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c40` | `krone/bigM450/bigM450.xml` | `krone/bigM450/bigM450.xml` | (+0.000, +2.987, +0.926) | (+0.490, +2.837, +0.716) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c41` | `krone/bigX1180/bigX1180.xml` | `krone/bigX1180/bigX1180.xml` | (+0.000, +3.190, +1.674) | (+0.530, +3.140, +1.464) | 0.000 | unique measured cab/seat geometry class | tuned (batch 4, 2026-12-25) |
| `c42` | `kubota/seriesM8/seriesM8.xml` | `kubota/seriesM8/seriesM8.xml` | (+0.000, +2.194, -1.102) | (+0.590, +2.084, -0.792) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c43` | `lindner/lintrac130/lintrac130.xml` | `lindner/lintrac130/lintrac130.xml` | (+0.000, +1.499, -0.743) | (+0.530, +1.489, -0.463) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c44` | `masseyFerguson/beta7360AL4/beta7360AL4.xml` | `masseyFerguson/beta7360AL4/beta7360AL4.xml`, `fendt/series5275csl/series5275csl.xml` | (+0.000, +2.889, +2.740) | (+0.500, +2.739, +2.530) | 0.000 | shared rig (`beta7360AL4.i3d.shapes`) | tuned (batch 5, 2026-12-25; Fendt 5275 C SL copy) |
| `c45` | `masseyFerguson/series7S/series7S.xml` | `masseyFerguson/series7S/series7S.xml` | (+0.000, +2.093, -0.943) | (+0.580, +2.103, -0.873) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24; driver-camera visibility fixed via `characterMinDistance="0.1"` 2026-12-26, user-confirmed; reverse not tested) |
| `c46` | `masseyFerguson/series9S/series9S.xml` | `masseyFerguson/series9S/series9S.xml` | (-0.000, +1.999, -0.964) | (+0.550, +2.049, -0.784) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c47` | `newHolland/chSeries/chSeries.xml` | `newHolland/chSeries/chSeries.xml` | (+0.000, +2.814, +2.285) | (+0.590, +2.844, +2.175) | 0.000 | unique measured cab/seat geometry class | tuned (batch 5, 2026-12-25) |
| `c48` | `newHolland/cr11/cr11.xml` | `newHolland/cr11/cr11.xml`, `caseIH/af11/af11.xml`, `newHolland/cr11/cr11GoldEdition.xml` | (+0.000, +2.767, +2.966) | (+0.580, +2.687, +2.896) | 0.000 | shared rig (`cr11.i3d.shapes`) | tuned (batch 4, 2026-12-25; config copy only, copies not in cold-load save) |
| `c49` | `newHolland/fr780/fr780.xml` | `newHolland/fr780/fr780.xml` | (+0.000, +2.705, +1.744) | (+0.580, +2.665, +1.714) | 0.000 | unique measured cab/seat geometry class | tuned (batch 5, 2026-12-25; batch-4 carryover) |
| `c50` | `newHolland/t8/t8.xml` | `newHolland/t8/t8.xml` | (+0.000, +2.363, -0.938) | (+0.560, +2.343, -0.838) | 0.000 | unique measured cab/seat geometry class | tuned (batch 1, 2026-12-24) |
| `c51` | `oxbo/at5105/at5105.xml` | `oxbo/at5105/at5105.xml` | (+0.000, +2.337, +3.005) | (+0.490, +2.267, +2.955) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c52` | `oxbo/bp2140e/bp2140e.xml` | `oxbo/bp2140e/bp2140e.xml` | (-0.033, +2.831, +3.226) | (+0.507, +2.761, +3.106) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c53` | `oxbo/epd540E/epd540E.xml` | `oxbo/epd540E/epd540E.xml` | (-0.040, +2.784, +3.207) | (+0.510, +2.784, +2.977) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c54` | `oxbo/mkb4TR/mkb4TR.xml` | `oxbo/mkb4TR/mkb4TR.xml` | (-0.040, +2.765, +2.476) | (+0.520, +2.765, +2.166) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c55` | `pfanzelt/felix/felix.xml` | `pfanzelt/felix/felix.xml` | (+0.001, +2.259, +1.816) | (+0.591, +2.259, +1.596) | 0.000 | unique measured cab/seat geometry class | tuned (batch 7, 2026-12-26) |
| `c56` | `pfanzelt/pmTraclll/pmTraclll.xml` | `pfanzelt/pmTraclll/pmTraclll.xml` | (+0.000, +1.986, -0.529) | (+0.570, +1.996, -0.679) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c57` | `ropa/tiger6S/tiger6S.xml` | `ropa/tiger6S/tiger6S.xml` | (+0.000, +2.825, +5.638) | (+0.500, +2.795, +5.158) | 0.000 | unique measured cab/seat geometry class | tuned (batch 5, 2026-12-25) |
| `c58` | `valtra/sSeries/sSeries.xml` | `valtra/sSeries/sSeries.xml` | (+0.006, +2.271, -0.936) | (+0.567, +2.321, -0.765) | 0.000 | unique measured cab/seat geometry class | tuned (Valtra S-Series, Stage A) |
| `c59` | `valtra/tSeries/tSeries.xml` | `valtra/tSeries/tSeries.xml` | (-0.001, +1.789, -1.040) | (+0.562, +1.837, -0.922) | 0.000 | unique measured cab/seat geometry class | tuned (Valtra T-Series, Stage A) |
| `c60` | `zetor/crystal/crystal.xml` | `zetor/crystal/crystal.xml` | (+0.000, +1.591, -0.733) | (+0.490, +1.561, -0.363) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25; in-game name CRYSTAL HD) |
| `c61` | `zetor/forterraHSX140/forterraHSX140.xml` | `zetor/forterraHSX140/forterraHSX140.xml` | (-0.000, +1.396, -1.013) | (+0.480, +1.426, -0.563) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c62` | `zetor/proximaHS120/proximaHS120.xml` | `zetor/proximaHS120/proximaHS120.xml` | (-0.020, +1.499, -1.002) | (+0.500, +1.539, -0.692) | 0.000 | unique measured cab/seat geometry class | tuned (batch 3, 2026-12-25) |
| `c63` | `johnDeere/series8R/series8R.xml` | `johnDeere/series8R/series8R.xml` | (+0.000, +2.235, -1.446) | (+0.550, +2.235, -1.316) | 0.000 | facsimile cab class (split from original c33 after batch-1 tuning) | tuned (batch 1, 2026-12-24) |
| `c64` | `johnDeere/series8RT/series8RT.xml` | `johnDeere/series8RT/series8RT.xml` | (+0.000, +2.233, -1.461) | (+0.550, +2.243, -1.321) | 0.000 | facsimile cab class (split from original c33 after batch-1 tuning) | tuned (batch 1, 2026-12-24) |

Tuning-status notes:
- Tuned clusters carried forward: `c07` (Puma/T7/Absolut), `c14` (Lexion
  8900/6900), `c17` (Deutz-Fahr series7), `c18` (Deutz-Fahr series8), `c26`
  (Fendt 900 Vario anchor), `c58` (Valtra S anchor), `c59` (Valtra T anchor).
- Work Item D batch 1 (2026-12-24): `c05`, `c11`, `c22`, `c25`, `c31`, `c33`,
  `c36`, `c42`, `c45`, `c50`, `c63`, `c64` tuned from in-game `TUNE DONE`
  transcriptions. `c33` (JD 7R/8R/8RT) was split after in-game tuning showed
  distinct per-model `rootOffset`/foot offsets (`c33` 7R, `c63` 8R, `c64`
  8RT). Cold-load validation passed (`validate_config.py`: 64 clusters, 72
  active, 151 entries) and `upTestRun` reported 13 vehicles, 0 failed; Ctrl+F7
  spot-checks were done for the tuned batch. `c32` (`series6RLarge`) was not
  tuned in this session and remains pending for the next batch.
- Work Item D batch 2 (2026-12-25): `c08` (Quadtrac 715), `c10` (Arion 400),
  `c16` (Deutz 6C + Same Virtus copy), `c21` (MT1100), `c23` (Vario 300),
  `c24` (Vario 500), `c30` (6M), `c32` (6R Large carryover), `c34` (8RX) and
  `c37` (9RX830) tuned from in-game `TUNE DONE` transcriptions. The `c16`
  tuning attributes were copied to the shared-rig `same/virtus135RVShift`
  member (kept its measured `seatOffset="0.49 -0.03 0.30"`). Cold-load
  validation: `validate_config.py` 64 clusters, 72 active, 151 entries;
  `upTestRun` 10 vehicles, 0 failed; Ctrl+F7 spot-checks passed after a live
  `c32` retune (`rootOffset="-0.05 0 0"`, repackaged). The Same Virtus copy
  target was not present in the save, so it was not part of the 10-vehicle
  cold-load run.
- Work Item D batch 3 (2026-12-25): `c09` (Vestrum), `c15` (XERION 12),
  `c43` (Lintrac 130), `c46` (MF 9S), `c56` (Pm Trac III), `c60` (Zetor
  CRYSTAL HD), `c61` (Forterra HSX), `c62` (Proxima HS) tuned from in-game
  `TUNE DONE` transcriptions (all single-member clusters, no copy targets).
  The `c60` representative is **CRYSTAL HD** (`zetor/crystal/crystal.xml`,
  motor config `CRYSTAL HD 170`), distinct from the excluded **Crystal
  16045** (`zetor/crystal16045/crystal16045.xml`), which has no passenger
  seat. Cold-load validation: `validate_config.py` 64 clusters, 72 active,
  151 entries; `upTestRun` 8 vehicles, 0 failed; Ctrl+F7 spot-checks passed
  for the 8 tuned vehicles.
- Work Item D batch 4 (2026-12-25): `c04` (Axial-Flow 7160), `c12` (EVION
  450), `c13` (JAGUAR 990 TERRA TRAC), `c20` (Fendt Katana), `c35` (JD 9000
  Series), `c38` (JD S7), `c39` (JD X9 1100), `c41` (Krone BiG X 1180,
  `rootOffset="0 -0.57 0"` intentional), `c48` (NH CR11) tuned from in-game
  `TUNE DONE` transcriptions; CR11 tuning copied to Case IH AF11 and CR11
  Gold Edition configs (kept measured `seatOffset`). `c49` FR 780 was not
  tuned in that session. Cold-load validation: `validate_config.py` 64
  clusters, 72 active, 151 entries; `upTestRun` 10 vehicles, 0 failed.
- Work Item D batch 5 (2026-12-25): `c49` (FR 780 carryover), `c28` (HOLMER
  Terra Dos 5‑40), `c44` (MF Beta 7360 AL4; tuning copied to Fendt 5275 C SL
  config member keeping its measured `seatOffset`), `c47` (NH CH7.70), `c57`
  (Ropa Tiger 6S) tuned from in-game `TUNE DONE` transcriptions. Cold-load
  validation: `validate_config.py` 64 clusters, 72 active, 151 entries;
  `upTestRun` 5 vehicles, 0 failed; `upDebugPreview` spot-check log entry for
  fr780; Fendt 5275 C SL copy target not in the save.
- Work Item D batch 6 (2026-12-26): `c01` (AGRIFAC Condor Endurance II),
  `c02` (AGRIO DINO II), `c03` (Case IH Austoft 8800 Multi-Row), `c06`
  (Case IH Module Express 635), `c19` (Dewulf ZKIVSE), `c27` (Grimme Ventor
  4150), `c29` (John Deere CP690) tuned from in-game `TUNE DONE`
  transcriptions (all single-member clusters, no copy targets). Cold-load
  validation: `validate_config.py` 64 clusters, 72 active, 151 entries;
  `upTestRun` 7 vehicles, 0 failed; `upDebugPreview` spot-checks for all 7.
- Work Item D batch 7 (2026-12-26): `c51` (OXBO AT5105; `rootOffset="0 0
  -0.06"`, arms y=0.18), `c52` (OXBO BP2140e; `rootOffset="0 0 0"`, arms y=0.2,
  feet y=-0.45), `c53` (OXBO EPD540e; `rootOffset="0 0 0"`, arms y=0.19), `c54`
  (OXBO MKB-4TR; `rootOffset="0 0 0.12"`, arms y=0.18), `c40` (KRONE BiG M 450;
  `rootOffset="0 0.14 0"`, arms y=0.19, feet y=-0.46), `c55` (PFANZELT Felix;
  `rootOffset="-0.1 0 0"`, arms y=0.18) tuned from in-game `TUNE DONE`
  transcriptions (all single-member clusters, no copy targets; default
  `characterRotation`/camera attrs omitted). Cold-load validation:
  `validate_config.py` 64 clusters, 72 active, 151 entries (64 tuned, 0
  pending); `upTestRun` 6 vehicles, 0 failed; `upDebugPreview` spot-checks for
  all 6.
- Work Item E final pilot (2026-12-26, 0.4.7.1): `tools/inject_fleet.py`
  pilot-injected MF 7S (`c45`) and CLAAS ARION 570-530 (`c11`) into save
  slot 3 (full save backup retained; 64 active vehicles remain uninjected).
  Guarded `upTestRun` autorun added to `SelfTest.lua` (marker-gated
  `modSettings/UniversalPassengers/autorun_upTestRun`, off by default; not
  yet exercised). User-confirmed driver indoor camera shows the passenger on
  Arion 570-530 and, after the `c45` `characterMinDistance="0.1"` override,
  on MF 7S (pose/rootOffset unchanged). Cold-load validation:
  `validate_config.py` 64 clusters, 72 active, 151 entries; `upTestRun` 8
  vehicles, 0 failed; no Lua errors. Final full-fleet `upTestRun` on the
  populated save remains outstanding.
- 64 of 64 clusters are tuned; 0 clusters remain pending Work Item D
  representative in-game tuning.

## Deferred / carried items
- `caseIH/patriot50` folded left jump seat remains excluded: static merged
  `interior_vis` geometry with no node/animation to unfold.
- `fendt/vario900` `reverseDriving` seat-fold watch item remains; static
  anchor rig is on `componentRoot` (`seatCoDriver` anchor) per Phase 2.
- Rotating cabs (`manitou/m504`, `merlo/ew25`, `sennebogen/g340`,
  `fendt/cargot740`) remain excluded pending rotation behavior work.
- Driver-camera visibility defects noted during batch-1 tuning on
  `masseyFerguson/series7S` and `claas/arion550` (driver could not see the
  passenger; reverse not tested): Arion 570-530 verified showing the
  passenger from the driver indoor camera (user-confirmed 2026-12-26); MF 7S
  fixed via per-seat `characterMinDistance="0.1"` (0.4.7.1, user-confirmed
  2026-12-26; pose unchanged). Reverse remains untested.
- In-game tuning batches (Work Item D) and per-batch verification (Work Item E)
  remain in progress: batch 1 is tuned and cold-load verified (`upTestRun`
  13 vehicles, 0 failed); batch 2 is tuned and cold-load verified (`upTestRun`
  10 vehicles, 0 failed, `c32` retuned live; Virtus copy target not in save);
  batch 3 is tuned and cold-load verified (`upTestRun` 8 vehicles, 0 failed;
  `c60` is Zetor CRYSTAL HD, distinct from excluded Crystal 16045); batch 4
  is tuned and cold-load verified (`upTestRun` 10 vehicles, 0 failed); batch
  5 is tuned and cold-load verified (`upTestRun` 5 vehicles, 0 failed); batch
  6 is tuned and cold-load verified (`upTestRun` 7 vehicles, 0 failed); batch
  7 is tuned and cold-load verified (`upTestRun` 6 vehicles, 0 failed).
  All 64 clusters are tuned. The final full-fleet `upTestRun` on a populated
  save remains outstanding; this record does not claim the full fleet is
  visually verified in game.
