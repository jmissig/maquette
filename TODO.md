# Pocket Maquette — viewer parity

**First delivery:** open a real 636 document from Files, orbit the house on its site on iPad, zoom into the facade, then close it and open another document. Build the shipping path from the start. Do not compare engines or wait for a complete exporter before showing the first house.

**Reference:** site-cabin at `4bb7628`, specifically the 3D viewer, not the surrounding website. Target its capabilities on iPad, native equivalents on Mac, and a deliberate subset on iPhone. Match the questions people can answer, not web chrome or file layout. [AGENTS.md](AGENTS.md) supersedes the engine experiments in [the research](docs/rendering-options.md). Maquette owns its package. No dependency on a running website, sibling checkout or Prospector.

Work in order within each dependency chain. Each **Review** asks Julian to judge a concrete result before we multiply the work; continue independent tasks while waiting. Record decisions in the package spec, tests or durable guidance, not just here.

## 1. Establish the app and exporter together

- [x] [Building export and import baseline](docs/export.md): Mac checker resolves both development branches. Synthetic and registered building stages imported. Full document contract, matched visual comparison and device verification remain open.

- [ ] **Decide with Julian:** identify the authoritative registered 636 assembly, current revision, reference views and target iPad. Pick a wide overview, close material detail and a room looking out a window. Save private reference frames at known aspect, camera and light. Identify the 1812 source separately; don't assume the same authoring pipeline.
- [x] Resolve development branches in the app and check in matching revisions. Build for Mac and generic iOS. Register read-only packages and render exterior + shared with the authored camera and neutral lighting. First offscreen Mac frame inspected; this is not terrain or device acceptance.
- [ ] Check picking APIs when adding interaction. Arrange signed iPad access early. Keep fixtures and logic tests runnable without a GPU; don't build a simulator renderer.
- [ ] **Decide the exporter home and first payload.** Prefer a repeatable Blender export into a fresh staging directory and standard glTF geometry where the resolved importer preserves it. Reuse registered assembly and camera extraction work, not property-specific paths or a captured web scene as master. Keep loader fixes separable from property semantics. Document how to regenerate a package from a named source revision.
- [ ] Write the smallest versioned manifest spec and a tiny synthetic golden package alongside its reader and writer. Specify package-relative resources, units, axes, origin, transforms, identifiers stable across re-export, bounds, material/image references and opening camera. Define required vs optional data. Validate both ends: reject path escapes, duplicate IDs, missing essentials, unsupported versions and invalid transforms. Test repeated display names and shared resources.
- [ ] Verify the read-only .maquette flow on hardware: Files/Finder open, local and iCloud availability, scoped access through deferred reads, progress, cancellation, retry, replacement and close. Never write viewer state into the document. Test offline local open, incomplete download and switching documents mid-load.

## 2. First usable miniature — ground, house, camera

- [x] Export optional ground separately from the building and load it at the authored transform. Exercise a cropped site and a building-only fixture.
- [ ] Add sky/background and review the exterior with everything needed to see through windows. Verify bounds, scale, north, winding, normals, color space and UVs against source. Start with one fixed overcast light rig so material and camera errors are distinguishable.
- [ ] Attach scene roots at authored transforms. Show a preview or useful loading state, then interactive ground and sky, then the building. No auto-fit on late arrival. Draw on demand, coalesce input, pause when inactive and release resources on close.
- [x] Implement orthographic opening pose, stable orbit, screen-space pan, anchored pinch/trackpad zoom, reset and menu alternatives. See [camera controls](README.md).
- [ ] Check gesture handoffs, toolbar accessibility, resize, rotation and multitasking on devices. Verify pointer direction and pinch anchoring on a Mac trackpad.
- [ ] **Review on iPad:** compare the wide and close views at matching scale. Does it feel like handling a miniature? Tune pivot, zoom limits, sensitivity, surface detail and shadow softness. Delay the house deliberately, move the camera and confirm nothing jumps when it arrives. Record first visible ground/house times on a separate uninterrupted run.

