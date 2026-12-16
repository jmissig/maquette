# Pocket Maquette

A native architectural model viewer for iPad, iPhone and Mac. Open a [Maquette package](docs/export.md) to start at its authored view.

## Camera controls

- **iPad and iPhone:** drag one finger to turn and tilt the model. Slide two fingers to pan, pinch to zoom, or combine the two. The point between your fingers follows them.
- **Mac:** drag to turn and tilt. Scroll with two fingers or Shift-drag to pan. Pinch, use a mouse wheel or Option-scroll to zoom at the pointer.
- **Toolbar:** Camera Controls offers stepwise turns and movement. Zoom buttons work around the center and move into the menu in narrow windows. Reset Framing (⌘0) restores the authored view, including angle and position.

## Loading and performance

Terrain appears first when present. Explore it while the exterior and building details load. A failed later stage leaves the partial model available; Reload Model reopens the package from the beginning.

Select the ladybug (**Debug Statistics**, ⇧⌘D) in the toolbar to show or hide the readout, including in TestFlight. It starts off. The readout doesn't intercept gestures or send telemetry.

- **FPS** is the renderer’s rolling frame rate. **App memory** is the current process footprint, not GPU allocation or peak memory. **Triangles** counts active scene geometry, not just triangles in the camera frustum. Live samples refresh at most twice per second.
- **Terrain ready** and **Model ready** are elapsed times from starting the open operation until the corresponding scene content is attached, not display presentation times. They include file access during loading, but not time in the file picker. The total excludes deferred interiors. You can turn the overlay on after loading to see the times.

## Camera checks

Run the camera math without a GPU:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/OrbitCamera.swift Tools/test-camera.swift -o "$work/camera-check"
"$work/camera-check"
```

Use the [Mac review command](docs/export.md#matched-lighting-reviews) with `--render-orbit` instead of `--render-model` for a fixed drag, pan and zoom. Use `--render-stages` with a fresh output like `turn.png` to save `turn.first.png` after moving the first stage, check that subsequent arrivals preserve that pose, and save the final frame. Use a separate `--render-model` run for timings because rendering the intermediate image adds delay. These check rendering, not live input.

On iPad, pinch over a window corner, slide both fingers together, lift one and continue turning. Check for jumps at contact changes and zoom limits. Rotate the device and resize the window, then reset. Compare with the authored opening and check that opening a second model starts fresh.
