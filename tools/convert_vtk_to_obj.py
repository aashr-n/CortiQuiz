"""Export the SPL/PNL/NAC atlas VTK models as plain OBJ files, for inspecting them in
other 3D tools.

The app no longer bundles OBJ files: it ships binary `.cqmesh` meshes built by
tools/build_meshes.py, which also reads the VTK files directly. The OBJs written here
(`v x y z` / `f a b c`, no normals) hold exactly the same vertices and triangles.

The atlas stores each surface as VTK triangle *strips* (or triangles). vtkOBJWriter drops
strips, which is why an early conversion produced OBJs with vertices but no faces; both
readers used here triangulate first.

Usage:
    python3 tools/convert_vtk_to_obj.py OBJ_DIR [--all] [--use-vtk]

Writes the models the app uses (or every atlas model with --all) into OBJ_DIR. Needs only
numpy; --use-vtk reads with the `vtk` package (pip install vtk) instead.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_meshes  # noqa: E402


def write_obj(points, triangles, obj_path):
    name = os.path.splitext(os.path.basename(obj_path))[0]
    lines = [f"# {name}"]
    # repr of a float32 widened to float64 round-trips exactly.
    lines += [f"v {x!r} {y!r} {z!r}" for x, y, z in points.astype(float).tolist()]
    lines += [f"f {a + 1} {b + 1} {c + 1}" for a, b, c in triangles.tolist()]
    with open(obj_path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.exit(__doc__)
    out_dir = args[0]
    use_vtk = "--use-vtk" in sys.argv
    os.makedirs(out_dir, exist_ok=True)

    if "--all" in sys.argv:
        names = sorted(f[:-4] for f in os.listdir(build_meshes.VTK_DIR) if f.endswith(".vtk"))
    else:
        names = build_meshes.used_models()
    for name in names:
        points, triangles = build_meshes.load_source(name, None, use_vtk)
        write_obj(points, triangles, os.path.join(out_dir, name + ".obj"))
    print(f"Wrote {len(names)} OBJ files to {out_dir}")


if __name__ == "__main__":
    main()
