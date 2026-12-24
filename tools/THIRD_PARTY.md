# Third-party notices

## I3DShapesTool

- Upstream: https://github.com/Donkie/I3DShapesTool (MIT License)
- Vendored file: `tools/vendor/I3DCipher.cs` — verbatim copy of the
  `keyConst` table / cipher reference used by `tools/i3d_shapes.py`.
- License copy: `tools/vendor/LICENSE-I3DShapesTool`
- Copyright (c) 2017 Daniel Hultgren. The MIT permission notice is retained
  in `tools/vendor/LICENSE-I3DShapesTool`.

`tools/i3d_shapes.py` is a pure-Python read-only decoder for the FS25
`.i3d.shapes` container/geometry format (v10) with an optional NumPy cipher
path and a pure-Python fallback. It is a keeper tool for offline static
audits and is not packaged into the mod zip.
