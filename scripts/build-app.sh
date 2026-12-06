#!/bin/bash
# Builds MDReader in release mode, assembles build/MDReader.app and ad-hoc
# signs it. With --install, also copies it to ~/Applications and registers it
# with Launch Services. Never uses sudo.
#
# Must stay compatible with macOS /bin/bash 3.2.
set -euo pipefail

usage() {
    echo "usage: scripts/build-app.sh [--install]"
    echo "  --install   copy build/MDReader.app to ~/Applications and register it"
}

INSTALL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --install) INSTALL=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="MDReader"
APP="$ROOT/build/$APP_NAME.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> swift build -c release --product MDReader"
swift build -c release --product MDReader
BIN_DIR="$(swift build -c release --product MDReader --show-bin-path)"

echo "==> building app icon"
ICON_TMP="$(mktemp -d "${TMPDIR:-/tmp}/mdreader-icon.XXXXXX")"
trap 'rm -rf "$ICON_TMP"' EXIT
ICON_SET="$ICON_TMP/AppIcon.iconset"
ICON_SOURCE="$ROOT/Resources/AppIcon-OpenBook.png"
mkdir "$ICON_SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_SOURCE" \
        --out "$ICON_SET/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$ICON_SOURCE" \
        --out "$ICON_SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICON_SET" -o "$ICON_TMP/AppIcon.icns"

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MDReader" "$APP/Contents/MacOS/MDReader"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ICON_TMP/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> ad-hoc signing"
codesign --force --sign - "$APP"
codesign --verify "$APP"

if [ "$INSTALL" -eq 1 ]; then
    DEST_DIR="$HOME/Applications"
    DEST="$DEST_DIR/$APP_NAME.app"
    echo "==> installing to $DEST"
    mkdir -p "$DEST_DIR"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    "$LSREGISTER" -f "$DEST"
    echo "installed $DEST"
else
    echo "built $APP"
fi
