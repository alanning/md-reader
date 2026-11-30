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

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/MDReader" "$APP/Contents/MacOS/MDReader"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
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
