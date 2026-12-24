#!/usr/bin/env python3
"""Pure-Python reader for Farming Simulator 25 `.i3d.shapes` files.

Decodes the container cipher and per-shape geometry (positions, normals,
UVs, tangents, skin bindings, material slot names) without the GIANTS
Editor or the game. Read-only; no native libraries required.

Usage:
    python3 tools/i3d_shapes.py <file.i3d.shapes> [--names]
    python3 tools/i3d_shapes.py <file.i3d.shapes> --shape-id N

The stream-cipher key table lives in tools/vendor/I3DCipher.cs (MIT,
vendored from Donkie/I3DShapesTool). See tools/THIRD_PARTY.md.
"""

from __future__ import annotations

import os
import re
import struct
import sys
from functools import lru_cache
from pathlib import Path

VENDOR_CIPHER = Path(__file__).resolve().parent / "vendor" / "I3DCipher.cs"
BLOCK_BYTES = 64
KEY_WORDS = 16
MASK32 = 0xFFFFFFFF

OPT_NORMALS = 0x001
OPT_UV1 = 0x002
OPT_UV2 = 0x004
OPT_UV3 = 0x008
OPT_UV4 = 0x010
OPT_VCOLOR = 0x020
OPT_SKIN = 0x040
OPT_TANGENTS = 0x080
OPT_SINGLE_BLEND = 0x100
OPT_GENERIC = 0x200
OPT_ALL = 0x3FF
UV_OPTIONS = (OPT_UV1, OPT_UV2, OPT_UV3, OPT_UV4)


@lru_cache(maxsize=1)
def load_key_table(path: str | None = None):
    """Load the 4096-word seed key table from the vendored C# source."""
    key_path = Path(path) if path else VENDOR_CIPHER
    text = key_path.read_text(encoding="utf-8-sig")
    match = re.search(r"keyConst\s*=\s*\{(.*?)\}\s*;", text, re.DOTALL)
    if not match:
        raise RuntimeError(f"keyConst table not found in {key_path}")
    values = [int(tok, 16) for tok in re.findall(r"0x[0-9A-Fa-f]{1,8}", match.group(1))]
    if len(values) != 256 * KEY_WORDS:
        raise RuntimeError(f"expected 4096 key words in {key_path}, got {len(values)}")
    return values


def _rol(value: int, bits: int) -> int:
    return ((value << bits) | (value >> (32 - bits))) & MASK32


def _ror(value: int, bits: int) -> int:
    return ((value >> bits) | (value << (32 - bits))) & MASK32


def _shuffle1(k, a, b, c, d):
    k[c] ^= _rol((k[b] + k[a]) & MASK32, 7)
    k[d] ^= _rol((k[c] + k[a]) & MASK32, 9)
    k[b] ^= _rol((k[c] + k[d]) & MASK32, 13)
    k[a] ^= _ror((k[b] + k[d]) & MASK32, 14)


def _shuffle2(k, a, b, c, d):
    k[c] ^= _rol((k[b] + k[a]) & MASK32, 7)
    k[d] ^= _rol((k[b] + k[c]) & MASK32, 9)
    k[a] ^= _rol((k[c] + k[d]) & MASK32, 13)
    k[b] ^= _ror((k[d] + k[a]) & MASK32, 14)


def _process_blocks(words, key):
    """ChaCha-style XOR keystream over uint32 words (symmetric)."""
    block_counter = key[8] | (key[9] << 32)
    for offset in range(0, len(words), KEY_WORDS):
        temp = list(key)
        for _ in range(10):
            _shuffle1(temp, 0x0, 0xC, 0x4, 0x8)
            _shuffle1(temp, 0x5, 0x1, 0x9, 0xD)
            _shuffle1(temp, 0xA, 0x6, 0xE, 0x2)
            _shuffle1(temp, 0xF, 0xB, 0x3, 0x7)
            _shuffle2(temp, 0x3, 0x0, 0x1, 0x2)
            _shuffle2(temp, 0x4, 0x5, 0x6, 0x7)
            _shuffle1(temp, 0xA, 0x9, 0xB, 0x8)
            _shuffle2(temp, 0xE, 0xF, 0xC, 0xD)
        for j in range(KEY_WORDS):
            words[offset + j] ^= (key[j] + temp[j]) & MASK32
        block_counter = (block_counter + 1) & 0xFFFFFFFFFFFFFFFF
        key[8] = block_counter & MASK32
        key[9] = (block_counter >> 32) & MASK32


