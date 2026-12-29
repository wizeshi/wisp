#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APP_DIR="${REPO_ROOT}/apps/wisp_app"

SIMULATOR=false
RELEASE=false
NO_CODESIGN=false
SKIP_PODS=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --simulator)
      SIMULATOR=true
      shift
      ;;
    --release)
      RELEASE=true
      shift
      ;;
    --no-codesign)
      NO_CODESIGN=true
      shift
      ;;
    --skip-pods)
      SKIP_PODS=true
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--simulator] [--release] [--no-codesign] [--skip-pods]" >&2
      exit 1
      ;;
  esac
done

for candidate in "/opt/homebrew/bin" "/usr/local/bin" "$HOME/.cargo/bin" "$HOME/flutter/bin" "$HOME/development/flutter/bin"; do
  if [[ -d "$candidate" && ":$PATH:" != *":$candidate:"* ]]; then
    export PATH="$candidate:$PATH"
  fi
done

echo "[build_ios] Ensuring Flutter iOS artifacts are cached..."
flutter precache --ios

echo "[build_ios] Resolving workspace dependencies..."
(cd "$REPO_ROOT" && flutter pub get)

if [[ "$SKIP_PODS" != "true" ]]; then
  echo "[build_ios] Installing iOS CocoaPods..."
  (cd "${APP_DIR}/ios" && pod install)
fi

BUILD_ARGS=(build ios)
if [[ "$SIMULATOR" == "true" ]]; then
  BUILD_ARGS+=(--simulator)
fi
if [[ "$RELEASE" == "true" ]]; then
  BUILD_ARGS+=(--release)
else
  BUILD_ARGS+=(--debug)
fi
if [[ "$NO_CODESIGN" == "true" && "$SIMULATOR" != "true" ]]; then
  BUILD_ARGS+=(--no-codesign)
fi

export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"

echo "[build_ios] Building wisp_app for iOS (${BUILD_ARGS[*]})..."
(cd "$APP_DIR" && flutter "${BUILD_ARGS[@]}")

echo ""
echo "[build_ios] iOS build complete."
