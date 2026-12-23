#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APP_DIR="${REPO_ROOT}/apps/wisp_app"
DIST_DIR="${REPO_ROOT}/dist/macos/app"

SKIP_SETUP=false
BUILD_NAME=""
BUILD_NUMBER=""
ADHOC=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-setup)
      SKIP_SETUP=true
      shift
      ;;
    --build-name)
      BUILD_NAME="$2"
      shift 2
      ;;
    --build-number)
      BUILD_NUMBER="$2"
      shift 2
      ;;
    --adhoc)
      ADHOC=true
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--skip-setup] [--build-name <ver>] [--build-number <num>] [--adhoc]" >&2
      exit 1
      ;;
  esac
done

for candidate in "/opt/homebrew/bin" "/usr/local/bin" "$HOME/flutter/bin" "$HOME/development/flutter/bin"; do
  if [[ -d "$candidate" && ":$PATH:" != *":$candidate:"* ]]; then
    export PATH="$candidate:$PATH"
  fi
done

if [[ "$SKIP_SETUP" != "true" ]]; then
  "${SCRIPT_DIR}/setup.sh"
fi

if ! command -v flutter >/dev/null 2>&1; then
  echo "flutter not found on PATH. Install it or run scripts/macos/setup.sh." >&2
  exit 1
fi

echo "[build_app] Resolving workspace dependencies..."
(cd "$REPO_ROOT" && flutter pub get)

BUILD_ARGS=(build macos --release)
if [[ -n "$BUILD_NAME" ]]; then
  BUILD_ARGS+=(--build-name="$BUILD_NAME")
fi
if [[ -n "$BUILD_NUMBER" ]]; then
  BUILD_ARGS+=(--build-number="$BUILD_NUMBER")
fi

echo "[build_app] Building wisp_app for macOS (release)..."
(
  cd "$APP_DIR"
  if command -v cider >/dev/null 2>&1; then
    cider bump build || echo "[build_app] Warning: cider bump build failed. Continuing..." >&2
  fi
  if [[ "$ADHOC" == "true" ]]; then
    flutter "${BUILD_ARGS[@]}" --config-only
    (
      cd macos
      pod install
    )
    xcodebuild \
      -workspace macos/Runner.xcworkspace \
      -scheme Runner \
      -configuration Release \
      -derivedDataPath build/macos \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGN_IDENTITY="" \
      DEVELOPMENT_TEAM="" \
      build
  else
    flutter "${BUILD_ARGS[@]}"
  fi
)

APP_BUNDLE="${APP_DIR}/build/macos/Build/Products/Release/wisp.app"
if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Expected built app bundle at $APP_BUNDLE, but it was not found." >&2
  exit 1
fi

echo "[build_app] Staging app bundle to ${DIST_DIR}/wisp.app..."
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
ditto "$APP_BUNDLE" "${DIST_DIR}/wisp.app"

if [[ "$ADHOC" == "true" ]]; then
  echo "[build_app] Verifying ad-hoc signature..."
  codesign --force --deep --sign - "${DIST_DIR}/wisp.app"
fi

echo ""
echo "[build_app] App build complete: ${DIST_DIR}/wisp.app"
