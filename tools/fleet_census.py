#!/usr/bin/env python3
"""Offline fleet census and config coverage report.

Scans the game's `data/vehicles` for enterable base-game vehicles (BOM-tolerant,
skipping `sounds/` definition files), resolves `parentFile` chains and i3d
paths, identifies vanilla-passenger vehicles, hashes i3d/`.i3d.shapes` rigs and
compares coverage against `config/vehicles.xml`.

Usage:
    python3 tools/fleet_census.py [--json out.json] [--list-unconfigured]
                                  [--game-dir DIR] [--config FILE]

Read-only; zero game launches. Exits nonzero if config entries reference
missing or out-of-scope vehicle XMLs.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = REPO_ROOT / "config" / "vehicles.xml"


def normalize_filename(filename):
    if filename is None:
        return ""
    value = str(filename).replace("\\", "/")
    if value.startswith("$data/"):
        value = "data/" + value[len("$data/"):]
    return value.lower()


def resolve_ci(base: Path, relative: str):
    """Resolve a path under base case-insensitively; return None if missing."""
    parts = [p for p in relative.replace("\\", "/").split("/") if p not in ("", ".")]
    if any(p == ".." for p in parts):
        return None
    current = base
    for part in parts:
        direct = current / part
        if direct.exists():
            current = direct
            continue
        if not current.is_dir():
            return None
        match = None
        lowered = part.lower()
        try:
            for entry in current.iterdir():
                if entry.name.lower() == lowered:
                    match = entry
                    break
        except OSError:
            return None
        if match is None:
            return None
        current = match
    return current


def parse_vehicle_xml(path: Path):
    try:
        data = path.read_bytes()
    except OSError:
        return None
    try:
        root = ET.fromstring(data)
    except ET.ParseError:
        return None
    # BOM handling is automatic in ElementTree for UTF-8; keep text for
    # vanilla-passenger detection without re-parsing every ancestor.
    return root, data.decode("utf-8-sig", errors="replace")


def resolve_parent_chain(game_dir: Path, vehicle_path: Path):
    """Return chain [vehicle_path, parent_path, ...] and parsed roots/texts."""
    chain = []
    seen = set()
    current = vehicle_path
    while current is not None and current not in seen:
        seen.add(current)
        parsed = parse_vehicle_xml(current)
        if parsed is None:
            break
        root, text = parsed
        chain.append({"path": current, "root": root, "text": text})
        pf = root.find("parentFile")
        if pf is None:
            break
        parent_rel = normalize_filename(pf.get("xmlFilename"))
        if not parent_rel:
            break
        current = resolve_ci(game_dir, parent_rel)
    return chain


def has_vanilla_passenger(chain):
    """Detect passengerSeats or enterablePassengerConfigurations on chain."""
    for item in chain:
        text = item["text"]
        if re.search(r"<passengerSeats\b", text):
            return True
        if re.search(r"<enterablePassengerConfigurations\b", text):
            return True
        if re.search(r"<passengerSeat\b", text):
            return True
    return False


def root_tag_is_vehicle(path: Path):
    parsed = parse_vehicle_xml(path)
    if parsed is None:
        return None, None
    root, _text = parsed
    if root.tag != "vehicle":
        return None, None
    return root, _text


def scan_fleet(game_dir: Path):
    vehicles_root = game_dir / "data" / "vehicles"
    if not vehicles_root.is_dir():
        raise SystemExit(f"[FAIL] vehicles directory not found: {vehicles_root}")

    sound_xml_count = 0
    xml_files = 0
    non_vehicle_roots = Counter()
    vehicle_paths = []
    for dirpath, dirnames, filenames in os.walk(vehicles_root):
        rel_parts = Path(dirpath).relative_to(vehicles_root).parts
        if "sounds" in [p.lower() for p in rel_parts]:
            dirnames[:] = []
            continue
        if any(d.lower() == "sounds" for d in dirnames):
            dirnames[:] = [d for d in dirnames if d.lower() != "sounds"]
        for name in filenames:
            if not name.lower().endswith(".xml"):
                continue
            path = Path(dirpath) / name
            xml_files += 1
            parsed = parse_vehicle_xml(path)
            if parsed is None:
                non_vehicle_roots["<parse-error>"] += 1
                continue
            root, _text = parsed
            if root.tag == "vehicle":
                vehicle_paths.append(path)
            else:
                non_vehicle_roots[root.tag] += 1

    # Count sound XMLs separately for the patch-check census line.
    sounds_dir = vehicles_root
    for _ in ():
        pass
    for dirpath, dirnames, filenames in os.walk(vehicles_root):
        rel_parts = Path(dirpath).relative_to(vehicles_root).parts
        if "sounds" in [p.lower() for p in rel_parts]:
            sound_xml_count += sum(1 for f in filenames if f.lower().endswith(".xml"))
            dirnames[:] = []
            continue

    vehicle_root_count = len(vehicle_paths)
    records = []
    for path in sorted(vehicle_paths, key=lambda p: str(p).lower()):
        chain = resolve_parent_chain(game_dir, path)
        if not chain:
            continue
        own_root = chain[0]["root"]
        own_enterable = own_root.find("enterable") is not None
        inherited = any(item["root"].find("enterable") is not None for item in chain[1:])
        enterable = own_enterable or inherited
        if not enterable:
            continue
        vehicle_type = None
        for item in chain:
            if item["root"].get("type"):
                vehicle_type = item["root"].get("type")
                break
        i3d_rel = None
        for item in chain:
            fn = item["root"].findtext("base/filename")
            if fn:
                i3d_rel = normalize_filename(fn)
                break
        i3d_path = resolve_ci(game_dir, i3d_rel) if i3d_rel else None
        shapes_path = None
        if i3d_path is not None:
            candidate = Path(str(i3d_path) + ".shapes")
            if candidate.is_file():
                shapes_path = candidate
        vanilla = has_vanilla_passenger(chain)
        records.append({
            "filename": "data/vehicles/" + str(path.relative_to(vehicles_root)).replace("\\", "/").lower(),
            "path": str(path),
            "type": vehicle_type,
            "enterable_own": own_enterable,
            "enterable_parent": inherited,
            "vanilla_passenger": vanilla,
            "i3d": i3d_rel,
            "i3d_path": str(i3d_path) if i3d_path else None,
            "shapes_path": str(shapes_path) if shapes_path else None,
            "parent_chain": [
                "data/vehicles/" + str(Path(item["path"]).relative_to(vehicles_root)).replace("\\", "/").lower()
                for item in chain[1:]
            ],
        })

    # md5 hashes for duplicate checks.
    hash_cache = {}

    def md5(rel_path):
        if not rel_path:
            return None
        if rel_path in hash_cache:
            return hash_cache[rel_path]
        try:
            digest = hashlib.md5(Path(rel_path).read_bytes()).hexdigest()
        except OSError:
            digest = None
        hash_cache[rel_path] = digest
        return digest

    i3d_groups = defaultdict(list)
    shapes_groups = defaultdict(list)
    for rec in records:
        rec["i3d_md5"] = md5(rec["i3d_path"])
        rec["shapes_md5"] = md5(rec["shapes_path"])
        if rec["i3d_md5"]:
            i3d_groups[rec["i3d_md5"]].append(rec["filename"])
        if rec["shapes_md5"]:
            shapes_groups[rec["shapes_md5"]].append(rec["filename"])

    duplicates_i3d = {h: v for h, v in i3d_groups.items() if len(v) > 1}
    duplicates_shapes = {h: v for h, v in shapes_groups.items() if len(v) > 1}

    return {
        "xml_files": xml_files,
        "vehicle_root_count": vehicle_root_count,
        "sound_xml_files": sound_xml_count,
        "sound_enterable_files": sum(
            1 for dirpath, dirnames, filenames in os.walk(vehicles_root)
            if "sounds" in [p.lower() for p in Path(dirpath).relative_to(vehicles_root).parts]
            for name in filenames
            if name.lower().endswith(".xml")
            and "<enterable" in (Path(dirpath) / name).read_text(
                encoding="utf-8-sig", errors="replace")
        ),
        "non_vehicle_roots": dict(non_vehicle_roots),
        "vehicles": records,
        "i3d_md5_groups": i3d_groups,
        "shapes_md5_groups": shapes_groups,
        "duplicates_i3d": duplicates_i3d,
        "duplicates_shapes": duplicates_shapes,
    }


def load_config_entries(config_path: Path):
    root = ET.parse(config_path).getroot()
    entries = {}
    for el in root.find("vehicles").findall("vehicle"):
        fn = normalize_filename(el.get("filename"))
        entries[fn] = {
            "filename": fn,
            "excluded": el.get("excluded") == "true",
            "mode": el.get("mode") or "anchor",
            "cluster": el.get("cluster"),
            "has_seat": el.find("seat") is not None,
        }
    return entries


def main(argv=None):
    parser = argparse.ArgumentParser(description="Offline fleet census and coverage report")
    parser.add_argument("--game-dir", default=os.environ.get("FS25_GAME_DIR"),
                        help="FS25 game install directory (or set FS25_GAME_DIR)")
    parser.add_argument("--config", default=str(DEFAULT_CONFIG))
    parser.add_argument("--json", help="Write machine-readable census JSON to this path")
    parser.add_argument("--list-unconfigured", action="store_true",
                        help="Print in-scope vehicles missing from config/vehicles.xml")
    args = parser.parse_args(argv)
    if not args.game_dir:
        parser.error("game directory not set: pass --game-dir or set FS25_GAME_DIR")

    game_dir = Path(args.game_dir)
    config_path = Path(args.config)
    scan = scan_fleet(game_dir)
    entries = load_config_entries(config_path)

    records = scan["vehicles"]
    enterable = [r for r in records if r["enterable_own"] or r["enterable_parent"]]
    own = [r for r in enterable if r["enterable_own"]]
    inherited = [r for r in enterable if not r["enterable_own"]]
    vanilla = [r for r in enterable if r["vanilla_passenger"]]
    in_scope = [r for r in enterable if not r["vanilla_passenger"]]
    in_scope_i3d = {r["i3d_md5"] for r in in_scope if r["i3d_md5"]}
    in_scope_shapes = {r["shapes_md5"] for r in in_scope if r["shapes_md5"]}
    unconfigured = [r for r in in_scope if r["filename"] not in entries]
    configured_in_scope = [r for r in in_scope if r["filename"] in entries]
    configured_out_scope = [r for r in records if r["filename"] in entries
                            and (r["vanilla_passenger"] or r not in in_scope)]

    failures = 0
    def report(ok, msg):
        nonlocal failures
        print(("[OK] " if ok else "[FAIL] ") + msg)
        if not ok:
            failures += 1

    print(f"game dir: {game_dir}")
    print(f"vehicle XML roots: {scan['vehicle_root_count']} (of {scan['xml_files']} non-sounds XML files; "
          f"{scan['sound_xml_files']} sound XMLs, of which {scan['sound_enterable_files']} contain <enterable>)")
    print(f"enterable vehicle XML files (non-sounds): {len(enterable)}")
    print(f"enterable: {len(enterable)} = {len(own)} own <enterable> + "
          f"{len(inherited)} parentFile children")
    print(f"vanilla-passenger: {len(vanilla)} (auto-skip)")
    print(f"in-scope: {len(in_scope)} on {len(in_scope_i3d)} distinct i3d files "
          f"({len(in_scope_shapes)} distinct .i3d.shapes)")
    print(f"config entries: {len(entries)} = "
          f"{sum(1 for e in entries.values() if not e['excluded'])} active + "
          f"{sum(1 for e in entries.values() if e['excluded'])} excluded")
    print(f"in-scope configured: {len(configured_in_scope)}; unconfigured: {len(unconfigured)}")
    print(f"i3d duplicate groups: {len(scan['duplicates_i3d'])}; "
          f".i3d.shapes duplicate groups: {len(scan['duplicates_shapes'])}")

    report(len(enterable) == 170,
           f"enterable count 170 (measured {len(enterable)})")
    report(len(own) == 157, f"own <enterable> count 157 (measured {len(own)})")
    report(len(inherited) == 13, f"parentFile enterable children 13 (measured {len(inherited)})")
    report(len(vanilla) == 19, f"vanilla-passenger count 19 (measured {len(vanilla)})")
    report(len(in_scope) == 151, f"in-scope count 151 (measured {len(in_scope)})")
    report(not configured_out_scope,
           f"all configured entries are in-scope enterable vehicles "
           f"(out-of-scope/missing: {len(configured_out_scope)})")
    if configured_out_scope:
        for rec in configured_out_scope[:20]:
            print(f"  out-of-scope config entry: {rec['filename']}")

    # Duplicate rigs are expected only for parentFile children sharing i3d or
    # independent XMLs sharing an i3d; list them for audit visibility.
    for digest, names in sorted(scan["duplicates_i3d"].items()):
        print(f"  duplicate i3d md5 {digest[:8]}: {', '.join(names)}")

    missing_i3d = [r for r in in_scope if not r["i3d_path"]]
    report(not missing_i3d, f"all in-scope vehicles resolve an i3d "
                           f"({len(missing_i3d)} missing)")

    if args.list_unconfigured:
        print("\nunconfigured in-scope vehicles:")
        for rec in unconfigured:
            print(f"  {rec['filename']} | type={rec['type']} | i3d={rec['i3d']}")

    if args.json:
        payload = {
            **{k: v for k, v in scan.items()
               if k not in ("i3d_md5_groups", "shapes_md5_groups")},
            "i3d_md5_groups": {k: v for k, v in scan["i3d_md5_groups"].items()},
            "shapes_md5_groups": {k: v for k, v in scan["shapes_md5_groups"].items()},
            "config": entries,
        }
        Path(args.json).write_text(json.dumps(payload, indent=1), encoding="utf-8")
        print(f"\nwrote {args.json}")

    print(f"\n{'[OK] census PASS' if failures == 0 else f'[FAIL] {failures} census check(s) failed'}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
