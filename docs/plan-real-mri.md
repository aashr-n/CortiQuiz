# Plan: real MRI in the MRI modes

Status: planned, not started.

## Goal

The MRI Slicer and MRI Quiz currently show cross-sections of the 3D models, filled with atlas colors. They will show real grayscale T1/T2 slices with the atlas labels drawn over them. Tap-picking and quiz slice selection become voxel lookups.

## Data (checked 2026-11-30)

| File | Size | Format |
|---|---|---|
| `volumes/imaging/A1_grayT1-1mm_resample.nrrd` | 8.9 MB | 256³ int16, gzip, 1 mm, values −122…2126 |
| `volumes/imaging/A1_grayT2-1mm_resample.nrrd` | 6.4 MB | 256³ int16, gzip, 1 mm |
| `volumes/labels/hncma-atlas.nrrd` | 0.5 MB | 256³ int16, gzip, 1 mm, 313 labels |

- **Axes.** Both files are LPS, with voxel axis i → posterior, j → inferior, k → left. The data is stored k-major: `vol[k][j][i]`.
- **Origins.** The scans start at (−127.5, −127.5, 127.5); the label map starts at (−128, −128, 128). The two grids are offset by half a voxel, so align them explicitly and never assume shared indices.
- **Label IDs equal the model numbers.** For example, `Model_12_left_putamen` is label 12.
- **The meshes are in RAS.** To look up a voxel from a mesh coordinate, negate x and y. Checked: the left putamen and right hippocampus mesh centroids land on labels 12 and 53, and about 50% of surface vertices hit their own label, as expected on a boundary.
- **22 app structures have no voxels.** These are the sulci (11 names), which are surfaces, not volumes.
- **10 structures are under 60 voxels.** These include the hypothalamic subdivisions, subthalamic nuclei and mammillothalamic tracts. The slice-table threshold drops them naturally.

## Pipeline (offline, Python + numpy): `tools/build_volumes.py`

1. Decompress the files. Move the label map onto the scan grid, nearest-neighbor with the half-voxel shift.
2. Reorder the axes to RAS (x = R, y = A, z = S), so each slicing axis is one array axis.
3. Crop to the head's bounding box plus a margin. Keep the skull: real scans have it.
4. **Intensity.** Window each scan to uint8 at the 1st–99.5th percentiles inside the brain mask. Store the window, so the UI can expose brightness and contrast later.
5. **Labels.** Remap the labels the app uses to uint8 (≤ 255 used) and write the remap table. Anything else becomes 0.
6. **Slice tables.** For each label, axis and slice, record the pixel area and extent. Keep slices where area ≥ ~30 px and extent ≥ 4 px, the equivalent of today's "≥ 10 pt on screen" rule. Also store each label's best slice per axis and its in-plane centroid. This replaces `SliceClassifier`'s runtime mesh-intersection pass with a lookup.
7. **Output.** Write raw arrays compressed with raw DEFLATE, which Apple's `Compression` framework decodes as `COMPRESSION_ZLIB`. Python writes it with `zlib.compressobj(wbits=-15)`. Add a JSON header with dimensions, spacing, the RAS origin, the label remap and per-file byte counts.
   - Expected bundle cost: about 4–6 MB.
   - Expected runtime memory: about 25 MB decompressed.
8. **Python tests.**
   - The centroid of each deep nucleus mesh maps to its own label at least 90% of the time.
   - A round trip of the stored arrays reproduces the source.
   - Every app structure is either in the slice tables or on an explicit exclusion list.

## Runtime (Swift)

1. **`VolumeStore`** (nonisolated, Sendable). It loads and decompresses once, off the main thread, and exposes:
   - `label(atRAS:) -> UInt8`
   - `slice(axis:index:) -> (gray, labels, width, height)`, a strided copy taking well under 1 ms at these sizes
   - mapping from the remapped label to structure IDs, via the model number in each structure's filename
2. **`SliceImage`.** Turns a gray slice into a `CGImage`. Labels go on a separate overlay layer: outlines wherever a neighboring pixel's label differs, plus an optional translucent fill for the target or selection. Scale the gray layer with smooth interpolation and the overlay with nearest-neighbor, so edges stay crisp. Merged items (such as cerebellar lobules) union their labels.
3. **Display convention.** Use radiological convention by default for axial and coronal (patient left on screen right), with a setting to flip. Label the orientation (R/L, A/P, S/I) on the frame.
4. **Picking.** Tap → image point → voxel → label → structure. This replaces the GPU readback in `SliceRenderer.structureIndex(at:)`.
5. **What stays.** The mini brain and its slice plane, unchanged. The 3D modes keep using the meshes.
6. **Sulci.** Sulci have no voxels. In v1, leave them out of the MRI modes. In v2, draw them as lines from mesh–plane intersection, reusing the current slicing math.

## Mode changes

- **MRI Slicer**
  - T1/T2 toggle
  - Overlay: off / outlines / fill
  - Tap to identify
  - Slice slider in 1 mm steps (array indices)
- **MRI Quiz**
  - Grayscale slice with a pulsing outline on the target.
  - Optional hard mode: an arrow at the target's centroid, with no outline.
  - Distractors come from labels present on the same slice, not just the same axis.
  - Slice choice comes from the precomputed tables, with zero load-time cost.
- **Find it on MRI.** Tap the named structure on a slice. This is trivial once picking is a voxel lookup, and follows naturally from the 3D Find-it mode.

## What gets deleted

- `SliceRenderer`'s cut-shader snapshot path, for the MRI modes only.
- `SliceClassifier` and `SliceCandidateCache`.
- The MRI-only mesh loading that MRI modes do on open, which makes the MRI modes load much faster. Only the mini brain still needs meshes.

## Risks

- **Labels and meshes disagree slightly.** The meshes are smoothed. Each mode uses a single source (voxels or meshes), so users never see both at once.
- **Lower resolution.** 1 mm voxels look softer than the current vector cuts. Use smooth upscaling for the scan and keep the overlay sharp.
- **Tiny structures** (< 60 voxels) almost never meet the slice threshold. They drop out of the MRI Quiz, and the Python test lists them explicitly.

## Order of work

1. Pipeline and Python tests.
2. `VolumeStore` and Swift tests: header parsing, RAS↔voxel round trip, putamen centroid → label 12.
3. Slicer UI.
4. MRI Quiz rewired to the tables.
5. Find it on MRI.
6. Remove the old mesh-cut path.
