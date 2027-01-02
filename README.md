# Pocket Maquette

A native architectural model viewer for iPad, iPhone and Mac. Open a [single-file Maquette document](docs/document.md) to start in Iso with the document’s framing.

The neutral grey backdrop follows Light and Dark Mode. A document with a [skybox](docs/package.md#skyboxes) shows its panorama instead in every view, aligned to true north. Turning changes your view of the horizon; panning and zooming do not move it.

## Opening a model in 1.0

Choose the new single file in Files or Finder. It has the same .maquette extension
as older directory packages, but the two formats are not interchangeable. To
convert a trusted existing export, follow [Finish a document](docs/export.md#finish-a-document).
Keep the original until you have checked your new model. Current camera and
selection state are not written into the file.

For offline use choose Keep Downloaded in Files. Before leaving the network,
open the model and try a floor cut. An opening image alone does not test all
resources. The embedded JPEG is for preview consumers, not a guarantee that
Files will display a thumbnail.

## Exploring a document

On iPad and iPhone, tap the model to hide the controls for a full-screen view. Tap again to bring them back without changing your camera or floor.

On iPhone and iPad, [return to the same model and view](docs/lifecycle.md) after leaving the app. Use Back to close the model and return to the file picker. On iPad and iPhone, the document menu also lets you open another model. The floor and camera pickers sit at the bottom left and right respectively, or in the window toolbar on Mac.

Choose Iso for a miniature viewed from 30° above the ground, diagonally across the building (45° from the nearest elevation). This puts a square floor tile in a 2:1 diamond. Choose 2D for an overhead plan, or Perspective for depth. In 2D, use the view menu beside the picker to choose Overhead, Front, Right, Back or Left. Drag to pan; the axes stay fixed. On a supported iPhone or iPad, Gyro starts from the perspective view and turns as you move the device. Select another mode to stop. Reset returns to the initial Iso view without changing the floor.

The floor picker follows the [document’s floor list](docs/package.md#floors-and-elevations). Pick the first entry for the whole building. Choosing a lower floor cuts the visible building at its authored height without changing the view. You can choose a floor while the building loads. If the document includes a separate interior, the first cut loads it on demand. Keep exploring while it loads; Retry Floor retries just the interior if it fails. Returning to the first entry restores the exterior. Iso cuts follow the document’s site visibility rules. Other cuts and 2D drawings hide the site. Documents without multiple floors or saved cameras don’t show the selector.

**Saved cameras:** If the document includes locations, choose the camera icon at the end of the floor picker. The adjacent menu lists the document’s views in order. Choose a name to visit its perspective and floor, or choose it again to undo any orbit, pan or zoom. Selecting a floor restores your previous framing. The camera icon returns to the last location you chose, initially the first in the list. Reset Framing from a saved camera returns to the whole model in Iso.

On a cut floor with [room metadata](docs/cutaway.md), Iso opens several rooms at once. Pan and zoom to frame the rooms you want to see. Shared partitions stay low. As you turn, upper walls and their assigned windows and fittings hide or reappear together, without a fade. Switch to 2D for the ordinary floor section. Switching from Iso to Perspective restores the whole building, even while a cut is loading. You can then select a floor in Perspective. Untagged buildings are unchanged.

In a [fixed-eye location](docs/package.md#saved-camera-locations), drag to look around from where you stand. Pinch or scroll to zoom the lens without moving. Camera Controls offers Look Around instead of Orbit. Untagged views still orbit.

Between exterior orbit cameras the view eases around the subject. Touch or click the model to stop where you are, drag to take over, or choose another location to redirect the move. The first view, trips into or out of a fixed-eye view or cut floor, and selections from Gyro or with Reduce Motion enabled switch immediately.

## Lighting

Open Lighting (cloud, sun or snowflake) in the toolbar. **Overcast** uses diffuse skylight and subtle shading where surfaces meet, with no direct sun or cast shadows. It shows summer geometry. **Summer** and **Winter** share a 5 AM–9 PM slider with clock noon at the center. Switch seasons at the same hour to compare shadows, without moving the camera or changing floors. The clock belongs to the model, not your device.

While dragging the time slider, the clock follows your finger and each preview frame uses the latest time. Release to see full shading and shadows at that minute, once camera motion has settled.

A [solar table and seasonal tags](docs/package.md#sun-and-seasons) make the comparison site-specific. Without a table, the viewer labels its example sun path as approximate. Untagged objects stay visible in both seasons; snow and leaf removal require authored geometry. This is a visual study, not a measure of indoor illuminance.

## Camera controls

In Iso and 2D, zoom in until the shorter side of the view spans 3 metres. Smaller opening frames stay available at their original scale.

In a model with [layout choices](docs/package.md#model-choices), tap or click an assigned item such as the bed to switch arrangements. Each tap advances to the next arrangement, wrapping from the last to the first. Two arrangements work like a toggle. The view stays put. Reopening the model starts with the original arrangement.

To orbit a room, pan it to the middle of the screen in Iso and choose Perspective. The heading, center and scale at the pivot carry over. A one-finger drag orbits that point, not the point where the drag starts. Two-finger panning moves the pivot horizontally through the model, not up into the air. Pinching uses the same horizontal plane under your fingers, with limited reach near the horizon. Returning to Iso keeps the heading and center and restores the 30° angle.

- **iPad and iPhone:** drag one finger to pan in Iso or 2D, or to orbit in Perspective and Gyro. Slide two fingers to pan and pinch to zoom. In Iso, twist two fingers to turn the model around its vertical axis. The viewing angle stays 30° above level and walls stay upright. Combine all three gestures freely.
- **Keyboard:** In Perspective, hold W/S to move forward or back and A/D to strafe left or right. Hold E to rise or Q to descend. WASD stays level and follows your heading. Combine the keys to move diagonally at the same speed. Drag to turn as you move. At a fixed-eye location, you can walk to a new position and look around from there. Reselect the location to return to its original position.
- **Mac:** drag to pan in Iso and 2D or orbit in Perspective. Use a trackpad rotation gesture in Iso to turn the model. Scroll with two fingers or Shift-drag to pan. Pinch, use a mouse wheel or Option-scroll to zoom at the pointer.
- **Toolbar:** Camera Controls offers Zoom In (⌘=), Zoom Out (⌘−), stepwise turns and movement. The zoom commands work around the center. Reset Framing (⌘0) restores the initial Iso angle and position.

## Loading and performance

Terrain appears first when present. Explore it while the exterior and building details load. A [site package](docs/export.md#assembled-site-comparisons) then adds neighboring buildings, distant terrain and vegetation without moving the camera. Zoom farther out on documents with surrounding terrain. Floor cuts and 2D drawings isolate the building. A failed later stage leaves the partial model available; Reload Model reopens the package from the beginning.

During camera movement, the viewer keeps the geometry, antialiasing and sunlight but skips the shadow caster pass, ambient occlusion and contact shadows. Full shading returns once the camera has been still for 240 ms.

Select the ladybug (**Debug Statistics**, ⇧⌘D) in the toolbar to show or hide the readout, including in TestFlight. It starts off. The readout doesn't intercept gestures or send telemetry.

- **FPS** is the renderer’s rolling frame rate. **GPU (ms)** is the latest available completed GPU submission time, not total frame latency. **App memory** is the current process footprint, not GPU allocation or peak memory. On iPhone and iPad, **Headroom** is the remaining allowance under the app’s current memory limit, not free device RAM. It’s a snapshot, not a guarantee that an allocation will succeed. **Triangles** counts active scene geometry, not just triangles in the camera frustum. Live samples refresh at most twice per second. At rest the view stops drawing and shows the last sample, not ongoing FPS.
- **Terrain ready** and **Model ready** are elapsed times from starting the open operation until the corresponding scene content is attached, not display presentation times. They include file access during loading, but not time in the file picker. The total excludes deferred interiors. You can turn the overlay on after loading to see the times.

## Camera checks

Run the camera math without a GPU:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/OrbitCamera.swift Tools/test-camera.swift -o "$work/camera-check"
"$work/camera-check"
```

Use the [Mac review command](docs/export.md#matched-lighting-reviews) with `--render-orbit` instead of `--render-model` for a fixed orbit, pan and zoom. These reference renders retain the authored camera for export comparisons; use `--render-views` to check the interactive Iso angle. Use `--render-stages` with a fresh output like `turn.png` to save `turn.first.png` after moving the first stage, check that subsequent arrivals preserve that pose, and save the final frame. Use a separate `--render-model` run for timings because rendering the intermediate image adds delay. These check rendering, not live input.

On iPad in Iso, swipe right from both the center and left edge. Both gestures should pan, never close the model. Use Back to return to the file picker. Reopen the model, pinch and twist over a window corner, slide both fingers together, lift one and continue panning. Check for jumps at contact changes and zoom limits. Rotate the device and resize the window, then reset. Compare with the initial Iso view and check that opening a second model starts fresh.

## Profiling the renderer

Use an optimized **Mac** build with the review entry point explicitly enabled. This does not add a profiling mode to TestFlight. Set `MODEL` to a local document path. Keep private models and captures outside source control.

```sh
work=$(mktemp -d)
XCODE_XCCONFIG_FILE="$PWD/ci_scripts/Mac.xcconfig" xcodebuild \
  -project Maquette.xcodeproj -scheme Maquette -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$work" \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) MAQUETTE_PROFILE' build
products="$work/Build/Products/Release"
app="$products/Pocket Maquette.app/Contents/MacOS/Pocket Maquette"
for mode in full motion spin; do
  /usr/bin/time -l "$app" --profile-model "$MODEL" "$mode"
done
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors \
  -I "$products" "$products/SwiftGLTF.o" Maquette/StaticMeshes.swift \
  Tools/test-static-meshes.swift -o "$work/check-meshes"
"$work/check-meshes"
```

Each phase reports upper median / nearest-rank p95 milliseconds for wall, GPU, caller element construction, framework update, setup and encoding. CPU phase times exclude submission and waiting. The first opening-stage frame is offscreen completion since open, not a presented frame or first terrain. Record live presentation timing separately on hardware.

Compare `full` and `motion` for matched wide and close orbits, then `spin` for repeated full turns at two tilts. The harness uses a single offscreen renderer at 2560 × 1440, discards the first four frames of each phase for timing and checks lighting restoration. Each frame waits for GPU completion. Wall time includes that wait; neither it nor GPU time alone is live FPS. Compare app footprint, Metal allocations (not additive to footprint) and the process peak from `time`. Repeat on hardware for gesture responsiveness, peak load and memory pressure.

To isolate motion shading, run these sequentially on a dense full-site model.
The reference bypasses only the matte approximation, **not** other motion settings.
The second command fails if no stage took the optimized path. A small or fully
metallic fixture can legitimately use only PBR.

```sh
MAQUETTE_REFERENCE=1 "$app" --profile-model "$MODEL" motion
MAQUETTE_REQUIRE_MATTE=1 "$app" --profile-model "$MODEL" motion
for ref in 1 0; do
  MAQUETTE_REFERENCE=$ref MAQUETTE_MOVING=1 "$app" --render-orbit "$MODEL" "$work/wide-$ref.png"
  MAQUETTE_REFERENCE=$ref MAQUETTE_MOVING=1 MAQUETTE_CLOSE=1 "$app" --render-model "$MODEL" "$work/close-$ref.png"
  MAQUETTE_REFERENCE=$ref "$app" --render-model "$MODEL" "$work/rest-$ref.png"
done
```

Expect subtle changes in motion; inspect foliage edges, wood, glazing and seams.
The stationary images should match. For separate resolution or MSAA probes,
prefix a command with `MAQUETTE_HALF=1` (half each dimension) or
`MAQUETTE_SAMPLES=1`, `2` or `4` (unsupported values use the scene default).
Check the reported size and sample count; do not use those overrides for the WebGL comparison.

To isolate [prepared PBR draws](docs/static-rendering.md#prepared-motion-draws),
keep matte shading on and compare these runs sequentially. The first uses
the original per-frame PBR renderer for non-matte draws. The second fails if
no prepared PBR pass completed on the GPU. Use a mixed full-site document, not
a small fixture without a matte stage. Repeat in `spin` mode to test culling.

```sh
MAQUETTE_FRAME_BATCHES=1 "$app" --profile-model "$MODEL" motion
MAQUETTE_REQUIRE_PBR=1 MAQUETTE_REQUIRE_MATTE=1 MAQUETTE_REQUIRE_CACHE=1 "$app" --profile-model "$MODEL" motion
```

For the complete change (including matte resource binding), compare moving
`--render-site`, `--render-orbit` and close `--render-model` against saved
captures from before the change, not just the PBR switch. Check a stationary
view separately. Keep all private captures outside the checkout.

For [static daylight](docs/static-rendering.md#static-daylight-cache), use these paired runs
sequentially on the same document. Use a new output prefix per run:

```sh
MAQUETTE_NO_CACHE=1 "$app" --profile-model "$MODEL" motion
MAQUETTE_REQUIRE_CACHE=1 "$app" --profile-model "$MODEL" motion
MAQUETTE_NO_CACHE=1 "$app" --check-shadows "$MODEL" "$work/reference"
"$app" --check-shadows "$MODEL" "$work/cache"
```

Compare the `start` and `idle` medians, not motion FPS. Check completed GPU replays
as well as scheduled hits. Compare matching opening, orbit, zoom, sun and floor PNGs.
Repeat with the room fixture to exercise a chair move. Prefix the window test below
with `MAQUETTE_REQUIRE_CACHE=1` to verify actual GPU replay after orbit.

Additional Mac checks (same profiling build; do not run concurrently with timings):

- `"$app" --check-reopen "$MODEL" "$OTHER_MODEL"` alternates two packages four times, checks scene deallocation, and prints post-close footprint, Metal allocation and weak resource probes. Prefix with `MAQUETTE_LOAD_ONLY=1` to isolate importing from drawing. Weak probes sample the shared stage; false can also mean no eligible shared stage. A successful exit checks scene lifetime, **not** absence of retained GPU resources.
- `"$app" --check-window "$ROOM" test` opens a temporary Mac test window with statistics enabled. It checks that frames settle after initial display, orbit, resize, lighting and floor changes. Use the [room fixture](docs/export.md#optional-static-object-metadata) on an active Mac display. Replace `test` with `keyboard` to check key presses and releases in a foreground viewer window instead.
- `"$app" --check-floors "$THREE" test` tests early selection, cancellation, retry, camera stability and exclusive picking of alternate skins. Export `Tools/fixture.py` as in [the recipe](docs/export.md#run-from-the-repository-root) with `--floors "$work/floors.json"` containing `[{"id":"roof","label":"Roof"},{"id":"upper","label":"2","cutY":0.75},{"id":"lower","label":"1","cutY":0.5}]`. Set THREE to that package. Run `--check-window` on it to verify SwiftUI starts the import.
- `"$app" --check-room "$ROOM" test` exercises selection, assembly transforms, layer/room visibility, material pass changes and section ray tests. `--check-interior` expects the original three-stage synthetic export with a roof and a cut floor; it checks a deferred interior attaches exactly once without resetting the camera. Neither command tests touch input.

On SceneSprockets updates, recheck whether its glTF → scene → PBR path still packs all vertices per submesh, and whether transparent ordering still creates new cached models before a second PBR depth sort. Compare a full-quality `--render-orbit` capture and repeated rotations before retiring the workarounds.

### Comparing the full site with WebGL

Use the same trusted full-site document for both runs. With the profiling build above, capture a single motion run. Pass a local site-cabin checkout with its existing npm dependencies (Three.js and esbuild). No website files are changed.

```sh
MAQUETTE_PRINT_POSES=1 "$app" --profile-model "$MODEL" motion > "$work/motion.log"
grep 'median ms' "$work/motion.log"
node Tools/compare-webgl.mjs "$MODEL" "$work/motion.log" /path/to/site-cabin
```

Open the printed loopback URL in Safari on this Mac. The server exposes only the comparison script, poses and selected GLBs at a random path. Stop it with Control-C after the results appear; it stops accepting connections after two minutes. Do not share the URL or the private model.

The comparison uses identical full-detail stages (no temporary rim or interior), camera matrices and orthographic spans at 2560 × 1440. Check the reported GPU and sample count. The Three.js control uses the site's exterior hemisphere and sunlight, not Maquette's PBR environment or the production site's optimized assets. WebGL reads one pixel to force completion; Metal waits for submission completion. Compare median wall times, not Metal GPU time against web wall time. Neither measures live frame pacing. Run separately, with no builds or other benchmarks competing for the GPU.

For plant changes, check the profile's placement, primitive and batch counts and compare the same full-quality orbit PNG before and after. Multiple opaque primitives can belong to one placed plant. Check repeated spin phases for memory growth and verify that detail and shadows return at rest.
