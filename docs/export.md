# Export a building for Pocket Maquette

The app opens the exterior and shared stages plus optional ground in the authored orthographic frame. The viewer attaches ground, rim, exterior, shared, neighborhood, surround and plants in that order, skipping missing stages and deferring interior. It checks each payload against the original manifest before attachment. No sky, seasonal layers or publishing step is implied. Use the same registered authoring assembly for both native and web. Keep property-specific corrections with the model; keep export code, validation and this contract together here.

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

For a registered building, set SOURCE to the .blend file and OPENING to an unshifted orthographic camera. Supply exact top-level building collections (not the whole scene). Example collection names for a building assembly:

```sh
"$BLENDER" -b --factory-startup --disable-autoexec "$SOURCE" --python-exit-code 1 \
  -P Tools/export.py -- "$work/Study.maquette" "$OPENING" \
  "Architecture" "Furnishings"
python3 Tools/check.py "$work/Study.maquette"
swift run --package-path Tools/SceneCheck SceneCheck "$work/Study.maquette"/*.glb
```

Review Blender warnings separately, particularly multiple source images feeding a sampler. The exporter neither saves Blender changes nor overwrites existing packages. A failed run can leave an incomplete directory. Use only trusted local candidates with SceneCheck; it is not a sandbox for arbitrary files.

## Property recipes

Keep a **private, versioned JSON recipe per composition** with the source handoff. The
recipe is a build input, not the document manifest. The version numbers are independent.
Use [the synthetic recipe](../Tools/fixture-recipe.json) as a runnable example:

```sh
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture.py -P Tools/export.py -- "$work/Parcel.maquette" --recipe Tools/fixture-recipe.json
python3 Tools/check.py "$work/Parcel.maquette"
```

For real data replace `-P Tools/fixture.py` with the registered .blend path and use the
property's recipe. Don't mix `--recipe` with the individual camera/collection/metadata
arguments. Run the same native checks as above.

- Record the approved revision, coordinate controls, exact scene, references and local
  corrections in the private handoff. Resolve authority per feature: measured registration,
  designed changes, observed conditions and display treatments are distinct. Never combine
  historical and current terrain, or infer approval from a newer modification date.
- Optional `scene` is an assertion about the active Blender scene. Only that scene exports.
  Use world metres regardless of display units; never recenter individual layers. Do not
  assume a plan axis is geographic north or the vertical datum is sea level.
- `camera`: an unshifted orthographic camera name, or a temporary orthographic frame
  with `eye` and `target` in Blender XYZ and `width`, `height` in metres. A review
  perspective or floor-plan close-up is not an opening view. Supply optional `frontYaw`
  and `floors` in document coordinates as described below. Omit uncertain metadata.
- `building`: assign exact top-level collection names to `exterior`, `shared`,
  `interior` or the legacy `skin68` tag adapter. Only render-enabled mesh objects under
  render-enabled collections participate. Reject duplicate ownership. Select approved
  content explicitly: exclude alternatives, trial assemblies, evidence, lights and review
  helpers. Non-mesh details (e.g. curves) require a reviewed conversion before inclusion.
  Collection membership controls residency, **not** floor visibility. Preserve room,
  category, assembly and part semantics in the source for future object-level removal;
  don't use generated node names as IDs or copy arbitrary metadata into the package.
- `ground`: optional local surface and display base together, not a required shape.
  Keep approach and crossing roads with the surface. Leave neighborhood, distant
  context and planting out of this stage. See below.
