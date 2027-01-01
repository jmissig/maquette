# Pocket Maquette — viewer parity

**Reference:** site-cabin at `4bb7628`, specifically the 3D viewer, not the surrounding website. Target its capabilities on iPad, native equivalents on Mac, and a deliberate subset on iPhone. Match the questions people can answer, not web chrome or file layout. [AGENTS.md](AGENTS.md) supersedes the engine experiments in [the research](docs/rendering-options.md). Maquette owns its package. No dependency on a running website, sibling checkout or Prospector.

Work in order within each dependency chain. Each **Review** calls for human review of a concrete result before we multiply the work; continue independent tasks while waiting. Record decisions in the package spec, tests or durable guidance, not just here.

## 1. Verify the current release on devices and reduce memory use

- [ ] Review the document controls, 2D elevations, mode switching and floor stack on iPad and compact iPhone. Check the revised floor labels, front direction and cut heights on device. Record rapid floor toggles for flicker, including the first interior load. Measure tap-to-display latency and memory with the previous building floor retained; move expensive uncached section preparation off the UI actor.
- [ ] Confirm the signed iOS distribution includes Increased Memory Limit. Record App memory and Headroom during loading and orbit on both devices; don't assume extra memory is available.
- [ ] Recheck the iPhone 16 Pro exit when loading the full-site model. Get a matching crash or jetsam report before attributing it to memory. Measure peak footprint through the first fully shaded frame, not just model readiness.
- [ ] Recheck v0.4's dark output and magenta tiles on the M4 iPad Pro with the full-site model and removable floors. Compare the live view with the sRGB reference, then repeat continuous orbit, fast zoom, and stop/start gestures. Check the recording frame by frame, not just the final still.
- [ ] Repeat the M4 iPad Pro TestFlight comparison with Debug Statistics: wide orbit, zoom into the glass, orbit again, reset, repeat, rest. Compare FPS, GPU time and app memory with the first recording (15–17 FPS wide, 5–8 close, 2,866 → 3,097 MB). Check for lighting pops or stalls when full quality returns, stale shadows after changing floors and drift during repeated zooms and turns. Repeat without screen recording.
- [ ] Compare [motion shading](docs/static-rendering.md#motion-shading-after-the-resident-rollout) on iPad against PBR at rest, especially foliage highlights, cutout edges and coplanar finishes. Verify [prepared draws](docs/static-rendering.md#prepared-motion-draws) during full rotations and floor changes on device. Profile close-up GPU time (~11 ms on Mac) and target sustained 60 FPS on M4 iPad without sacrificing visual quality.
- [ ] Return to upstream SceneSprockets when it includes the [texture lifetime fix](docs/static-rendering.md#upstream-texture-lifetime). Recheck post-close Metal allocations in both reopen modes and verify repeated opens on iOS.
- [ ] **Review:** in Iso, pan the wide view, twist and pinch into a window, lift one finger and keep panning. Verify the model turns upright at fixed elevation, rightward swipes (including from the edge) pan without closing, and Back opens the picker. In Perspective, orbit to the other roof slope. Watch for jumps, check reset and compare against the [Mac review frames](docs/export.md#matched-lighting-reviews). Tune pivot, sensitivity, zoom limits, material detail and shadow softness.
- [ ] Measure cold and warm time to first usable frame, peak memory and responsiveness during gestures. Check rotation, multitasking, toolbar accessibility and gesture alternatives. Verify pointer direction, pinch anchoring and resize on Mac; check the compact controls on iPhone.
- [ ] Run the [document lifecycle checks](docs/lifecycle.md) on iPhone and iPad, including Files Recents, per-window restoration, lock during load, changed manifests and memory pressure. Close and open a different package. Test Finder/Files handoff, offline local open, incomplete iCloud downloads, cancellation, retry and switching mid-load. Verify the old model releases its resources and cannot replace the new one.

## 2. Prepare the site and package for larger models

- [ ] Audit the visible seam beside the driveway and the road connection against the registered Blender assembly. Check for missing, duplicated or misaligned surfaces before changing geometry. Reconcile the granite-chip exclusions, deck finishes and ceiling differences before promoting the full-site package. Recheck both deck clearances and preserve the private source revision and export recipe.
- [ ] Check scale, north, winding, normals, color space and UVs against the source. Review sky/background and views through glass under fixed overcast lighting. Save a matched room-to-window reference when the interior is available.
- [ ] Extend the [v1 package contract](docs/package.md) with revision, origin/north, bounds and resource references. Author real assembly, room and layer tags and verify a furnished room on the parcel. Test repeated labels, shared resources and malformed packages against the exporter and reader. Check picking support before assigning selectable roles.
- [ ] On iPad, move the terrain while the house loads and check for jumps. Compare Debug Statistics readiness times with first visible frames. Check that a failed later stage leaves the camera usable and reload works. Verify drawing stops at rest and in the background, then resumes on input or foregrounding without a stale frame.

## 3. Fit the full neighborhood on mobile devices

- [ ] Export material and memory inventories. Add texture variants and optional detail levels where device measurements justify them. Compare against the full-detail scene and the [matched WebGL orbit](README.md#comparing-the-full-site-with-webgl).
- [ ] Investigate what more Maquette can do with Blender procedural textures. Compare baking at export with recreating selected patterns in Metal, checking close-up detail, package size, texture memory and rendering cost on iPad.
- [ ] Measure duplicate embedded site textures before adding a shared image resolver. Check Meshopt support before requiring compression. Validate UV channel selection (including UV2 and invalid indices), vertex colors, normal maps, unlit/emissive surfaces, transparency, masked leaves, glass and clearcoat. Compare actual windows and foliage, not just successful imports. Fix producer errors upstream of the package.
- [ ] Keep scene preparation off the UI actor where possible. Bound concurrent uploads, reuse textures and track ownership across stages. Handle baked shadows before neighboring buildings appear. Fade arrivals and retry individual stages. Verify temporary rim and surrounding terrain transitions on device.
- [ ] Measure decoded and GPU memory, frame time and peak load on iPad and iPhone. Under pressure evict inactive detail before active rooms, restore the rim if needed, reduce future loads and allow re-entry. Verify one shared texture is released only after its last user. Don't infer resident cost from package size.
- [ ] **Second property check:** review the furnished parcel, confirm the opening camera and front direction, test the roof toggle, and audit omissions (including curves and alternative assemblies). Open the parcel and full-site models in succession on device. Check scale, orientation, missing optional stages and no leaked state.
- [ ] **Review:** compare near/far detail and navigation on actual hardware. Choose device budgets and what to simplify on iPhone before processing every texture or property.

## 4. Named places and perspective

- [ ] Export a per-document opening ID, primary and archived locations, including older exterior and room stations. Preserve position, target, up/roll, projection, orthographic span, reference aspect, lens shift, vertical field of view and floor when applicable. Reconcile all entries; never join on labels alone.
- [ ] Review the camera segment, location menu and return to floors on iPad and iPhone. Switch projection preserving live heading, pivot, apparent scale and framing. Support wide/tight framing, lens adjustment and reset. Verify exterior transitions on iPad and iPhone: interrupt by touch, redirect mid-arc, and check immediate placement for rooms, Gyro and Reduce Motion.
- [ ] Implement exterior perspective drag/look, scroll pan and terrain clearance. Sample full ground even when hidden; distinguish a camera height limit from a visibility change. Test sloped approaches, rolled views, shifted lenses and portrait/landscape changes.
- [ ] **Review:** compare the same named views to the reference. Decide the iPad control arrangement and the smallest useful iPhone control set. Preserve one-tap recovery when lost.

## 5. Rooms, sections and layer controls

- [ ] Author [two layouts](docs/export.md#author-a-bedroom-layout) for a real bedroom. On iPad and iPhone tap the bed to switch, then tap it again to restore. Check gesture conflicts, occlusion, shadow updates, switch latency and memory before adding [transitions and working parts](docs/interactions.md).

- [ ] Verify [multi-room cutaways](docs/cutaway.md) on iPad. Record slow turns, reversals and pans at room boundaries. Check frame pacing, memory, cap seams, floor/skin/layer exclusions, attachment timing, picking, shadows and restoration. Recheck the reported flicker when switching between adjacent cuts with instant visibility, separately from camera turns. Review independent obstruction groups separately from wall attachments.
- [ ] Consider camera-aware visibility for site stages and objects. Compare two overhead plans before deciding whether the document should override the viewer's camera-mode defaults.
  - Proposal only: `visibleWhen` could combine lists of modes, floors and seasons (any within a list, all specified lists must match). Decide how to distinguish elevations from plans, express alternatives and relate this to [existing visibility rules](docs/package.md#floor-visibility).
- [ ] **Decide with one room first:** which groups deserve manual toggles versus automatic visibility? Author stable layer membership, site/room variants, finished floor height, section height, grade surfaces, soil boundary, fill and occluder roles. Keep these rules independent of object names and projection.
- [ ] On iPad and iPhone, switch floors during initial load and interior download, return to Roof and open another document. Verify retry with a missing iCloud stage, camera stability and memory headroom while both variants are resident.
- [ ] On room selection, move the camera immediately and reuse the interior loader. Keep scenery on return outside; release unused interiors after a grace period or under memory pressure.
- [ ] Review Blender exports in iso and overhead: cycle the multi-level model and toggle the roof on the furnished parcel. Verify whole assemblies disappear together, retained furniture and windows stay intact, only intended walls and stairs are sliced, and Roof restores the original scene.
- [ ] Resolve the dark overlap inside the hillside model’s ground-floor garage in Iso. Compare the ground and buried base against the unobstructed 2D plan; keep the driveway, neighboring houses and local vegetation intact.
- [ ] Compose authored visibility, manual layers, site/room variants, full/shallow grade and seasonal flags. Generate the overhead room cut at the authored floor offset (reference: 1.4 m), cap exposed soil at the slice, preserve driveway fill and tie shadow fill to scenery. Restore full geometry on exit. Avoid clipping unrelated floors or losing required shadow casters.
- [ ] Verify locked overhead pan/zoom with room views. Test fixed-eye drag and lens pinch on iPad and iPhone. Add bounded flick inertia. Handle gesture handoff, cancellation and Reduce Motion. Match cut surfaces in drawing and picking. Cull only when safe.
- [ ] **Review:** enter the selected room, read its layout, switch to eye height, look through the window and return outside. Decide whether hidden geometry still casts shadows. Approve the section and layer recipe before authoring the remaining rooms on both properties.

## 6. Sun, seasons and snow

- [ ] Verify the registered solar table and model north against a known shadow at each site. Check interior and exterior light while scrubbing on iPad, including painted surfaces and window transmission. Measure redraw latency and shadow quality near the house.
- [ ] Check rapid reversals and selecting Winter before vegetation loads on device. Assess foliage fades and lazy snow residency/retry for larger studies. Author shelter footprints before adding falling snow.
- [ ] **Display P3 and HDR:** carry color-managed wide-gamut materials and lighting through a linear 16-bit float render target. Tone-map to the display’s current EDR headroom, with a matching SDR fallback. Keep motion and resting views consistent.
- [ ] On M4 iPad Pro, compare a shaded interior looking out at sunlit snow in HDR and SDR. Check shadow detail, bright reflections and color accuracy as display brightness changes. Measure GPU time, memory and frame pacing against the sRGB baseline.
- [ ] **Review:** show matched morning/noon/evening frames in both seasons and the overcast baseline. Check indoor light, winter shelter and moving shadows at neighborhood and room scales. Tune art direction separately from physical orientation.

## 7. Additional ways to look and move

Can start after §4; complete indoor checks after §5.

- [ ] Verify relative Core Motion indoors and out, including rotation/resume. Add roll stabilization and explicit recentering. Preserve the prior mode on denial, cancellation or unsupported devices. This is not AR.
- [ ] Add Game Controller sticks for movement and look/orbit, walk/flight toggle and trigger altitude. Normalize diagonals, apply dead zones and stop on disconnect/focus loss/location change. Apply terrain limits to controller and WASD movement.
- [ ] **Review on hardware:** test both landscape orientations, motion comfort, controller directions, precision stops and returning to touch. Verify Mac keyboard, mouse and trackpad alongside iPad touch.

## 8. Close the parity gaps and repeat the export

- [ ] Audit secondary tools separately from the visible HUD. The reference has handlers behind a hidden framing panel. Cover clean view/reveal, PNG frame export, model camera, save/restore viewpoint per document and reset. Decide with Julian which belong in normal UI versus development tools; keep raw GLB inspection a diagnostic, not a second document contract.
- [ ] Run a reproducible export from each approved source into a new package. Validate assets, compare camera overlays and regenerate after a revision. Confirm saved poses either resolve safely or explain why they cannot. Keep private models and captures out of git.
- [ ] Replay both properties on iPad and Mac, then the agreed iPhone subset. Exercise cold/warm opens, missing assets, interruptions, memory pressure, rapid location/season switches, repeated close/reopen, VoiceOver, Dynamic Type and Reduce Motion. Record hardware, revision, results and explicit exceptions. A build alone is not visual acceptance.
- [ ] **Final walkthrough:** browse every named place, compare sightlines and light, navigate without gestures, recover from a failed load and open another document. File remaining differences by feature and device before declaring parity.

## Evidence and scope

Reference paths below are relative to the inspected site-cabin checkout. Consult behavior and tests, not just its backlog.

- Shell and tools: `cabin/viewer/index.html`, `renderer/{main,hud,site-picker}.js`, `renderer/{locations,site-views,stations}.json`.
- Production: `scripts/scene-recipes/`, `scripts/scene-targets/`, `scripts/build-solar-table.py`, `docs/{native-scene-targets,scenery-memory}.md`. Existing target scripts are precedents, not a Maquette exporter.
- Regression cases: port the applicable assertions in `tests/` for camera controls, site flight, room gestures/staging/culling, shared grades, terrain fill, residency, rendering, seasons, snowfall, device look, WASD and gamepad. Use deterministic synthetic fixtures for logic; keep an on-device checklist for perceptual checks.
- Separate from parity: deferred roof-lift slider, archived map navigation, general object interactions, AR and visionOS. Do not make them prerequisites for viewing a house.
