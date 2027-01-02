---
name: export-maquette
description: Prepare or check a Pocket Maquette building export from a registered Blender assembly, including handoff of reusable glTF stages for web review.
---

Read AGENTS.md, docs/export.md, docs/document.md and docs/package.md at the repository root. Use the tools there rather than reconstructing the export from chat.

1. Confirm source revision, linked libraries, visibility rules and the approved camera with the property's authoring guide. Identify downstream-only fixes before replacing anything. If uncertain, export a comparison only.
2. Run the synthetic fixture without ground, with the study block, and with Tools/fixture-recipe.json after tool changes. Prefer the registered site boundary and a private versioned recipe. For separate ground compositions use --building-from only after checking shared controls and view; confirm all non-ground hashes and document metadata are unchanged. Exclude alternative scenes and unapproved studies; check the exported deck clearance and driveway contact, not just the source scene. Export the requested building to a new private staging directory. Never edit the master, deploy to a website or commit real assets.
3. For a populated site, follow “Assembled site comparisons” in docs/export.md. Confirm approach ownership, full vs shallow selection, and preserved plant placements before profiling. Follow “Authoring site visibility” to compile the property’s floor choices with Tools/site_visibility.py. Start from the unfiltered package, preserve the original GLB hashes, and compare Iso and overhead frames. Never display overlapping terrain variants together.
4. For room cutaways, read docs/cutaway.md and Tools/fixture-cutaway.json. Test one adjacent room pair first. Join stable building part IDs across registered sources, preflight with Tools/cutaway.py, and keep normal floor behavior intact. Validate both inline and sidecar paths when changing cutaway tooling.
5. Finish after all postprocessing per docs/export.md → Finish a document. Preserve the property document UUID across revisions. A directory is staging only. Run check.py and verify_conversion.py on the final regular file; use the single file for native viewer checks. Compare matching camera frames when available. Report source revision, stage sizes, counts, warnings, unresolved visual checks and candidate location. Distinguish import from actual rendering. Stop before promotion unless asked.

Example: “Regenerate the building stages for this revised assembly and flag changes in the view through the window.”
