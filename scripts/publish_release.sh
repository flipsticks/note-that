#!/usr/bin/env bash
set -euo pipefail

# Packages a lightweight model-free Note That release zip (~6–7 MB zipped, ~15 MB app) that runs on
# Apple Foundation Models by default and lets users download Qwen 3 4B (~2.5 GB) optionally in Settings.
# Existing installations migrate any legacy bundled GGUF model into Application Support automatically.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Note That.app"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "==> dist/Note That.app not found — running bundle_app.sh first..."
  "$ROOT_DIR/scripts/bundle_app.sh"
fi

PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo "2.3.0")"
TAG="${1:-v${PLIST_VERSION}}"
STAGE_DIR="$(mktemp -d /tmp/notethat-release-stage-XXXXXX)"
trap 'rm -rf "$STAGE_DIR"' EXIT

echo "==> Staging model-free release bundle (Apple On-Device default; optional Qwen 3 4B in Settings)..."
cp -R "$APP_BUNDLE" "$STAGE_DIR/Note That.app"
rm -f "$STAGE_DIR/Note That.app/Contents/Resources/Models/"*.gguf

ZIP_NAME="Note-That-${TAG}.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
rm -f "$ZIP_PATH"

echo "==> Creating $ZIP_PATH..."
ditto -c -k --keepParent "$STAGE_DIR/Note That.app" "$ZIP_PATH"
ls -lh "$ZIP_PATH"

echo "==> Publishing GitHub Release $TAG..."
if gh release view "$TAG" --repo flipsticks/note-that >/dev/null 2>&1; then
  gh release upload "$TAG" "$ZIP_PATH" --clobber --repo flipsticks/note-that
  echo "Uploaded updated asset to existing release $TAG."
else
  gh release create "$TAG" "$ZIP_PATH" \
    --repo flipsticks/note-that \
    --title "Note That ${TAG}" \
    --generate-notes
  echo "Created new GitHub Release $TAG."
fi
