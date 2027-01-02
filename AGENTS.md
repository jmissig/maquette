# Pocket Maquette

**Pocket Maquette** is the product name. **Maquette** is the iOS Home Screen name and Xcode scheme.

## Product and posture

Build a native architectural viewer for iPhone, iPad and Mac. Keep visionOS out of the target for now. The experience should feel like handling a finely detailed scale model of a house and its neighborhood.

- Design for one household with a growing collection of models. Adding a property should mean creating a package, not changing app code. Keep property names, camera presets and layer definitions out of the app. Do not design for public distribution or sharing unless explicitly requested.
- Design the full interaction on iPad first. Treat iPhone as a pocket viewer: preserve a clear, responsive view of the model and simplify or omit secondary controls rather than shrinking the iPad interface. Support native Mac without letting desktop conventions dictate the touch experience.
- Start with an orthographic miniature. Make rotation, zoom, layers and sunlight easy to explore without losing the user's framing. Support perspective inspection and optional motion-driven looking on equipped devices.
- Treat material fidelity, readable shadows and responsive navigation as product features. Preserve the relationship between a room, its building and the surrounding terrain as detail loads.
- Stay a viewer. Do not grow a modeling suite, general-purpose asset browser or reusable game engine.

**Early exploration.** Change architecture and package schemas decisively when the product benefits. Remove superseded paths rather than maintaining speculative compatibility. Build real viewer features, not competing engine prototypes.

## Platform and compiler policy

- Target the latest shipping iOS, iPadOS and macOS (Apple silicon only). Do not lower deployment targets or add fallback paths for older releases. A newer beta SDK is not a reason to raise the minimum.
- Use Swift 6 language mode, complete concurrency checking, strict memory safety and warnings as errors in Debug and Release. Fix diagnostics rather than weakening checks or suppressing them.
- Keep MainActor isolation for UI. Give expensive decoding and scene preparation explicit execution boundaries; async alone does not move work off the main actor. Prefer safe APIs. Isolate unavoidable unsafe operations, especially GPU buffer access, and document the lifetime, bounds and synchronization guarantees at the call site. Do not use unchecked sendability just to satisfy the compiler.

## Implementation

- Use Swift, SwiftUI and Swift Package Manager. Render with SceneSprockets on MetalSprockets. The engine decision is settled; do not introduce a second renderer or a generic engine abstraction.
- Track the latest development branches of SceneSprockets and MetalSprockets until explicitly directed otherwise. Keep the app’s resolved revisions in source control for reproducible builds. Check compatibility across the dependency graph when updating. When MetalSprockets or MetalCompilerPlugin changes, review the macro or build plugin and update its approved fingerprint in `ci_scripts/ci_post_clone.sh` alongside the lockfile. Keep Xcode Cloud fingerprint validation enabled.
- Follow Apple’s HIG and start with the semantic SwiftUI control: navigation destinations and titles, toolbar items, pickers for mutually exclusive choices, toggles for independent state, and menus for commands. Let the system draw Liquid Glass, selection, contrast, hit targets and accessibility states. Do not imitate stock controls with styled button stacks. Use custom UI only for a specific unmet need, such as direct model manipulation. Support Dynamic Type, keyboard, pointer and touch.
- Keep package decoding, scene interpretation and GPU resource management out of SwiftUI views. Expose plain values for camera, layer, lighting and selection state. Keep those rules testable without a GPU.
- Check the libraries before writing custom graphics infrastructure. Keep general importer or renderer fixes separable from app-specific behavior so they can be proposed upstream.

## Model contract

For local model work, consult `LOCAL_CONTEXT.md` at the repository root if present.
It is private and gitignored. Keep property identifiers, real document names, source
locations and private recipes there, not in tracked files or commit messages. Use
descriptive model roles and synthetic examples in public materials.

For the document contract see the [v2 document reference](docs/document.md).
For building exports and verification, follow the [export skill](skills/export-maquette/SKILL.md) and [export recipe](docs/export.md).

Pocket Maquette owns the `.maquette` package. Design it for visual quality, performance and interaction first. Prefer portable components where they fit; existing exports do not dictate the schema.

- Open standalone `.maquette` document packages through Files on iPad and iPhone and Finder on Mac. Support local files and let iCloud Drive handle cross-device availability. Do not require a custom download service or app-managed sync.
- Use a versioned, human-readable manifest. Give selectable objects stable identities independent of display names and traversal order. Describe semantic layers, authored views, orientation and lighting explicitly.
- Allow independent loading and eviction of geometry, shared textures and levels of detail. Budget for decoded and GPU-resident resources, not just file sizes.
- Authoring sources produce packages. The viewer reads the package as the authority for scene content; it must not modify source assets. Keep user state separate and caches rebuildable.
- Document the precise schema alongside its implementation. Use small synthetic fixtures for contract tests and bug reports, not private property models.

## Verification

Work on `main` by default, including diagnostic builds. Tag TestFlight builds from current `main` so they include the latest features. Branch only when isolation has a specific benefit. For a branch build, append a descriptive suffix and iteration to the version it branched from (for example, `0.9.3-flickerfix2`), rather than taking the next main release number. Bring confirmed fixes back promptly.

Before every push, check [TODO.md](TODO.md) against the outgoing changes. Keep only open work, including unverified device behavior. Remove completed or obsolete tasks; git history is the record.

Choose checks to match the change. The workflow is still evolving: use Mac for fast visual iteration where useful and prioritize physical iPad review for the primary experience. Check iPhone separately when adapting controls or changing resource use.

Check the scheme with `xcodebuild -list -project Maquette.xcodeproj`. For an unsigned native Mac build:

```sh
xcodebuild -project Maquette.xcodeproj -scheme Maquette -destination 'platform=macOS' \
  -derivedDataPath "$(mktemp -d)" CODE_SIGNING_ALLOWED=NO build
```

For Mac distribution changes, verify an **Any Mac** archive, not just the host build. The app’s architecture settings do not propagate to Swift package targets. Apply the macOS-only exclusion to the whole build so MetalSprocketsLighting does not compile for Intel (`Float16` is unavailable there):

```sh
XCODE_XCCONFIG_FILE="$PWD/ci_scripts/Mac.xcconfig" \
  xcodebuild -project Maquette.xcodeproj -scheme Maquette -configuration Release \
  -destination 'generic/platform=macOS' -disableAutomaticPackageResolution \
  -archivePath "$(mktemp -d)/Maquette.xcarchive" CODE_SIGNING_ALLOWED=NO archive
```

A build verifies compilation, not rendering. For visual changes inspect the scene on supported Metal hardware. Check texture placement, shadow direction, cutaways and picking against visible geometry as applicable. Verify touch, motion, frame pacing and memory on relevant physical devices; simulator or Mac results do not establish mobile behavior. Report what was actually exercised and what remains unverified.
