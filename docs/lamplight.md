# Lamplight in the miniature

**Design direction and research · 23 December 2026**

Keep the lighting mode separate from the sun study. The sun study asks where a shadow falls at a given hour. Lamplight asks what it feels like to come home and see a light on upstairs. Judge it by that feeling, not by the accuracy of the shadows.

Imagine looking through a window at dusk. A reading lamp picks out the arm of a chair and warms a patch of wall. The hall beyond is dim. Lift the roof and turn the model: the same chair should still look inviting. The house hasn't changed just because we opened the miniature.

## What to borrow from Home Assistant

These are community projects, not a single built-in dollhouse feature. Home Assistant supplies the device states. The interesting differences are in how each project makes those states visible.

- **[HA Dollhouse](https://github.com/yasingunaydiin/ha-dollhouse) · [simulated demo](https://yasingunaydiin.github.io/ha-dollhouse/).** Upper floors lift away and the near walls cut down. Lamps follow on/off and brightness. The demo works without a connected house. That's a useful design test for Maquette too: the experience should stand on its own before we connect anything.
- **[Homescape design notes](https://github.com/muratozturkdev/homescape/blob/main/DESIGN.md).** In daylight a gentle glow makes an illuminated fixture legible. At night the light it casts does the work. The materials stay the same. Borrow that shift in emphasis rather than painting a second set of night materials.
- **[DomoView](https://github.com/tomjschr/DomoView) · [hand-modeled example](https://raw.githubusercontent.com/tomjschr/DomoView/main/docs/images/hero-hand-modelled.webp).** Look at the bright work surfaces and plants in the foreground against the quiet rooms behind them. The furniture tells you which lights are on. A fixture can drive several bulbs. The [live renderer](https://github.com/tomjschr/DomoView/blob/main/src/renderers/live3d/renderer.js) budgets lights and shadows separately: even its high preset pools 20 point lights and four spots with a local shadow budget of two. Those are WebGL choices, not targets for Metal.
- **[Sweet Home 3D floor plan generator](https://github.com/shmuelzon/home-assistant-floor-plan) · [Home Assistant picture elements](https://www.home-assistant.io/dashboards/picture-elements/).** One approach starts with an unlit image and renders each lamp separately. The browser blends contributions instead of needing an image for every combination of switches. The images lock the camera. The idea of separating each lamp's contribution is worth keeping.

## What to try in Maquette

Start with a glowing shade and a soft patch of light on nearby surfaces. Give the unlit rooms enough cool fill to read the floor plan. Let light spill through an open doorway, but don't flood the next room just because the viewer cut down a wall. Fade between states. See how much the model can tell us without icons or labels.

If that needs more depth, compare two approaches at the same framing:

- **Bake light onto surfaces, not into a screenshot.** Precompute the diffuse contribution of a fixture or small group on the intact model. Blend it by brightness and tint as the camera moves. This could preserve soft bounce and room boundaries through cutaways. Check texture memory and what happens when furniture or layers disappear.
- **Use a few local lights.** Try short-range, unshadowed lights first. Watch for light leaking through walls. Maquette's [daylight shadow cache](../Maquette/StaticShadows.swift) currently requires exactly one directional light. Adding even an unshadowed lamp to that scene prevents reuse. Keep the sun study intact; don't spend the evening mode's budget reproducing solar shadows.

**First review:** one furnished room, an adjoining hall and a window. Compare off, low and bright from outside, in Iso with the roof lifted, and close to the chair. Turn slowly through a wall cutaway. Does the room feel inhabited? Can you tell where the light comes from without seeing the bulb? Does the effect hold while moving on iPad and iPhone? If the simple version works, stop there.

**Optional later input:** map stable fixture IDs to Home Assistant entities outside the model. Mirror [on/off, brightness and color or color temperature](https://developers.home-assistant.io/docs/core/entity/light/) via [state changes](https://developers.home-assistant.io/docs/api/websocket/). Live state could drive the same look as a local preset without taking over the model's sun clock. No dashboard or device controls required.

The visual goal is the decision. The rendering method, controls and live connection are proposals, not implemented or benchmarked features.
