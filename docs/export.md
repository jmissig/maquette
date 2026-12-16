# Export a building for Pocket Maquette

The app opens the exterior and shared stages plus optional ground in the authored orthographic frame. The viewer attaches ground first, then exterior and shared, skipping missing stages and deferring interior. It checks each payload against the original manifest before attachment. No sky, seasonal layers or publishing step is implied. Use the same registered authoring assembly for both native and web. Keep property-specific corrections with the model; keep export code, validation and this contract together here.

## One geometry path, two consumers

1. Resolve the source revision and linked libraries under the property’s authoring instructions. Preserve the survey frame, artist overrides and approved visibility. Record the exact revision and reference camera in a private handoff. A working web export is a comparison, not the master.
2. Export self-contained, full-precision GLB 2 stages. Embedded images avoid missing sibling resources during document access. Keep normal maps; omit blanket tangents because the pinned SceneSprockets loader generates MikkTSpace tangents for normal-mapped primitives. Compact the UV sets actually sampled per material into slots 0 and 1 by reassigning accessor references, never guessing that UV0 looks right. Reject unrepresentable materials. This pass targets Blender's ordinary PBR output, not arbitrary GLBs.
3. Load the GLBs into MetalSprocketsGLTF then SceneSprocketsPBR. Preserve the original transforms when attaching roots. Do not fit each stage separately. An optional web adapter can reuse the **same geometry, image data and camera math**; generate its own stage manifest, hashes, visibility metadata, shared image extraction and compression downstream. Do not install these files over a live web package: the web viewer also needs grade, season, terrain, sky and section semantics. No web export depends on a running native app.
4. Measure before introducing another representation. The largest payload here is geometry, not images. Next split always-visible vs detail geometry, preserve instancing, and measure decoded memory and first frame on iPad. Compare Meshopt with the matching decoder enabled only after baseline visual checks. Compression on disk is not a memory budget. Consider external content-addressed images when measured duplication warrants the resource resolver.

## Run from the repository root

Use Blender with its bundled glTF exporter, Python 3, SwiftPM and Xcode with the matching Metal toolchain. Set BLENDER to the Blender executable. Use a new private working directory each time. The synthetic fixture needs no model files:

```sh
work=$(mktemp -d)
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture.py -P Tools/export.py -- "$work/Test.maquette" Camera Collection
python3 Tools/check.py "$work/Test.maquette"
swift run --package-path Tools/SceneCheck SceneCheck "$work/Test.maquette"/*.glb
```

For a registered building, set SOURCE to the .blend file and OPENING to an unshifted orthographic camera. Supply exact top-level building collections (not the whole scene). Example collection names for the current Smallest assembly:

```sh
"$BLENDER" -b --factory-startup --disable-autoexec "$SOURCE" --python-exit-code 1 \
  -P Tools/export.py -- "$work/Study.maquette" "$OPENING" \
  "01 Klopf converted" "04 Cabin dressing"
python3 Tools/check.py "$work/Study.maquette"
swift run --package-path Tools/SceneCheck SceneCheck "$work/Study.maquette"/*.glb
```

Review Blender warnings separately, particularly multiple source images feeding a sampler. The exporter neither saves Blender changes nor overwrites existing packages. A failed run can leave an incomplete directory. Use only trusted local candidates with SceneCheck; it is not a sandbox for arbitrary files.

## Optional ground

Append `--ground Tools/fixture-ground.json` to the synthetic Blender command to exercise
a sloped surface, rotated cut and contrasting sides. Omit the flag to test the building alone.
For a real assembly, use a **private** JSON recipe in the same shape:

- `meshes`: unique exact mesh object names in the registered assembly. Select the reviewed
  full grade, including the proposed approach exactly once. Exclude alternate grades, duplicate
  roads, vegetation and scenery. Do not include these objects in building collections.
