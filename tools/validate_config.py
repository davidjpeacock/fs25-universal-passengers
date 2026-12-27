#!/usr/bin/env python3
"""Offline static validator for config/vehicles.xml.

Read-only and zero game launches. Game directory comes from --game-dir or
FS25_GAME_DIR. Exits nonzero if any check fails.
"""

import argparse
import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = REPO_ROOT / "config" / "vehicles.xml"
RIG_BUILDER = REPO_ROOT / "src" / "RigBuilder.lua"
MODDESC_PATH = REPO_ROOT / "modDesc.xml"
TRANSLATION_PATH = REPO_ROOT / "translations" / "translation_en.xml"

MAPPING_ATTRS = [
    "anchorMapping",
    "exitPointMapping",
    "shadowFocusBoxMapping",
    "indoorCameraMapping",
    "cameraMapping",
]

MAPPING_DEFAULTS = {
    "anchorMapping": "passengerSeat",
    "exitPointMapping": "exitPoint",
    "shadowFocusBoxMapping": "shadowFocusBox",
}

VECTOR_ATTRS = [
    "seatOffset",
    "rootOffset",
    "characterRotation",
    "cameraOffset",
    "cameraRotation",
    "exitOffset",
    "ikLeftArmOffset",
    "ikLeftArmRotation",
    "ikRightArmOffset",
    "ikRightArmRotation",
    "ikLeftFootOffset",
    "ikLeftFootRotation",
    "ikRightFootOffset",
    "ikRightFootRotation",
]

VALID_ATTACH = {"deployedParent", "anchorParent", "componentRoot"}
VALID_MODES = {"anchor", "mirrorDriver"}
CLUSTER_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")

# Attributes whose effective values must agree across members of a cluster.
# seatOffset is a measured per-vehicle placement value; mapping attributes are
# per-vehicle wiring. Both are outside the tuning-attrs equality check.
TUNING_DEFAULTS = {
    "rootOffset": "0 0 0",
    "characterRotation": "0 0 0",
    "cameraOffset": "0 0.81 -0.06",
    "cameraRotation": "-18 180 0",
    "exitOffset": "0 0 0",
}
IK_TUNING_ATTRS = [
    "ikLeftArmOffset", "ikLeftArmRotation",
    "ikRightArmOffset", "ikRightArmRotation",
    "ikLeftFootOffset", "ikLeftFootRotation",
    "ikRightFootOffset", "ikRightFootRotation",
]
TUNING_ATTRS = list(TUNING_DEFAULTS.keys()) + ["ikSet"] + IK_TUNING_ATTRS


def canonical_tuning_value(attr, value, ik_set):
    if attr == "ikSet":
        return value or "tractorCab"
    if value is None:
        if attr in TUNING_DEFAULTS:
            value = TUNING_DEFAULTS[attr]
        else:
            return f"template:{ik_set or 'tractorCab'}"
    tokens = value.split()
    if len(tokens) != 3:
        return value
    try:
        return " ".join(f"{float(token):.4f}" for token in tokens)
    except ValueError:
        return value


def tuning_signature(vehicle_el):
    """Return per-seat normalized tuning signature list for one active entry."""
    sigs = []
    for seat in vehicle_el.findall("seat"):
        ik_set = seat.get("ikSet") or "tractorCab"
        sig = {}
        for attr in TUNING_ATTRS:
            sig[attr] = canonical_tuning_value(attr, seat.get(attr), ik_set)
        sigs.append(sig)
    return sigs


def signatures_equal(a, b):
    return a == b

# Base-game vehicles with vanilla passenger data (normalized).
VANILLA_PASSENGER = {
    "data/vehicles/riedler/timberframefh16/timberframefh16.xml",
    "data/vehicles/prinoth/leitwolf/leitwolf.xml",
    "data/vehicles/kubota/rtvxg850/rtvxg850.xml",
    "data/vehicles/mack/anthem/anthem.xml",
    "data/vehicles/mack/anthem/anthemblack.xml",
    "data/vehicles/mack/superliner1979/superliner1979.xml",
    "data/vehicles/aprilia/rx125/rx125.xml",
    "data/vehicles/lizard/pickup2017/pickup2017.xml",
    "data/vehicles/lizard/multipurposetruck/multipurposetruck.xml",
    "data/vehicles/international/transtarii/transtariieagle.xml",
    "data/vehicles/international/series200/series200.xml",
    "data/vehicles/skoda/enyaq/enyaq.xml",
    "data/vehicles/skoda/kodiaq/kodiaq.xml",
    "data/vehicles/skoda/fabia/fabia.xml",
    "data/vehicles/volvo/vnx300/vnx300.xml",
    "data/vehicles/volvo/fh16/fh16.xml",
    "data/vehicles/volvo/fhelectric/fhelectric.xml",
    "data/vehicles/kubota/rtvx1140/rtvx1140.xml",
    "data/vehicles/international/cvseries/cvseries.xml",
}