try:
    import numpy as _np
except Exception:  # pragma: no cover - numpy is optional
    _np = None


def _process_blocks_numpy(data: bytes, seed: int, block_index: int) -> bytes:
    if not data:
        return data
    table = load_key_table()
    padded = data + b"\x00" * ((-len(data)) % BLOCK_BYTES)
    words = _np.frombuffer(padded, dtype="<u4").reshape(-1, KEY_WORDS).copy()
    nblocks = words.shape[0]
    base_key = _np.asarray(table[(seed << 4):(seed << 4) + KEY_WORDS], dtype="<u4")
    keys = _np.tile(base_key, (nblocks, 1))
    counters = _np.arange(block_index, block_index + nblocks, dtype="<u8")
    keys[:, 8] = (counters & 0xFFFFFFFF).astype("<u4")
    keys[:, 9] = (counters >> 32).astype("<u4")
    x = keys.copy()

    def rol(arr, bits):
        return (arr << _np.uint32(bits)) | (arr >> _np.uint32(32 - bits))

    def ror(arr, bits):
        return (arr >> _np.uint32(bits)) | (arr << _np.uint32(32 - bits))

    def s1(a, b, c, d):
        x[:, c] ^= rol(x[:, b] + x[:, a], 7)
        x[:, d] ^= rol(x[:, c] + x[:, a], 9)
        x[:, b] ^= rol(x[:, c] + x[:, d], 13)
        x[:, a] ^= ror(x[:, b] + x[:, d], 14)

    def s2(a, b, c, d):
        x[:, c] ^= rol(x[:, b] + x[:, a], 7)
        x[:, d] ^= rol(x[:, b] + x[:, c], 9)
        x[:, a] ^= rol(x[:, c] + x[:, d], 13)
        x[:, b] ^= ror(x[:, d] + x[:, a], 14)

    with _np.errstate(over="ignore"):
        for _ in range(10):
            s1(0x0, 0xC, 0x4, 0x8)
            s1(0x5, 0x1, 0x9, 0xD)
            s1(0xA, 0x6, 0xE, 0x2)
            s1(0xF, 0xB, 0x3, 0x7)
            s2(0x3, 0x0, 0x1, 0x2)
            s2(0x4, 0x5, 0x6, 0x7)
            s1(0xA, 0x9, 0xB, 0x8)
            s2(0xE, 0xF, 0xC, 0xD)
        words ^= keys + x
    return words.tobytes()[:len(data)]


def process(data: bytes, seed: int, block_index: int = 0) -> bytes:
    """XOR `data` with the keystream for `seed` starting at `block_index`."""
    if _np is not None:
        return _process_blocks_numpy(data, seed, block_index)
    table = load_key_table()
    key = [table[(seed << 4) + i] for i in range(KEY_WORDS)]
    key[8] = block_index & MASK32
    key[9] = (block_index >> 32) & MASK32
    padded = data + b"\x00" * ((-len(data)) % BLOCK_BYTES)
    words = list(struct.unpack(f"<{len(padded) // 4}I", padded))
    _process_blocks(words, key)
    return struct.pack(f"<{len(words)}I", *words)[:len(data)]


def read_header(raw: bytes):
    b0, _b1, b2, b3 = raw[0], raw[1], raw[2], raw[3]
    if b0 >= 4:
        return b0, b2, 4
    if b3 in (2, 3):
        return b3, b2, 4
    raise ValueError(f"unknown .i3d.shapes header {raw[:4].hex()}")


class CipherReader:
    """Stream reader matching the engine's per-read block-counter behavior."""

    def __init__(self, raw: bytes, seed: int):
        self.raw = raw
        self.seed = seed
        self.pos = 0
        self.block = 0

    def read(self, n: int) -> bytes:
        chunk = self.raw[self.pos:self.pos + n]
        if len(chunk) != n:
            raise EOFError(f"wanted {n} bytes at {self.pos}, got {len(chunk)}")
        out = process(chunk, self.seed, self.block)
        self.pos += n
        self.block += (n + BLOCK_BYTES - 1) // BLOCK_BYTES
        return out

    def i32(self) -> int:
        return struct.unpack("<i", self.read(4))[0]


