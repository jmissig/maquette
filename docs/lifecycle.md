# iPhone and iPad document lifecycle

The live session owns the scene. Restoration is a fallback, not the normal way
to return from another app. A window keeps a small, protected, backup-excluded
record in Application Support, never inside the model. It contains a Files
bookmark, camera, stable floor ID, sunlight mode and time, and controls visibility.
Debug stats, transient gestures, dialogs and physical device attitude aren't saved.
Only the window identifier goes in [SceneStorage](https://developer.apple.com/documentation/swiftui/scenestorage).
On single-window devices use one stable slot; on iPad restoring a particular
window depends on iPadOS restoring its scene. A new window starts empty.

## Transition audit and device checks

Run on iPhone and iPad with a local and an iCloud Drive document. These are
expected behaviors, not claims that every provider/device has been tested.

- **First launch / new window:** show Documents. Open two different models in
  separate iPad windows; switching or restoring one must not replace the other.
- **Open from Files or the picker:** explicit URLs supersede pending restoration.
  Reopening the same live URL checks its manifest without resetting the view.
  Canceling or failing the picker leaves the existing viewer in place. Switch
  during a staged load; the old load cannot publish into the replacement.
- **Recent Documents:** open from Browse, return via Back and inspect Recents.
  Repeat with iCloud Drive and a direct Files handoff. The viewer uses UIDocument
  for the manifest, not a recursive package read. The picker and provider own
  [recent ordering](https://developer.apple.com/documentation/fileprovider/nsfileprovideritem/lastuseddate).
  A background revision probe uses plain coordination, not another document open.
- **Control Center, app switcher, interruptions:** save the view, pause drawing,
  end time scrubbing and stop motion tracking. Return to the same in-memory
  scene; Gyro recenters. Verify no jump or stale touch after interruption.
- **Lock / Home / another app:** repeat during initial load and deferred interior
  import. Gate GPU work and check cancellation between stages. When active again,
  compare the validated manifest digest for a fully loaded session. Retain the
  live scene on unchanged or unreadable manifests. A changed manifest triggers a
  reload with the current view. A removed floor falls back to the whole model.
  Asset-only edits without updated manifest hashes are not valid revisions.
- **Memory pressure:** a background window with a completed, bookmarked model
  saves its view and drops the session. Foreground windows retain their scene.
- **System termination:** background, terminate the process without discarding
  the window, then resume. Check camera, floor (including pending interior),
  sunlight, and hidden controls. A reconstructed Gyro view starts in Perspective.
  Interrupted opens need explicit Reopen Last Model rather than a crash loop.
- **Offline / revoked access:** test removing or moving a disposable copy.
  Bookmark failure offers another open; a failed load offers retry. A successful
  open refreshes the bookmark. No model data is written.
- **Back:** close and clear this window's resume record before presenting Files.
  Cancel, background and relaunch; the closed document must not come back.
- **Rotation, resizing, Split View:** preserve the scene and camera, recompute
  projection and cutaway viewport, and verify both windows keep independent views.

## Local checks

Run from the repository root. The first test needs no model. The debug Mac
harness takes a model with removable floors and exercises the shared loader,
including a pending floor selection, serialized state, revalidation and a render.
It does not simulate an iOS security grant, Files indexing or scene delivery.

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -strict-memory-safety -warnings-as-errors \
  Maquette/OrbitCamera.swift Maquette/DocumentResume.swift Tools/test-resume.swift -o "$work/resume"
"$work/resume"
MAQUETTE_HALF=1 "$executable" --check-resume "$model" "$work/restored.png"
```