def normalize_filename(filename):
    if filename is None:
        return ""
    normalized = str(filename).replace("\\", "/")
    if normalized.startswith("$data/"):
        normalized = "data/" + normalized[len("$data/"):]
    return normalized.lower()


def canonical_relative(normalized):
    if normalized.startswith("data/"):
        return normalized
    if normalized.startswith("vehicles/"):
        return "data/" + normalized
    return normalized


def resolve_case_insensitive(base_dir, relative):
    """Resolve a relative path under base_dir, matching path parts case-insensitively."""
    parts = [part for part in relative.split("/") if part not in ("", ".")]
    if any(part == ".." for part in parts):
        return None
    current = Path(base_dir)
    if not current.is_dir():
        return None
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


def collect_vehicle_xml_chain(game_dir, vehicle_path):
    """Collect <i3dMapping> ids and canonical parentFile ancestors.

    Follows <parentFile xmlFilename="..."> recursively. The direct vehicle XML
    read error is raised to the caller; missing/unreadable ancestors stop the
    chain (their missing mappings surface in the per-mapping checks).
    """
    mapping_ids = set()
    ancestors = []
    seen = set()
    current = vehicle_path
    while current is not None:
        key = str(current)
        if key in seen:
            break
        seen.add(key)
        try:
            text = current.read_text(encoding="utf-8", errors="replace")
        except OSError:
            if current == vehicle_path:
                raise
            break
        mapping_ids.update(re.findall(
            r"<i3dMapping\b[^>]*\bid\s*=\s*[\"']([^\"']+)[\"']",
            text,
            flags=re.S,
        ))
        match = re.search(
            r"<parentFile\b[^>]*\bxmlFilename\s*=\s*[\"']([^\"']+)[\"']",
            text,
            flags=re.S,
        )
        if match is None:
            break
        parent_canonical = canonical_relative(normalize_filename(match.group(1)))
        ancestors.append(parent_canonical)
        if not parent_canonical.startswith("data/"):
            break
        parent_path = resolve_case_insensitive(game_dir, parent_canonical)
        if parent_path is None or not parent_path.is_file():
            break
        current = parent_path
    return mapping_ids, ancestors


def parse_template_keys(path):
    if not path.is_file():
        return set()
    src = path.read_text(encoding="utf-8", errors="replace")
    src = re.sub(r"--\[\[.*?\]\]", "", src, flags=re.S)
    src = re.sub(r"--[^\n]*", "", src)

    match = re.search(r"RigBuilder\.TEMPLATES\s*=\s*\{", src)
    if match is None:
        return set()

    start = match.end() - 1
    depth = 0
    quote = None
    escaped = False
    end = None
    i = start
    while i < len(src):
        ch = src[i]
        if quote is not None:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = None
        else:
            if ch in ('"', "'"):
                quote = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    end = i
                    break
        i += 1
    if end is None:
        return set()

    body = src[start + 1:end]
    keys = set()
    depth = 0
    quote = None
    escaped = False
    i = 0
    while i < len(body):
        ch = body[i]
        if quote is not None:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = None
            i += 1
            continue
        if ch in ('"', "'"):
            quote = ch
            i += 1
            continue
        if ch in "{[(":
            depth += 1
            i += 1
            continue
        if ch in "}])":
            depth -= 1
            i += 1
            continue
        if depth == 0 and (ch.isalpha() or ch == "_"):
            j = i
            while j < len(body) and (body[j].isalnum() or body[j] == "_"):
                j += 1
            k = j
            while k < len(body) and body[k].isspace():
                k += 1
            if k < len(body) and body[k] == "=" and (k + 1 >= len(body) or body[k + 1] != "="):
                keys.add(body[i:j])
            i = j
            continue
        i += 1
    return keys


