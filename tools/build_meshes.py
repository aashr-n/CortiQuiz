"""Build the app's binary brain meshes (`.cqmesh`) from the atlas VTK models.

The app bundles one `.cqmesh` file per brain structure it renders, in
CortiQuizSwift/CortiQuizSwift/BrainModels (loaded by MeshLoader.swift). Muscles, skin and
the duplicate models the atlas JSON never references are not bundled.

`.cqmesh` format (little-endian, read by `MeshFile` in MeshLoader.swift):

    offset  size      field
    0       4         magic b"CQMS"
    4       2         version (1)
    6       2         flags: bit 0 set = 16-bit indices, clear = 32-bit
    8       4         vertex count V
    12      4         index count I (3 per triangle)
    16      12 V      positions, float32 x y z (atlas millimetres, same as the VTK points)
    16+12V  12 V      unit vertex normals, float32 x y z
    16+24V  2 I / 4 I triangle vertex indices, counter-clockwise front faces

Normals are smooth, area-weighted vertex normals of the triangles (the sum of the
cross products of every triangle that uses the vertex, normalized), so the rim glow and
lighting shade the surfaces smoothly. Vertex order and triangles are exactly the VTK
points and triangulated strips/polygons.

Usage:
    python3 tools/build_meshes.py              # VTK -> .cqmesh for every used model
    python3 tools/build_meshes.py --check      # verify the bundled files against the VTK
    python3 tools/build_meshes.py --from-obj DIR   # convert OBJ files (v / f only) instead
    python3 tools/build_meshes.py --use-vtk    # triangulate with the `vtk` package

Only numpy is required: the legacy VTK reader below triangulates strips exactly like
vtkTriangleFilter. `--use-vtk` (pip install vtk) runs VTK's own reader and filter
instead, as a cross-check.
"""

import json
import os
import struct
import sys

import numpy as np

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VTK_DIR = os.path.join(REPO, "brainAtlas2017-01", "models")
OUT_DIR = os.path.join(REPO, "CortiQuizSwift", "CortiQuizSwift", "BrainModels")
ATLAS_JSON = os.path.join(REPO, "CortiQuizSwift", "CortiQuizSwift", "atlasStructure.json")

EXTENSION = ".cqmesh"
MAGIC = b"CQMS"
VERSION = 1
FLAG_UINT16_INDICES = 1
HEADER = struct.Struct("<4sHHII")


# MARK: - Which models the app uses


def is_brain_model(name):
    """Mirrors BrainStructure.isBrainStructure: no skin (Model_3_*) or muscles (Model_4001-4100)."""
    if name.startswith("Model_3_"):
        return False
    parts = name.split("_")
    if len(parts) >= 2 and parts[1].isdigit() and 4001 <= int(parts[1]) <= 4100:
        return False
    return True


def used_models(atlas_json=ATLAS_JSON):
    """Model base names (no extension) of the non-group brain structures, as AtlasLoader maps them."""
    with open(atlas_json) as f:
        entries = json.load(f)
    sources = {
        e["@id"]: os.path.splitext(os.path.basename(e["source"]))[0]
        for e in entries
        if e.get("@type") == "DataSource" and "source" in e
    }
    names = set()
    for e in entries:
        if e.get("@type") != "Structure":
            continue
        for selector in e.get("sourceSelector", []):
            kind = selector.get("@type")
            kinds = kind if isinstance(kind, list) else [kind]
            if any("Geometry" in (k or "") for k in kinds) and selector.get("dataSource"):
                name = sources.get(selector["dataSource"])
                if name and is_brain_model(name):
                    names.add(name)
                break
    return sorted(names)


# MARK: - Readers


