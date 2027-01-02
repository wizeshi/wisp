#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APP_DIR="${REPO_ROOT}/apps/wisp_app"
RELEASE_DIR="${REPO_ROOT}/dist/release"

BUMP_BUILD=false
BUILD_NAME=""
BUILD_NUMBER=""

usage() {
  cat >&2 <<'EOF'
Usage: build_apk.sh [options]
  --build-name <ver>     Override Flutter build name (versionName)
  --build-number <num>   Override Flutter build number (versionCode base)
  --bump-build           Run 'cider bump build' in apps/wisp_app before building
  -h, --help             Show this help message

Output:
  dist/release/wisp_android_arm64.apk
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-name)
      if [[ $# -lt 2 ]]; then
        echo "[build_apk] Missing value for --build-name" >&2
        exit 1
      fi
      BUILD_NAME="$2"
      shift 2
      ;;
    --build-number)
      if [[ $# -lt 2 ]]; then
        echo "[build_apk] Missing value for --build-number" >&2
        exit 1
      fi
      BUILD_NUMBER="$2"
      shift 2
      ;;
    --bump-build)
      BUMP_BUILD=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

for candidate in \
  "/opt/homebrew/bin" \
  "/usr/local/bin" \
  "$HOME/flutter/bin" \
  "$HOME/development/flutter/bin" \
  "$HOME/fvm/default/bin"; do
  if [[ -d "$candidate" && ":$PATH:" != *":$candidate:"* ]]; then
    export PATH="$candidate:$PATH"
  fi
done

if ! command -v flutter >/dev/null 2>&1; then
  echo "[build_apk] flutter not found on PATH. Install Flutter or add flutter/bin to your PATH." >&2
  exit 1
fi

echo "[build_apk] Resolving workspace dependencies..."
(cd "$REPO_ROOT" && flutter pub get)

if [[ "$BUMP_BUILD" == "true" ]]; then
  if command -v cider >/dev/null 2>&1; then
    echo "[build_apk] Bumping build number with cider..."
    (cd "$APP_DIR" && cider bump build) || echo "[build_apk] Warning: cider bump build failed. Continuing..." >&2
  else
    echo "[build_apk] Warning: cider not found on PATH; skipping --bump-build." >&2
  fi
fi

# Keep --split-per-abi with android-arm64 so Flutter applies the expected
# ABI-split versionCode offset (2000 + buildNumber) for in-place upgrades.
BUILD_ARGS=(build apk --release --target-platform android-arm64 --split-per-abi)
if [[ -n "$BUILD_NAME" ]]; then
  BUILD_ARGS+=(--build-name="$BUILD_NAME")
fi
if [[ -n "$BUILD_NUMBER" ]]; then
  BUILD_ARGS+=(--build-number="$BUILD_NUMBER")
fi

echo "[build_apk] Building wisp_app for Android arm64 (flutter ${BUILD_ARGS[*]})..."
(cd "$APP_DIR" && flutter "${BUILD_ARGS[@]}")

BUILT_APK="${APP_DIR}/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
if [[ ! -f "$BUILT_APK" ]]; then
  echo "[build_apk] Expected built APK at $BUILT_APK, but it was not found." >&2
  exit 1
fi

mkdir -p "$RELEASE_DIR"
OUTPUT_APK="${RELEASE_DIR}/wisp_android_arm64.apk"
echo "[build_apk] Copying APK to ${OUTPUT_APK}..."
cp -f "$BUILT_APK" "$OUTPUT_APK"

echo ""
echo "[build_apk] Android arm64 APK ready: $OUTPUT_APK"
