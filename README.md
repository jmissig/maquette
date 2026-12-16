# Pocket Maquette

A native architectural model viewer for iPad, iPhone and Mac. Open a [Maquette package](docs/export.md) to start at its authored view.

## Camera controls

- **iPad and iPhone:** drag one finger to turn and tilt the model. Slide two fingers to pan, pinch to zoom, or combine the two. The point between your fingers follows them.
- **Mac:** drag to turn and tilt. Scroll with two fingers or Shift-drag to pan. Pinch, use a mouse wheel or Option-scroll to zoom at the pointer.
- **Toolbar:** Camera Controls offers stepwise turns and movement. Zoom buttons work around the center. Reset Framing (⌘0) restores the authored view, including angle and position.

## Camera checks

Run the camera math without a GPU:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors Maquette/OrbitCamera.swift Tools/test-camera.swift -o "$work/camera-check"
"$work/camera-check"
```

Use the [Mac review command](docs/export.md#matched-lighting-reviews) with `--render-orbit` instead of `--render-model` for a fixed drag, pan and zoom. This checks rendering, not live input.

On iPad, pinch over a window corner, slide both fingers together, lift one and continue turning. Check for jumps at contact changes and zoom limits. Rotate the device and resize the window, then reset. Compare with the authored opening and check that opening a second model starts fresh.
