#!/usr/bin/env bash
set -euo pipefail

# Builds the crash-isolated Metal llama.cpp helper (Helpers/notethat-llm).
# Pass --with-model to also download Qwen3-4B-Instruct-2507 GGUF into models/ for offline bundling or testing.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR_DIR="$ROOT_DIR/vendor"
MODELS_DIR="$ROOT_DIR/models"
HELPERS_DIR="$ROOT_DIR/Helpers"
WITH_MODEL=0

for arg in "$@"; do
  case "$arg" in
    --with-model)
      WITH_MODEL=1
      ;;
    *)
      echo "Usage: $0 [--with-model]" >&2
      exit 1
      ;;
  esac
done

mkdir -p "$VENDOR_DIR" "$MODELS_DIR" "$HELPERS_DIR"

if [[ ! -d "$VENDOR_DIR/llama.cpp" ]]; then
  echo "==> Cloning llama.cpp..."
  git clone --depth 1 https://github.com/ggml-org/llama.cpp.git "$VENDOR_DIR/llama.cpp"
fi

echo "==> Building libllama static libraries with embedded Metal shaders..."
cmake -S "$VENDOR_DIR/llama.cpp" -B "$VENDOR_DIR/llama-build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
  -DBUILD_SHARED_LIBS=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_BUILD_TOOLS=OFF \
  -DLLAMA_BUILD_COMMON=OFF \
  -DLLAMA_CURL=OFF \
  -DGGML_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DGGML_OPENMP=OFF \
  -DGGML_BLAS=ON \
  -DGGML_ACCELERATE=ON

cmake --build "$VENDOR_DIR/llama-build" --target llama -j "$(sysctl -n hw.ncpu)"

echo "==> Compiling Helpers/notethat-llm..."
clang++ -std=c++17 -O3 -mmacosx-version-min=26.0 -Wno-deprecated-declarations \
  -I"$VENDOR_DIR/llama.cpp/include" \
  -I"$VENDOR_DIR/llama.cpp/ggml/include" \
  "$HELPERS_DIR/notethat_llm.cpp" \
  "$VENDOR_DIR/llama-build/src/libllama.a" \
  "$VENDOR_DIR/llama-build/ggml/src/libggml.a" \
  "$VENDOR_DIR/llama-build/ggml/src/libggml-base.a" \
  "$VENDOR_DIR/llama-build/ggml/src/libggml-cpu.a" \
  "$VENDOR_DIR/llama-build/ggml/src/ggml-metal/libggml-metal.a" \
  "$VENDOR_DIR/llama-build/ggml/src/ggml-blas/libggml-blas.a" \
  -framework Accelerate -framework Metal -framework MetalKit -framework Foundation \
  -o "$HELPERS_DIR/notethat-llm"

if [[ "$WITH_MODEL" -eq 1 ]]; then
  MODEL_FILE="$MODELS_DIR/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
  if [[ ! -f "$MODEL_FILE" ]]; then
    echo "==> Downloading Qwen3-4B-Instruct-2507-Q4_K_M.gguf..."
    curl -fL --progress-bar -o "$MODEL_FILE" \
      "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
  fi
else
  echo "==> Skipping GGUF model download (pass --with-model to download locally, or download inside Settings)."
fi

echo "Done. Run ./scripts/bundle_app.sh to build lightweight dist/Note That.app."
