# Cutaway authoring v1

**Author a room, not a camera angle.** Start with two adjoining furnished rooms,
one shared partition, one exterior opening and one overhead beam. Leave the rest
of the house alone. The exported metadata is optional. Existing viewers ignore
it and retain the ordinary floor view. In Iso the viewer opens rooms together based on their visible footprints.

For the final manifest see [room cutaways](package.md#room-cutaways) and [Iso blockers](package.md#iso-blockers).

## Deliverable

Keep a private JSON file beside the registered model recipe. Use the **value** of
`cutaway` in [the working example](../Tools/fixture-cutaway.json) as the template.
A building exporter may instead include that key directly in its v1 recipe.
Generate the lists from source collections, stable IDs and plan geometry where
possible. The author reviews the boundaries and exceptions; no per-heading lists.

- `version: 1`, `levels`: one record per participating cut floor. `floor` is a
  floor ID, never a label or the uncut first entry. `baseY` is the absolute
  finished floor height in metres. Start with `lowHeight: 0.30` above it.
  Example: a 0.274 m floor leaves a 0.574 m absolute low cut. This must be
  below the existing `cutY`. Do not change the normal section to achieve it.
- Coordinates are registered **document** metres after all links and parent
  transforms. Convert Blender world (x,y,z) to plan **[x,−y]** and height **z**.
  In the resulting glTF XZ plan, +X is right, −Z is up. Never apply front yaw,
  north or camera rotation to these coordinates.
- `rooms`: each has a stable `id` and a simple polygon `outline` of at least
  three [X,Z] points. Close implicitly; no holes or repeated end vertex.
  Optional room `baseY` overrides the level's absolute finished height for a split
  level. A wall bordering two rooms uses the higher finished floor plus
  `lowHeight`; an outside wall uses its one room. Do not infer offsets from names.
  Use the same keys for any corresponding object room tags. A room may be an
  open-plan zone; omit a wall where there is no physical boundary.
- `walls`: one straight run per `id`, from `from` to `to` along its centerline.
  Looking along it on that plan, name the room on the `left` and `right`.
  Use JSON null for a side outside the participating rooms. For a run heading
  +X, left is −Z. Record a shared wall **once**, not once per room. Split runs
  where adjacency, storey or desired behavior changes, not at every stud.
- **lower** (required): the physical section, e.g. core, lining, cladding, base,
  reveals, or sill. Clip these together at baseY + lowHeight when cut.
- **hide** (optional): remove the whole attachment when its wall lowers, e.g.
  glass, sash, door, casing, curtain, wall light, art, rail and brackets.
  Include the contents of a disappearing shelf. Don't saw a painting in half.
  A furnishing that needs a backdrop may instead warrant keeping the wall.
- Optional **groups** each have an `id`, `rooms` affected, `parts` and a `role`:
  **overhead** for clearable beams, fans and pendants; **obstruction** for a
  last-resort foreground blocker such as a tall screen; **keep** for an explicit
  protected feature. A beam crossing rooms can be one group if it clears as one.
  Split it at a support if only one bay should clear. Floors, stairs, desks,
  beds and ordinary furniture need no tags: unlisted parts stay as authored.

### Independent sources

Each member of `lower`, `hide` or `parts` is either a stable `maquette_id` string
or an exact selector such as `{"assembly":"south"}`. Use an assembly only if **all**
its members should behave alike. Otherwise list the part IDs. Cut membership
does not change editing/selection assemblies. No matching by name or proximity.

The final composition owns the join: shell, fit-out and detail authors supply
stable, globally unique part IDs; the integrator links them after registration.
Selectors expand across shared, interior and exterior stages to sorted ID arrays
in `manifest.json → cutaway`. List both skin variants if relevant; the viewer
must only affect the active one. Site stages use separate groups below. A part has one owner
per floor. If a single mesh spans incompatible behaviors, split it at source.
A cross-storey element that cannot be split should stay out of this first pass.

### Optional site blockers

On a static `plants` or `neighborhood` stage, set e.g.
`"isoBlockers": [[0, 2], [5]]`. Each nonempty list is one unit of visibility:
one tree including trunk and leaves, or one neighboring building including
its roof, trim and glazing. Use disjoint glTF mesh node indices resolved
from the source registry for that export. Leave roads, terrain and snow out.
Keep unrelated buildings separate. This does not change selection or layer IDs.
The prefix `iso-site:` is reserved for the viewer's derived fade groups.
Earlier viewers ignore this optional field. The uncut view and other modes
retain normal site visibility.

### Check and hand off

From the Maquette repo, with a new private output path:

```sh
# Sidecar: preflight alone, then build a new candidate. Never edits the input.
python3 Tools/cutaway.py "$MODEL" "$RULES"
python3 Tools/cutaway.py "$MODEL" "$RULES" "$CANDIDATE"
python3 Tools/check.py "$CANDIDATE"

# Alternative: exercise the inline Blender recipe with synthetic geometry.
work=$(mktemp -d)
"$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
  -P Tools/fixture-cutaway.py -P Tools/export.py -- "$work/Cut.maquette" --recipe Tools/fixture-cutaway.json
python3 Tools/check.py "$work/Cut.maquette"
```

The sidecar replaces only the cutaway block on a new copy, not a patch to a
previous block. Supply all participating floors together. Both paths reject
broken references, overlapping ownership, explicit floor exclusions and invalid
plan data. They cannot prove that a rail belongs to a wall or a polygon matches
the mesh. Review the plan overlay, left/right sides, opening ownership and
split points against the source. Hand off the source revision, recipe, checked
package, intended focus rooms and any intentionally retained blockers privately.
No changes to the master, published model or normal `visibleOn` rules required.

## Review in the viewer

In Iso, the viewer projects the viewport onto each room's low-cut plane.
Rooms enter when enough of their footprint lies inside the inset frame. A
wider exit margin keeps rooms open through small pans. This also works when
the center lies in a courtyard or unmapped gap. Shared partitions between
open rooms stay low. Other boundaries follow the camera, with an angular
margin near edge-on. Overhead groups clear for any participating room.

For walls outside those rooms, the viewer projects the run from the normal
section height onto the target plane. It lowers the run when that projected
area overlaps enough visible floor. This is an estimate, not per-mesh depth
testing. Independent room obstruction groups remain inactive. For explicit
site blockers the viewer projects the group's visible world bounds above each
target plane along the viewing ray. Overlap with the visible room polygon
fades the group as a whole; a smaller release threshold limits flicker.
Loose bounds can clear a group before any solid face overlaps.

Each site snapshot prefilters candidates for each floor. A 30° Iso ray reaches
at most √3 times the height above a room plane in horizontal distance. Reject
groups below that plane or beyond that reach from every room's footprint bounds,
with a small numerical margin. Reuse the lists while turning, panning and zooming.

Visible opaque and masked parts stay batched. Only during a partial fade do the
same picking and shadow nodes switch to full meshes in the transparent pass.
Hidden groups have no draw entries. Authored glass stays in the sorted pass and
inherits group opacity. No mesh conversion or stage rebuild runs on a fade tick.

On each floor the viewer prepares a permanent low wall and an upper section
with its authored attachments. Closed wall sections get a top face using
even-odd fill to preserve holes. Open or excessively complex sections may
remain uncapped. One opacity per group fades out over 120 ms and back over
250 ms at normal frame rates. Reversals continue from the current opacity.
Keep preview shading until the final fade callback, even if the camera has
already settled. Finishing a fade does not restart the camera timer.
Reduce Motion keeps these fades. No attachment is inferred from a name or
from its proximity to the wall.

On Mac, use a Debug executable and a new output basename. For a room with its
vertex average inside the footprint, this produces four quarter turns and matching
ordinary controls at the same poses. The output folder must already exist.

```sh
MAQUETTE_FLOOR=entry MAQUETTE_ROOM=study "$APP" --render-cutaways "$MODEL" "$work/study.png"
```

For tagged site stages the check also exercises a fade, reversal, disappearance
and return, comparing full and motion visibility, picking IDs and caster flags.

For a continuous sequence, add `MAQUETTE_MOVIE=1` and optionally
`MAQUETTE_ZOOM=5`. This writes 210 numbered 960×540 PNGs at a simulated
30 Hz. The path turns, reverses and completes a full rotation without
resetting visibility. The capture checks stage identity and fade completion;
it does not measure device frame pacing.

## Further viewer iteration (not part of authoring)

For an Iso cut, start with normal floor, skin, season and layer visibility.
A cutaway may only remove or reduce what survives; `keep` never resurrects a
hidden part. Use the existing result everywhere else. Treat the ordinary cut
as an upper bound and use an independent low section for eligible parts, even
when `visibleOn` normally preserves the whole part.

Consider explicit room selection and whole obstruction groups only where
the automatic pass still leaves important sightlines blocked. Preserve far
walls and check attachment ownership on both sides of shared partitions.
Keep the last stable decision near a boundary. Cache full/low representations;
don't rebuild sections on every gesture. Check silhouettes, caps, picking,
shadows, late-loaded interiors and restoration at all four diagonals before
expanding coverage. Never encode camera thresholds or animation times in the model.
