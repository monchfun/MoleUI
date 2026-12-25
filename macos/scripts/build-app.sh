#!/bin/bash
# Build the native MoleUI.app with its bundled Mole CLI.
#
# Requirements: Xcode command line tools, Go 1.26+, network access on the
# first build (Go modules and, if needed, the pinned Go toolchain).
#
# Usage:
#   ./macos/scripts/build-app.sh
#   MOLEUI_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
#     ./macos/scripts/build-app.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$MACOS_DIR/.." && pwd)"
BUILD_DIR="$MACOS_DIR/.build"
STAGE_DIR="$BUILD_DIR/cli"
APP="$MACOS_DIR/build/MoleUI.app"
CLI_DEST="$APP/Contents/Resources/MoleCLI"
VERSION="${MOLEUI_VERSION:-0.1.0}"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "MoleUI can only be built on macOS." >&2
    exit 1
fi

case "$(uname -m)" in
    arm64) GO_ARCH="arm64" ;;
    x86_64) GO_ARCH="amd64" ;;
    *) echo "Unsupported macOS architecture: $(uname -m)" >&2; exit 1 ;;
esac

printf '==> Building Mole Go helpers (%s)\n' "$GO_ARCH"
GO_BIN="${GO_BIN:-$(command -v go || true)}"
if [[ -z "$GO_BIN" || ! -x "$GO_BIN" ]]; then
    echo "Go not found. Install Go 1.26+ first (brew install go)." >&2
    exit 1
fi
mkdir -p "$STAGE_DIR/bin" "$BUILD_DIR/go-mod" "$BUILD_DIR/go-cache"
(
    cd "$ROOT"
    export GOMODCACHE="$BUILD_DIR/go-mod"
    export GOCACHE="$BUILD_DIR/go-cache"
    export CGO_ENABLED=0
    export GOOS=darwin
    export GOARCH="$GO_ARCH"
    "$GO_BIN" build -ldflags="-s -w" -o "$STAGE_DIR/bin/status-go" ./cmd/status
    "$GO_BIN" build -ldflags="-s -w" -o "$STAGE_DIR/bin/analyze-go" ./cmd/analyze
)

printf '==> Building SwiftUI app\n'
build_ui() {
    (cd "$MACOS_DIR" && swift build -c release "$@")
    BIN_DIR="$(cd "$MACOS_DIR" && swift build -c release "$@" --show-bin-path)"
}

# SwiftBuild can record the deployment target as the SDK, opting out of
# macOS 26's native appearance. Retry only affected builds, without raising minOS.
linked_sdk_major() {
    xcrun vtool -show-build "$BIN_DIR/MoleUI" | awk '$1 == "sdk" { print int($2) }'
}

build_ui
if [[ "$(linked_sdk_major)" -lt 26 ]]; then
    echo "==> Retrying with native SwiftPM to link against the current macOS SDK"
    build_ui --build-system native --scratch-path "$BUILD_DIR/native"
    if [[ "$(linked_sdk_major)" -lt 26 ]]; then
        echo "MoleUI requires the macOS 26 SDK or newer. Select Xcode 26+ and rerun this script." >&2
        exit 1
    fi
fi
if [[ ! -x "$BIN_DIR/MoleUI" ]]; then
    echo "Swift build did not produce $BIN_DIR/MoleUI" >&2
    exit 1
fi

printf '==> Assembling %s\n' "$APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$CLI_DEST"

cp "$BIN_DIR/MoleUI" "$APP/Contents/MacOS/MoleUI"
cp "$MACOS_DIR/Info.plist" "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"

if [[ ! -f "$MACOS_DIR/Assets/AppIcon.icns" ]]; then
    echo "==> Generating app icon"
    swift "$MACOS_DIR/scripts/make-icon.swift" "$MACOS_DIR/Assets/AppIcon.icns"
fi
cp "$MACOS_DIR/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Mole is not a single executable: the Bash launcher needs bin/ and lib/,
# while analyze and status need their Go helpers. Keep the layout the launcher
# already understands so upstream syncs do not require path patch-ups.
cp "$ROOT/mole" "$ROOT/mo" "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/TRADEMARK.md" \
    "$ROOT/appfiles.json" "$CLI_DEST/"
cp -R "$ROOT/bin" "$CLI_DEST/bin"
cp -R "$ROOT/lib" "$CLI_DEST/lib"
cp "$STAGE_DIR/bin/status-go" "$CLI_DEST/bin/status-go"
cp "$STAGE_DIR/bin/analyze-go" "$CLI_DEST/bin/analyze-go"
chmod +x "$CLI_DEST/mole" "$CLI_DEST/mo" "$CLI_DEST/bin/status-go" "$CLI_DEST/bin/analyze-go"
find "$CLI_DEST/bin" -type f -name '*.sh' -exec chmod +x {} +

printf '==> Signing (local ad-hoc by default)\n'
if [[ -n "${MOLEUI_SIGN_IDENTITY:-}" ]]; then
    codesign --force --deep --options runtime --timestamp --sign "$MOLEUI_SIGN_IDENTITY" "$APP"
else
    codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

printf '\nBuilt: %s\n' "$APP"
printf 'Open:  open "%s"\n' "$APP"
printf 'Note:  ad-hoc signing is for local use; use MOLEUI_SIGN_IDENTITY for distribution.\n'