## 3. Grow to the neighborhood without losing the phone

- [ ] Extend the exporter and manifest with independently loadable groups, dependencies, bounds, texture variants and optional detail levels. Map ground, exterior, shared inside/outside elements, neighborhood, surround, plants and on-demand interior to roles, not a fixed seven-file requirement. Export material and memory inventories.
- [ ] Resolve external images relative to their payload. Check Meshopt support before requiring compression. Validate UV channel selection (including UV2 and invalid indices), vertex colors, normal maps, unlit/emissive surfaces, transparency, masked leaves, glass and clearcoat. Compare actual windows and foliage, not just successful imports. Fix producer errors upstream of the package.
- [ ] Schedule decode off the UI actor, bound concurrent uploads, reuse textures and track ownership across stages. Apply current visibility before first draw. Fade arrivals, cancel stale work, keep useful partial scenes on failures and retry individual stages. Preserve temporary terrain edges until the surround replaces them.
- [ ] Measure decoded and GPU memory, frame time and peak load on iPad and iPhone. Under pressure evict inactive detail before active rooms, restore the rim if needed, reduce future loads and allow re-entry. Verify one shared texture is released only after its last user. Don't infer resident cost from package size.
- [ ] **Second property check:** export a minimal 1812 package now. Open both in succession without app changes. Check differing scale, orientation, missing optional stages and no leaked state. If sources aren't ready, use a second synthetic layout and keep real 1812 acceptance open.
- [ ] **Review:** compare near/far detail and navigation on actual hardware. Choose device budgets and what to simplify on iPhone before processing every texture or property.

## 4. Named places and perspective

- [ ] Export a per-document opening ID, primary and archived locations, including older exterior and room stations. Preserve position, target, up/roll, projection, orthographic span, reference aspect, lens shift, vertical field of view and floor when applicable. Reconcile all entries; never join on labels alone.
- [ ] Build the location picker, current-place label and quick return outside. Switch projection preserving live heading, pivot, apparent scale and framing. Support wide/tight framing, lens adjustment and reset. Ease between exterior views around the model, cancel at the live pose on input, and jump for initial placement, rooms, motion look and Reduce Motion.
- [ ] Implement exterior perspective drag/look, scroll pan and terrain clearance. Sample full ground even when hidden; distinguish a camera height limit from a visibility change. Test sloped approaches, rolled views, shifted lenses and portrait/landscape changes.
- [ ] **Review:** compare the same named views to the reference. Decide the iPad control arrangement and the smallest useful iPhone control set. Preserve one-tap recovery when lost.

## 5. Rooms, sections and layer controls

- [ ] **Decide with one room first:** which groups deserve manual toggles versus automatic visibility? Author stable layer membership, site/room variants, finished floor height, section height, grade surfaces, soil boundary, fill and occluder roles. Keep these rules independent of object names and projection.
- [ ] Selecting a room changes camera immediately. Load interior on demand after core readiness, coalesce requests, show status/retry, and never let a late load override a newer selection. Keep scenery when returning outside; unload unused interiors after a grace period or on pressure.
- [ ] Compose authored visibility, manual layers, site/room variants, full/shallow grade and seasonal flags. Generate the overhead room cut at the authored floor offset (reference: 1.4 m), cap exposed soil at the slice, preserve driveway fill and tie shadow fill to scenery. Restore full geometry on exit. Avoid clipping unrelated floors or losing required shadow casters.
- [ ] Implement overhead room pan/zoom without rotation or floor drift; eye-height drag to look in place, pinch for framing and bounded flick inertia. Handle gesture handoff, cancellation and Reduce Motion. Match cut surfaces in drawing and picking. Cull only when safe.
- [ ] **Review:** enter the selected room, read its layout, switch to eye height, look through the window and return outside. Decide whether hidden geometry still casts shadows. Approve the section and layer recipe before authoring the remaining rooms on both properties.

