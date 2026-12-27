#!/usr/bin/env python3
"""Offline savegame vehicle injection for a dedicated test save.

Reads active vehicle entries from `config/vehicles.xml`, compares them with the
vehicles already present in a savegame `vehicles.xml`, and appends minimal
vehicle entries for selected configured vehicles:

    <vehicle filename="..." uniqueId="vehicle<32 hex>" age="0.000000"
             price="..." farmId="1" propertyState="OWNED"
             operatingTime="0.000000">
        <component index="1" position="x y z" rotation="0.00 0.00 0.00"/>
    </vehicle>

The game supplies default configurations and default component transforms for
components without saved positions. New vehicles are staged on a deterministic
grid on the flat ground around the existing test fleet. The rest of the save
file (BOM, CRLF line endings, existing entries) is preserved byte-for-byte.

Usage:
    python3 tools/inject_fleet.py --savegame <savegameN> --keys masseyFerguson/series7S claas/arion550
    python3 tools/inject_fleet.py --savegame <savegameN> --keys masseyFerguson/series7S claas/arion550 --apply
    python3 tools/inject_fleet.py --savegame <savegameN> --remaining [--apply]
    python3 tools/inject_fleet.py --savegame <savegameN> [--json out.json]

Set FS25_GAME_DIR or pass --game-dir for the FS25 game install directory.
Default mode is a dry run; pass `--apply` to write `vehicles.xml`. Only use
this on a dedicated test save. Always back up the whole savegame folder before
the first modification.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import secrets
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.sax.saxutils import quoteattr

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = REPO_ROOT / "config" / "vehicles.xml"

# Staging grid on the flat ground around the measured existing test fleet
# (x approx -80..-140, z approx -130..-160). Physics settles the vehicles onto
# the terrain; the spawned y is a neighbor-height starting point.
STAGING_ORIGIN_X = -100.0
STAGING_ORIGIN_Z = -145.0
GROUND_Y = 49.05
STEP_X = 10.0
STEP_Z = 14.0
CLEARANCE = 7.0


def normalize_filename(filename: str) -> str:
    value = (filename or "").replace("\\", "/").lower()
    if value.startswith("$data/"):
        value = "data/" + value[len("$data/"):]
    return value


def resolve_ci(base: Path, relative: str) -> Path | None:
    current = base
    for part in relative.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            return None
        direct = current / part
        if direct.exists():
            current = direct
            continue
        if not current.is_dir():
            return None
        match = None
        try:
            for entry in current.iterdir():
                if entry.name.lower() == part.lower():
                    match = entry
                    break
        except OSError:
            return None
        if match is None:
            return None
        current = match
    return current


def load_active_config_entries(config_path: Path) -> list[dict]:
    root = ET.parse(config_path).getroot()
    entries = []
    for vehicle_el in root.findall("./vehicles/vehicle"):
        if vehicle_el.get("excluded") == "true":
            continue
        if len(vehicle_el.findall("./seat")) == 0:
            continue
        filename = vehicle_el.get("filename")
        if not filename:
            continue
        entries.append(
            {
                "filename": filename,
                "normalized": normalize_filename(filename),
                "cluster": vehicle_el.get("cluster"),
            }
        )
    return entries


def match_key(entry: dict, token: str) -> bool:
    norm = normalize_filename(token)
    if norm.startswith("data/vehicles/"):
        norm = norm[len("data/vehicles/"):]
    if norm.endswith(".xml"):
        norm = norm[:-len(".xml")]
    entry_norm = entry["normalized"]
    if entry_norm.startswith("data/vehicles/"):
        entry_norm = entry_norm[len("data/vehicles/"):]
    if entry_norm.endswith(".xml"):
        entry_norm = entry_norm[:-len(".xml")]
    if entry_norm == norm or entry_norm.endswith("/" + norm) or entry_norm.startswith(norm + "/"):
        return True
    return False


def select_entries(active: list[dict], tokens: list[str] | None, remaining: bool, present_norm: set[str]) -> list[dict]:
    if remaining:
        return [entry for entry in active if entry["normalized"] not in present_norm]
    if not tokens:
        return []
    selected = []
    seen = set()
    for token in tokens:
        matches = [entry for entry in active if match_key(entry, token)]
        if not matches:
            raise SystemExit(f"[FAIL] no active config entry matches key: {token}")
        if len(matches) > 1:
            listing = ", ".join(entry["filename"] for entry in matches)
            raise SystemExit(f"[FAIL] ambiguous key '{token}': {listing}")
        entry = matches[0]
        if entry["normalized"] not in seen:
            seen.add(entry["normalized"])
            selected.append(entry)
    return selected


def store_price(game_dir: Path, filename: str) -> float:
    path = resolve_ci(game_dir, normalize_filename(filename))
    if path is None or not path.is_file():
        return 0.0
    try:
        root = ET.parse(path).getroot()
    except (ET.ParseError, OSError):
        return 0.0
    text = root.findtext("./storeData/price") or "0"
    match = re.search(r"-?\d+(?:\.\d+)?", text)
    if not match:
        return 0.0
    try:
        return float(match.group(0))
    except ValueError:
        return 0.0


def parse_positions(root: ET.Element) -> list[tuple[float, float, float]]:
    positions = []
    for vehicle_el in root.findall("vehicle"):
        for component_el in vehicle_el.findall("component"):
            parts = (component_el.get("position") or "").split()
            if len(parts) != 3:
                continue
            try:
                positions.append((float(parts[0]), float(parts[1]), float(parts[2])))
            except ValueError:
                continue
    return positions


def make_unique_id(existing_ids: set[str]) -> str:
    while True:
        candidate = "vehicle" + secrets.token_hex(16)
        if candidate not in existing_ids:
            existing_ids.add(candidate)
            return candidate


def generate_staging_slots(count: int, occupied_xyz: list[tuple[float, float, float]]) -> list[tuple[float, float, float]]:
    candidates = []
    radius = 30
    for i in range(-radius, radius + 1):
        for j in range(-radius, radius + 1):
            x = STAGING_ORIGIN_X + i * STEP_X
            z = STAGING_ORIGIN_Z + j * STEP_Z
            candidates.append((x, z, i * i + j * j, i, j))
    candidates.sort(key=lambda item: (item[2], item[3], item[4]))

    occupied_xz = [(px, pz) for px, _py, pz in occupied_xyz]
    chosen = []
    for x, z, _dist2, i, j in candidates:
        if all(math.hypot(x - px, z - pz) >= CLEARANCE for px, pz in occupied_xz):
            chosen.append((x, GROUND_Y, z))
            occupied_xz.append((x, z))
            if len(chosen) >= count:
                break
    if len(chosen) < count:
        raise SystemExit(f"[FAIL] staging grid found only {len(chosen)}/{count} free slots")
    return chosen


def build_vehicle_block(entry: dict, unique_id: str, price: float, position: tuple[float, float, float], newline: str) -> str:
    x, y, z = position
    attrs = [
        ("filename", entry["filename"]),
        ("uniqueId", unique_id),
        ("age", "0.000000"),
        ("price", f"{price:.6f}"),
        ("farmId", "1"),
        ("propertyState", "OWNED"),
        ("operatingTime", "0.000000"),
    ]
    attr_text = " ".join(f"{name}={quoteattr(str(value))}" for name, value in attrs)
    lines = [
        f"    <vehicle {attr_text}>",
        f'        <component index="1" position="{x:.3f} {y:.3f} {z:.3f}" rotation="0.00 0.00 0.00"/>',
        "    </vehicle>",
    ]
    return newline.join(lines) + newline


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Inject configured vehicles into a dedicated test savegame.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG, help="config/vehicles.xml path")
    parser.add_argument("--savegame", type=Path, required=True, help="savegame directory (savegameN); required")
    parser.add_argument("--game-dir", type=Path, default=os.environ.get("FS25_GAME_DIR"),
                        help="FS25 game install directory (store prices; or set FS25_GAME_DIR)")
    parser.add_argument("--keys", nargs="+", help="config keys to inject (e.g. masseyFerguson/series7S claas/arion550)")
    parser.add_argument("--remaining", action="store_true", help="select all active config vehicles not present in the save")
    parser.add_argument("--apply", action="store_true", help="write vehicles.xml (default: dry run)")
    parser.add_argument("--json", type=Path, help="write full injection report JSON to this path")
    args = parser.parse_args()
    if not args.game_dir:
        print("[FAIL] game directory not set: pass --game-dir or set FS25_GAME_DIR", file=sys.stderr)
        return 1
    game_dir = args.game_dir.resolve()
    if not game_dir.is_dir():
        print(f"[FAIL] game directory not found: {game_dir}", file=sys.stderr)
        return 1

    save_dir = args.savegame.resolve()
    vehicles_path = save_dir / "vehicles.xml"
    if not vehicles_path.is_file():
        print(f"[FAIL] savegame vehicles.xml not found: {vehicles_path}")
        return 1
    if args.remaining and args.keys:
        print("[FAIL] use either --keys or --remaining, not both")
        return 1

    active = load_active_config_entries(args.config)
    if not active:
        print("[FAIL] no active config entries parsed")
        return 1

    raw = vehicles_path.read_bytes()
    has_bom = raw.startswith(b"\xef\xbb\xbf")
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        print(f"[FAIL] vehicles.xml is not valid UTF-8: {exc}")
        return 1
    try:
        root = ET.fromstring(text)
    except ET.ParseError as exc:
        print(f"[FAIL] vehicles.xml XML parse error before edit: {exc}")
        return 1
    if root.tag != "vehicles":
        print(f"[FAIL] unexpected vehicles.xml root tag: {root.tag}")
        return 1
    newline = "\r\n" if "\r\n" in text else "\n"

    existing_vehicles = root.findall("vehicle")
    present_norm = {
        normalize_filename(el.get("filename"))
        for el in existing_vehicles
        if el.get("filename")
    }
    active_present = [entry for entry in active if entry["normalized"] in present_norm]
    active_remaining = [entry for entry in active if entry["normalized"] not in present_norm]

    print(f"[OK] savegame: {vehicles_path}")
    print(f"[OK] config active: {len(active)}; save vehicle entries: {len(existing_vehicles)}; active present: {len(active_present)}; active remaining: {len(active_remaining)}")

    selected = select_entries(active, args.keys, args.remaining, present_norm)
    if not selected:
        if args.keys or args.remaining:
            print("[OK] nothing to inject (selection already present)")
        else:
            print("[OK] status only (pass --keys or --remaining to select vehicles)")
        return 0

    to_add = [entry for entry in selected if entry["normalized"] not in present_norm]
    skipped = [entry for entry in selected if entry["normalized"] in present_norm]
    for entry in skipped:
        print(f"[SKIP] already present: {entry['filename']}")

    existing_ids = {
        el.get("uniqueId")
        for el in existing_vehicles
        if el.get("uniqueId")
    }
    occupied = parse_positions(root)
    slots = generate_staging_slots(len(to_add), occupied)

    added = []
    blocks = []
    for entry, position in zip(to_add, slots):
        unique_id = make_unique_id(existing_ids)
        price = store_price(game_dir, entry["filename"])
        block = build_vehicle_block(entry, unique_id, price, position, newline)
        blocks.append(block)
        added.append(
            {
                "filename": entry["filename"],
                "cluster": entry["cluster"],
                "uniqueId": unique_id,
                "price": price,
                "position": [round(value, 3) for value in position],
                "rotation": [0.0, 0.0, 0.0],
            }
        )
        print(
            f"[ADD] {entry['filename']} -> uniqueId={unique_id} "
            f"position=({position[0]:.3f}, {position[1]:.3f}, {position[2]:.3f}) price={price:.2f}"
        )

    close_index = text.rfind("</vehicles>")
    if close_index < 0:
        print("[FAIL] closing </vehicles> tag not found")
        return 1
    tail = text[close_index + len("</vehicles>"):]
    if tail.strip():
        print("[FAIL] unexpected content after closing </vehicles> tag")
        return 1
    if not text[:close_index].endswith(newline):
        text = text[:close_index] + newline + text[close_index:]
        close_index += len(newline)
    new_text = text[:close_index] + "".join(blocks) + text[close_index:]

    try:
        new_root = ET.fromstring(new_text)
    except ET.ParseError as exc:
        print(f"[FAIL] modified XML parse error (not written): {exc}")
        return 1
    new_vehicles = new_root.findall("vehicle")
    if len(new_vehicles) != len(existing_vehicles) + len(added):
        print("[FAIL] vehicle count mismatch after edit (not written)")
        return 1
    all_ids = [el.get("uniqueId") for el in new_vehicles if el.get("uniqueId")]
    if len(all_ids) != len(set(all_ids)):
        print("[FAIL] duplicate uniqueId after edit (not written)")
        return 1

    summary = {
        "savegame": str(save_dir),
        "config": str(args.config),
        "active_total": len(active),
        "existing_entries_before": len(existing_vehicles),
        "active_present_before": [entry["filename"] for entry in active_present],
        "active_remaining_before": [entry["filename"] for entry in active_remaining],
        "selected": [entry["filename"] for entry in selected],
        "skipped_present": [entry["filename"] for entry in skipped],
        "added": added,
        "existing_entries_after": len(new_vehicles),
        "active_remaining_after": [
            entry["filename"]
            for entry in active_remaining
            if entry["normalized"] not in {normalize_filename(item["filename"]) for item in added}
        ],
        "applied": bool(args.apply),
    }
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(summary, indent=2), encoding="utf-8")
        print(f"[OK] report written: {args.json}")

    if not args.apply:
        print(f"[DRY-RUN] would add {len(added)} vehicle(s); pass --apply to write")
        return 0

    out_bytes = (b"\xef\xbb\xbf" if has_bom else b"") + new_text.encode("utf-8")
    mode = vehicles_path.stat().st_mode & 0o777
    with tempfile.NamedTemporaryFile(dir=save_dir, prefix=".vehicles.xml.", delete=False) as handle:
        temp_path = Path(handle.name)
        handle.write(out_bytes)
    os.chmod(temp_path, mode)
    os.replace(temp_path, vehicles_path)
    print(f"[APPLIED] added {len(added)} vehicle(s); total vehicle entries: {len(new_vehicles)}")
    print(f"[OK] active remaining after: {len(summary['active_remaining_after'])}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
