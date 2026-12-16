---
name: export-maquette
description: Prepare or check a Pocket Maquette building export from a registered Blender assembly, including handoff of reusable glTF stages for web review.
---

Read AGENTS.md and docs/export.md at the repository root. Use the tools there rather than reconstructing the export from chat.

1. Confirm source revision, linked libraries, visibility rules and the approved camera with the property's authoring guide. Identify downstream-only fixes before replacing anything. If uncertain, export a comparison only.
2. Run the synthetic fixture with and without ground after tool changes. For terrain use a private selection recipe; check the exported deck clearance and driveway contact, not just the source scene. Export the requested building to a new private staging directory. Never edit the master, deploy to a website or commit real assets.
3. Run structural and native checks. Compare matching camera frames when available. Report source revision, stage sizes, counts, warnings, unresolved visual checks and candidate location. Distinguish import from actual rendering. Stop before promotion unless asked.

Example: “Regenerate the building stages for this revised assembly and flag changes in the view through the window.”
