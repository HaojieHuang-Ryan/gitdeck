#!/bin/zsh

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUST_MANIFEST="$PROJECT_ROOT/rust-core/Cargo.toml"
RUST_LIBRARY_DIR="$PROJECT_ROOT/rust-core/target/release"
APP_OUTPUT="$PROJECT_ROOT/dist/GitDeck.app"

if command -v cargo >/dev/null 2>&1; then
    CARGO_EXECUTABLE="$(command -v cargo)"
elif [ -x /Users/ryan/.cargo/bin/cargo ]; then
    CARGO_EXECUTABLE="/Users/ryan/.cargo/bin/cargo"
else
    echo "cargo is required. Install Rust with rustup first." >&2
    exit 1
fi

"$CARGO_EXECUTABLE" build --release --manifest-path "$RUST_MANIFEST"

swift build \
    --package-path "$PROJECT_ROOT" \
    -c release \
    -Xlinker "-L$RUST_LIBRARY_DIR"

SWIFT_BINARY_DIR="$(swift build --package-path "$PROJECT_ROOT" -c release --show-bin-path)"

if [ "$APP_OUTPUT" != "$PROJECT_ROOT/dist/GitDeck.app" ]; then
    echo "Unexpected app output path: $APP_OUTPUT" >&2
    exit 1
fi

rm -rf "$APP_OUTPUT"
mkdir -p "$APP_OUTPUT/Contents/MacOS"
mkdir -p "$APP_OUTPUT/Contents/Resources"

cp "$SWIFT_BINARY_DIR/GitDeck" "$APP_OUTPUT/Contents/MacOS/GitDeck"
cp "$PROJECT_ROOT/app/Info.plist" "$APP_OUTPUT/Contents/Info.plist"
cp "$PROJECT_ROOT/app/GitDeck.icns" "$APP_OUTPUT/Contents/Resources/GitDeck.icns"
cp -R "$PROJECT_ROOT/Sources/GitDeck/Resources/en.lproj" "$APP_OUTPUT/Contents/Resources/"
cp -R "$PROJECT_ROOT/Sources/GitDeck/Resources/zh-Hans.lproj" "$APP_OUTPUT/Contents/Resources/"

codesign --force --deep --sign - "$APP_OUTPUT"

echo "$APP_OUTPUT"