def main():
    parser = argparse.ArgumentParser(description="Offline static validator for config/vehicles.xml")
    parser.add_argument("--game-dir", help="FS25 game install directory (overrides FS25_GAME_DIR)")
    parser.add_argument("config", nargs="?", default=str(DEFAULT_CONFIG), help="config XML path")
    args = parser.parse_args()

    game_dir_value = args.game_dir or os.environ.get("FS25_GAME_DIR")
    if not game_dir_value:
        print("[FAIL] game directory not set: pass --game-dir or set FS25_GAME_DIR", file=sys.stderr)
        return 1
    game_dir = Path(game_dir_value)
    config_path = Path(args.config).resolve()

    failures = 0

    def emit(ok, message):
        nonlocal failures
        if ok:
            print(f"[OK] {message}")
        else:
            print(f"[FAIL] {message}")
            failures += 1

    def emit_warn(message):
        print(f"[WARN] {message}")

    if not game_dir.is_dir():
        emit(False, f"game directory not found: {game_dir}")
        return 1
    if not config_path.is_file():
        emit(False, f"config file not found: {config_path}")
        return 1

    try:
        root = ET.parse(config_path).getroot()
    except ET.ParseError as exc:
        emit(False, f"config XML parse error: {exc}")
        return 1

    template_keys = parse_template_keys(RIG_BUILDER)
    if not template_keys:
        emit(False, f"could not parse RigBuilder.TEMPLATES from {RIG_BUILDER}")
    else:
        emit(True, f"RigBuilder templates parsed: {', '.join(sorted(template_keys))}")

    # Check action l10n entries so the game does not log missing-l10n warnings.
    if not MODDESC_PATH.is_file():
        emit(False, "modDesc.xml missing")
        return 1
    try:
        moddesc_root = ET.parse(MODDESC_PATH).getroot()
    except ET.ParseError as exc:
        emit(False, f"could not parse modDesc XML: {exc}")
        return 1
    action_names = [
        el.get("name")
        for el in moddesc_root.findall("./actions/action")
        if el.get("name")
    ]
    if action_names:
        if not TRANSLATION_PATH.is_file():
            emit(False, "translations/translation_en.xml missing for action l10n entries")
        else:
            try:
                l10n_root = ET.parse(TRANSLATION_PATH).getroot()
                l10n_names = {
                    el.get("name")
                    for el in l10n_root.findall("./texts/text")
                    if el.get("name")
                }
                for action_name in action_names:
                    key = f"input_{action_name}"
                    exists = key in l10n_names
                    emit(exists, f"l10n {key} " + ("exists" if exists else "missing from translations/translation_en.xml"))
            except ET.ParseError as exc:
                emit(False, f"could not parse modDesc/l10n XML: {exc}")
    else:
        emit(True, "no mod actions defined; action l10n check skipped")

    vehicles_parent = root.find("vehicles")
    if vehicles_parent is None:
        emit(False, "missing <vehicles> element in config")
        return 1
    vehicle_entries = vehicles_parent.findall("vehicle")
    if not vehicle_entries:
        emit(False, "no <vehicle> entries in config")
        return 1

    data_vehicles_dir = (game_dir / "data" / "vehicles").resolve()
    seen_normalized = set()
    clusters = {}
    cluster_members = {}

    for entry_index, vehicle_el in enumerate(vehicle_entries):
        filename = vehicle_el.get("filename")
        label = filename if filename else f"vehicle[{entry_index}]"
        normalized = normalize_filename(filename)
        canonical = canonical_relative(normalized)

        # Check 6: duplicate normalized filenames.
        if canonical in seen_normalized:
            emit(False, f"{label}: duplicate normalized filename")
        else:
            emit(True, f"{label}: unique normalized filename")
        seen_normalized.add(canonical)

        # Check 5: vanilla-passenger redundancy.
        if canonical in VANILLA_PASSENGER:
            emit(False, f"{label}: redundant entry (vehicle already has vanilla passenger data)")
        else:
            emit(True, f"{label}: not a vanilla-passenger vehicle")

        # Check 1: vehicle XML exists under <game>/data/vehicles/.
        vehicle_path = None
        if not filename:
            emit(False, f"{label}: missing filename attribute")
        else:
            relative = canonical
            if not relative.startswith("data/vehicles/"):
                emit(False, f"{label}: path is not under data/vehicles/ ({normalized})")
            else:
                resolved = resolve_case_insensitive(game_dir, relative)
                if resolved is None or not resolved.is_file():
                    emit(False, f"{label}: vehicle XML not found under game data/vehicles/")
                else:
                    try:
                        resolved.resolve().relative_to(data_vehicles_dir)
                        inside = True
                    except ValueError:
                        inside = False
                    if not inside:
                        emit(False, f"{label}: resolved path is outside data/vehicles/")
                    else:
                        vehicle_path = resolved
                        emit(True, f"{label}: vehicle XML exists")

        # Check 7: configuration mode value.
        mode = vehicle_el.get("mode") or "anchor"
        emit(mode in VALID_MODES,
             f"{label}: mode '{mode}' "
             + ("valid" if mode in VALID_MODES else "invalid (expected anchor or mirrorDriver)"))

        # Cluster annotation and active/excluded seat-shape checks.
        excluded = vehicle_el.get("excluded") == "true"
        cluster_id = vehicle_el.get("cluster")
        if excluded:
            if cluster_id is not None:
                emit(False, f"{label}: excluded entry must not carry cluster id")
            if vehicle_el.find("seat") is not None:
                emit(False, f"{label}: excluded entry must not carry <seat> elements")
        else:
            if cluster_id is None:
                tuned = any(
                    any(canonical_tuning_value(attr, seat.get(attr), seat.get("ikSet") or "tractorCab")
                        != canonical_tuning_value(attr, None, "tractorCab")
                        for attr in TUNING_ATTRS)
                    for seat in vehicle_el.findall("seat"))
                if tuned:
                    emit_warn(f"{label}: unclustered active entry carries tuning attributes")
                emit(False, f"{label}: active entry missing cluster id")
            elif not CLUSTER_ID_RE.match(cluster_id):
                emit(False, f"{label}: invalid cluster id '{cluster_id}' (expected [a-z0-9][a-z0-9_-]*)")
            else:
                clusters.setdefault(cluster_id, []).append(
                    (label, tuning_signature(vehicle_el)))
            if vehicle_el.find("seat") is None:
                emit(False, f"{label}: active entry has no <seat> element")

        mapping_ids = set()
        ancestors = []
        if vehicle_path is not None:
            try:
                mapping_ids, ancestors = collect_vehicle_xml_chain(game_dir, vehicle_path)
            except OSError as exc:
                emit(False, f"{label}: could not read vehicle XML ({exc})")
                vehicle_path = None

        # Warn (not fail) on parentFile variants of vanilla-passenger vehicles:
        # runtime skips them because the inherited XML has passenger data.
        if vehicle_path is not None and canonical not in VANILLA_PASSENGER:
            for ancestor in ancestors:
                if ancestor in VANILLA_PASSENGER:
                    emit_warn(f"{label}: parentFile variant of vanilla-passenger "
                              f"{ancestor} (runtime auto-skips)")
                    break

        is_mirror = mode == "mirrorDriver"
        seats = vehicle_el.findall("seat")
        for seat_index, seat_el in enumerate(seats, start=1):
            seat_label = f"{label} seat {seat_index}"

            # Check 2: referenced mapping ids exist in the vehicle XML or its
            # parentFile chain.
            if vehicle_path is not None:
                if is_mirror:
                    driver_id = seat_el.get("driverMapping") or "playerSkin"
                    driver_exists = driver_id in mapping_ids
                    emit(driver_exists,
                         f"{seat_label}: mapping driverMapping '{driver_id}' "
                         + ("exists" if driver_exists else "missing from vehicle/parentFile <i3dMapping> list"))
                    for attr in ("exitPointMapping", "shadowFocusBoxMapping", "cameraMapping"):
                        mapping_id = seat_el.get(attr)
                        if mapping_id is None:
                            mapping_id = MAPPING_DEFAULTS.get(attr)
                        if mapping_id is None:
                            continue
                        exists = mapping_id in mapping_ids
                        emit(exists, f"{seat_label}: mapping {attr} '{mapping_id}' "
                                      + ("exists" if exists else "missing from vehicle/parentFile <i3dMapping> list"))
                    indoor_id = seat_el.get("indoorCameraMapping")
                    if indoor_id is not None:
                        indoor_exists = indoor_id in mapping_ids
                        emit(indoor_exists,
                             f"{seat_label}: mapping indoorCameraMapping '{indoor_id}' "
                             + ("exists" if indoor_exists else "missing from vehicle/parentFile <i3dMapping> list"))
                    else:
                        candidates = [name for name in ("indoorCamera1", "indoorCamera")
                                      if name in mapping_ids]
                        indoor_exists = len(candidates) > 0
                        found = candidates[0] if indoor_exists else "indoorCamera1/indoorCamera"
                        emit(indoor_exists,
                             f"{seat_label}: indoor camera mapping '{found}' "
                             + ("exists" if indoor_exists else "missing from vehicle/parentFile <i3dMapping> list"))
                else:
                    for attr in MAPPING_ATTRS:
                        mapping_id = seat_el.get(attr)
                        if mapping_id is None:
                            mapping_id = MAPPING_DEFAULTS.get(attr)
                        if mapping_id is None:
                            continue
                        exists = mapping_id in mapping_ids
                        emit(exists, f"{seat_label}: mapping {attr} '{mapping_id}' "
                                      + ("exists" if exists else "missing from vehicle <i3dMapping> list"))

            # Check 3: ikSet exists in RigBuilder.TEMPLATES.
            ik_set = seat_el.get("ikSet") or "tractorCab"
            emit(ik_set in template_keys,
                 f"{seat_label}: ikSet '{ik_set}' "
                 + ("exists in RigBuilder.TEMPLATES" if ik_set in template_keys else "is not defined in RigBuilder.TEMPLATES"))

            # Check 4a: vector attributes parse as exactly 3 finite numbers.
            for attr in VECTOR_ATTRS:
                value = seat_el.get(attr)
                if value is None:
                    continue
                tokens = value.split()
                valid = len(tokens) == 3
                numbers = []
                if valid:
                    for token in tokens:
                        try:
                            number = float(token)
                            if not math.isfinite(number):
                                valid = False
                                break
                            numbers.append(number)
                        except ValueError:
                            valid = False
                            break
                emit(valid, f"{seat_label}: vector {attr} "
                            + (f"valid ({value})" if valid else f"invalid '{value}' (expected 3 numbers)"))

            # Check 4a-scalar: optional characterMinDistance override.
            min_distance = seat_el.get("characterMinDistance")
            if min_distance is not None:
                try:
                    number = float(min_distance)
                    valid = math.isfinite(number) and number > 0
                except ValueError:
                    valid = False
                emit(valid, f"{seat_label}: scalar characterMinDistance "
                            + (f"valid ({min_distance})" if valid else f"invalid '{min_distance}' (expected number > 0)"))

            # Check 4b: attach mode (anchor mode only; unused in mirror mode).
            if not is_mirror:
                attach = seat_el.get("attach") or "deployedParent"
                emit(attach in VALID_ATTACH,
                     f"{seat_label}: attach '{attach}' "
                     + ("valid" if attach in VALID_ATTACH else "invalid (expected deployedParent or anchorParent)"))

    # Cluster consistency: identical tuning attributes within every cluster.
    for cluster_id in sorted(clusters):
        members = clusters[cluster_id]
        first_label, first_sig = members[0]
        mixed_members = []
        mixed_attrs = set()
        for label_, sig in members[1:]:
            if not signatures_equal(first_sig, sig):
                diff_attrs = []
                if len(first_sig) != len(sig):
                    diff_attrs.append("seatCount")
                else:
                    for idx, (sa, sb) in enumerate(zip(first_sig, sig)):
                        for attr in TUNING_ATTRS:
                            if sa[attr] != sb[attr]:
                                diff_attrs.append(f"seat{idx + 1}.{attr}")
                mixed_members.append(label_)
                mixed_attrs.update(diff_attrs)
        if mixed_members:
            emit(False,
                 f"cluster {cluster_id}: mixed tuning attrs between {first_label} and "
                 f"{', '.join(mixed_members)} ({', '.join(sorted(mixed_attrs))})")
        else:
            emit(True,
                 f"cluster {cluster_id}: {len(members)} member(s), tuning attrs consistent")
    if clusters:
        print(f"[OK] cluster summary: {len(clusters)} cluster(s), "
              f"{sum(len(m) for m in clusters.values())} active vehicle(s)")

    if failures > 0:
        print(f"[FAIL] {failures} check(s) failed")
        return 1
    print(f"[OK] all checks passed ({len(vehicle_entries)} vehicle entries)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
