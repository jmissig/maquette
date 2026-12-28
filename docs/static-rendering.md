# Static rendering for Pocket Maquette

**Implemented locally; hardware acceptance pending.** Starting point: Maquette `2a1ea86`, SceneSprockets `21adc347`.

Keep SceneSprockets and its physically based materials. **Use the graph to describe what can change; draw the static world from persistent GPU resources.** A camera turn should change the view, visibility and glass ordering, not reconstruct the relationships between rooms, furniture and materials.

## Local rollout results

The main path now keeps imported geometry. A small graph proxy per placement supplies
bounds, picking, statistics and shadow casters. Motion normally filters out all but one owner
per resident order before expensive entry work; the framework still scans category
bits. On a cut, each independently visible [site group](cutaway.md#optional-site-blockers)
that can reach a room also keeps one representative in the same draw. The renderer
derives a dense slot mask from the immutable frame entries, not live graph nodes.
Slot zero is always enabled. A missing or masked representative turns off
its whole group in the existing per-node visibility mask.

Iso cutaways publish an immutable set of hidden mesh IDs with the camera.
The mask covers upper wall slices, attachments and site groups, never the
permanent wall feet. A tap skips masked hits before testing the nearest remaining
surface. During motion and in Overcast, the graph stays intact across cutaway
changes. For clipped surfaces and glass, the draw thread packs each stable
batch once per structure revision. Use the mask to rebuild only the instance
list for changed batches, sharing the packed primitives. Preserve first-visible
material order for coincident faces and exclude hidden glass before the depth
sort. Cache at most one filtered list per batch. Unsupported
materials keep the standard renderer with filtered entries.

For stationary direct sunlight, restore graph visibility before requesting
shadow casters. This also invalidates any shadow map recorded for a different
cut. Returning to motion exposes all groups to the mask again. Structural
edits (including floor, season and layout changes) rebuild the mask from
the new snapshot's IDs.

All eligible opaque/masked draws use the same stage renderer in live and offscreen
views. Mixed stages build instance lists over existing buffers, not new vertex arrays.
Glass stays in a single sorted graph pass. Untagged unsupported content (including
transmissive materials in the earlier parcel export) still uses the original graph importer. Keep its splitting and
glass-cache safeguards until the pinned dependencies no longer need them.

Stage edits are transactional and rebuild placement lists for affected stages only.
Each stage retains at most one alternate floor snapshot, sharing geometry and
textures. Site snapshots compare the authored membership sets rather than floor
names. Only seasonal stages key on season. An inactive building skin waits until
it is needed, then compares its own snapshot against the latest edits and floor.
They retain flattened world transforms, not an editable rig. Floor crossings alone
need new clipped vertices. A graph hit resolves to the selection independently of
the camera mask. See the [object contract](package.md#objects).
Loading an interior is an explicit session operation, not a change to opening stages.
The room controls, production metadata and touch selection UX are separate work.

On an M4 Pro the matched full-site motion run went from about 39–40 / 34 ms
(wide / close) to about 34 / 28.5 ms. Final three runs: 41.73 / 29.79, 33.74 / 28.43,
33.97 / 28.50 ms (first wide run was slower after the rebuild; not discarded).
Framework update dropped from ~11–12 ms to ~6 / 5 ms on the latter two runs. GPU remains ~26 / 22 ms. Metal allocation during repeated full
turns was stable around 1,597 MiB. One opening render peaked near 3.46 GB,
but the repeated forced redraw benchmark peaked near **4.3 GB**, higher than
the original ~3.7 GB. Do not infer a mobile memory pass. Continuous stationary
redraws cost ~150 ms each; the live view now pauses after settling instead.
In isolated stage-omission runs, plants accounted for ~12 ms of wide GPU time
and little close up; removing shared geometry reduced close GPU time by ~14 ms.
These are directional probes, not proposals to remove artwork or additive costs.

All 7,746,911 triangles return after Roof → Loft → 1 → G → Roof. Against the
saved opening, corner and site views, fewer than 0.01% of pixels changed per
frame; four elevations matched exactly. Two cut views differed (largest: 1,960
of 3,686,400 pixels). Draw ordering and batching changed, including the handling
of coplanar surfaces and crossing geometry. The differences are consistent with
edge/depth ties, not proof of identical material output. Recheck seams on device.

### Motion shading after the resident rollout

A shader control using unlit materials cut wide / close GPU time to about
10.5 / 8.8 ms. Unlit plants alone got to 16.3 / 21.4 ms. Halving each
dimension or disabling MSAA helped less than removing lighting. These probes
changed the image and are not the shipping configuration.

`MotionMatte` reuses resident geometry and approximates daylight only during
camera motion: a directional diffuse term, sky/ground fill, base color and
emission, mask coverage and neutral tone mapping. It targets simple, rough,
nonmetallic foliage and finishes with at least 20,000 placed triangles per
material per stage (no density threshold on the plant stage). Keep the existing
visibility, mirrored winding, UV transforms and instance transforms. Materials
needing other effects stay on PBR; glass still sorts separately. Missing shaders,
unsupported lighting or a failed split fall back to the existing stage draw.
The stationary path is unchanged. Recheck eligibility and the vertex/uniform
layout on dependency updates. Review the approximation again if daylight changes.

[Matched Mac runs](../README.md#profiling-the-renderer) on M4 Pro, full-site model,
2560 × 1440, 4× MSAA, same Release profiling binary, alternating paths:

- Previous motion PBR: wide 33.37 / 33.07 ms, close 27.72 / 28.54 ms.
- Mixed motion: wide 16.83 / 16.79 ms, close 17.48 / 17.41 ms.
  Six stages took the fast path. GPU medians ~8.7 / 10.8 ms, but framework
  update still takes ~6 / 5 ms. Four full turns at two tilts: medians
  19.56, 18.98, 19.17, 18.98 ms; peak process footprint 4.33 GB.
- Opening, orbit and site stationary PNGs matched the resident baseline exactly.
  Motion captures differ: mean absolute channel error ~1.88 wide and ~0.87
  close on an 8-bit scale, with visible shifts in tree highlights. Inspect
  the transition to full lighting on device; an average can hide local artifacts.

This improves motion by changing shading, **not** by reducing geometry,
sample count or resolution. It is not identical-quality Safari parity, an
improvement in peak memory, or a measurement of presented FPS.

### Prepared motion draws

A mixed stage keeps one matte argument buffer and one matte draw list per
visible stage rather than a chain of bindings per finish. Prepare world and
inverse-transpose normal matrices with the material index in matte batch order
once per stage snapshot. Compact visible records per frame, subtracting the
camera origin from translation only. This keeps one contiguous draw per batch
without an extra vertex-shader lookup. `MotionPBR` prepares the remaining eligible
opaque and masked triangles with SceneSprockets’ PBR vertex and fragment
shaders. Material records are shared by identity **and** normal/tangent
availability. Draw rows retain the original base instance; the frame filters
visible ranges and shifts the model by the camera origin. Only the motion
pass uses this path. Stage replacement rebuilds the plan; glass, unsupported
state and full quality stay on their existing paths.

On package updates, check the shader entry points, `PBRViewUniforms`,
instance layout, material table fields, vertex descriptor and mask state
against `PBRRenderer` and `PBRMaterialTable`. Run the [profile checks](../README.md#profiling-the-renderer)
to detect a silent fallback. Keep direct draw encoding: caching indirect
commands regressed the test when visibility changed during orbit.

Full-site model on M4 Pro at 2560 × 1440 and 4× MSAA, Release, wide / close:

- Baseline `dae3cf3`: 16.53 / 17.82 ms synchronous frame medians.
- Prepared draws: 12.34 / 14.22 and 12.04 / 13.83 ms. Summing median CPU
  update, setup and encoding yields ~2.0–2.8 ms vs ~6.3–7.2 ms before.
  Five PBR stages used 415 material records for 3,484 batches.
- With only the PBR optimization switched off: 15.77 / 16.83 ms.
- Full turns: 14.07 / 15.03 ms medians, 17.00 / 19.66 ms p95 on the first
  pair. Measure presented frames on devices; offscreen timings are not FPS.
- Three moving PNGs matched the baseline byte for byte and the stationary
  opening matched pixel for pixel. This is not a memory optimization.

### Static daylight cache

The default single directional shadow projection fits the visible scene bounds,
not the camera frustum. Keep the first successful depth array for this graph
revision. On a hit, use SceneSprockets’ `ShadowCasterRenderer` hook to copy the
already biased slice into the current submission with one full-screen triangle
instead of drawing every caster. Both material families share the same map.
The regular lighting, glass and contact-shadow passes still run. The saved
2048² depth32 slice costs 16 MiB beyond the replay ring; the original and new
rings can overlap temporarily while earlier frames retire.

The cache is per scene. A structural or transform revision (including stage
attachment, edits, section cuts, terrain visibility or moving the sun) drops
the recording and the replay. Late GPU completions only reach their own
recording. Camera poses are external overrides; movement skips shadows without
evicting the map. Keep materials immutable and publish edits through the graph.
If adding in-place opacity/texture edits, configurable depth bias, shadow size
or other caster settings, include these changes in invalidation. Additional
lights, explicit light shadow settings, skinning, morphs and LOD use fresh
shadows. Recheck this contract when upgrading SceneSprockets.

On an M4 Pro with the full-site model at 2560 × 1440 and 4× MSAA, a matched Release run
after movement measured 148.63 → 91.31 ms median wall time per forced redraw.
CPU update + setup + encoding fell from ~70 to ~19 ms. GPU time went from
74.38 to 71.57 ms. All 24 post-motion draws reused depth; none of the moving
frames did. This does not shorten the 240 ms settling delay or measure iPad FPS.
Of 18 [paired captures](../README.md#profiling-the-renderer) on the full-site model and the room
fixture, 16 matched pixel-for-pixel. The rotated and zoomed full-site views differed
by at most 2 and 5 levels per RGB channel respectively. The engine recomputes
camera-relative projection matrices, so don't assume exact equality after moving.

### Upstream texture lifetime

Normal builds use [the temporary SceneSprockets fix](https://github.com/jmissig/SceneSprockets/commit/02a4fc33d13b2a0f9195dfcbdb45281544a0ee07)
on `maquette/texture-lifetime`, one change on top of upstream `21adc347`.
No build hook edits SwiftPM checkouts. When upstream releases the initialized
results correctly, return the project reference to `schwa/SceneSprockets`
on `main`, resolve the lockfile and verify both [reopen checks](../README.md#profiling-the-renderer).
Check the weak texture probe and post-close Metal allocation across the run,
not just scene release or process footprint.

SceneSprockets `21adc347`, `GLTFMaterialResource.swift` in `GLTFTextureCache.preload`,
initializes an unsafe buffer of optional texture results and deallocates its storage
without deinitializing the elements. The imported shared texture survives while the
stage, vertex buffer and material all deallocate. No rendering is needed to reproduce.

In one Mac process alternating the full-site and parcel models four times via `--check-reopen`, post-close
Metal allocation climbed from 492 MB to 1,735 MB. The [one-line patch](../Tools/Upstream/release-texture-results.patch)
was tested with an isolated compiler file overlay against the identical source revision:
the texture probe cleared, rendered close-to-close Metal allocation stayed near 77 MB,
and load-only Metal allocation settled near 5 MB. Process footprint is a separate
measurement; it still rose before levelling near 1.47 GB in the rendered run.
The patch file records the same change for comparison with upstream.

## Original migration rationale

[BuildingLoader](../Maquette/BuildingLoader.swift) already produces a `GLTFAsset` with an immutable, instanced `PBRModel`. [BuildingScene](../Maquette/BuildingScene.swift) converts it back into mesh nodes through `ModelFile.load`. The scene material renderer then packs geometry into cached PBR models. [PlantBatch](../Maquette/PlantBatch.swift) fixes repeated packing within vegetation but still starts from those converted meshes.

There are **two different costs**. Conversion and repacking primarily hurt load time, memory and structural changes. The existing graph caches presentations and models; it does **not** upload every mesh on every orbit. Frame costs include entry processing, batch construction, visibility, pose preparation, draw encoding, shading and synchronization. Direct PBR still does per-frame work. Measure both costs independently.

- **Document and interaction:** keep hierarchy, authored transforms, camera, selectable assemblies, floor and room membership. Ownership is a tree; room, layer, category and variant membership can overlap. The graph need not contain a drawable node per primitive.
- **Resident stage:** retain the loader's model, bounds and compact lookup tables. Release temporary container data when safe. Share geometry and textures across instances. Bound residency by loaded stages, not by the number of views or floors visited.
- **Frame:** publish immutable snapshots to the draw thread. Supply camera-relative transforms, lighting, visible instances and ordered transparent draws. Keep the same rendering code for the live view and offscreen checks. No second engine, permanent dual path or new document format prerequisite.

## Migration order

### 1. Establish the cost of one frame

Use the [matched Safari orbit](../README.md#comparing-the-full-site-with-webgl) on the same Mac, with no competing builds. Save three warm runs, a cold open, a full spin and fixed captures outside Git. Record p50/p95 wall time, GPU time, CPU phases, peak footprint, Metal allocation, time to first presented frame and to first detailed frame. Count geometry uploads, repacks, batches and visible placements. Use MetalSprockets' CPU phase timings plus Instruments where necessary; wall minus GPU is **not** a CPU profile.

Reference: full-site model, 7.75M triangles, 2560 × 1440, 4× MSAA. Motion medians were ~39 ms wide / 34 ms close (~24 / 21 ms GPU), peak ~3.69 GB; warm Safari control ~13 / 10 ms. These are synchronous offscreen comparisons with different lighting, not live FPS or the production website. Keep resolution, model, pose, MSAA and motion/rest quality fixed while comparing paths. Record stationary redraw cost separately.

### 2. Replace plant repacking with the imported model

Start with vegetation: the reviewed full-site file has 847 placements, 963 opaque and 1,325 masked primitive instances, no blended surfaces or animation. Select eligibility from actual contents, not just a stage name.

1. Before transforming the document, retain the mapping from authored node to render instances. Don't split static primitives on the direct path. Retain `asset.model` and pass it to `MetalSprocketsPBR.PBRRenderer` instead of rebuilding it with `PBRGeometryBuilder`. Keep the original pose, mirrored winding, material bindings and mask cutoffs. Check that culling uses the model's node indices, **not** the old mesh-entry order. Multiple primitives can share a node; GPU-instanced copies may need separate visibility groups.
2. First replace the matching draw in [StablePBRRenderer](../Maquette/StablePBRRenderer.swift), with the graph still supplying required pass participation. One owner per draw per pass. Treat any temporary duplicate residency as a migration cost, not the destination. Then remove full mesh conversion for eligible stages as step 3 takes ownership of the passes.
3. Compare with the committed path via saved captures, not a permanent runtime flag. Require every placement, correct masked edges, no new geometry uploads during orbit, and no memory growth across repeated spins. Inspect both near and distant foliage, silhouettes and shadows. Verify a package **without** vegetation too.

### 3. Remove static meshes from per-frame graph traversal

Move plants, ground, rim and surround first. Keep `SceneView` and the camera/light graph initially. A public `sceneRenderStage(.afterOpaque)` hook (offscreen: `SceneGraphElement.renderStage`) can insert opaque content before glass. **It does not automatically add that content to shadow, AO/depth or transmission passes.** Do not use a decoration after glass. Check the actual pass order at the pinned revision.

Before removing graph geometry, supply the same resident draws to every required pass, via a stage-level material renderer or a small upstream extension if the public hooks are insufficient. Keep existing nodes for an unmigrated stage until parity is proved. Preserve shadow casters outside the camera frustum, depth convention, lighting origin, bounds, debug counts and picking. Never submit an object through both paths in the same pass.

Publish each prepared stage once, off the UI actor where possible. Keep coordinated reads, hash checks, cancellation and partial recovery. Retire old resources only after in-flight submissions finish. Confirm the rim disappears only after successful surround attachment and the house pivot never follows the terrain. Preserve terrain hiding in plans and floor cuts.

**Decision point:** compare the imported-model change against removing graph work. If the latter makes little difference, stop dismantling the graph. If GPU time dominates, profile overdraw, masked foliage, visible triangles and shader cost before more CPU work. The current GPU time alone exceeds the 16.7 ms frame budget.

### 4. Move mixed stages and protect semantic interactions

Next: neighborhood, exterior, shared, then on-demand interior. The first three include 2, 54 and 25 blended primitive instances respectively in the full-site model. Keep opaque/masked draws ahead of glass. Maintain one cross-stage back-to-front ordering for blended items; drawing complete stage models in stage order is not sufficient. Keep transmission separate from alpha blending. If needed, build an ordered list referencing existing primitives and materials, not new vertex buffers. Check both sides of windows during a full turn.

- Map a stable authored object ID to its assembly, parent transform, memberships and one or more stage-local instance handles. Reverse-map picking to the same ID. Use transient handles for older packages; never persist names or traversal indices as identity. Add whitelisted IDs and memberships to the exporter and reader together, separately from the first rendering change.
- Exercise a synthetic furnished room and later one furnished parcel room: tap a cushion to select the sofa; hide furniture without hiding fixtures; move one chair without moving another that shares its mesh. Use a furnished export rather than an architectural shell. Promote only moving subtrees to dynamic transforms; no scene-wide rebuild.
- Keep [FloorSection](../Maquette/FloorSection.swift) working until direct draws support cuts. Hide whole objects by membership where available. For crossing walls and stairs, replace **only** affected primitives with section geometry. Keep clipping consistent for drawing, shadows and picking. Test Roof → Loft → 1 → G → Roof, all elevations, perspective, and a document with different or absent floors.

### 5. Make redraw and invalidation explicit

- **Camera only:** update view, culling and glass order. Reuse immutable batches. No asset decoding, repacking or full semantic traversal.
- **Selection / room / floor:** update highlights and visibility for affected groups; recut only crossings. Invalidate affected shadow casters.
- **Stage arrival, transform or material change:** invalidate affected ranges, bounds, picking and dependent passes. Coalesce updates. A material becoming transparent changes its pass.
- **Sun or caster change:** refresh shadow depth. Reuse it across views only with valid light-space coverage, stable origin and correct in-flight texture ownership. Camera-fitted cascades may need refitting. Keep the current motion policy until reuse is verified.
- **Still scene:** render the final fully lit frame after motion settles, then stop redundant redraws. Resume for input, gyro, resize, stage arrival, animation or lighting. Do not let the debug overlay drive the scene.

## Acceptance and rollout

Keep each step independently reversible. First require a repeatable CPU or memory benefit with no material regression elsewhere. Target a matched motion median below 25 ms as an intermediate milestone, then Safari parity and sustained 60 FPS on the M4 iPad Pro. Neither offscreen timings nor reduced image quality count as a device pass.

Run the camera, reader and mesh checks, add synthetic tests for mapping, shared instances, invalidation and visibility, and build Mac and iOS Release. Compare the opening, close glass, whole disk, elevation and restored roof; explain pixel differences. Reopen the full-site and parcel models alternately and check peak and retained memory. Remove obsolete primitive splitting, glass sorting and plant packing workarounds only when their regression cases pass.

**Human review:** show matched images and timings after the first complete site migration, then review moving/rest lighting and touch on iPad. Check iPhone 16 Pro under the normal memory limit. No signing, entitlement, tag, shared package or Cloud workflow changes for this migration. Use TestFlight for hardware confirmation, not the optimization loop.
