#!/bin/sh
set -eu

# Xcode Cloud has no interactive package trust prompt. Only approve the
# reviewed plugin and macro, not every executable in the dependency graph.
: "${CI_PRIMARY_REPOSITORY_PATH:?Run this hook in Xcode Cloud}"
cd "$CI_PRIMARY_REPOSITORY_PATH"

/usr/bin/python3 - <<'PY'
import json
from pathlib import Path

lock = Path("Maquette.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
pins = {p["identity"]: p for p in json.loads(lock.read_text())["pins"]}
approvals = [
    ("plugins.json", "MetalCompilerPlugin", "MetalCompilerPlugin", "59c1aaf1dfa3183988decd9b9e49686f5d1c36c1"),
    ("macros.json", "MetalSprockets", "MetalSprocketsMacros", "58d163a47f61720ee07b6ad6430364894400da81"),
]

# Check all pins before writing anything. Never auto-trust a new branch tip.
for _, repo, target, revision in approvals:
    pin = pins.get(repo.lower(), {})
    if (pin.get("location") != f"https://github.com/schwa/{repo}"
            or pin.get("state", {}).get("revision") != revision):
        raise SystemExit(f"Review {target} and update ci_scripts/ci_post_clone.sh for the new pin.")

security = Path.home() / "Library/org.swift.swiftpm/security"
security.mkdir(parents=True, exist_ok=True)
for filename, repo, target, revision in approvals:
    path = security / filename
    entries = json.loads(path.read_text()) if path.exists() else []
    if not isinstance(entries, list):
        raise SystemExit(f"Unexpected SwiftPM trust store format: {filename}")
    identity = repo.lower()
    entries = [e for e in entries if (e["packageIdentity"], e["targetName"]) != (identity, target)]
    entries.append(dict(packageIdentity=identity, targetName=target, fingerprint=revision))
    path.write_text(json.dumps(entries, indent=2) + "\n")
    print(f"Approved {target} at {revision}")
PY

# Finding the xcrun shim alone doesn't prove the optional compiler is installed.
if ! xcrun --sdk iphoneos metal -v >/dev/null 2>&1; then
    xcodebuild -downloadComponent MetalToolchain
    xcrun --sdk iphoneos metal -v
fi
