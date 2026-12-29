#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

info()  { printf "\033[1;34m[setup]\033[0m %s\n" "$*"; }
warn()  { printf "\033[1;33m[setup]\033[0m %s\n" "$*" >&2; }
error() { printf "\033[1;31m[setup]\033[0m %s\n" "$*" >&2; }

if [[ "$(uname -s)" != "Darwin" ]]; then
  error "This setup script is for macOS only."
  exit 1
fi

# Add common Homebrew / Flutter paths if not already on PATH.
for candidate in \
  "/opt/homebrew/bin" \
  "/usr/local/bin" \
  "$HOME/.cargo/bin" \
  "$HOME/development/flutter/bin" \
  "$HOME/flutter/bin" \
  "$HOME/fvm/default/bin" \
  "/opt/homebrew/Caskroom/flutter/latest/flutter/bin"; do
  if [[ -d "$candidate" && ":$PATH:" != *":$candidate:"* ]]; then
    export PATH="$candidate:$PATH"
  fi
done

# ---------------------------------------------------------------------------
# 1. Xcode
# ---------------------------------------------------------------------------
if ! xcode_dev="$(xcode-select -p 2>/dev/null)"; then
  error "Xcode command line tools are not configured. Install Xcode from the App Store and run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi

if [[ "$xcode_dev" != *"Xcode"*".app/Contents/Developer" ]]; then
  error "xcode-select currently points to: $xcode_dev"
  error "Full Xcode is required for macOS/iOS Flutter builds."
  error "Install Xcode.app and run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept"
  exit 1
fi

info "Using Xcode at: $xcode_dev"
xcodebuild -version || {
  error "xcodebuild failed. Run 'sudo xcodebuild -license accept' and 'sudo xcodebuild -runFirstLaunch'."
  exit 1
}

# ---------------------------------------------------------------------------
# 2. Homebrew & CLI tools (git-lfs, cocoapods)
# ---------------------------------------------------------------------------
if ! command -v brew >/dev/null 2>&1; then
  error "Homebrew is not installed."
  error "Install it with:"
  error '  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  exit 1
fi

install_brew_pkg() {
  local cmd="$1"
  local formula="$2"
  local optional="${3:-false}"
  if command -v "$cmd" >/dev/null 2>&1; then
    info "$formula already installed ($(command -v "$cmd"))."
  else
    info "Installing $formula via Homebrew..."
    if ! brew install "$formula"; then
      if [[ "$optional" == "true" ]]; then
        warn "Failed to install optional package '$formula'."
      else
        error "Failed to install required package '$formula'."
        exit 1
      fi
    fi
  fi
}

install_brew_pkg git-lfs git-lfs false
install_brew_pkg pod cocoapods false

# ---------------------------------------------------------------------------
# 3. Flutter & Dart
# ---------------------------------------------------------------------------
if ! command -v flutter >/dev/null 2>&1; then
  error "flutter was not found on PATH."
  error "Install Flutter (https://docs.flutter.dev/get-started/install/macos) or add flutter/bin to your PATH."
  exit 1
fi

info "Using Flutter: $(flutter --version | head -n 1)"

# ---------------------------------------------------------------------------
# 3b. Rust toolchain (required for building wasm_run/wasmi 2.0.6 on iOS)
# ---------------------------------------------------------------------------
if ! command -v rustc >/dev/null 2>&1 || ! command -v cargo >/dev/null 2>&1; then
  error "Rust (rustc/cargo) was not found on PATH."
  error "Install Rust >= 1.86 via rustup: https://rustup.rs"
  exit 1
fi

RUSTC_VER="$(rustc --version | awk '{print $2}')"
RUSTC_MAJOR="${RUSTC_VER%%.*}"
RUSTC_REST="${RUSTC_VER#*.}"
RUSTC_MINOR="${RUSTC_REST%%.*}"
if (( RUSTC_MAJOR < 1 || (RUSTC_MAJOR == 1 && RUSTC_MINOR < 86) )); then
  error "Rust >= 1.86 is required by wasmi 2.0.6 / wasmi_wasi 2.0.6 (found rustc $RUSTC_VER)."
  error "Run 'rustup update stable' and re-run setup."
  exit 1
fi
info "Using Rust: rustc $RUSTC_VER"

if command -v rustup >/dev/null 2>&1; then
  info "Ensuring iOS Rust targets are installed..."
  rustup target add aarch64-apple-ios aarch64-apple-ios-sim
else
  warn "rustup not found; make sure targets aarch64-apple-ios and aarch64-apple-ios-sim are installed."
fi

# ---------------------------------------------------------------------------
# 4. Git LFS assets (Discord Social SDK native binaries)
# ---------------------------------------------------------------------------
info "Fetching Git LFS assets..."
(
  cd "$REPO_ROOT"
  git lfs install --local
  git lfs pull
)

verify_macho() {
  local rel_path="$1"
  local full_path="$REPO_ROOT/$rel_path"
  if [[ ! -f "$full_path" ]]; then
    error "Expected native binary missing: $rel_path"
    exit 1
  fi
  local file_desc
  file_desc="$(file -b "$full_path")"
  if [[ "$file_desc" != *"Mach-O"* ]]; then
    error "Expected Mach-O binary at $rel_path, got: $file_desc"
    error "Make sure 'git lfs pull' downloaded the LFS objects properly."
    exit 1
  fi
  info "Verified Mach-O: $rel_path"
}

verify_macho "packages/wisp_discord_sdk/native/macos/libdiscord_partner_sdk.dylib"
verify_macho "packages/wisp_discord_sdk/native/ios/discord_partner_sdk.xcframework/ios-arm64/discord_partner_sdk.framework/discord_partner_sdk"
verify_macho "packages/wisp_discord_sdk/native/ios/discord_partner_sdk.xcframework/ios-arm64-simulator/discord_partner_sdk.framework/discord_partner_sdk"

# ---------------------------------------------------------------------------
# 5. Workspace dependencies
# ---------------------------------------------------------------------------
info "Resolving Dart/Flutter workspace dependencies..."
(
  cd "$REPO_ROOT"
  flutter pub get
)

info "Setup complete."