class _Reader:
    """Small little-endian reader over an already-decrypted entity blob."""

    def __init__(self, data: bytes):
        self.data = data
        self.pos = 0

    def take(self, n: int) -> bytes:
        chunk = self.data[self.pos:self.pos + n]
        if len(chunk) != n:
            raise EOFError(f"blob wanted {n} at {self.pos}/{len(self.data)}")
        self.pos += n
        return chunk

    def i32(self): return struct.unpack("<i", self.take(4))[0]
    def u32(self): return struct.unpack("<I", self.take(4))[0]
    def u16(self): return struct.unpack("<H", self.take(2))[0]
    def i16(self): return struct.unpack("<h", self.take(2))[0]
    def f32(self): return struct.unpack("<f", self.take(4))[0]

    def align(self, n: int = 4):
        rem = self.pos % n
        if rem:
            self.take(n - rem)

    def remaining(self) -> int:
        return len(self.data) - self.pos


def decode_entities(path: os.PathLike | str):
    """Decode the container. Returns (version, seed, [(entity_type, data), ...])."""
    raw = Path(path).read_bytes()
    version, seed, header_len = read_header(raw)
    reader = CipherReader(raw[header_len:], seed)
    count = reader.i32()
    if count < 0 or count > 1_000_000:
        raise ValueError(f"bad entity count {count} (wrong header/seed?)")
    entities = []
    for _ in range(count):
        etype = reader.i32()
        size = reader.i32()
        if size < 0 or size > len(raw):
            raise ValueError(f"bad entity size {size}")
        entities.append((etype, reader.read(size)))
    return version, seed, entities


def _read_part_name(r: _Reader):
    name_len = r.i32()
    name = r.take(name_len).decode("ascii", "replace")
    r.align(4)
    shape_id = r.u32()
    return name, shape_id


def parse_shape(data: bytes, version: int, entity_type: int = 1) -> dict:
    """Decode one shape entity blob into geometry + metadata."""
    r = _Reader(data)
    name, shape_id = _read_part_name(r)
    bounding_volume = None
    if entity_type != 5:
        bounding_volume = (r.f32(), r.f32(), r.f32(), r.f32())
    corner_count = r.u32()
    num_subsets = r.u32()
    vertex_count = r.u32()
    options = r.u32()
    no_bind_pose = bool(options & 0x80000000)
    options_low = options & OPT_ALL
    vtx_compression = r.f32() if version >= 9 else None

    subsets = []
    for _ in range(num_subsets):
        subset = {
            "first_vertex": r.u32(),
            "num_vertices": r.u32(),
            "first_index": r.u32(),
            "num_indices": r.u32(),
            "uv_density": [],
        }
        for bit in UV_OPTIONS:
            if options_low & bit:
                subset["uv_density"].append(r.f32())
        subsets.append(subset)

    material_slot_names = []
    if version >= 10:
        for _ in range(num_subsets):
            n = r.u16()
            slot_name = r.take(n).decode("ascii", "replace")
            material_slot_names.append(slot_name)
            r.align(2)
        r.align(4)

    if version == 9:
        r.take(4)

    num_tris = corner_count // 3
    is_u32_indices = vertex_count > 65536
    if is_u32_indices:
        raw_idx = struct.unpack(f"<{num_tris * 3}I", r.take(num_tris * 12))
    else:
        raw_idx = struct.unpack(f"<{num_tris * 3}H", r.take(num_tris * 6))
    triangles = [(raw_idx[i], raw_idx[i + 1], raw_idx[i + 2])
                 for i in range(0, len(raw_idx), 3)]
    r.align(4)

    positions = [struct.unpack("<3f", r.take(12)) for _ in range(vertex_count)]
    normals = None
    if options_low & OPT_NORMALS:
        normals = [struct.unpack("<3f", r.take(12)) for _ in range(vertex_count)]
    tangents = None
    if (options_low & OPT_TANGENTS) and version >= 5:
        tangents = [struct.unpack("<4f", r.take(16)) for _ in range(vertex_count)]
    uvsets = [None, None, None, None]
    for i, bit in enumerate(UV_OPTIONS):
        if options_low & bit:
            if 4 <= version <= 5:
                uvsets[i] = [(u, v) for v, u in
                             (struct.unpack("<2f", r.take(8)) for _ in range(vertex_count))]
            else:
                uvsets[i] = [struct.unpack("<2f", r.take(8)) for _ in range(vertex_count)]
    vertex_colors = None
    if options_low & OPT_VCOLOR:
        vertex_colors = [struct.unpack("<4f", r.take(16)) for _ in range(vertex_count)]
    blend_weights = None
    blend_indices = None
    single_blend_weights = bool(options_low & OPT_SINGLE_BLEND)
    if options_low & OPT_SKIN:
        if not single_blend_weights:
            blend_weights = [struct.unpack("<4f", r.take(16)) for _ in range(vertex_count)]
        n_idx = 1 if single_blend_weights else 4
        raw_blend = r.take(vertex_count * n_idx)
        blend_indices = [tuple(raw_blend[i:i + n_idx])
                         for i in range(0, len(raw_blend), n_idx)]
    generic = None
    if options_low & OPT_GENERIC:
        generic = list(struct.unpack(f"<{vertex_count}f", r.take(vertex_count * 4)))
    attachments = []
    if r.remaining() >= 4:
        try:
            num_att = r.u32()
            if 0 <= num_att < 10000:
                for _ in range(num_att):
                    flags = r.u32()
                    floats = tuple(r.f32() for _ in range(3)) if flags & 4 else None
                    nb = r.i32()
                    attachments.append((flags, floats, r.take(nb)))
        except (EOFError, struct.error):
            attachments = []
    if version == 9 and r.remaining() >= 8 and r.data[r.pos:r.pos + 8] == b"\x00" * 8:
        r.take(8)
    return {
        "name": name,
        "shape_id": shape_id,
        "bounding_volume": bounding_volume,
        "corner_count": corner_count,
        "num_subsets": num_subsets,
        "vertex_count": vertex_count,
        "options": options,
        "options_low": options_low,
        "no_bind_pose": no_bind_pose,
        "vtx_compression": vtx_compression,
        "subsets": subsets,
        "material_slot_names": material_slot_names,
        "triangles": triangles,
        "positions": positions,
        "normals": normals,
        "tangents": tangents,
        "uvsets": uvsets,
        "vertex_colors": vertex_colors,
        "blend_weights": blend_weights,
        "blend_indices": blend_indices,
        "single_blend_weights": single_blend_weights,
        "generic": generic,
        "attachments": attachments,
        "has_skin": bool(options_low & OPT_SKIN),
        "unread_bytes": r.remaining(),
    }