## 6. Sun, seasons and snow

Can start after §3 once coordinates and material behavior are reliable. Recheck through windows after §5.

- [ ] Export site orientation, geographic/time-zone inputs or registered solar samples, seasonal dates, foliage groups, optional snow geometry and shelter footprints. Verify local noon against a known shadow direction, not the device clock. Decide how dates and clock labels should be presented.
- [ ] Implement fixed overcast without a time slider; summer/winter with site-local time scrubbing from early morning through darkness. Update sun direction, shadows, ambient fill, sky and unlit ground coherently. Match earlier winter twilight.
- [ ] Fade leaves without hiding trunks or mutating shared materials. Load accumulated snow lazily, reuse it, expose failure/retry and add falling snow sheltered by roofs. Test rapid reversal and choosing winter before plants load: no green flash or stale snow.
- [ ] **Review:** show matched morning/noon/evening frames in both seasons and the overcast baseline. Check indoor light, winter shelter and moving shadows at neighborhood and room scales. Tune art direction separately from physical orientation.

## 7. Additional ways to look and move

Can start after §4; complete indoor checks after §5.

- [ ] Use Core Motion for a mutually exclusive device-look mode from the current perspective position, indoors and out. Anchor initial heading, handle north wrap, ignore roll, recenter and re-anchor on rotation/resume. Preserve the prior mode on denial, cancellation or unsupported devices. This is not AR.
- [ ] Add heading-relative WASD and Game Controller sticks for movement and look/orbit, walk/flight toggle and trigger altitude. Normalize diagonals, apply dead zones, stop on disconnect/focus loss/location change and respect terrain limits.
- [ ] **Review on hardware:** test both landscape orientations, motion comfort, controller directions, precision stops and returning to touch. Verify Mac keyboard, mouse and trackpad alongside iPad touch.

## 8. Close the parity gaps and repeat the export

- [ ] Audit secondary tools separately from the visible HUD. The reference has handlers behind a hidden framing panel. Cover clean view/reveal, PNG frame export, model camera, save/restore viewpoint per document and reset. Decide with Julian which belong in normal UI versus development tools; keep raw GLB inspection a diagnostic, not a second document contract.
- [ ] Run a reproducible export from each approved source into a new package. Validate assets, compare camera overlays and regenerate after a revision. Confirm saved poses either resolve safely or explain why they cannot. Keep private models and captures out of git.
- [ ] Replay both properties on iPad and Mac, then the agreed iPhone subset. Exercise cold/warm opens, missing assets, interruptions, memory pressure, rapid location/season switches, repeated close/reopen, VoiceOver, Dynamic Type and Reduce Motion. Record hardware, revision, results and explicit exceptions. A build alone is not visual acceptance.
- [ ] **Final walkthrough with Julian:** browse every named place, compare sightlines and light, navigate without gestures, recover from a failed load and open another document. File remaining differences by feature and device before declaring parity.

## Evidence and scope

Reference paths below are relative to the inspected site-cabin checkout. Consult behavior and tests, not just its backlog.

- Shell and tools: `cabin/viewer/index.html`, `renderer/{main,hud,site-picker}.js`, `renderer/{locations,site-views,stations}.json`.
- Production: `scripts/scene-recipes/`, `scripts/scene-targets/`, `scripts/build-solar-table.py`, `docs/{native-scene-targets,scenery-memory}.md`. Existing target scripts are precedents, not a Maquette exporter.
- Regression cases: port the applicable assertions in `tests/` for camera controls, site flight, room gestures/staging/culling, shared grades, terrain fill, residency, rendering, seasons, snowfall, device look, WASD and gamepad. Use deterministic synthetic fixtures for logic; keep an on-device checklist for perceptual checks.
- Separate from parity: deferred roof-lift slider, archived map navigation, general object interactions, AR and visionOS. Do not make them prerequisites for viewing a house.
