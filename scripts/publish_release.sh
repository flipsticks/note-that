#!/usr/bin/env bash
set -euo pipefail

# Packages a lightweight Note That update zip (omitting the 2.3 GB offline GGUF model so it uploads
# cleanly under GitHub Releases' 2 GiB limit) and publishes/updates the GitHub Release via `gh`.
# Installed Macs running Note That automatically preserve their existing bundled GGUF model when updating.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Note That.app"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "==> dist/Note That.app not found — running bundle_app.sh first..."
  "$ROOT_DIR/scripts/bundle_app.sh"
fi

PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo "2.2.2")"
TAG="${1:-v${PLIST_VERSION}}"
STAGE_DIR="$(mktemp -d /tmp/notethat-release-stage-XXXXXX)"
trap 'rm -rf "$STAGE_DIR"' EXIT

echo "==> Staging lightweight update bundle (without 2.3 GB GGUF model)..."
cp -R "$APP_BUNDLE" "$STAGE_DIR/Note That.app"
rm -f "$STAGE_DIR/Note That.app/Contents/Resources/Models/"*.gguf

ZIP_NAME="Note-That-${TAG}-update.zip"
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