def read_shapes_file(path: os.PathLike | str) -> dict:
    """Decode all shape entities in an .i3d.shapes file.

    Returns {"version", "seed", "shapes": {shape_id: parsed_shape}, "entity_count"}.
    Non-shape entities are skipped.
    """
    version, seed, entities = decode_entities(path)
    shapes = {}
    for etype, data in entities:
        if etype not in (1, 4, 5):
            continue
        try:
            shape = parse_shape(data, version, entity_type=etype)
        except (EOFError, struct.error, ValueError):
            continue
        shapes[shape["shape_id"]] = shape
    return {"version": version, "seed": seed, "shapes": shapes,
            "entity_count": len(entities)}


def _main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    path = argv[1]
    result = read_shapes_file(path)
    shapes = result["shapes"]
    print(f"version={result['version']} seed={result['seed']} "
          f"entities={result['entity_count']} shapes={len(shapes)}")
    if "--shape-id" in argv:
        sid = int(argv[argv.index("--shape-id") + 1])
        shape = shapes.get(sid)
        if shape is None:
            print(f"shape {sid} not found")
            return 1
        print(f"name={shape['name']} id={shape['shape_id']} verts={shape['vertex_count']} "
              f"tris={len(shape['triangles'])} subsets={shape['num_subsets']} "
              f"materials={shape['material_slot_names']} unread={shape['unread_bytes']}")
        return 0
    if "--names" in argv:
        for sid in sorted(shapes):
            s = shapes[sid]
            print(f"{sid:4d} {s['name']:40s} verts={s['vertex_count']:7d} "
                  f"tris={len(s['triangles']):7d} skin={s['has_skin']} "
                  f"mats={[m for m in s['material_slot_names'] if m]}")
        return 0
    bad = sum(1 for s in shapes.values() if s["unread_bytes"])
    print(f"parsed {len(shapes)} shapes, {bad} with unread trailing bytes")
    return 0


if __name__ == "__main__":
    sys.exit(_main(sys.argv))
