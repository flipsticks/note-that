#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Note That.app"
HELPER_SRC="$ROOT_DIR/Helpers/notethat-llm"
MODEL_SRC="$ROOT_DIR/models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
BUNDLE_MODEL=0

for arg in "$@"; do
  case "$arg" in
    --bundle-model)
      BUNDLE_MODEL=1
      ;;
    *)
      echo "Usage: $0 [--bundle-model]" >&2
      exit 1
      ;;
  esac
done

if [[ ! -x "$HELPER_SRC" ]]; then
  echo "ERROR: Offline LLM helper binary missing at $HELPER_SRC" >&2
  exit 1
fi
if [[ "$BUNDLE_MODEL" -eq 1 && ! -f "$MODEL_SRC" ]]; then
  echo "ERROR: --bundle-model specified, but offline LLM model is missing at $MODEL_SRC" >&2
  exit 1
fi

echo "==> Building pure-Swift Release binary..."
swift build --disable-sandbox --package-path "$ROOT_DIR" -c release

BIN_PATH="$(swift build --disable-sandbox --package-path "$ROOT_DIR" -c release --show-bin-path)/NoteThat"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ROOT_DIR/.build/AppIcon.icns"

echo "==> Assembling lightweight app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Helpers"
mkdir -p "$APP_BUNDLE/Contents/Resources/Fonts"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/NoteThat"
chmod +x "$APP_BUNDLE/Contents/MacOS/NoteThat"

cp "$HELPER_SRC" "$APP_BUNDLE/Contents/Helpers/notethat-llm"
chmod +x "$APP_BUNDLE/Contents/Helpers/notethat-llm"

cp "$ROOT_DIR/.build/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
if [[ "$BUNDLE_MODEL" -eq 1 ]]; then
  mkdir -p "$APP_BUNDLE/Contents/Resources/Models"
  echo "==> Copying bundled Qwen3-4B-Instruct-2507-Q4_K_M.gguf (--bundle-model)..."
  cp "$MODEL_SRC" "$APP_BUNDLE/Contents/Resources/Models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
else
  echo "==> Skipping bundled GGUF model (uses Apple On-Device by default; optional download in Settings)."
fi
if [[ -d "$ROOT_DIR/Sources/NoteThatCore/Resources/Fonts" ]]; then
  cp "$ROOT_DIR/Sources/NoteThatCore/Resources/Fonts/"*.ttf "$APP_BUNDLE/Contents/Resources/Fonts/"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>ATSApplicationFontsPath</key>
    <string>Fonts</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Note That</string>
    <key>CFBundleExecutable</key>
    <string>NoteThat</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.notethat.classroom</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Note That</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.3.0</string>
    <key>CFBundleVersion</key>
    <string>7</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.education</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Note That listens completely offline for the phrase "note that" so classroom points appear as section headings. Raw audio stays strictly in memory and is discarded automatically.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Note That uses on-device speech recognition to transcribe classroom discussion locally and detect "note that".</string>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing helper and bundle..."
codesign --force --sign - "$APP_BUNDLE/Contents/Helpers/notethat-llm"
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Verifying dynamic library dependencies (macOS system frameworks only)..."
otool -L "$APP_BUNDLE/Contents/MacOS/NoteThat"
echo "--- Helper dependencies ---"
otool -L "$APP_BUNDLE/Contents/Helpers/notethat-llm"

echo "==> Bundle size:"
du -sh "$APP_BUNDLE"
if [[ "$BUNDLE_MODEL" -eq 0 ]]; then
  echo "Note: Built without an embedded AI model. Users can download Qwen 3 4B (~2.5 GB) anytime in Settings."
fi
echo "Done: $APP_BUNDLE"