- `choices`: optional [two-state model choices](#model-choices). Use the same object
  and assembly IDs as the exported building; locations and pivots are in document metres.
- `locations`: optional [saved camera locations](#saved-camera-locations). The exporter
  copies these directly into the manifest. Unlike the opening camera recipe, use
  document coordinates, not Blender XYZ.

### Replacing only the site

When a registered alternative has the correct ground but a partial or outdated building,
use only its ground. Supply a recipe with `version`, `camera`, optional `scene` and
`ground`, but no building or document overrides:

```sh
"$BLENDER" -b --factory-startup --disable-autoexec "$SITE_SOURCE" --python-exit-code 1 \
  -P Tools/export.py -- "$work/Local.maquette" --recipe "$SITE_RECIPE" --building-from "$BASE"
python3 Tools/check.py "$work/Local.maquette"
```

The exporter checks the base package and matching camera pose **and** extents, replaces
ground rather than stacking grades, and copies all other payloads with verified hashes.
The original opening, front direction and floor list survive. Matching a camera is a
guard, not proof of registration: compare common control points and contacts too.

### Two different source patterns

- **Multi-file site:** combine the registered building with its authored ground
  and section. Check for duplicate roads, painted shadows and soil breaking
  through the surface. Don't stack full and clipped terrain.
- **Single parcel:** verify the source revision, datum and units. Select the
  approved building and landscape collections; exclude design alternatives
  and room review scenes. Verify whole-object roof removal separately.

## Optional ground

Append `--ground Tools/fixture-ground.json` to the synthetic Blender command to exercise
a sloped surface, rotated cut and contrasting sides. Omit the flag to test the building alone.
For a real assembly, use a **private** JSON recipe in the same shape:

- `meshes`: unique exact mesh object names in the registered assembly. Select the reviewed
  grade, including the proposed approach exactly once. Exclude alternate grades, duplicate
  roads, vegetation and scenery. Do not include these objects in building collections.
- Prefer already authored extents. Optional `finishes` applies the `colors` and
  `surfaces` rules below to temporary static mesh copies without cutting a new edge.
  Mutually exclusive with `block`.
- Optional study-only `block`: clip static terrain copies to a square in Blender world XY. Specify
  `center` [x, y], `width` and `bottom` in metres, and optional `rotation` in degrees
  counterclockwise from +X. `edgeColor` and optional `colors` (keyed by original material
  name) use linear RGB. For different surfaces sharing a single painted atlas, optional
  `surfaces` entries such as `{"name":"Paving","meshes":["Road"],"color":[0.2,0.2,0.2]}`
  override every material on the named meshes. Buried geometry below the base is trimmed.
  The sides are a display treatment, not a watertight solid.
  Omit both treatments to retain the authored geometry and materials.
- Optional `diffusePaint`: exact exported names of emission-only landscape textures that
  should receive daylight as matte base color. Do not use on lights, materials replaced by
  the block, or paint containing baked shadows that would be lit twice.

Review any geometry repairs reported on working copies. Compare both deck footprints,
stairs, road joins and driveway contact in the exported geometry, then inspect matched
close and wide frames. Keep local corrections and selection lists with private staging
artifacts; do not alter linked libraries or promote a comparison automatically.

## Assembled site comparisons

Use `Tools/assemble_site.py` to add an already registered schema-5 site to a native
building, **not** to turn a derived comparison into an authoring master. Finish the
building and local terrain first. Confirm the same metre frame, proposed grade and
architectural revision using control points. Check ownership of the approach: a web
building stage can contain a driveway that the native model assigns to the site.

```sh
python3 Tools/assemble_site.py "$BASE" "$SCENE_JSON" "$work/Site.maquette" \
  --retain-ground "Approach" --rim "Section body" "Embedded stones"
python3 Tools/check.py "$work/Site.maquette"
swift run --package-path Tools/SceneCheck SceneCheck "$work/Site.maquette"/*.glb
python3 -m unittest discover -s Tools -p 'test_*.py'
```

Use exact private mesh names or omit the optional selections. The tool copies the
native building stages, camera and floor list; it **replaces** ground, except for
the requested retained meshes. It packs only active, flat, static, full-grade
exterior site geometry. No publication, website dependency or runtime fetch.
It verifies local content hashes, embeds referenced textures per stage, preserves
repeated mesh references, drops unused mesh definitions and authoring extras, and
rejects unsupported encodings. A legacy −1 binding is mapped to UV0 only when
every primitive using that material has exactly that one UV set.

- `ground` owns the local surface. Optional `rim` depends on it: use a separate
  edge only, not a second grade. Keep the local grade and driveway in `ground`.
- `neighborhood` owns other buildings and roads. `surround` owns outer terrain
  and enables the extended zoom and depth range. `plants` owns vegetation.
  None refits the house camera. These optional ids require the site-aware reader;
  v0.2 rejects them. Building-only and disk-only documents remain valid.
- Check driveway/road contact, both deck footprints and temporary edge fit. Inspect
  baked shadows on early frames. Prototype count, placed mesh nodes, active triangles
  and submitted GPU geometry are distinct measurements. Shared GLB geometry does
  not guarantee the PBR renderer packs it once.
- Capture `--render-site` in the Mac review executable for a 0.36× frame and
  `--render-stages` to check that a moved camera stays put during attachment.
  Compare the same base document and environment under `--profile-model` before
  choosing a lower-detail variant. Record source revision and hashes privately.

### Authoring site visibility

The model decides what remains on each Iso floor. Any site stage (`ground`, `rim`,
`neighborhood`, `surround`, `plants`) can carry `"visibleOn":["top","loft"]`.
Use exact floor IDs, **including the opening floor**. Within a site stage the same
field on an object further restricts it. Stage, object, season and user filters
must all pass. Omission means no floor restriction; do not use an empty list.
An unconfigured rim remains a loading fallback until a visible surround attaches.
Give the rim explicit membership to override that default. The viewer never
calculates a site radius or cuts scenery at the building's cut height. 2D drawings
and eye-level cuts still suppress the site.

For Blender ground, set `maquette_visibleOn` to a JSON list encoded as a string.
A site-only record like `{"node":4,"visibleOn":["entry"]}` needs no durable ID.
It is scoped to the hashed GLB, not selectable by an invented name. Other metadata
requires an authored ID. Give alternate ground surfaces disjoint lists. Don't
expect a shallow grade that was never exported to appear.

For an assembled site, apply a private recipe to the **original, unfiltered**
package. For example, a model with floor IDs top, loft and entry might use:

```json
{"version":1,"stages":{
  "rim":{"visibleOn":["loft","entry"]},
  "surround":{"visibleOn":["top"]},
  "neighborhood":{"outsideRim":["top"]},
  "plants":{"outsideRim":["top"]}
}}
```

```sh
python3 Tools/site_visibility.py "$work/Site.maquette" "$RULES" "$work/Study.maquette"
```

This writes a new package, verifies stage hashes and changes only the manifest.
`outsideRim` is an optional **export-only** shortcut for flat static GLBs:
the horizontal rim bounds define an ellipse. Outside plants (pivot or baked
bounds center) and neighborhood placements not wholly inside it receive the
specified floor list. Split long roads and use separate plant nodes. Existing
authored object membership wins; seasonal data is retained. To show the wider
world on Loft too, include loft in the surround and both outside lists and
remove it from the rim. Omit the shortcut entirely for non-elliptical sites.
Compare `--render-views` on both packages; inspect the wide Iso cut, each floor,
the clear 2D plans, and restoration of the original scene.

### Possible direction: camera-aware visibility

**Proposal only — not a manifest field.** Today the viewer suppresses the site
in 2D and on eye-level cuts. A future `visibleWhen` on a stage or object could
let an author choose, for example, to keep parcel lines in one home's overhead
plan but omit them in another.

```json
{"visibleWhen":{"modes":["iso","perspective","gyro"],"floors":["roof","loft"],"seasons":["summer"]}}
```

Match any value within each list and require every specified list to match.
An omitted condition imposes no restriction. Before adoption, decide whether
overhead and individual elevations need separate identifiers, how to express
alternative combinations, and whether this replaces `visibleOn` and `seasons`.
Keep using the current fields for exports until those questions are settled.

## Draft manifest v1

Read manifest.json last in the export process, first in the viewer. Geometry is metres, right-handed glTF Y-up, Blender (x,y,z) → (x,z,−y). opening.cameraToWorld is a row-major 4×4 matrix acting on column vectors, local forward −Z and up +Y. width and height give the orthographic frame in metres. Each stages entry has a unique id, file (id plus .glb), sha256 and meshNodes. Require at least one exterior or shared stage. Optional ground uses the same coordinates and never defines a separate camera fit. Include shared in both views; combine it with exterior outside or interior inside, not both alternatives together.

Only render-enabled meshes from the requested collections participate. The current input adapter maps skin68 site/both/rooms to exterior/shared/interior; missing means both. This legacy tag is not a runtime requirement. Export no arbitrary custom properties. Neither Blender display names nor node order is a persistent ID. Before full document support add origin/north, bounds, revision, resource policy and required-stage semantics. Keep private paths out of public manifests.

### Skyboxes

Attach a panorama to a **new** package after export. No Blender edit or solar table is required.

```sh
python3 Tools/skybox.py House.maquette horizon.png View.maquette --center-bearing 90
```

Supply a full 360° × 180° equirectangular, 8-bit sRGB PNG (RGB or opaque RGBA, 2:1,
up to 8192 × 4096 and 128 MiB). Top is zenith, middle is the level horizon, bottom
is nadir. Bearings increase clockwise to the right. Here the center faces east,
so the left quarter faces north, the right quarter south, and the seam west.
Use 0 for a north-centered image. Bake orientation into pixels, not EXIF.
Prefer 4096 × 2048 on mobile; include the ground below the horizon for overhead views.

The optional manifest object `skybox` has `file` (always `skybox.png`), `sha256`
(lowercase hex digest of that file), `centerBearing` (true degrees in [0, 360)) and
optional `north` (true bearing of model −Z, −360…360). Pass `--north` for a rotated
site without a solar table. Otherwise the viewer uses `solar.north`, defaulting to
zero. If both are supplied they must agree; frontYaw is independent. A ray with
model bearing atan2(x, −z) in degrees samples horizontal fraction
`0.5 + (bearing + north - centerBearing) / 360`, wrapped at the seam.

The panorama is a background, not a light or a mesh. It follows camera rotation,
including Gyro, without translation or parallax. Orthographic views use a 60°
vertical field for the background only; a plan looks straight down. Without a
skybox, a neutral grey follows system appearance. Use the Debug Mac executable
with `--render-background View.maquette /tmp/example.png` for light, dark, plan,
four elevations, Perspective and simulated Gyro reference frames.

### Sun and seasons

The optional v1 recipe field `solar` is copied into the manifest. It contains:

- `step`: whole minutes per sample (1–60, evenly dividing 1440).
- `summer` and `winter`: each an array of exactly `1440 / step + 1` pairs
  `[azimuth, apparentElevation]`, in degrees, starting at local 00:00 and including
  the next midnight. Azimuth is clockwise from true north (0–360), elevation −90…90.
  Supply the property's representative dates in **site wall time**, including DST.
- `north` (optional, −360…360): true bearing of model −Z, default 0. +Y is up.
  At zero, +X is east. This is independent of the building's front elevation.

For a registered midyear/winter study, generate both days offline at five-minute cadence
(289 pairs each). Use the property's coordinates, time zone and approved dates. No live
location or time-zone lookup is needed. Do not copy one property's table to another.
The viewer interpolates directions, fades direct light at the horizon, and keeps some
sky fill when dark. Untabled packages use an illustrative 40°N path, not a site study.

For seasonal geometry give each static mesh a stable `maquette_id` and optional
`maquette_seasons` Blender string containing JSON, e.g. `["summer"]` for deciduous
leaves or `["winter"]` for accumulated snow. Keep trunks separate and untagged.
The corresponding stage record is e.g.
`{"node":3,"id":"aspen-4:leaves","seasons":["summer"]}`. Only summer and winter
are valid; no empty lists or repeats. Omit for year-round geometry. Overcast uses
summer visibility. Membership applies per placement, before floor or layer filters;
tag every part of a seasonal assembly. It does not propagate down a hierarchy.

For the schema-5 adapter, add `--solar /path/to/solar-table.json` and optionally
`--snow` to the assembly command above. The adapter maps leafOn by treePlacement,
and embeds the single registered snow surface in the plants stage as winter-only.
Snow is loaded once with vegetation; no falling snow or network access. Use a new
package and the updated viewer (old readers ignore seasonal membership).
Run the Debug Mac executable with `--render-lighting "$MODEL" "$work/light.png"`
for matched views and a visibility/restore check. Compile `Tools/test-sunlight.swift`
with `Maquette/PackageReader.swift`, `Maquette/Cutaway.swift` and `Maquette/Sunlight.swift`; run without arguments
or with a registered northern study table for the 5 PM summer/winter contrast check.

### Optional static object metadata

Set `maquette_id` (a unique nonempty string per authored part) on Blender mesh objects.
Only these objects receive persistent identity. Use `maquette_assembly` to group parts under a stable selection
and movement ID; preserve their relative placement. `maquette_rooms`, `maquette_layers`
and `maquette_visibleOn` are JSON arrays encoded as string properties. Layers and rooms
can overlap. For house sections, `visibleOn` explicitly lists the cut floors on which
the *whole* object survives. Omit it on crossing walls and stairs for geometric clipping.
The uncut view always restores all house floors; site membership is literal instead. Ordinary layer visibility still applies.

A stage may carry e.g. `"objects":[{"node":2,"id":"pad","assembly":"sofa","layers":["furniture"],"rooms":["living"],"visibleOn":["entry"]}]`.
The node is a local index in the matching hashed GLB, not a durable key. All primitives of
that placement map to the same record. Untagged placements have only ephemeral handles.
Only static, non-transmissive stages support tags; keep unsupported assets untagged.
The exported world transform includes the parent chain. This is not an editable rig.

Run the Blender example above with `Tools/fixture-room.py` and `--recipe Tools/fixture-room.json` instead of `Tools/fixture.py` and the parcel recipe
and a fresh output. Run the profile-enabled Mac executable with
`--check-room "$work/Room.maquette" test` to verify picking and shared placements.

### Model choices

An optional top-level `choices` array in the manifest or export recipe enables
tap/click toggles. No choices means the original viewing behavior. See the
[bedroom recipe](../Tools/fixture-bedroom.json) for two independent examples.
The default is the authored geometry, so older viewers see a usable layout.
Do not export overlapping copies of alternative layouts.

```json
{
  "choices": [{
    "id": "bedroom.layout", "label": "Bedroom layout", "default": "window",
    "triggers": [{"assembly": "bed"}, {"assembly": "linen"}],
    "options": [
      {"id": "window", "label": "Window wall", "effects": []},
      {"id": "side", "label": "Side wall", "effects": [
        {"assemblies": ["bed", "linen", "table"], "pivot": [-1.55, 0, -1],
         "yawDegrees": -90, "translation": [3.35, 0, 1]}
      ]}
    ]
  }]
}
```

- Each choice has a unique nonblank string `id`, nonblank `label`, a `default`
  option ID and exactly two `options` with distinct IDs and nonblank labels.
  The default has an empty `effects` array; the other has at least one effect.
- `triggers` is a nonempty array of references, each with exactly one string
  `object` or `assembly`. Triggers and effects only address tagged building
  parts (shared, exterior or interior). After expanding assemblies each part
  may trigger at most one choice. Select only surfaces meant to be tapped.
- Each effect targets arrays of `objects` and/or `assemblies` (string IDs,
  at least one target). Apply `yawDegrees` (−360…360) around +Y at the shared
  `pivot`, then `translation`. Both vectors are [x,y,z] in document metres,
  absolute component limit 1,000,000. Omitted values are zero. A placement
  requires translation or yaw. Optional `hidden: true` excludes a part instead
  of or in addition to moving it. Never hide a trigger. No duplicate placement
  or visibility writes, including indirect overlap between parts and groups.
- Options resolve against the original pose. Floor cuts, season and visibility
  filters still apply. A hidden part can retain its position from another
  choice. The current selections belong to this open scene, not the file.
  Changes switch directly; there is no animation or menu.

From the repository root, using a fresh output directory and the Mac review build:

```sh
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture-bedroom.py -P Tools/export.py -- "$work/Bedroom.maquette" --recipe Tools/fixture-bedroom.json
python3 Tools/check.py "$work/Bedroom.maquette"
"$APP" --check-choices "$work/Bedroom.maquette" "$work/layout"
cmp "$work/layout.original.png" "$work/layout.restored.png"
"$APP" --check-window "$work/Bedroom.maquette" test
```

### Room cutaways

Use the [cutaway v1 authoring guide](cutaway.md) for optional room footprints,
wall runs and attachment groups across separately authored stages. Supply
`cutaway` inline in a building recipe or compile a private sidecar against an
existing package. In Iso, these rules may further lower or hide parts of the selected floor. They never override exclusions.

### Floors and elevations

Optional manifest fields, shown as a fragment of v1 (other opening fields omitted):

```json
{
  "opening": { "frontYaw": 30 },
  "floors": [
    { "id": "all", "label": "Roof" },
    { "id": "upper", "label": "2", "cutY": 4.4 },
    { "id": "main", "label": "1", "cutY": 1.4 }
  ]
}
```

Supply the array alone to Blender via `--floors /path/to/floors.json` and the optional angle via `--front-yaw 30`. Author these per document. The viewer follows array order, not numeric labels, and never infers floors from property names. Use unique nonblank IDs and short nonblank labels. First is the full model without a cut; subsequent entries need a finite absolute Y in metres. A useful initial cut is 1.4 m above the finished floor. Missing, empty or single-entry lists need no selector. The front is the direction from building toward viewer, in degrees around +Y from +Z toward +X (default 0, range −360…360). Overhead shows the front toward the bottom.

The first cut requests the optional `interior` stage after the opening building stages are ready. A cut uses `shared` plus `interior`, replacing (not overlaying) `exterior`. Until the swap succeeds, or if the package has no interior, cuts use `shared` plus `exterior`. Put parts needed in both views in `shared`; apply floor membership to both variants where applicable. Returning to the uncut floor restores the exterior. Loaded interiors stay available for subsequent cuts. Iso cuts follow the authored site rules above. Geometric cuts interpolate vertex channels but do not cap openings.

For an offscreen review use `--render-views "$MODEL" "$work/check.png"` with the Mac review executable. Compare iso and restored PNGs and inspect the elevations, perspective, each iso cut and overhead drawing. Check transitions on hardware.


### Saved camera locations

`locations` is an optional top-level array in `manifest.json`, alongside `opening`,
`floors` and `stages`. Array order determines menu order. The first location is the
initial choice when entering Saved Cameras, not the document’s opening view.
Omit the array or use `[]` to hide the camera option.

Each object describes an upright perspective camera:

- `id` (required string): stable, nonblank and unique within `locations`.
- `label` (required string): nonblank menu title. Use the ID, not the label, for lookup.
- `eye` (required array of three numbers): camera position in document metres, [x, y, z], Y up.
- `target` (required array of three numbers): initial look-at point in the same coordinates.
  The eye-to-target distance must exceed 0.05 m, and the horizontal (XZ) separation
  must exceed 0.1% of that distance so the upright direction is defined.
- `floor` (optional string): an existing `floors[].id`. Omit for the whole model.
  A cut floor loads the interior skin if available.
- `navigation` (optional string): `"orbit"` (default) moves the eye around the target;
  `"look"` fixes the eye, uses the target for initial direction, and changes the
  lens instead of moving when zooming. Use `"look"` for a room or a stationary
  outdoor viewpoint. Floor visibility does not determine navigation. Flights
  require two orbit views of the uncut model.
- `verticalFOV` (optional number): vertical field of view in degrees, 1–170 inclusive,
  default 60. Changing the viewport aspect ratio preserves the eye and vertical angle.

Manifest excerpt with an exterior and an indoor view:

```json
{
  "floors": [
    {"id": "roof", "label": "Roof"},
    {"id": "entry", "label": "G", "cutY": 0.5}
  ],
  "locations": [
    {"id": "approach", "label": "Approach", "eye": [4, 2, 6], "target": [0, 0, 0]},
    {"id": "inside", "navigation": "look", "label": "Inside", "floor": "entry", "eye": [1.5, 0.2, 0], "target": [3, 0, 0], "verticalFOV": 74}
  ]
}
```

The viewer never writes camera changes back to the package.

For optional camera-dependent tree and neighbor groups, see
[Iso site blockers](cutaway.md#optional-site-blockers). Resolve these after
finalizing mesh node order; normal floor and season exclusions still apply.

## Evidence and remaining checks

On 2026-12-16 the full-site building fixture exported 283 exterior, 1,028 shared and 267 interior mesh nodes. SceneSprockets 21adc34 / MetalSprockets 58d163a imported 283 / 1,283 / 267 primitive instances on Mac without loader or graph warnings. Mesh nodes and material-split primitives differ. Three.js GLTFLoader parsed the same primitive counts with image decoding stubbed, not a browser visual test. Repeated Blender runs varied slightly in UV floats; SHA-256 identifies an artifact, not semantic equality.

Compare matched overview, close timber and room-through-window frames before accepting fidelity. Check deck clearance and finishes, driveway/terrain contact, trees and winter separately against reviewed revisions. Do not promote until downstream-only corrections have been reconciled. Run actual app builds and physical iPad checks separately; compare the app and SceneCheck lockfiles when updating development branches.


## Native reader checks

Run from the repository root:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/PackageReader.swift Maquette/Cutaway.swift Tools/test-reader.swift -o "$work/reader-tests"
"$work/reader-tests"
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/PackageReader.swift Maquette/Cutaway.swift Tools/test-cutaway.swift -o "$work/cut-tests"
"$work/cut-tests"
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/PackageReader.swift Maquette/Cutaway.swift Maquette/SectionCap.swift Tools/test-wall-motion.swift -o "$work/motion-tests"
"$work/motion-tests"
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
