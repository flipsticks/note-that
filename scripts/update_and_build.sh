#!/usr/bin/env bash
set -euo pipefail

# Turnkey Mac update, test, and rebuild script for Note That v2.
# Safely backs up any untracked local Sources/NoteThatCore/Models/ files that were
# previously hidden by the unanchored `models/` gitignore rule on case-insensitive macOS APFS.

if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Checking for previously ignored untracked files under Sources/NoteThatCore/Models..."
UNTRACKED_MODELS="$(git ls-files --others --ignored --exclude-standard -- Sources/NoteThatCore/Models Sources/NoteThatCore/models 2>/dev/null || true)"
UNTRACKED_REGULAR="$(git ls-files --others --exclude-standard -- Sources/NoteThatCore/Models Sources/NoteThatCore/models 2>/dev/null || true)"
COMBINED_UNTRACKED="$(printf "%s\n%s\n" "$UNTRACKED_MODELS" "$UNTRACKED_REGULAR" | sed '/^$/d' | sort -u)"

if [[ -n "$COMBINED_UNTRACKED" ]]; then
  BACKUP_DIR="/tmp/notethat-legacy-models-backup-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$BACKUP_DIR"
  echo "==> Backing up untracked local model files to $BACKUP_DIR..."
  while IFS= read -r file; do
    if [[ -e "$file" ]]; then
      mkdir -p "$BACKUP_DIR/$(dirname "$file")"
      mv "$file" "$BACKUP_DIR/$file"
      echo "    Moved: $file"
    fi
  done <<< "$COMBINED_UNTRACKED"
fi

echo "==> Pulling latest changes from origin/main..."
git pull --ff-only origin main

echo "==> Rebuilding Helpers/notethat-llm..."
if [[ -d "$ROOT_DIR/vendor/llama-build" && -f "$ROOT_DIR/models/Qwen3-4B-Instruct-2507-Q4_K_M.gguf" ]]; then
  clang++ -std=c++17 -O3 -mmacosx-version-min=26.0 -Wno-deprecated-declarations \
    -I"$ROOT_DIR/vendor/llama.cpp/include" \
    -I"$ROOT_DIR/vendor/llama.cpp/ggml/include" \
    "$ROOT_DIR/Helpers/notethat_llm.cpp" \
    "$ROOT_DIR/vendor/llama-build/src/libllama.a" \
    "$ROOT_DIR/vendor/llama-build/ggml/src/libggml.a" \
    "$ROOT_DIR/vendor/llama-build/ggml/src/libggml-base.a" \
    "$ROOT_DIR/vendor/llama-build/ggml/src/libggml-cpu.a" \
    "$ROOT_DIR/vendor/llama-build/ggml/src/ggml-metal/libggml-metal.a" \
    "$ROOT_DIR/vendor/llama-build/ggml/src/ggml-blas/libggml-blas.a" \
    -framework Accelerate -framework Metal -framework MetalKit -framework Foundation \
    -o "$ROOT_DIR/Helpers/notethat-llm"
else
  echo "    vendor/llama-build or model not found — running full ./scripts/setup_deps.sh..."
  "$ROOT_DIR/scripts/setup_deps.sh"
fi

echo "==> Running swift test..."
swift test --disable-sandbox --package-path "$ROOT_DIR"

echo "==> Building & signing dist/Note That.app..."
"$ROOT_DIR/scripts/bundle_app.sh"

echo ""
echo "Success! Launch with:"
echo "  open \"$ROOT_DIR/dist/Note That.app\""
