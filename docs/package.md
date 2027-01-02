# Maquette authoring vocabulary (v1 intermediate only)

The export staging tree is a directory containing `manifest.json`, one or more
self-contained GLB files and optionally `skybox.png`. All are regular files
at the root, not symlinks. Read the manifest first; verify each payload against
it before loading. The viewer never writes selections or camera changes back.

This is the **exported document**, not the [Blender recipe](export.md#property-recipes).
The recipe selects source assets. The manifest describes only what ships.
See the [complete example](#complete-example) for a furnished room.

## Manifest

The root is a JSON object with three required fields:

- `version` — integer **1**, independent of the app and recipe versions.
- [`opening`](#opening) — orthographic frame object, shared by all stages.
- [`stages`](#stages) — array containing at least `exterior` or `shared`.

Optional fields:

- [`floors`](#floors-and-elevations) — ordered array of whole-building and cut views.
- [`locations`](#saved-camera-locations) — ordered array of perspective cameras.
- [`choices`](#model-choices) — array of selectable placement and visibility changes.
- [`cutaway`](#room-cutaways) — object describing rooms, walls and attachments for Iso.
- [`solar`](#sun-and-seasons) — object containing two sampled solar days.
- [`skybox`](#skyboxes) — object identifying and orienting the panorama.

Fields below are required unless marked optional or conditional. Omit unused
optional fields. IDs and labels are nonblank strings. Use stable IDs for
references; labels need not be unique. Membership lists contain distinct IDs.
Numbers are finite; coordinates and angles must fit a Swift `Float`.
All stages share one right-handed, Y-up frame in metres. XYZ means
`[x, y, z]`, XZ means `[x, z]`. Blender world (x, y, z) maps to (x, z, −y).

## Opening

- `width`, `height` — positive numbers; orthographic frame dimensions in metres.
- `cameraToWorld` — four rows of four numbers, acting on column vectors.
  Translation is the last column. Final row: `[0, 0, 0, 1]`. Local forward
  is −Z, up is +Y. The 3×3 rotation must be orthonormal, not scaled or
  reflected. The reader checks RᵀR against identity with tolerance 0.001
  and requires |det(R) − 1| < 0.001.
- `frontYaw` — optional number, −360…360 degrees, default 0. Direction from
  building to viewer for the front elevation, around +Y from +Z toward +X.
  Overhead puts the front at the bottom. This is independent of true north.

The viewer uses this frame to set up its 30° Iso view. It does not fit each
new stage separately or open at the first saved perspective camera.

## Stages

Each entry in `stages` describes one payload:

- `id` — unique stage name from the list below.
- `file` — string, exactly the ID followed by `.glb`, e.g. `shared.glb`.
- `sha256` — SHA-256 of the entire file, 64 lowercase hexadecimal characters.
- `meshNodes` — positive integer counting all glTF nodes with a `mesh` key,
  not unique meshes, primitives, triangles or entries in `objects`.
- [`objects`](#objects) — optional array of placement records.
- [`visibleOn`](#floor-visibility) — optional nonempty floor ID array, site stages only.
- [`isoBlockers`](#iso-blockers) — optional array of mesh node index arrays,
  only on `plants` and `neighborhood`.

Opening load order is fixed, regardless of array order. Missing stages are skipped:

1. `ground` — local grade, approach and base.
2. `rim` — display edge; requires `ground`.
3. `exterior` — building skin for the uncut view.
4. `shared` — building geometry common to both skins.
5. `neighborhood` — nearby buildings and roads.
6. `surround` — distant terrain; enables extended zoom and depth range.
7. `plants` — vegetation and optional seasonal surfaces.

The eighth supported ID, `interior`, is deferred until the first cut.
Only `exterior`, `shared` and `interior` are **building** stages. All others
are **site** stages.

### GLB payloads

Use glTF binary version 2, matching file length, one aligned JSON chunk
followed by one nonempty BIN chunk. Use one embedded buffer and embed
images via `bufferView`; no buffer or image URIs, including data URIs.
Texture slots must reference a present UV set, `TEXCOORD_0` or `TEXCOORD_1`.

Stages with object records or Iso blockers must use the static path. Refer
only to mesh placements reachable and visible in the default scene. Use an
unambiguous hierarchy: no shared children, repeated roots or roots that are
also children. Do not include cameras, animation, skins, morph targets,
`KHR_materials_transmission`, `KHR_lights_punctual` or `EXT_mesh_gpu_instancing`
in these stages. Multiple nodes may reference the same mesh.

### Objects

An `objects` entry describes one placement, including all its primitives.
Metadata does not propagate to children. Untagged nodes need no entry.

- `node` — nonnegative integer index into **this GLB's** `nodes` array,
  unique within the stage's object records. Not a persistent identifier.
- `id` — part ID unique across **all stages**. The only exception is a site
  filter containing just `node` and `visibleOn`, e.g. `{"node":4,"visibleOn":["entry"]}`.
- `assembly` — optional shared ID grouping parts for selection and movement.
- `layers`, `rooms` — optional arrays of membership IDs. Parts can belong
  to multiple layers and rooms. They do not require a cutaway definition.
- `visibleOn` — optional array of existing floor IDs; see below.
- `seasons` — optional nonempty array of `"summer"` and/or `"winter"`.
  Omission means year-round. Overcast uses summer geometry.

### Floor visibility

**Building:** on the first, uncut floor, ignore object `visibleOn`. On a cut,
omit the field to section geometry at `cutY`. An explicit list keeps the
whole placement on listed cuts and removes it on others. An empty list
therefore means uncut only. Iso cutaways may further lower or hide it.

**Site:** stage and object `visibleOn` are literal, including the first floor.
Both lists must pass if present; neither can be empty. Omission imposes no
floor filter. A rim without stage membership disappears when a surround
eligible for the current floor attaches. Explicit rim membership overrides
that fallback. Iso can show the site on cuts. All 2D views and cut Perspective
or Gyro views suppress it. Never clip site geometry to the house's `cutY`.

Floor, season, layer, room and choice exclusions combine. A positive membership
does not restore an otherwise excluded placement.

### Iso blockers

On `plants` and `neighborhood`, `"isoBlockers": [[0, 2], [5]]` defines two
groups that can hide independently when blocking rooms on an Iso cut.
The outer array and each group must be nonempty. Each member is a nonnegative
integer mesh node index in the stage GLB, used only once across all its groups.
A node may also have an object record. Groups neither require nor confer
stable IDs. Without a matching room cutaway, ordinary visibility applies.
See [how to group trees and buildings](cutaway.md#optional-site-blockers).

## Floors and elevations

`floors` is in picker order, not sorted by label or height. Each entry has:

- `id` — unique within the list.
- `label` — display name.
- `cutY` — omit on the first entry (whole model). Required number on every
  subsequent entry: absolute Y in metres, not a storey-relative offset.

An absent, empty or single-entry list offers no floor changes. A cut keeps
`shared` and swaps `exterior` for `interior` once loaded. Until then, or
without an interior, it sections the opening building. Returning to the
first floor restores the exterior. The two skins never overlay one another.
See [elevation orientation](#opening) and [floor authoring](export.md#floors-and-elevations).

## Saved camera locations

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

## Model choices

`choices` is optional. Omit it or use `[]` for no switches. Start at the named
default, wherever it appears in the array. Each tap or click advances one
option in array order, wrapping from last to first without moving the camera.
For example, with options A, B, C and default B, the sequence is B → C → A → B.
Two options still toggle. Use Maquette 0.9.2 or newer for three or more;
0.9.1 rejects such documents.
See [authoring a bedroom layout](export.md#author-a-bedroom-layout).

Each choice requires:

- `id` (unique across choices), `label` and `default` (one of its option IDs).
- `triggers` — nonempty array. Each trigger has exactly one string reference:
  `object` (part ID) or `assembly` (group ID).
- `options` — ordered array of at least two objects. Each has a distinct `id` within
  the choice, a `label` and an `effects` array. The default must have no
  effects; every other option must have at least one.

Each effect targets `objects` and/or `assemblies` (arrays of IDs, at least
one target in total). Supply at least one of `yawDegrees`, `translation` or
`hidden: true`. The effect fields are:

- `yawDegrees` — optional number, −360…360, default 0. Rotate about +Y.
- `pivot` — optional XYZ point for rotation, default origin.
- `translation` — optional XYZ vector applied after rotation, default zero.
  Both vectors use document metres, absolute component limit 1,000,000.
- `hidden` — optional boolean, default false. True hides the part, with
  or without a placement change.

All references resolve to named **building** parts. Expand assemblies before
checking conflicts. Each part can be a trigger only once and must never be
hidden by a choice. Within an option, write placement and visibility at most
once each per part. Different options of the **same** choice may affect the
same parts. Different choices cannot both move the same part or both hide it,
but one can move a part that another hides. Each option starts from the
original pose and visibility, not the previous option. Omitted effects reset
without undoing other choices.

## Room cutaways

`cutaway` is optional. It affects only Iso cuts with a matching level. Use
**part ID strings**, not assembly selectors, in the exported lists. The
[authoring guide](cutaway.md) covers compiling selectors and reviewing a plan.

- `version` — integer 1.
- `levels` — nonempty array of level objects, at most one per cut floor.

Each level requires:

- `floor` — existing floor ID with a `cutY`.
- `baseY` — number, absolute finished floor height in metres.
- `lowHeight` — positive number, metres above the finished floor. Both
  level and individual room bases plus this height must be below `cutY`.
- `rooms` — nonempty array of rooms. Each has a unique `id`, an `outline`
  array of at least three distinct XZ points, and optional numeric `baseY`
  overriding the level base. Use a simple polygon with implicit closure.
  The exporter rejects self-intersections and absolute doubled area ≤ 1e−8 m².
- `walls` — nonempty array of wall runs as defined below.

A level can also include an optional `groups` array. Wall and group IDs share
one namespace per level; the prefix `iso-site:` is reserved. Each listed
part must belong to a building stage, not be excluded by its `visibleOn`
for this floor and occur only once across all wall and group lists on it.

**Wall:** `id`, distinct XZ points `from` and `to`, and distinct `left` and
`right` room IDs in this level. Write both sides; use JSON `null` for the
outside of a run. Facing +X, left is −Z. The reader also accepts a missing
outside reference. `lower` is a nonempty part ID array clipped at the higher
adjacent room base plus `lowHeight`. Optional `hide` is a nonempty part ID
array removed as a unit with the upper wall.

**Group:** `id`, `role` (string), `rooms` (nonempty array of room IDs in this
level) and `parts` (nonempty part ID array). The viewer clears `"overhead"`
groups for exposed rooms. It accepts `"obstruction"` and `"keep"` but does
not automatically hide them. No group overrides other visibility filters.

## Sun and seasons

`solar` is optional. Without it the viewer uses an illustrative sun path.
Seasonal object membership works with or without a table.

- `step`: integer minutes per sample (1–60, evenly dividing 1440).
- `summer` and `winter`: each an array of exactly `1440 / step + 1` pairs
  `[azimuth, apparentElevation]`, in degrees, starting at local 00:00 and including
  the next midnight. Azimuth is clockwise from true north (0–360), elevation −90…90.
  Supply the property's representative dates in **site wall time**, including DST.
- `north` (optional number, −360…360): true bearing of model −Z, default 0. +Y is up.
  At zero, +X is east. This is independent of the building's front elevation.

## Skyboxes

`skybox` is optional. Without it the viewer uses a neutral background.
It supplies a panorama, not a mesh, light source or reflection map.

- `file` — string, exactly `skybox.png`. One 360° × 180° equirectangular
  8-bit sRGB PNG (RGB or opaque RGBA), width exactly twice height, at most
  8192 × 4096 and 128 MiB. Top is zenith, middle horizon, bottom nadir.
- `sha256` — 64 lowercase hexadecimal characters hashing the entire PNG.
- `centerBearing` — number, true bearing of the center in degrees, 0 inclusive
  to 360 exclusive. Bearings increase clockwise to the right.
- `north` — optional number, true bearing of model −Z in degrees, −360…360.
  Defaults to `solar.north` or 0. With a solar table an explicit value must
  match the table's north, including its default.

For a ray at model bearing `atan2(x, −z)` in degrees, sample horizontal
fraction `0.5 + (bearing + north - centerBearing) / 360`, wrapped at the seam.
See [attaching a panorama](export.md#skyboxes).

## Complete example

This is a complete `manifest.json` from the [bedroom fixture](export.md#verify-the-bedroom-example).
It needs just one sibling, `shared.glb`. The two choices move the furniture
and hide the lampshade independently. Use the hash and node mapping from
**your** export; even equivalent exports can differ byte for byte.

```json
{
  "version": 1,
  "opening": {
    "cameraToWorld": [
      [0.8944271802902222, 0.24913641810417175, -0.3713907301425934, -5],
      [6.022207088562936e-8, 0.8304548859596252, 0.5570859909057617, 8],
      [0.44721361994743347, -0.4982728660106659, 0.742781400680542, 10],
      [0, 0, 0, 1]
    ],
    "width": 11,
    "height": 8
  },
  "floors": [{"id": "roof", "label": "Roof"}, {"id": "entry", "label": "G", "cutY": 1.4}],
  "stages": [
    {
      "id": "shared",
      "file": "shared.glb",
      "sha256": "d0f567fa6b9b86a040d6a637dd37a3b7cc2b135ebe06030009bf77b9e234dc3a",
      "meshNodes": 13,
      "objects": [
        {"node": 0, "id": "base", "assembly": "table"},
        {"node": 1, "id": "floor"},
        {"node": 2, "id": "frame", "assembly": "bed"},
        {"node": 3, "id": "headboard", "assembly": "bed"},
        {"node": 4, "id": "mattress", "assembly": "bed"},
        {"node": 5, "id": "nightstand", "assembly": "table"},
        {"node": 6, "id": "pillow-0", "assembly": "linen"},
        {"node": 7, "id": "pillow-1", "assembly": "linen"},
        {"node": 8, "id": "quilt", "assembly": "linen"},
        {"node": 9, "id": "rug"},
        {"node": 10, "id": "shade", "assembly": "table"},
        {"node": 11, "id": "sill"},
        {"node": 12, "id": "wall"}
      ]
    }
  ],
  "choices": [
    {
      "id": "bedroom.layout",
      "label": "Bedroom layout",
      "default": "window",
      "triggers": [{"assembly": "bed"}, {"assembly": "linen"}],
      "options": [
        {"id": "window", "label": "Window wall", "effects": []},
        {
          "id": "side",
          "label": "Side wall",
          "effects": [{
            "assemblies": ["bed", "linen", "table"],
            "pivot": [-1.55, 0, -1],
            "yawDegrees": -90,
            "translation": [3.35, 0, 1]
          }]
        },
        {
          "id": "center",
          "label": "Centered",
          "effects": [{"assemblies": ["bed", "linen"], "translation": [2.1, 0, 0]}]
        }
      ]
    },
    {
      "id": "lamp.shade",
      "label": "Lampshade",
      "default": "on",
      "triggers": [{"object": "base"}],
      "options": [
        {"id": "on", "label": "With shade", "effects": []},
        {
          "id": "off",
          "label": "Without shade",
          "effects": [{"objects": ["shade"], "hidden": true}]
        }
      ]
    }
  ]
}
```

## Validation

Run `python3 Tools/check.py path/to/House.maquette` from the repository root.
The [offline checker](../Tools/check.py) checks the payloads, references,
UVs and [plan geometry](../Tools/cutaway.py). It is not a full glTF validator.
The [Swift reader](../Maquette/PackageReader.swift) checks the manifest,
including the opening transform and [cutaway bindings](../Maquette/Cutaway.swift),
then validates files as requested. A successful open alone does not exercise a
deferred interior. Run the [native checks](export.md#native-reader-checks)
and inspect the rendered stages as well.
