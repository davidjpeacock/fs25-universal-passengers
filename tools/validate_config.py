#!/usr/bin/env python3
"""Offline static validator for config/vehicles.xml.

Read-only and zero game launches. Game directory comes from FS25_GAME_DIR
(default: /games/SteamLibrary/steamapps/common/Farming Simulator 25).
Exits nonzero if any check fails.
"""

import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

DEFAULT_GAME_DIR = "/games/SteamLibrary/steamapps/common/Farming Simulator 25"
REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = REPO_ROOT / "config" / "vehicles.xml"
RIG_BUILDER = REPO_ROOT / "src" / "RigBuilder.lua"
CHARACTER_SCALER = REPO_ROOT / "src" / "CharacterScaler.lua"
MODDESC_PATH = REPO_ROOT / "modDesc.xml"
TRANSLATION_PATH = REPO_ROOT / "translations" / "translation_en.xml"

DEFAULT_SCALE_METHODS = ["combined", "skeleton", "components", "root", "anchor", "link", "geo", "geoRoot", "geoSkel", "geoAnchor", "perBone", "geoPerBone", "attachments", "styleRoots", "characterLink", "skeletonRoot", "animationRoot", "playerF", "composite"]
DEFAULT_COMBINED_MEMBERS = ["skeleton", "components", "root", "anchor"]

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

VALID_ATTACH = {"deployedParent", "anchorParent"}

# The 17 vanilla-passenger vehicles from plan section 2.3 (normalized).
VANILLA_PASSENGER = {
    "data/vehicles/riedler/timberframefh16/timberframefh16.xml",
    "data/vehicles/prinoth/leitwolf/leitwolf.xml",
    "data/vehicles/kubota/rtvxg850/rtvxg850.xml",
    "data/vehicles/mack/anthem/anthem.xml",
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


def parse_string_array(path, field):
    """Parse a simple `Name.field = {"a", "b", ...}` Lua string array."""
    if not path.is_file():
        return []
    src = path.read_text(encoding="utf-8", errors="replace")
    src = re.sub(r"--\[\[.*?\]\]", "", src, flags=re.S)
    src = re.sub(r"--[^\n]*", "", src)
    pattern = r"CharacterScaler\." + re.escape(field) + r"\s*=\s*\{([^}]*)\}"
    match = re.search(pattern, src)
    if match is None:
        return []
    values = []
    for quoted in re.findall(r'"([^"]+)"|\'([^\']+)\'', match.group(1)):
        value = quoted[0] or quoted[1]
        if value:
            values.append(value)
    return values


def main():
    game_dir = Path(os.environ.get("FS25_GAME_DIR", DEFAULT_GAME_DIR))
    config_path = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else DEFAULT_CONFIG

    failures = 0

    def emit(ok, message):
        nonlocal failures
        if ok:
            print(f"[OK] {message}")
        else:
            print(f"[FAIL] {message}")
            failures += 1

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

    known_scale_methods = parse_string_array(CHARACTER_SCALER, "METHODS") or DEFAULT_SCALE_METHODS
    if not known_scale_methods:
        known_scale_methods = DEFAULT_SCALE_METHODS
    known_combined_members = parse_string_array(CHARACTER_SCALER, "MEMBER_ORDER") or DEFAULT_COMBINED_MEMBERS
    if not known_combined_members:
        known_combined_members = DEFAULT_COMBINED_MEMBERS

    # Check action l10n entries so the game does not log missing-l10n warnings.
    if MODDESC_PATH.is_file() and TRANSLATION_PATH.is_file():
        try:
            moddesc_root = ET.parse(MODDESC_PATH).getroot()
            action_names = [
                el.get("name")
                for el in moddesc_root.findall("./actions/action")
                if el.get("name")
            ]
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
        emit(False, "modDesc.xml or translations/translation_en.xml missing")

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

        mapping_ids = set()
        if vehicle_path is not None:
            try:
                vehicle_text = vehicle_path.read_text(encoding="utf-8", errors="replace")
                mapping_ids = set(re.findall(
                    r"<i3dMapping\b[^>]*\bid\s*=\s*[\"']([^\"']+)[\"']",
                    vehicle_text,
                    flags=re.S,
                ))
            except OSError as exc:
                emit(False, f"{label}: could not read vehicle XML ({exc})")
                vehicle_path = None

        seats = vehicle_el.findall("seat")
        for seat_index, seat_el in enumerate(seats, start=1):
            seat_label = f"{label} seat {seat_index}"

            # Check 2: referenced mapping ids exist in the vehicle XML.
            if vehicle_path is not None:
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

            # Check 4b: attach mode.
            attach = seat_el.get("attach") or "deployedParent"
            emit(attach in VALID_ATTACH,
                 f"{seat_label}: attach '{attach}' "
                 + ("valid" if attach in VALID_ATTACH else "invalid (expected deployedParent or anchorParent)"))

            # Optional scalar characterScale must be a positive finite number.
            scale_value = seat_el.get("characterScale")
            if scale_value is not None:
                try:
                    scale_number = float(scale_value)
                    scale_valid = math.isfinite(scale_number) and scale_number > 0
                except ValueError:
                    scale_valid = False
                emit(scale_valid, f"{seat_label}: scalar characterScale "
                                  + (f"valid ({scale_value})" if scale_valid else f"invalid '{scale_value}' (expected positive number)"))

            # Optional characterScaleMethod: single method name or combined:member+...
            scale_method_value = seat_el.get("characterScaleMethod")
            if scale_method_value is not None:
                raw = scale_method_value.strip()
                known_scale_lower = {m.lower(): m for m in known_scale_methods}
                known_members_lower = {m.lower(): m for m in known_combined_members}
                method_valid = True
                reason = ""
                if ":" in raw:
                    method_name, member_part = raw.split(":", 1)
                    method_name = method_name.strip().lower()
                    members = [tok.strip().lower() for tok in member_part.split("+") if tok.strip()]
                    if method_name != "combined":
                        method_valid = False
                        reason = "members are only allowed with combined"
                    elif method_name not in known_scale_lower:
                        method_valid = False
                        reason = f"unknown method '{method_name}'"
                    elif not members:
                        method_valid = False
                        reason = "combined requires at least one member"
                    else:
                        bad_members = [m for m in members if m not in known_members_lower]
                        if bad_members:
                            method_valid = False
                            reason = "unknown combined member(s): " + ", ".join(bad_members)
                else:
                    method_name = raw.lower()
                    if method_name not in known_scale_lower:
                        method_valid = False
                        reason = f"unknown method '{method_name}'"
                emit(method_valid, f"{seat_label}: characterScaleMethod "
                                   + (f"valid ({scale_method_value})" if method_valid else f"invalid '{scale_method_value}' ({reason})"))
                if method_valid and (raw.lower() == "combined" or raw.lower().startswith("combined:")):
                    print(f"[WARN] {seat_label}: characterScaleMethod uses deprecated combined method "
                          f"({scale_method_value}); prefer an exactly-once geo* recipe")

            if scale_value is not None and scale_method_value is None:
                print(f"[WARN] {seat_label}: characterScale set without characterScaleMethod "
                      f"(inherits module default recipe GEO+ROOT / geoRoot)")

    if failures > 0:
        print(f"[FAIL] {failures} check(s) failed")
        return 1
    print(f"[OK] all checks passed ({len(vehicle_entries)} vehicle entries)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
