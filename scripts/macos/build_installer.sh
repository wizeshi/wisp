#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
INSTALLER_DIR="${REPO_ROOT}/apps/wisp_installer"
APP_PAYLOAD="${REPO_ROOT}/dist/macos/app/wisp.app"
STAGING_DIR="${REPO_ROOT}/dist/macos/installer"
RELEASE_DIR="${REPO_ROOT}/dist/release"

HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  arm64|aarch64) ARCH="arm64" ;;
  x86_64|amd64)  ARCH="x64" ;;
  *)             ARCH="$HOST_ARCH" ;;
esac

SKIP_SETUP=false
SKIP_APP_BUILD=false
VERSION="0.0.0"
NO_ZIP=false
CREATE_DMG=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-setup)
      SKIP_SETUP=true
      shift
      ;;
    --skip-app-build)
      SKIP_APP_BUILD=true
      shift
      ;;
    --version)
      VERSION="$2"
      shift 2
      ;;
    --no-zip)
      NO_ZIP=true
      shift
      ;;
    --dmg)
      CREATE_DMG=true
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--skip-setup] [--skip-app-build] [--version <ver>] [--no-zip] [--dmg]" >&2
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

if [[ "$SKIP_APP_BUILD" != "true" ]]; then
  "${SCRIPT_DIR}/build_app.sh" --skip-setup --build-name "$VERSION"
fi

if [[ ! -d "$APP_PAYLOAD" ]]; then
  echo "No app build found at $APP_PAYLOAD. Run build_app.sh first or omit --skip-app-build." >&2
  exit 1
fi

echo "[build_installer] Resolving workspace dependencies..."
(cd "$REPO_ROOT" && flutter pub get)

echo "[build_installer] Building wisp_installer for macOS (release)..."
(
  cd "$INSTALLER_DIR"
  if command -v cider >/dev/null 2>&1; then
    cider bump build || echo "[build_installer] Warning: cider bump build failed. Continuing..." >&2
  fi
  flutter build macos --release --build-name="$VERSION"
)

INSTALLER_APP="${INSTALLER_DIR}/build/macos/Build/Products/Release/wisp_installer.app"
if [[ ! -d "$INSTALLER_APP" ]]; then
  echo "Expected installer app bundle at $INSTALLER_APP, but it was not found." >&2
  exit 1
fi

echo "[build_installer] Staging installer bundle with embedded wisp.app payload..."
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"
DEST_APP="${STAGING_DIR}/wisp_installer.app"
ditto "$INSTALLER_APP" "$DEST_APP"

mkdir -p "${DEST_APP}/Contents/Resources"
rm -rf "${DEST_APP}/Contents/Resources/wisp.app"
ditto "$APP_PAYLOAD" "${DEST_APP}/Contents/Resources/wisp.app"

echo "[build_installer] Re-signing installer bundle (ad-hoc) after embedding payload..."
codesign --force --deep --sign - "$DEST_APP"

if [[ "$NO_ZIP" != "true" ]]; then
  ZIP_OUT="${RELEASE_DIR}/wisp_macos_${ARCH}.zip"
  mkdir -p "$RELEASE_DIR"
  rm -f "$ZIP_OUT"
  echo "[build_installer] Packaging ZIP with ditto..."
  ditto -c -k --sequesterRsrc --keepParent "$DEST_APP" "$ZIP_OUT"
  echo ""
  echo "[build_installer] Self-contained macOS installer built: $ZIP_OUT"
else
  echo "[build_installer] Skipping ZIP creation (--no-zip)."
  echo "[build_installer] Installer bundle ready: $DEST_APP"
fi

if [[ "$CREATE_DMG" == "true" ]]; then
  DMG_OUT="${RELEASE_DIR}/wisp_macos_${ARCH}.dmg"
  mkdir -p "$RELEASE_DIR"
  rm -f "$DMG_OUT"

  if command -v create-dmg >/dev/null 2>&1; then
    echo "[build_installer] Packaging DMG with create-dmg..."
    create-dmg \
      --volname "wisp Setup" \
      --window-pos 200 120 \
      --window-size 540 360 \
      --icon-size 100 \
      --icon "wisp_installer.app" 270 170 \
      --hide-extension "wisp_installer.app" \
      "$DMG_OUT" \
      "$STAGING_DIR"
  else
    echo "[build_installer] create-dmg not found; packaging DMG with hdiutil..."
    hdiutil create \
      -volname "wisp Setup" \
      -srcfolder "$STAGING_DIR" \
      -ov \
      -format UDZO \
      "$DMG_OUT"
  fi

  echo ""
  echo "[build_installer] macOS DMG built: $DMG_OUT"
fi
