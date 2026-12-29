#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APP_DIR="${REPO_ROOT}/apps/wisp_app"
DIST_DIR="${REPO_ROOT}/dist/ios"

SIMULATOR=false
RELEASE=false
NO_CODESIGN=false
CODESIGN_EXPLICIT=false
SKIP_PODS=false
SKIP_SETUP=false
PACKAGE_IPA=false
BUMP_BUILD=false
BUILD_NAME=""
BUILD_NUMBER=""

usage() {
  cat >&2 <<'EOF'
Usage: build_ios.sh [options]
  --ipa                  Package unsigned Release .ipa into dist/ios/ (implies --release --no-codesign unless --codesign is passed)
  --simulator            Build for the iOS Simulator (incompatible with --ipa)
  --release              Build Release configuration (default is Debug unless --ipa is set)
  --no-codesign          Build without code signing
  --codesign             Keep code signing enabled even when --ipa is passed
  --build-name <ver>     Override Flutter build name (CFBundleShortVersionString)
  --build-number <num>   Override Flutter build number (CFBundleVersion)
  --bump-build           Run 'cider bump build' in apps/wisp_app before building
  --skip-pods            Skip running 'pod install'
  --skip-setup           Skip pre-build Git LFS / symlink / SwiftPM checks
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ipa)
      PACKAGE_IPA=true
      shift
      ;;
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
    --codesign)
      CODESIGN_EXPLICIT=true
      NO_CODESIGN=false
      shift
      ;;
    --build-name)
      if [[ $# -lt 2 ]]; then
        echo "[build_ios] Missing value for --build-name" >&2
        exit 1
      fi
      BUILD_NAME="$2"
      shift 2
      ;;
    --build-number)
      if [[ $# -lt 2 ]]; then
        echo "[build_ios] Missing value for --build-number" >&2
        exit 1
      fi
      BUILD_NUMBER="$2"
      shift 2
      ;;
    --bump-build)
      BUMP_BUILD=true
      shift
      ;;
    --skip-pods)
      SKIP_PODS=true
      shift
      ;;
    --skip-setup)
      SKIP_SETUP=true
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

if [[ "$PACKAGE_IPA" == "true" ]]; then
  if [[ "$SIMULATOR" == "true" ]]; then
    echo "[build_ios] --ipa cannot be combined with --simulator." >&2
    exit 1
  fi
  RELEASE=true
  if [[ "$CODESIGN_EXPLICIT" != "true" ]]; then
    NO_CODESIGN=true
  fi
fi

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
  echo "[build_ios] flutter not found on PATH. Install Flutter or run scripts/macos/setup.sh." >&2
  exit 1
fi

verify_ios_native_deps() {
  local discord_bin="${REPO_ROOT}/packages/wisp_discord_sdk/native/ios/discord_partner_sdk.xcframework/ios-arm64/discord_partner_sdk.framework/discord_partner_sdk"
  if [[ ! -f "$discord_bin" ]]; then
    echo "[build_ios] Missing Discord SDK iOS binary: $discord_bin" >&2
    echo "[build_ios] Ensure Git LFS objects are fetched (git lfs pull, or actions/checkout with lfs: true)." >&2
    exit 1
  fi

  local file_desc
  file_desc="$(file -b "$discord_bin")"
  if [[ "$file_desc" != *"Mach-O"* ]]; then
    echo "[build_ios] Expected Mach-O binary at $discord_bin, got: $file_desc" >&2
    echo "[build_ios] Run 'git lfs pull' (or set 'lfs: true' on actions/checkout)." >&2
    exit 1
  fi
  echo "[build_ios] Verified Mach-O: discord_partner_sdk (ios-arm64)"

  local xcfw_plist="${REPO_ROOT}/packages/wisp_discord_sdk/ios/Frameworks/discord_partner_sdk.xcframework/Info.plist"
  if [[ ! -r "$xcfw_plist" ]]; then
    echo "[build_ios] Unreadable Discord SDK xcframework symlink target: $xcfw_plist" >&2
    echo "[build_ios] Verify symlinks were preserved when checking out or copying the repository." >&2
    exit 1
  fi
  echo "[build_ios] Verified xcframework symlink: $xcfw_plist"
}

if [[ "$SKIP_SETUP" != "true" ]]; then
  echo "[build_ios] Running pre-build checks..."
  verify_ios_native_deps

  echo "[build_ios] Ensuring Flutter Swift Package Manager is enabled..."
  flutter config --enable-swift-package-manager
fi

echo "[build_ios] Ensuring Flutter iOS artifacts are cached..."
flutter precache --ios

echo "[build_ios] Resolving workspace dependencies..."
(cd "$REPO_ROOT" && flutter pub get)

if [[ "$BUMP_BUILD" == "true" ]]; then
  if command -v cider >/dev/null 2>&1; then
    echo "[build_ios] Bumping build number with cider..."
    (cd "$APP_DIR" && cider bump build) || echo "[build_ios] Warning: cider bump build failed. Continuing..." >&2
  else
    echo "[build_ios] Warning: cider not found on PATH; skipping --bump-build." >&2
  fi
fi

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
if [[ -n "$BUILD_NAME" ]]; then
  BUILD_ARGS+=(--build-name="$BUILD_NAME")
fi
if [[ -n "$BUILD_NUMBER" ]]; then
  BUILD_ARGS+=(--build-number="$BUILD_NUMBER")
fi

echo "[build_ios] Building wisp_app for iOS (${BUILD_ARGS[*]})..."
(cd "$APP_DIR" && flutter "${BUILD_ARGS[@]}")

if [[ "$PACKAGE_IPA" == "true" ]]; then
  APP_BUNDLE="${APP_DIR}/build/ios/iphoneos/Runner.app"
  if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "[build_ios] Expected built app bundle at $APP_BUNDLE, but it was not found." >&2
    exit 1
  fi

  APP_VERSION="$BUILD_NAME"
  if [[ -z "$APP_VERSION" ]]; then
    APP_VERSION="$(sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p' "${APP_DIR}/pubspec.yaml" | head -n 1 || true)"
  fi

  if [[ "$NO_CODESIGN" == "true" ]]; then
    SIGN_SUFFIX="unsigned"
  else
    SIGN_SUFFIX="signed"
  fi
  if [[ -n "$APP_VERSION" ]]; then
    IPA_NAME="wisp-${APP_VERSION}-${SIGN_SUFFIX}.ipa"
  else
    IPA_NAME="wisp-${SIGN_SUFFIX}.ipa"
  fi

  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"' EXIT

  echo "[build_ios] Packaging Payload/Runner.app -> ${DIST_DIR}/${IPA_NAME}..."
  mkdir -p "${STAGE_DIR}/Payload" "$DIST_DIR"
  ditto "$APP_BUNDLE" "${STAGE_DIR}/Payload/Runner.app"

  IPA_PATH="${DIST_DIR}/${IPA_NAME}"
  rm -f "$IPA_PATH"
  (cd "$STAGE_DIR" && zip -qry "$IPA_PATH" Payload)

  if ! unzip -l "$IPA_PATH" Payload/Runner.app/Runner >/dev/null 2>&1; then
    echo "[build_ios] Verification failed: Payload/Runner.app/Runner not found inside $IPA_PATH" >&2
    exit 1
  fi

  echo ""
  echo "[build_ios] IPA packaged and verified: $IPA_PATH"
else
  echo ""
  echo "[build_ios] iOS build complete."
fi
