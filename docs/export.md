# Export a building for Pocket Maquette

Use this guide to turn a registered Blender assembly into a new `.maquette`
document. For the files the viewer reads, see the [v1 package reference](package.md)
and [complete manifest](package.md#complete-example). Keep source paths, recipes
and property-specific corrections private.

## One geometry path, two consumers

1. Resolve the source revision and linked libraries under the property’s authoring instructions. Preserve the survey frame, artist overrides and approved visibility. Record the exact revision and reference camera in a private handoff. A working web export is a comparison, not the master.
2. Export self-contained, full-precision GLB 2 stages. Embedded images avoid missing sibling resources during document access. Keep normal maps; omit blanket tangents because the pinned SceneSprockets loader generates MikkTSpace tangents for normal-mapped primitives. Compact the UV sets actually sampled per material into slots 0 and 1 by reassigning accessor references, never guessing that UV0 looks right. Reject unrepresentable materials. This pass targets Blender's ordinary PBR output, not arbitrary GLBs.
3. Load the GLBs into MetalSprocketsGLTF then SceneSprocketsPBR. Preserve the original transforms when attaching roots. Do not fit each stage separately. An optional web adapter can reuse the **same geometry, image data and camera math**; generate its own stage manifest, hashes, visibility metadata, shared image extraction and compression downstream. Do not install these files over a live web package: the web viewer also needs grade, season, terrain, sky and section semantics. No web export depends on a running native app.

## Finish a document

All directory examples below are **intermediate staging** for Blender and site tools,
not viewer inputs. To publish directly from export.py or assemble_site.py append
`--document "$work/Result.maquette" --document-id "$UUID" --title "Study"`.
For existing approved stage trees, including after site and cutaway processing:

```sh
python3 Tools/document.py "$STAGING" "$work/Result.maquette" --id "$UUID" --title "Study" --preview "$JPEG"
python3 Tools/check.py "$work/Result.maquette"
python3 Tools/verify_conversion.py "$STAGING" "$work/Result.maquette"
```

Assign a UUID once per document and reuse on revision. Preview is optional.
Only use finished files for native review. See [the single-file contract](document.md).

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
  and `floors` in document coordinates as described [below](#floors-and-elevations). Omit uncertain metadata.
- `building`: assign exact top-level collection names to `exterior`, `shared`,
  `interior` or the legacy `skin68` tag adapter. Only render-enabled mesh objects under
  render-enabled collections participate. Reject duplicate ownership. Select approved
  content explicitly: exclude alternatives, trial assemblies, evidence, lights and review
  helpers. Non-mesh details (e.g. curves) require a reviewed conversion before inclusion.
  The legacy adapter maps `skin68` values `site`, `both` (default) and `rooms`
  to `exterior`, `shared` and `interior` respectively. This tag stays in Blender.
  Collection membership controls residency, **not** floor visibility. Preserve room,
  category, assembly and part semantics in the source for future object-level removal;
  don't use generated node names as IDs or copy arbitrary metadata into the package.
- `ground`: optional local surface and display base together, not a required shape.
  Keep approach and crossing roads with the surface. Leave neighborhood, distant
  context and planting out of this stage. See [Optional ground](#optional-ground).
- `choices`: optional [model choices](#model-choices). Use the same object
  and assembly IDs as the exported building; locations and pivots are in document metres.
- `locations`: optional [saved camera locations](#saved-camera-locations). The exporter
  copies these directly into the manifest. Unlike the opening camera recipe, use
  document coordinates, not Blender XYZ.
- `solar`: optional [solar table](#sun-and-seasons) in site wall time.
- `cutaway`: optional [room and wall rules](#room-cutaways). Assembly selectors
  are expanded to part IDs during export.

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
  None refits the house camera. Building-only documents remain valid.
- Check driveway/road contact, both deck footprints and temporary edge fit. Inspect
  baked shadows on early frames. Prototype count, placed mesh nodes, active triangles
  and submitted GPU geometry are distinct measurements. Shared GLB geometry does
  not guarantee the PBR renderer packs it once.
- Capture `--render-site` in the Mac review executable for a 0.36× frame and
  `--render-stages` to check that a moved camera stays put during attachment.
  Compare the same base document and environment under `--profile-model` before
  choosing a lower-detail variant. Record source revision and hashes privately.

### Authoring site visibility

Choose what remains on each Iso floor using [stage and object membership](package.md#floor-visibility).
Include the opening floor explicitly when using `visibleOn`. Give a rim
explicit membership only to override its normal loading fallback. Use
[Iso blocker groups](cutaway.md#optional-site-blockers) for trees and neighbors
that should disappear when they obscure rooms. Resolve indices after finalizing
the GLB node order.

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

## Authoring model features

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

Pass `--north` for a rotated site without a solar table. With a table, use
its north. See [skybox fields and sampling](package.md#skyboxes).

The panorama is a background, not a light or a mesh. It follows camera rotation,
including Gyro, without translation or parallax. Orthographic views use a 60°
vertical field for the background only; a plan looks straight down. Without a
skybox, a neutral grey follows system appearance. Use the Debug Mac executable
with `--render-background View.maquette /tmp/example.png` for light, dark, plan,
four elevations, Perspective and simulated Gyro reference frames.

### Sun and seasons

Supply [`solar`](package.md#sun-and-seasons) in the recipe. The exporter copies it
directly to the manifest.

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

For example, the resulting [stage metadata](package.md#objects) might contain
`"objects":[{"node":2,"id":"pad","assembly":"sofa","layers":["furniture"],"rooms":["living"],"visibleOn":["entry"]}]`.
The node is a local index in the matching hashed GLB, not a durable key. All primitives of
that placement map to the same record. Untagged placements have only ephemeral handles.
Only static, non-transmissive stages support tags; keep unsupported assets untagged.
The exported world transform includes the parent chain. This is not an editable rig.

Run the Blender example above with `Tools/fixture-room.py` and `--recipe Tools/fixture-room.json` instead of `Tools/fixture.py` and the parcel recipe
and a fresh output. Run the profile-enabled Mac executable with
`--check-room "$work/Room.maquette" test` to verify picking and shared placements.

### Model choices

An optional top-level `choices` array in the manifest or export recipe enables
cycling through options by tap or click. No choices means the original viewing behavior. See the
[bedroom recipe](../Tools/fixture-bedroom.json) for two independent examples.
The default is the authored geometry. Use Maquette 0.9.2 or later for three
or more options; 0.9.1 accepts only two per choice.
Do not export overlapping copies of alternative layouts. See the
[choice fields and conflict rules](package.md#model-choices).

#### Author a bedroom layout

**Triggers are what you tap. Effects are what changes.** In this example,
tapping the quilt, a pillow or the bed frame moves the bed and its nightstand
together. Tap again to center the bed, then again to restore the original.
The camera stays put. The order of the options is the order of the taps.

1. Model the default arrangement once. On each Blender mesh object, set the
   string custom property `maquette_id` to a unique part ID. Set
   `maquette_assembly` to a shared group ID as in the
   [fixture source](../Tools/fixture-bedroom.py):
   - `bed`: `frame`, `headboard`, `mattress`
   - `linen`: `quilt`, `pillow-0`, `pillow-1`
   - `table`: `nightstand`, `base`, `shade`
2. Add the following `choices` field alongside `building` in the export recipe.
   The exporter writes it alongside `stages` in `manifest.json`. Use the custom
   property values, not Blender names, collection names or GLB node numbers.
3. Include both `bed` and `linen` as triggers. Maquette tests the nearest
   surface, so tagging only the frame won't make the quilt tappable. Include
   `table` in the effect but not the triggers: it moves with the bed without
   switching the layout when tapped.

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
      ]},
      {"id": "center", "label": "Centered", "effects": [
        {"assemblies": ["bed", "linen"], "translation": [2.1, 0, 0]}
      ]}
    ]
  }]
}
```

#### Calculate the alternative pose

Choose one pivot for all parts moving together. Use **world coordinates**
in the exported document, not object-local offsets. For a standard Blender
export in metres, Blender `(x, y, z)` becomes document `[x, z, -y]`.
Rotate around the original pivot, then move it to the desired position:

```text
translation = desired pivot − original pivot
new point   = original pivot + rotateY(point − original pivot) + translation
```

Here the bed's floor pivot moves from `[-1.55, 0, -1]` to `[1.8, 0, 0]`,
so the translation is `[3.35, 0, 1]`. The −90° turn takes the headboard from
the −Z side of the bed to the +X side. The nightstand swings around the
**bed's** pivot, not its own center. If it should move differently, take
`table` out of this effect and give it a separate effect in the same option.

The third option moves the bed and linen 2.1 m along +X from their **original**
positions, not from the side wall. Omitting `table` restores the nightstand
to its authored position. Add further options the same way.

#### Give a moved part its own toggle

Append this second entry to the same `choices` array. Tap the lamp base to
hide its shade, switch the bed layout, then tap the moved base to restore
the shade. The lamp follows the table because the layout controls placement;
the second choice controls only visibility. This does not change illumination.

```json
{
  "id": "lamp.shade", "label": "Lampshade", "default": "on",
  "triggers": [{"object": "base"}],
  "options": [
    {"id": "on", "label": "With shade", "effects": []},
    {"id": "off", "label": "Without shade", "effects": [{"objects": ["shade"], "hidden": true}]}
  ]
}
```

#### Verify the bedroom example

From the repository root, using a fresh output directory and the Mac review build
(`APP` is the executable inside the bundle):

```sh
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture-bedroom.py -P Tools/export.py -- "$work/Bedroom.maquette" --recipe Tools/fixture-bedroom.json
python3 Tools/check.py "$work/Bedroom.maquette"
"$APP" --check-choices "$work/Bedroom.maquette" "$work/layout"
cmp "$work/layout.original.png" "$work/layout.restored.png"
"$APP" --check-window "$work/Bedroom.maquette" test
```

### Room cutaways

See the [exported fields](package.md#room-cutaways) and the [cutaway v1 authoring guide](cutaway.md) for optional room footprints,
wall runs and attachment groups across separately authored stages. Supply
`cutaway` inline in a building recipe or compile a private sidecar against an
existing package. In Iso, these rules may further lower or hide parts of the selected floor. They never override exclusions.

### Floors and elevations

Use `floors` and `frontYaw` at the top level of the **recipe**. For example:

```json
{
  "frontYaw": 30,
  "floors": [
    { "id": "all", "label": "Roof" },
    { "id": "upper", "label": "2", "cutY": 4.4 },
    { "id": "main", "label": "1", "cutY": 1.4 }
  ]
}
```

Without a recipe, supply the array alone via `--floors /path/to/floors.json`
and the angle via `--front-yaw 30`. The exporter puts the angle in
[`opening.frontYaw`](package.md#opening). A useful first cut is 1.4 m above
the finished floor. Put parts needed in both views in `shared`; apply floor
membership to both skin variants where applicable. See [floor order and skin
replacement](package.md#floors-and-elevations).

For an offscreen review use `--render-views "$MODEL" "$work/check.png"` with the Mac review executable. Compare iso and restored PNGs and inspect the elevations, perspective, each iso cut and overhead drawing. Check transitions on hardware.


### Saved camera locations

Copy the [camera example](package.md#saved-camera-locations) into your recipe,
adjusting the floor IDs, positions and targets. Unlike the Blender opening
camera, these coordinates are already in the exported frame: map world
`(x, y, z)` to `[x, z, -y]`. Use `"navigation": "look"` for a fixed viewpoint
and omit it for orbit. Verify both the floor and drag behavior in the viewer.

## Native reader checks

Use the Debug Mac executable, including its resolved ZIPFoundation dependency.
The old standalone reader harness targets the retired directory format; do not
use it as evidence for 1.0. Run from the repository root:

```sh
work=$(mktemp -d)
python3 -m unittest discover -s Tools -p 'test_*.py'
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture.py -P Tools/export.py -- "$work/Stage.maquette" --recipe Tools/fixture-recipe.json \
  --document "$work/Result.maquette" --document-id "$(uuidgen)" --title "Study"
python3 Tools/verify_conversion.py "$work/Stage.maquette" "$work/Result.maquette"
python3 Tools/check_document.py "$APP" "$work/Result.maquette"
```

The last command checks for a first frame and a final frame on valid input,
then corrupts only a later geometry entry in a private temporary copy and
requires a first frame, a specific failure, and no final frame.

On Mac, open the synthetic package and a registered building via Finder or Open Model. Verify that replacing a document during loading never shows the previous result. A bad hash should offer Retry and allow another document. Confirm the real Files handoff, deferred iCloud downloads and memory usage on iPad separately. Local checks exercise neither signed sandbox behavior nor cloud hydration.

## Matched lighting reviews

The Debug Mac executable can render one 2560 × 1440 PNG without capturing the desktop.
Set APP to the executable inside the built .app and MODEL to a local .maquette package. Use a fresh output path.

```sh
"$APP" --render-model "$MODEL" "$work/opening.png"
```

The capture uses the viewer’s building graph, lighting, antialiasing and shadows
with the authored opening projection.
Use `--render-views` to compare interactive Iso instead. It does not test input, view presentation, device memory
or frame rate. Compare equal camera matrices, orthographic extents, aspect ratios, payload hashes
and pixel dimensions. Change only a staged copy's opening for close-ups. Record differences in
light rigs; a building-only WebGL control is not a screenshot of a full neighborhood.

The default daylight is an illustrative miniature studio with sky and ground reflections, not a
simulation of site-local sun position. Preserve authored material values when changing the rig.
Inspect roof seams, window visibility, balcony shadows and stairs at full resolution.

Compare matched overview, close timber and room-through-window frames before accepting fidelity. Check deck clearance and finishes, driveway/terrain contact, trees and winter separately against reviewed revisions. Do not promote until downstream-only corrections have been reconciled. Run actual app builds and physical iPad checks separately; compare the app and SceneCheck lockfiles when updating development branches.

## Historical import comparison

On 2026-12-16 the full-site building fixture exported 283 exterior, 1,028 shared and 267 interior mesh nodes. SceneSprockets 21adc34 / MetalSprockets 58d163a imported 283 / 1,283 / 267 primitive instances on Mac without loader or graph warnings. Mesh nodes and material-split primitives differ. Three.js GLTFLoader parsed the same primitive counts with image decoding stubbed, not a browser visual test. Repeated Blender runs varied slightly in UV floats; SHA-256 identifies an artifact, not semantic equality.