def read_vtk(path):
    """Points (float32, N×3) and triangles (uint32, T×3) of a legacy VTK POLYDATA file.

    Polygons come first, then strips, as vtkTriangleFilter emits them. Strip triangles
    alternate their vertex order so they all keep the strip's facing.
    """
    with open(path, "rb") as f:
        data = f.read()
    pos = 0

    def line():
        nonlocal pos
        end = data.index(b"\n", pos)
        text = data[pos:end].decode("ascii").strip()
        pos = end + 1
        return text

    if not line().startswith("# vtk DataFile"):
        raise ValueError(f"{path}: not a legacy VTK file")
    line()  # title
    encoding = line().upper()
    if encoding not in ("BINARY", "ASCII"):
        raise ValueError(f"{path}: unknown encoding {encoding}")
    binary = encoding == "BINARY"
    if line().upper() != "DATASET POLYDATA":
        raise ValueError(f"{path}: not POLYDATA")

    def values(count, dtype):
        nonlocal pos
        if binary:
            size = count * np.dtype(dtype).itemsize
            out = np.frombuffer(data, dtype=np.dtype(dtype).newbyteorder(">"), count=count, offset=pos)
            pos += size
            return out.astype(dtype)
        out = []
        while len(out) < count:
            out.extend(line().split())
        return np.array(out[:count], dtype=dtype)

    points = None
    cells = {}
    while pos < len(data):
        text = line()
        if not text:
            continue
        words = text.split()
        keyword = words[0].upper()
        if keyword == "POINTS":
            n = int(words[1])
            dtype = {"float": np.float32, "double": np.float64}[words[2].lower()]
            points = values(n * 3, dtype).reshape(n, 3).astype(np.float32)
        elif keyword in ("VERTICES", "LINES", "POLYGONS", "TRIANGLE_STRIPS"):
            if len(words) >= 3 and words[1].upper() == "OFFSETS":
                raise ValueError(f"{path}: VTK 5 cell layout is not supported")
            size = int(words[2])
            cells[keyword] = values(size, np.int32)
        elif keyword in ("POINT_DATA", "CELL_DATA"):
            break  # normals, scalars, field data: not needed
        else:
            raise ValueError(f"{path}: unexpected section {text!r}")
    if points is None:
        raise ValueError(f"{path}: no POINTS")

    triangles = []
    polys = cells.get("POLYGONS")
    i = 0
    while polys is not None and i < len(polys):
        n = polys[i]
        ids = polys[i + 1:i + 1 + n]
        if n != 3:
            raise ValueError(f"{path}: {n}-sided polygon; only triangles are supported")
        triangles.append(tuple(ids))
        i += 1 + n
    strips = cells.get("TRIANGLE_STRIPS")
    i = 0
    while strips is not None and i < len(strips):
        n = strips[i]
        ids = strips[i + 1:i + 1 + n]
        for k in range(n - 2):
            if k % 2:
                triangles.append((ids[k + 1], ids[k], ids[k + 2]))
            else:
                triangles.append((ids[k], ids[k + 1], ids[k + 2]))
        i += 1 + n
    return points, np.array(triangles, dtype=np.uint32).reshape(-1, 3)


def read_vtk_with_vtk(path):
    """Same as read_vtk, using VTK's own reader and vtkTriangleFilter (pip install vtk)."""
    import vtk
    from vtk.util.numpy_support import vtk_to_numpy

    reader = vtk.vtkPolyDataReader()
    reader.SetFileName(path)
    triangles = vtk.vtkTriangleFilter()
    triangles.SetInputConnection(reader.GetOutputPort())
    triangles.Update()
    mesh = triangles.GetOutput()
    points = vtk_to_numpy(mesh.GetPoints().GetData()).astype(np.float32)
    ids = vtk.vtkIdList()
    polys = mesh.GetPolys()
    polys.InitTraversal()
    out = []
    while polys.GetNextCell(ids):
        if ids.GetNumberOfIds() == 3:
            out.append([ids.GetId(k) for k in range(3)])
    return points, np.array(out, dtype=np.uint32).reshape(-1, 3)


def read_obj(path):
    """Points and triangles of a minimal OBJ (`v x y z` / `f a b c`, 1-based, no slashes)."""
    points, triangles = [], []
    with open(path) as f:
        for text in f:
            words = text.split()
            if not words:
                continue
            if words[0] == "v":
                points.append([float(w) for w in words[1:4]])
            elif words[0] == "f":
                if len(words) != 4:
                    raise ValueError(f"{path}: non-triangle face {text.strip()!r}")
                triangles.append([int(w.split("/")[0]) - 1 for w in words[1:4]])
    p = np.array(points, dtype=np.float64)
    p32 = p.astype(np.float32)
    if not np.array_equal(p32.astype(np.float64), p):
        raise ValueError(f"{path}: coordinates are not exact float32 values")
    return p32, np.array(triangles, dtype=np.uint32).reshape(-1, 3)


# MARK: - Normals and the binary format


def vertex_normals(points, triangles):
    """Area-weighted smooth vertex normals (float32, N×3). Unused vertices get +Z."""
    p = points.astype(np.float64)
    t = triangles.astype(np.int64)
    face = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    acc = np.zeros_like(p)
    for k in range(3):
        np.add.at(acc, t[:, k], face)
    length = np.linalg.norm(acc, axis=1)
    normals = np.tile(np.array([0.0, 0.0, 1.0]), (len(p), 1))
    ok = length > 0
    normals[ok] = acc[ok] / length[ok, None]
    return normals.astype(np.float32)


def encode(points, triangles):
    points = np.ascontiguousarray(points, dtype="<f4")
    triangles = np.asarray(triangles)
    if len(triangles) and int(triangles.max()) >= len(points):
        raise ValueError("triangle index out of range")
    small = len(points) <= 0x10000
    indices = np.ascontiguousarray(triangles.reshape(-1), dtype="<u2" if small else "<u4")
    normals = np.ascontiguousarray(vertex_normals(points, triangles), dtype="<f4")
    header = HEADER.pack(MAGIC, VERSION, FLAG_UINT16_INDICES if small else 0, len(points), len(indices))
    return header + points.tobytes() + normals.tobytes() + indices.tobytes()


