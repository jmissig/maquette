# Furniture layouts and working parts

**First implementation · 27 December 2026.** Start with one question: would the bedroom
work better with the bed against the other wall? Compare from the same place,
without opening another model, entering an edit mode or moving furniture by hand.

## First milestone: tap the bed to switch layouts

Tap the bed or quilt to switch from the window wall to the side wall. The bed,
linen, table and lamp move together. Tap again to center the bed and return
the table to its starting spot. A third tap restores the original layout.
The camera and lampshade choice stay put. No menu, picker or edit mode.

Keep the model API independent of input: set a choice ID to an option ID.
The tap handler advances in authored order using this same API, wrapping
after the last option. Two-option choices still toggle.

## One choice, many affected parts

A choice selects one option. Its effects describe what changes. A bedroom
layout is one choice, not a switch per piece of furniture. Doors, shades and
lamps have independent choices. Never export every combination as a separate
scene.

Use the existing [object and assembly IDs](package.md#objects).
An assembly can contain many meshes; a choice can affect many assemblies.
Keep input bindings separate from the affected parts: moving a lamp with
the bed need not change what tapping the lamp does.

The [package contract](package.md#model-choices) and [bedroom example](../Tools/fixture-bedroom.json)
show the layout cycle and a separate two-state choice. Author transforms directly in the
recipe today. A later Blender workflow could derive them from reference frames.

Author the original arrangement once in Blender. Place named reference frames
(empties) for the alternative arrangements in a review collection. Export the
rigid change from the original frame to each alternative in package coordinates.
For the example, rotate about the shared pivot around +Y, then translate in
metres. Never rotate each pillow about its own center. Allow separate effects
when a table stays against a wall. Only export additional geometry for actual
substitutions, with mutually exclusive membership and an explicit default.

Apply the selected option to the immutable original, never to the last result.
An empty option restores that choice's baseline. One owner per affected part
and property (placement, variant visibility, fixture output); reject conflicting
writes after expanding assemblies. Validate IDs, defaults, finite transforms
and target support in exporter and reader. No scripts or arbitrary commands.
Keep old packages unchanged. Before shipping geometry alternatives, guard
against older readers drawing every alternative at once; use a required format
revision if necessary. The current contract allows hiding existing parts, not loading replacements.

## Implementation and review gates

Steps 1–3 have a synthetic fixture. Real bedroom review, transitions and lighting remain open.

1. **Switch arrangements programmatically.** Extend the synthetic
   room fixture and `--check-room`. Add a session-local choice-ID → option-ID map.
   Resolve it into the existing `StageContents.Edit` and `BuildingScene.apply`
   transaction, extending translation to rigid transforms. Update snapshot
   matching and the original-model shortcut together. Publish the choice only
   if preparation succeeds. Preserve framing, floor, time and unrelated choices.
   Apply current selections to later interior arrivals. Don't modify packages
   or persist experimental layouts across opens initially.
2. **Prove reversibility.** Run A → B → B → C → A without UI. A repeated
   selection should do no work. Compare the final transforms and render with
   the original. Check that a failed switch leaves the last complete layout
   intact. Repeat with an independent choice active and across floor changes.
3. **Wire the tap before the first review.** Use the displayed camera and
   full scene hit test to resolve the nearest visible part to its assembly.
   Bind only the authored bed and linen triggers. Consume a successful tap
   instead of toggling the toolbar. Keep drag and pinch separate. Verify on
   iPad that tapping the moved bed cycles through all layouts without shifting the view.
4. **Make comparison fast.** Measure first and repeated switches on a full
   model. Target visible response within 100 ms on iPad, with no document
   reload, texture decode or unrelated stage rebuild. Existing edits can
   rebuild an entire affected stage. If costly, isolate movable groups in a
   small prepared batch sharing mesh and texture resources. Fade only changed
   parts; reuse preview shading until settled. Never rebuild a stage per tick.
   Check repeated reversals, no drift, stable memory, picking at the new
   position, no hits at the old position, refreshed shadows and idle redraw stop.
5. **Add a hinged door and a shade.** Same choices, different transitions.
   Rotate the leaf and handle about an authored hinge, not the frame. Use a
   slide for a sliding panel; use authored endpoints for a deforming blind.
   Reverse from the displayed pose. Keep cutaway attachments and clipping
   authoritative. An open door must not resurrect a hidden wall. Test a floor
   change mid-transition and compare both endpoints with Blender.
6. **Connect a lamp to [Lamplight](lamplight.md).** Start with one fixture ID,
   a glowing shade and a localized pool of light that follows the layout.
   Keep fixture state separate from the sun clock. Verify no stale baked light
   at the old location, no spill through closed walls and no loss of the
   daylight shadow cache when off. Model-only: no physical device commands.

Review one real bedroom from Iso, overhead and eye height before expanding scope.
Free placement, physics, scripting and a general scene editor are out of scope.