- Optional `block`: clip static terrain copies to a square in Blender world XY. Specify
  `center` [x, y], `width` and `bottom` in metres, and optional `rotation` in degrees
  counterclockwise from +X. `edgeColor` and optional `colors` (keyed by original material
  name) use linear RGB. For different surfaces sharing a single painted atlas, optional
  `surfaces` entries such as `{"name":"Paving","meshes":["Road"],"color":[0.2,0.2,0.2]}`
  override every material on the named meshes. Buried geometry below the base is trimmed.
  The sides are a display treatment, not a watertight solid.
  Omit the block to keep the complete selection and its materials.
- Optional `diffusePaint`: exact exported names of emission-only landscape textures that
  should receive daylight as matte base color. Do not use on lights, materials replaced by
  the block, or paint containing baked shadows that would be lit twice.

Review any geometry repairs reported on working copies. Compare both deck footprints,
stairs, road joins and driveway contact in the exported geometry, then inspect matched
close and wide frames. Keep local corrections and selection lists with private staging
artifacts; do not alter linked libraries or promote a comparison automatically.

## Draft manifest v1

Read manifest.json last in the export process, first in the viewer. Geometry is metres, right-handed glTF Y-up, Blender (x,y,z) → (x,z,−y). opening.cameraToWorld is a row-major 4×4 matrix acting on column vectors, local forward −Z and up +Y. width and height give the orthographic frame in metres. Each stages entry has a unique id, file (id plus .glb), sha256 and meshNodes. Require at least one exterior or shared stage. Optional ground uses the same coordinates and never defines a separate camera fit. Include shared in both views; combine it with exterior outside or interior inside, not both alternatives together.

Only render-enabled meshes from the requested collections participate. The current input adapter maps skin68 site/both/rooms to exterior/shared/interior; missing means both. This legacy tag is not a runtime requirement. Export no arbitrary custom properties. Before adding picking, explicitly whitelist stable authored IDs and semantic layers; neither Blender display names nor node order is a persistent ID. Before full document support add origin/north, bounds, revision, resource policy and required-stage semantics. Keep private paths out of public manifests.

## Evidence and remaining checks

On 2026-12-16 the registered Smallest building with Pin 1 exported 283 exterior, 1,028 shared and 267 interior mesh nodes. SceneSprockets 21adc34 / MetalSprockets 58d163a imported 283 / 1,283 / 267 primitive instances on Mac without loader or graph warnings. Mesh nodes and material-split primitives differ. Three.js GLTFLoader parsed the same primitive counts with image decoding stubbed, not a browser visual test. Repeated Blender runs varied slightly in UV floats; SHA-256 identifies an artifact, not semantic equality.

Compare matched overview, close timber and room-through-window frames before accepting fidelity. Check deck clearance and finishes, driveway/terrain contact, trees and winter separately against reviewed revisions. Do not promote until downstream-only corrections have been reconciled. Run actual app builds and physical iPad checks separately; compare the app and SceneCheck lockfiles when updating development branches.


## Native reader checks

Run from the repository root:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/PackageReader.swift Tools/test-reader.swift -o "$work/reader-tests"
"$work/reader-tests"
```

On Mac, open the synthetic package and a registered building via Finder or Open Model. Verify that replacing a document during loading never shows the previous result. A bad hash should offer Retry and allow another document. Confirm the real Files handoff, deferred iCloud downloads and memory usage on iPad separately. Local checks exercise neither signed sandbox behavior nor cloud hydration.

## Matched lighting reviews

The Debug Mac executable can render one 2560 × 1440 PNG without capturing the desktop.
Set APP to the built .app path and MODEL to a local .maquette package. Use a fresh output path.

```sh
"$APP/Contents/MacOS/Pocket Maquette" --render-model "$MODEL" "$work/opening.png"
```

The capture uses the same building graph, lighting, antialiasing, shadows and opening projection
as the interactive view at reset zoom. It does not test input, view presentation, device memory
or frame rate. Compare equal camera matrices, orthographic extents, aspect ratios, payload hashes
and pixel dimensions. Change only a staged copy's opening for close-ups. Record differences in
light rigs; a building-only WebGL control is not a screenshot of a full neighborhood.

The default daylight is an illustrative miniature studio with sky and ground reflections, not a
simulation of site-local sun position. Preserve authored material values when changing the rig.
Inspect roof seams, window visibility, balcony shadows and stairs at full resolution.
