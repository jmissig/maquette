# Maquette 2 · one place, one file

Pocket Maquette 1.0 opens a regular .maquette ZIP, never a directory. Read in place.
Use classic single-volume ZIP under 4 GiB without a ZIP comment. Use independent stored or deflated entries, no encryption, links, paths outside the
inventory, duplicate names, nested archives or external references. Names are
case-sensitive ASCII. Read by name, never extract a tree. Reject over-limit entries
before and during inflation. A coordinated read may wait for iCloud. Opening the
index is not proof of offline availability: check every entry for that claim.

## Index

manifest.json (at most 1 MiB) contains version 2, a stable documentID (UUID
retained across revisions), title, opening (orthographic frame as in the
[authoring reference](package.md#opening), without frontYaw), frame, resources
and revision. Frame is local metres, right-handed Y up, origin [0,0,0]; north is
the bearing of −Z and frontYaw the elevation heading, in degrees. Never recenter
individual resources. Revision is the lowercase SHA-256 of model.json. Model
binds all other content by digest. Repacking does not constitute a model edit.

The archive contains exactly manifest.json plus the resources keys; the index never lists itself.
Inventory keys are archive names. Values contain bytes (uncompressed) and
sha256 (lowercase hex of uncompressed bytes). Required model.json ≤32 MiB;
optional preview.jpg ≤8 MiB (authored opening image), environment/skybox.png
≤128 MiB; geometry/<id>.glb ≤512 MiB each. At most 256 inventory entries.
Verify before use, including deferred reads. Detect replacement between reads.
User camera, current selection, caches and bookmarks live outside the file.

## Model

model.json repeats documentID, frame and opening (must match); optional preview
is the JPEG digest. Keep floors, locations, choices and cutaway semantics from
the [authoring vocabulary](package.md); solar samples and skybox centerBearing
are optional, with north only in frame. Skybox carries sha256. Omit version and
stages. Instead provide geometry, an array of resource bindings. Example fragment
(digests abbreviated here only):

```json
{"frame":{"origin":[0,0,0],"north":12,"frontYaw":30},
 "geometry":[
   {"id":"main-house","role":"structure","sha256":"…","meshNodes":2,
    "bounds":[[-4,0,-3],[4,6,3]],"requires":[],
    "objects":[{"node":0,"id":"wall","section":"slice"},
               {"node":1,"id":"bed","assembly":"suite","rooms":["east"],
                "section":"whole","floors":["entry"]}]},
   {"id":"lining","role":"cutShell","sha256":"…","meshNodes":1,
    "bounds":[[-4,0,-3],[4,6,3]],"requires":["main-house"],"replaces":"skin"},
   {"id":"skin","role":"outerShell","sha256":"…","meshNodes":1,
    "bounds":[[-4,0,-3],[4,6,3]],"requires":["main-house"]}
 ]}
```

IDs match [a-z][a-z0-9-]{0,63}. Bind each GLB once. bounds are finite ordered
world-space corners enclosing the default placements. Dependencies are IDs, never
filenames; no cycles or absent references. Roles describe function, not identity:
grade, edge, outerShell, structure, context, terrain, vegetation, cutShell.
At least structure or outerShell is required. Support multiple resources per role except for one optional pair of shells. Cut shells load on first section;
replaces names an outer shell when present. Keep the original until replacement
is ready. An edge requires grade. Dependencies must point to earlier roles in the list. Opening resources cannot depend on cut shells.
The viewer schedules the available roles; array order is not a render command.

Objects bind stable part IDs to local mesh nodes. Keep assemblies, rooms, layers,
choices and blocker groups independent of file names. Never persist node offsets.
Season and choice determine existence. Site floors filter all views including
the uncut view. Building section is slice (omit floors; clip at cutY) or whole
(require floors; [] means uncut only). The uncut building includes both.
Site objects have no section; site floors, if supplied, must be nonempty.
Only site resources can specify floors; intersect site resource and object floor lists. Anonymous site filters {node,floors} are valid.
Cutaway and layer exclusions still apply; no rule revives excluded objects.
Keep the existing true-bearing, choices, navigation and cutaway math. Named
views default to perspective; an orthographic view uses projection "orthographic"
and a positive span in metres, not verticalFOV. Orthographic navigation is orbit, never fixed-eye.

## Acceptance

Exercise a structure-only furnished parcel and an eight-resource neighborhood
with alternate shells, registered panorama and saved views. Validate all entries
before delivery. Compare opening, every floor, restored camera and late loads.
A new type registration must distinguish old directories, not edit them in place.
