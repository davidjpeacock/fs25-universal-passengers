#!/usr/bin/env python3
"""Static passenger-seat geometry auditor (offline, zero launches).

Loads a base-game vehicle XML chain and its i3d scene, decodes the referenced
.i3d.shapes geometry with tools/i3d_shapes.py, transforms cab triangles into
the component-root frame relative to the driver character anchor, and reports
horizontal cushion-top and upright backrest surface patches (seat evidence).

Usage:
    python3 tools/seat_audit.py --vehicle data/vehicles/fendt/vario300/vario300.xml
    python3 tools/seat_audit.py --vehicle <path> --json out.json
    python3 tools/seat_audit.py --list   # audit all in-scope vehicles

Read-only; exits nonzero only on load/parse failure or unknown vehicle.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import i3d_shapes  # noqa: E402
import fleet_census  # noqa: E402

EXCLUDE_NAME = re.compile(
    r"decal|light|glass|mirror|shadowfocus|collision|colpart|numberplate|reflector|"
    r"beacon|sticker|screw|window|grid|hose|cable|wire|raster|lever|button|screen|"
    r"display|antenna|exhaust|pipe", re.I)
EXCLUDE_MAT = re.compile(r"alpha|light|glass|decal|grid|emissiv|screen|display", re.I)
INTERIOR_NAME = re.compile(r"interior|seat|sitz|cabin", re.I)


def parse_vec(text, default="0 0 0"):
    return [float(x) for x in (text or default).split()]


def euler_matrix(deg_text):
    """Euler XYZ degrees -> 4x4 rotation (Rz @ Ry @ Rx, i3d convention)."""
    x, y, z = [math.radians(v) for v in parse_vec(deg_text)]
    cx, sx = math.cos(x), math.sin(x)
    cy, sy = math.cos(y), math.sin(y)
    cz, sz = math.cos(z), math.sin(z)
    rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return rz @ ry @ rx


def node_local(n):
    t = np.array(parse_vec(n.get("translation")))
    rot = n.get("rotation")
    scale = np.array(parse_vec(n.get("scale"), "1 1 1"))
    m = np.eye(4)
    m[:3, :3] = euler_matrix(rot) @ np.diag(scale)
    m[:3, 3] = t
    return m


def resolve_path(scene, path):
    idx = [int(x) for x in re.split(r"[>|]", path)]
    cur = scene[idx[0]]
    for i in idx[1:]:
        cur = list(cur)[i]
    return cur


class VehicleGeometry:
    def __init__(self, game_dir: Path, xml_path: Path):
        self.game_dir = game_dir
        self.xml_path = xml_path
        self.chain = []
        seen = set()
        cur = xml_path
        while cur is not None and cur not in seen:
            seen.add(cur)
            root = ET.parse(cur).getroot()
            self.chain.append((cur, root))
            pf = root.find("parentFile")
            if pf is None:
                break
            rel = fleet_census.normalize_filename(pf.get("xmlFilename"))
            cur = fleet_census.resolve_ci(game_dir, rel)
        self.maps = {}
        self.i3d_path = None
        for _path, root in reversed(self.chain):
            for m in root.iter("i3dMapping"):
                self.maps[m.get("id")] = m.get("node")
            fn = root.findtext("base/filename")
            if fn:
                self.i3d_path = fleet_census.resolve_ci(
                    game_dir, fleet_census.normalize_filename(fn))
        if self.i3d_path is None:
            self.i3d_path = xml_path.with_suffix(".i3d")
        self.i3d = ET.parse(self.i3d_path).getroot()
        self.scene = self.i3d.find("Scene")
        self.nodes = []
        self.by_el = {}
        self.by_node_id = {}
        self.el_by_node_id = {}

        def walk(n, parent_matrix, parent):
            world = parent_matrix @ node_local(n)
            idx = len(self.nodes)
            self.nodes.append((n, world, parent))
            self.by_el[id(n)] = idx
            nid = n.get("nodeId")
            if nid is not None:
                try:
                    self.by_node_id[int(nid)] = idx
                    self.el_by_node_id[int(nid)] = n
                except ValueError:
                    pass
            for child in n:
                walk(child, world, idx)

        for child in self.scene:
            walk(child, np.eye(4), None)
        if not self.nodes:
            raise ValueError("empty i3d scene")
        self.invc = np.linalg.inv(self.nodes[0][1])
        self.shapes = None

        def node_pos(mapping):
            if mapping not in self.maps:
                return None
            try:
                el = resolve_path(self.scene, self.maps[mapping])
            except (IndexError, ValueError):
                return None
            idx = self.by_el.get(id(el))
            if idx is None:
                return None
            return (self.invc @ self.nodes[idx][1])[:3, 3].copy()

        self.node_pos = node_pos
        self.driver = node_pos("playerSkin")
        # Fallback to enterable/characterNode node name (e.g. player_skin).
        if self.driver is None:
            char_node = None
            for _path, root in reversed(self.chain):
                ent = root.find("enterable")
                if ent is not None:
                    cn = ent.find("characterNode")
                    if cn is not None and cn.get("node"):
                        char_node = cn.get("node")
            if char_node in self.maps:
                self.driver = node_pos(char_node)

    def shape_objs(self):
        if self.shapes is None:
            path = str(self.i3d_path) + ".shapes"
            self.shapes = i3d_shapes.read_shapes_file(path)["shapes"]
        return self.shapes

    def world_matrix_comp(self, node_index):
        return self.invc @ self.nodes[node_index][1]

    def shape_world_vertices(self, node_index, shape):
        n, _world, _parent = self.nodes[node_index]
        positions = shape["positions"]
        if not positions:
            return np.zeros((0, 3))
        pts = np.asarray(positions, dtype=np.float64)
        bind = [int(x) for x in (n.get("skinBindNodeIds") or "").split()]
        if (shape["has_skin"] and shape["single_blend_weights"]
                and shape["no_bind_pose"] and bind and shape["blend_indices"]):
            out = np.empty_like(pts)
            slots = np.fromiter((b[0] for b in shape["blend_indices"]),
                                dtype=np.int32, count=len(pts))
            for slot, nid in enumerate(bind):
                mask = slots == slot
                if not mask.any():
                    continue
                bi = self.by_node_id.get(nid)
                mat = (self.world_matrix_comp(bi) if bi is not None
                       else self.world_matrix_comp(node_index))
                out[mask] = (mat[:3, :3] @ pts[mask].T).T + mat[:3, 3]
            return out
        mat = self.world_matrix_comp(node_index)
        return (mat[:3, :3] @ pts.T).T + mat[:3, 3]


def collect_triangles(vg: VehicleGeometry):
    if vg.driver is None:
        return []
    shapes = vg.shape_objs()
    cands = []
    for i, (n, _world, _parent) in enumerate(vg.nodes):
        if n.tag != "Shape" or not n.get("shapeId"):
            continue
        try:
            shape = shapes.get(int(n.get("shapeId")))
        except ValueError:
            continue
        if shape is None or not shape["positions"] or not shape["triangles"]:
            continue
        if len(shape["positions"]) < 100:
            continue
        nm = (n.get("name") or "") + " " + (shape["name"] or "")
        mats = " ".join(m for m in shape["material_slot_names"] if m)
        if EXCLUDE_NAME.search(nm):
            continue
        if mats and EXCLUDE_MAT.search(mats) and not INTERIOR_NAME.search(nm):
            continue
        world = vg.shape_world_vertices(i, shape)
        rel = world - vg.driver
        if rel[:, 0].max() < -1.6 or rel[:, 0].min() > 1.6:
            continue
        if rel[:, 1].max() < -0.6 or rel[:, 1].min() > 1.2:
            continue
        if rel[:, 2].max() < -1.5 or rel[:, 2].min() > 1.5:
            continue
        interiorish = bool(INTERIOR_NAME.search(nm)) or bool(
            re.search(r"interior|seat|leather|carpet", mats, re.I))
        tris = np.asarray(shape["triangles"], dtype=np.int64)
        if tris.ndim != 2 or not len(tris):
            continue
        valid = (tris >= 0).all(1) & (tris < len(world)).all(1)
        tris = tris[valid]
        if not len(tris):
            continue
        # Resolve per-face bound node names for MergeGroup skins.
        bind_raw = [int(x) for x in (n.get("skinBindNodeIds") or "").split()]
        bind_names = []
        for nid in bind_raw:
            el = vg.el_by_node_id.get(nid)
            if el is None:
                bind_names.append(f"?{nid}")
            else:
                bind_names.append(el.get("name") or el.tag)
        face_names = np.array([nm.strip()] * len(tris), dtype=object)
        if (shape["has_skin"] and shape["single_blend_weights"] and bind_raw
                and shape["blend_indices"]):
            slots = np.fromiter((b[0] for b in shape["blend_indices"]),
                                dtype=np.int32, count=len(shape["blend_indices"]))
            face_slot = slots[np.clip(tris[:, 0], 0, len(slots) - 1)]
            face_names = np.array(
                [bind_names[b] if b < len(bind_names) else f"?{b}" for b in face_slot],
                dtype=object)
        verts = rel[tris]
        e1 = verts[:, 1] - verts[:, 0]
        e2 = verts[:, 2] - verts[:, 0]
        cross = np.cross(e1, e2)
        norm = np.linalg.norm(cross, axis=1)
        good = norm > 1e-10
        verts = verts[good]
        cross = cross[good]
        norm = norm[good]
        face_names = face_names[good]
        areas = norm * 0.5
        normals = cross / norm[:, None]
        centers = verts.mean(1)
        mask = ((centers[:, 0] > -0.5) & (centers[:, 0] < 1.3)
                & (centers[:, 1] > -0.7) & (centers[:, 1] < 1.0)
                & (centers[:, 2] > -1.3) & (centers[:, 2] < 1.2))
        if not mask.any():
            continue
        cands.append({
            "name": nm.strip(), "shape": shape["name"], "node": n.get("name"),
            "interiorish": interiorish, "nverts": len(world),
            "V": verts[mask], "areas": areas[mask], "normals": normals[mask],
            "cen": centers[mask], "slot_names": face_names[mask],
        })
    return cands


def planar_components(centers, x_idx, z_idx, cell=0.05, conn=1):
    """8-connected grid components in a 2D plane."""
    if not len(centers):
        return []
    keys = np.floor(centers[:, [x_idx, z_idx]] / cell).astype(np.int64)
    uniq, inverse = np.unique(keys, axis=0, return_inverse=True)
    inv = inverse.reshape(-1)
    cell_to_idx = {tuple(k): i for i, k in enumerate(uniq)}
    adjacency = [[] for _ in range(len(uniq))]
    for i, (a, b) in enumerate(uniq):
        for da in range(-conn, conn + 1):
            for db in range(-conn, conn + 1):
                if da == 0 and db == 0:
                    continue
                j = cell_to_idx.get((a + da, b + db))
                if j is not None:
                    adjacency[i].append(j)
    seen = [False] * len(uniq)
    comps = []
    for start in range(len(uniq)):
        if seen[start]:
            continue
        stack = [start]
        seen[start] = True
        cells = []
        while stack:
            cur = stack.pop()
            cells.append(cur)
            for nxt in adjacency[cur]:
                if not seen[nxt]:
                    seen[nxt] = True
                    stack.append(nxt)
        comps.append(np.where(np.isin(inv, cells))[0])
    return comps


def band_patches(c, plane_axes, band_axis, band=0.04, cell=0.05,
                 min_area=0.015, max_dim=None):
    """Cluster faces per band and merge overlapping patches in adjacent bands."""
    centers = c["cen"]; verts = c["V"]; areas = c["areas"]; normals = c["normals"]
    a0, a1 = plane_axes
    values = centers[:, band_axis]
    if not len(values):
        return []
    b = math.floor(values.min() / band) * band
    hi = values.max()
    clusters = []
    while b <= hi + 1e-9:
        sel = np.where((values >= b - 1e-9) & (values < b + band - 1e-9))[0]
        if len(sel):
            for comp in planar_components(centers[sel], a0, a1, cell=cell):
                idx = sel[comp]
                area = float(areas[idx].sum())
                if area < min_area:
                    continue
                pts = verts[idx].reshape(-1, 3)
                mn = pts.min(0); mx = pts.max(0); dim = mx - mn
                w = float(mx[a0] - mn[a0]); d = float(mx[a1] - mn[a1])
                if max_dim is not None and (w > max_dim[0] or d > max_dim[1]):
                    continue
                if dim[band_axis] > 0.12:
                    continue
                clusters.append({
                    "idx": idx, "area": area, "bmin": mn, "bmax": mx,
                    "band_lo": b, "band_hi": b + band,
                })
        b += band
    clusters.sort(key=lambda x: x["band_lo"])
    merged = []
    used = [False] * len(clusters)
    for i, cl in enumerate(clusters):
        if used[i]:
            continue
        used[i] = True
        group = [cl]
        changed = True
        while changed:
            changed = False
            g_xmin = min(g["bmin"][a0] for g in group)
            g_xmax = max(g["bmax"][a0] for g in group)
            g_zmin = min(g["bmin"][a1] for g in group)
            g_zmax = max(g["bmax"][a1] for g in group)
            g_band_min = min(g["band_lo"] for g in group)
            g_band_max = max(g["band_hi"] for g in group)
            for j, other in enumerate(clusters):
                if used[j]:
                    continue
                gap = max(other["band_lo"] - g_band_max,
                          g_band_min - other["band_hi"], 0)
                if gap > 0.05:
                    continue
                ox = min(g_xmax, other["bmax"][a0]) - max(g_xmin, other["bmin"][a0])
                oz = min(g_zmax, other["bmax"][a1]) - max(g_zmin, other["bmin"][a1])
                if ox <= 0 or oz <= 0:
                    continue
                oa = max((other["bmax"][a0] - other["bmin"][a0])
                         * (other["bmax"][a1] - other["bmin"][a1]), 1e-6)
                if (ox * oz) / oa <= 0.45:
                    continue
                n_xmin = min(g_xmin, other["bmin"][a0])
                n_xmax = max(g_xmax, other["bmax"][a0])
                n_zmin = min(g_zmin, other["bmin"][a1])
                n_zmax = max(g_zmax, other["bmax"][a1])
                n_band_min = min(g_band_min, other["band_lo"])
                n_band_max = max(g_band_max, other["band_hi"])
                if ((n_xmax - n_xmin) <= 1.0 and (n_zmax - n_zmin) <= 1.0
                        and (n_band_max - n_band_min) <= 0.14):
                    used[j] = True
                    group.append(other)
                    changed = True
        idx = np.concatenate([g["idx"] for g in group])
        area = float(sum(g["area"] for g in group))
        pts = verts[idx].reshape(-1, 3)
        mn = pts.min(0); mx = pts.max(0); dim = mx - mn
        if dim[band_axis] > 0.2:
            continue
        center_w = (centers[idx] * areas[idx, None]).sum(0) / area
        normal_w = (normals[idx] * areas[idx, None]).sum(0) / area
        slots = {}
        for nm_, aw in zip(c["slot_names"][idx], areas[idx]):
            slots[str(nm_)] = slots.get(str(nm_), 0.0) + float(aw)
        merged.append({
            "idx": idx, "area": area, "bmin": mn, "bmax": mx, "dim": dim,
            "center": center_w, "normal": normal_w,
            "w": float(mx[a0] - mn[a0]), "d": float(mx[a1] - mn[a1]),
            "yspan": float(mx[1] - mn[1]), "zspan": float(mx[2] - mn[2]),
            "source": c["name"], "node": c["node"],
            "interiorish": c["interiorish"], "slots": slots,
        })
    return merged


def find_patches(vg: VehicleGeometry):
    cush = []; back = []
    for c in collect_triangles(vg):
        m = c["normals"][:, 1] > 0.75
        if m.any():
            cc = {k: (v[m] if isinstance(v, np.ndarray) and v.ndim > 0
                      and v.shape[:1] == m.shape else v) for k, v in c.items()}
            for p in band_patches(cc, (0, 2), 1, band=0.04, cell=0.05,
                                  min_area=0.030, max_dim=(1.1, 1.1)):
                if not (0.25 <= p["center"][0] <= 1.05):
                    continue
                if not (-0.40 <= p["center"][1] <= 0.30):
                    continue
                if not (-1.0 <= p["center"][2] <= 0.9):
                    continue
                if not (0.18 <= p["w"] <= 0.85 and 0.15 <= p["d"] <= 0.85):
                    continue
                if p["yspan"] > 0.22:
                    continue
                cush.append(p)
        m = ((np.abs(c["normals"][:, 2]) > 0.62)
             & (np.abs(c["normals"][:, 0]) < 0.6)
             & (np.abs(c["normals"][:, 1]) < 0.6))
        if m.any():
            cc = {k: (v[m] if isinstance(v, np.ndarray) and v.ndim > 0
                      and v.shape[:1] == m.shape else v) for k, v in c.items()}
            for p in band_patches(cc, (0, 1), 2, band=0.04, cell=0.05,
                                  min_area=0.030, max_dim=(1.1, 1.2)):
                if not (0.25 <= p["center"][0] <= 1.05):
                    continue
                if not (-0.05 <= p["center"][1] <= 0.75):
                    continue
                if not (-1.0 <= p["center"][2] <= 0.7):
                    continue
                if not (0.18 <= p["w"] <= 0.85 and 0.15 <= p["d"] <= 1.0):
                    continue
                if p["zspan"] > 0.22:
                    continue
                back.append(p)
    return cush, back


def pair_seats(cush, back):
    results = []
    for c in cush:
        aligned = []
        for b in back:
            if abs(b["center"][0] - c["center"][0]) > 0.20:
                continue
            dz = b["center"][2] - c["center"][2]
            if not (-0.75 <= dz <= -0.03):
                continue
            if not (b["bmin"][1] <= c["center"][1] + 0.35
                    and b["bmax"][1] >= c["center"][1] + 0.10):
                continue
            aligned.append(b)
        aligned.sort(key=lambda b: -b["area"])
        score = c["area"] + (aligned[0]["area"] if aligned else 0)
        if c["interiorish"]:
            score += 0.03
        if aligned:
            score += 0.02
        results.append({"cushion": c, "backs": aligned, "score": score})
    results.sort(key=lambda r: -r["score"])
    return results


def _round(v, nd=3):
    return round(float(v), nd)


def serialize_results(vg, results, max_items=8):
    driver = None if vg.driver is None else [_round(x) for x in vg.driver]
    cush, back = find_patches(vg)
    items = []
    for r in results[:max_items]:
        c = r["cushion"]
        b = r["backs"][0] if r["backs"] else None
        items.append({
            "score": _round(r["score"], 4),
            "cushion": {
                "source": c["source"], "area": _round(c["area"], 3),
                "center": [_round(x) for x in c["center"]],
                "w": _round(c["w"]), "d": _round(c["d"]),
                "yspan": _round(c["yspan"]), "interior": bool(c["interiorish"]),
                "bbox": [_round(x) for x in list(c["bmin"]) + list(c["bmax"])],
            },
            "back": None if b is None else {
                "source": b["source"], "area": _round(b["area"], 3),
                "center": [_round(x) for x in b["center"]],
                "w": _round(b["w"]), "h": _round(b["d"]),
                "dz": _round(b["center"][2] - c["center"][2]),
                "normal_z": _round(b["normal"][2]),
            },
            "aligned_backs": len(r["backs"]),
        })
    return {
        "driver": driver,
        "cushion_patches": len(cush),
        "backrest_patches": len(back),
        "candidates": items,
    }


def audit_vehicle(game_dir: Path, xml_rel: str | Path):
    path = Path(xml_rel)
    if not path.is_absolute():
        canonical = fleet_census.normalize_filename(str(xml_rel))
        if not canonical.startswith("data/"):
            canonical = "data/vehicles/" + canonical.lstrip("/")
        resolved = fleet_census.resolve_ci(game_dir, canonical)
        if resolved is None:
            raise FileNotFoundError(f"vehicle XML not found: {xml_rel}")
        path = resolved
    vg = VehicleGeometry(game_dir, path)
    if vg.driver is None:
        return {
            "vehicle": str(path), "driver": None,
            "note": "no playerSkin character anchor mapping; not a standard cab rig",
            "cushion_patches": 0, "backrest_patches": 0, "candidates": [],
        }
    cush, back = find_patches(vg)
    results = pair_seats(cush, back)
    out = serialize_results(vg, results)
    out["vehicle"] = str(path)
    out["i3d"] = str(vg.i3d_path)
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description="Static passenger-seat geometry auditor")
    parser.add_argument("--game-dir", default=os.environ.get("FS25_GAME_DIR"),
                        help="FS25 game install directory (or set FS25_GAME_DIR)")
    parser.add_argument("--vehicle", help="vehicle XML path (data/vehicles/...)")
    parser.add_argument("--json", help="write full candidate JSON to this path")
    parser.add_argument("--top", type=int, default=5, help="candidates to print")
    args = parser.parse_args(argv)
    if not args.game_dir:
        parser.error("game directory not set: pass --game-dir or set FS25_GAME_DIR")

    game_dir = Path(args.game_dir)
    if not game_dir.is_dir():
        print(f"[FAIL] game directory not found: {game_dir}")
        return 1
    if not args.vehicle:
        parser.print_help()
        return 2
    try:
        result = audit_vehicle(game_dir, args.vehicle)
    except Exception as exc:  # noqa: BLE001
        print(f"[FAIL] {args.vehicle}: {exc}")
        return 1
    if args.json:
        Path(args.json).write_text(json.dumps(result, indent=1), encoding="utf-8")
    if result.get("driver") is None:
        print(f"{result['vehicle']}: {result.get('note', 'no driver anchor')}")
        return 0
    print(f"{result['vehicle']} driver={result['driver']} "
          f"cushion_patches={result['cushion_patches']} backrest_patches={result['backrest_patches']}")
    for item in result["candidates"][:args.top]:
        c = item["cushion"]
        b = item["back"]
        line = (f"  score={item['score']:.3f} cushion={c['source']} area={c['area']:.3f} "
                f"center={c['center']} w={c['w']:.2f} d={c['d']:.2f}")
        if b:
            line += (f" | back={b['source']} area={b['area']:.3f} "
                     f"center={b['center']} dz={b['dz']:.2f}")
        else:
            line += " | back=none"
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