def decode(blob):
    """(points, normals, triangles) of a .cqmesh blob; raises ValueError if it's malformed."""
    if len(blob) < HEADER.size:
        raise ValueError("truncated header")
    magic, version, flags, v, i = HEADER.unpack_from(blob)
    if magic != MAGIC or version != VERSION or i % 3:
        raise ValueError(f"bad header {magic!r} v{version} indices={i}")
    width = 2 if flags & FLAG_UINT16_INDICES else 4
    expected = HEADER.size + 24 * v + width * i
    if len(blob) != expected:
        raise ValueError(f"size {len(blob)} != {expected}")
    o = HEADER.size
    points = np.frombuffer(blob, dtype="<f4", count=3 * v, offset=o).reshape(v, 3)
    normals = np.frombuffer(blob, dtype="<f4", count=3 * v, offset=o + 12 * v).reshape(v, 3)
    indices = np.frombuffer(blob, dtype="<u2" if width == 2 else "<u4", count=i, offset=o + 24 * v)
    if i and int(indices.max()) >= v:
        raise ValueError("index out of range")
    return points, normals, indices.astype(np.uint32).reshape(-1, 3)


# MARK: - Commands


def source_path(name, from_obj):
    return os.path.join(from_obj, name + ".obj") if from_obj else os.path.join(VTK_DIR, name + ".vtk")


def load_source(name, from_obj, use_vtk):
    path = source_path(name, from_obj)
    if from_obj:
        return read_obj(path)
    return read_vtk_with_vtk(path) if use_vtk else read_vtk(path)


def build(names, from_obj, use_vtk):
    os.makedirs(OUT_DIR, exist_ok=True)
    for name in names:
        points, triangles = load_source(name, from_obj, use_vtk)
        blob = encode(points, triangles)
        with open(os.path.join(OUT_DIR, name + EXTENSION), "wb") as f:
            f.write(blob)
    stale = sorted(set(os.listdir(OUT_DIR)) - {n + EXTENSION for n in names})
    print(f"Wrote {len(names)} meshes to {os.path.relpath(OUT_DIR, REPO)}")
    for s in stale:
        print(f"  not used by the app (delete it?): {s}")


def check(names, from_obj, use_vtk):
    """Every used model is bundled, decodes, and matches its source exactly."""
    failures = 0
    bundled = {f for f in os.listdir(OUT_DIR) if f.endswith(EXTENSION)}
    expected = {n + EXTENSION for n in names}
    for f in sorted(expected - bundled):
        print(f"MISSING {f}")
        failures += 1
    for f in sorted(bundled - expected):
        print(f"UNUSED  {f}")
        failures += 1
    for f in sorted(os.listdir(OUT_DIR)):
        if not f.endswith(EXTENSION):
            print(f"STRAY   {f}")
            failures += 1
    triangles_total = 0
    for name in names:
        path = os.path.join(OUT_DIR, name + EXTENSION)
        if not os.path.exists(path):
            continue
        with open(path, "rb") as f:
            blob = f.read()
        try:
            points, normals, triangles = decode(blob)
        except ValueError as e:
            print(f"BAD     {name}: {e}")
            failures += 1
            continue
        src_points, src_triangles = load_source(name, from_obj, use_vtk)
        problems = []
        if not np.array_equal(points, src_points):
            problems.append("positions differ")
        if not np.array_equal(triangles, src_triangles):
            problems.append("triangles differ")
        if not np.array_equal(normals, vertex_normals(src_points, src_triangles)):
            problems.append("normals differ")
        if not np.allclose(np.linalg.norm(normals, axis=1), 1, atol=1e-5):
            problems.append("normals not unit length")
        if blob != encode(src_points, src_triangles):
            problems.append("not byte-identical to a fresh encode")
        if problems:
            print(f"DIFF    {name}: {', '.join(problems)}")
            failures += 1
        triangles_total += len(triangles)
    source = "OBJ" if from_obj else ("vtk package" if use_vtk else "VTK")
    print(f"Checked {len(names)} meshes ({triangles_total:,} triangles) against {source}: "
          + ("OK" if failures == 0 else f"{failures} problem(s)"))
    return failures == 0


def main():
    args = sys.argv[1:]
    from_obj = None
    if "--from-obj" in args:
        from_obj = args[args.index("--from-obj") + 1]
    use_vtk = "--use-vtk" in args
    names = used_models()
    if "--check" in args:
        sys.exit(0 if check(names, from_obj, use_vtk) else 1)
    build(names, from_obj, use_vtk)


if __name__ == "__main__":
    main()
