# Pocket Maquette — viewer parity

**First delivery:** open a real 636 document from Files, orbit the house on its site on iPad, zoom into the facade, then close it and open another document. Build the shipping path from the start. Do not compare engines or wait for a complete exporter before showing the first house.

**Reference:** site-cabin at `4bb7628`, specifically the 3D viewer, not the surrounding website. Target its capabilities on iPad, native equivalents on Mac, and a deliberate subset on iPhone. Match the questions people can answer, not web chrome or file layout. [AGENTS.md](AGENTS.md) supersedes the engine experiments in [the research](docs/rendering-options.md). Maquette owns its package. No dependency on a running website, sibling checkout or Prospector.

Work in order within each dependency chain. Each **Review** asks Julian to judge a concrete result before we multiply the work; continue independent tasks while waiting. Record decisions in the package spec, tests or durable guidance, not just here.

## 1. Next: reduce memory and verify interaction on devices

- [ ] Review the document controls, 2D elevations, mode switching and floor stack on iPad and compact iPhone. Check the revised floor labels, front direction and cut heights on device. Measure floor-switch latency and memory; move expensive section preparation off the UI actor.
- [ ] Recheck the iPhone 16 Pro exit during 636 loading. Get a matching crash or jetsam report before attributing it to memory. Measure peak footprint through the first fully shaded frame, not just model readiness.
- [ ] Repeat the M4 iPad Pro TestFlight comparison with Debug Statistics: wide orbit, zoom into the glass, orbit again, reset, repeat, rest. Compare FPS, GPU time and app memory with the first recording (15–17 FPS wide, 5–8 close, 2,866 → 3,097 MB). Check for lighting pops or stalls when full quality returns, stale shadows after changing floors and drift during repeated zooms and turns. Repeat without screen recording.
- [ ] Compare [motion shading](docs/static-rendering.md#motion-shading-after-the-resident-rollout) on iPad against PBR at rest, especially foliage highlights, cutout edges and coplanar finishes. Verify [prepared draws](docs/static-rendering.md#prepared-motion-draws) during full rotations and floor changes on device. Profile close-up GPU time (~11 ms on Mac) and target sustained 60 FPS on M4 iPad without sacrificing visual quality.
- [ ] Retest the upstream GLTF texture preload lifetime on every dependency update. Do not treat a released scene as proof its textures were released.
- [ ] **Review with Julian:** open the wide view, orbit to the other roof slope, pinch into a window, pan while pinching, lift one finger and keep turning. Watch for jumps, check reset and compare against the [Mac review frames](docs/export.md#matched-lighting-reviews). Tune pivot, sensitivity, zoom limits, material detail and shadow softness.
- [ ] Measure cold and warm time to first usable frame, peak memory and responsiveness during gestures. Check rotation, multitasking, toolbar accessibility and gesture alternatives. Verify pointer direction, pinch anchoring and resize on Mac; check the compact controls on iPhone.
- [ ] Close and open a different package. Test Finder/Files handoff, offline local open, incomplete iCloud downloads, cancellation, retry and switching mid-load. Verify the old model releases its resources and cannot replace the new one.

## 2. Prepare the site and package for larger models

- [ ] Audit the visible seam beside the driveway and the road connection against the registered Blender assembly. Check for missing, duplicated or misaligned surfaces before changing geometry. Reconcile the granite-chip exclusions, deck finishes and ceiling differences before promoting 636. Recheck both deck clearances and preserve the private source revision and export recipe.
- [ ] Check scale, north, winding, normals, color space and UVs against the source. Review sky/background and views through glass under fixed overcast lighting. Save a matched room-to-window reference when the interior is available.
- [ ] Extend the [v1 package contract](docs/export.md#draft-manifest-v1) with revision, origin/north, bounds and resource references. Author real assembly, room and layer tags and verify the first furnished 1812 room. Test repeated labels, shared resources and malformed packages against the exporter and reader. Check picking support before assigning selectable roles.
- [ ] On iPad, move the terrain while the house loads and check for jumps. Compare Debug Statistics readiness times with first visible frames. Check that a failed later stage leaves the camera usable and reload works. Draw on demand, coalesce input and pause when inactive.

## 3. Grow to the neighborhood without losing the phone

- [ ] Add texture variants and optional detail levels. Reduce remaining CPU draw preparation and GPU shading costs against the [matched WebGL orbit](README.md#comparing-the-full-site-with-webgl). Check the shadow transition on device; investigate reusing static caster depths instead of resubmitting them. Keep the full-detail scene as a visual reference. Export material and memory inventories.
- [ ] Measure duplicate embedded site textures before adding a shared image resolver. Check Meshopt support before requiring compression. Validate UV channel selection (including UV2 and invalid indices), vertex colors, normal maps, unlit/emissive surfaces, transparency, masked leaves, glass and clearcoat. Compare actual windows and foliage, not just successful imports. Fix producer errors upstream of the package.
- [ ] Keep scene preparation off the UI actor where possible. Bound concurrent uploads, reuse textures and track ownership across stages. Handle baked shadows before neighboring buildings appear. Fade arrivals and retry individual stages. Verify temporary rim and surrounding terrain transitions on device.
- [ ] Measure decoded and GPU memory, frame time and peak load on iPad and iPhone. Under pressure evict inactive detail before active rooms, restore the rim if needed, reduce future loads and allow re-entry. Verify one shared texture is released only after its last user. Don't infer resident cost from package size.
- [ ] **Second property check:** review the 1812 parcel and architectural shell, choose a whole-site camera, front direction and floors, and audit omissions (including curves and alternative assemblies). Open 1812 and 636 in succession on device. Check scale, orientation, missing optional stages and no leaked state.
- [ ] **Review:** compare near/far detail and navigation on actual hardware. Choose device budgets and what to simplify on iPhone before processing every texture or property.

## 4. Named places and perspective

- [ ] Export a per-document opening ID, primary and archived locations, including older exterior and room stations. Preserve position, target, up/roll, projection, orthographic span, reference aspect, lens shift, vertical field of view and floor when applicable. Reconcile all entries; never join on labels alone.
- [ ] Build the location picker, current-place label and quick return outside. Switch projection preserving live heading, pivot, apparent scale and framing. Support wide/tight framing, lens adjustment and reset. Ease between exterior views around the model, cancel at the live pose on input, and jump for initial placement, rooms, motion look and Reduce Motion.
- [ ] Implement exterior perspective drag/look, scroll pan and terrain clearance. Sample full ground even when hidden; distinguish a camera height limit from a visibility change. Test sloped approaches, rolled views, shifted lenses and portrait/landscape changes.
- [ ] **Review:** compare the same named views to the reference. Decide the iPad control arrangement and the smallest useful iPhone control set. Preserve one-tap recovery when lost.

## 5. Rooms, sections and layer controls

- [ ] **Decide with one room first:** which groups deserve manual toggles versus automatic visibility? Author stable layer membership, site/room variants, finished floor height, section height, grade surfaces, soil boundary, fill and occluder roles. Keep these rules independent of object names and projection.
- [ ] Selecting a room changes camera immediately. Load interior on demand after core readiness, coalesce requests, show status/retry, and never let a late load override a newer selection. Keep scenery when returning outside; unload unused interiors after a grace period or on pressure.
- [ ] Author and review real whole-object floor membership in Blender. Hide whole objects such as roofs and upper-floor furniture before slicing geometry. Keep shared objects visible and cut only elements that cross the section plane, such as continuous walls.
- [ ] Compose authored visibility, manual layers, site/room variants, full/shallow grade and seasonal flags. Generate the overhead room cut at the authored floor offset (reference: 1.4 m), cap exposed soil at the slice, preserve driveway fill and tie shadow fill to scenery. Restore full geometry on exit. Avoid clipping unrelated floors or losing required shadow casters.
- [ ] Verify locked overhead pan/zoom with room views; eye-height drag to look in place, pinch for framing and bounded flick inertia. Handle gesture handoff, cancellation and Reduce Motion. Match cut surfaces in drawing and picking. Cull only when safe.
- [ ] **Review:** enter the selected room, read its layout, switch to eye height, look through the window and return outside. Decide whether hidden geometry still casts shadows. Approve the section and layer recipe before authoring the remaining rooms on both properties.

## 6. Sun, seasons and snow

Can start after §3 once coordinates and material behavior are reliable. Recheck through windows after §5.

- [ ] Export site orientation, geographic/time-zone inputs or registered solar samples, seasonal dates, foliage groups, optional snow geometry and shelter footprints. Verify local noon against a known shadow direction, not the device clock. Decide how dates and clock labels should be presented.
- [ ] Implement fixed overcast without a time slider; summer/winter with site-local time scrubbing from early morning through darkness. Update sun direction, shadows, ambient fill, sky and unlit ground coherently. Match earlier winter twilight.
- [ ] Fade leaves without hiding trunks or mutating shared materials. Load accumulated snow lazily, reuse it, expose failure/retry and add falling snow sheltered by roofs. Test rapid reversal and choosing winter before plants load: no green flash or stale snow.
- [ ] **Review:** show matched morning/noon/evening frames in both seasons and the overcast baseline. Check indoor light, winter shelter and moving shadows at neighborhood and room scales. Tune art direction separately from physical orientation.

## 7. Additional ways to look and move

Can start after §4; complete indoor checks after §5.

- [ ] Verify relative Core Motion indoors and out, including rotation/resume. Add roll stabilization and explicit recentering. Preserve the prior mode on denial, cancellation or unsupported devices. This is not AR.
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
