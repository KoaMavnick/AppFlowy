#!/usr/bin/env bash
# User-level Notely installer (no sudo). Run from the extracted tarball.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$PREFIX/notely"
BIN_DIR="$HOME/.local/bin"

[ -d "$HERE/Notely" ] || { echo "Bundle directory '$HERE/Notely' not found" >&2; exit 1; }

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR" "$BIN_DIR" "$PREFIX/applications"
cp -a "$HERE/Notely/." "$APP_DIR/"
chmod +x "$APP_DIR/AppFlowy"
ln -sf "$APP_DIR/AppFlowy" "$BIN_DIR/notely"

for s in 16 32 48 64 128 256 512; do
  if [ -f "$HERE/icons/notely_$s.png" ]; then
    mkdir -p "$PREFIX/icons/hicolor/${s}x${s}/apps"
    cp -f "$HERE/icons/notely_$s.png" "$PREFIX/icons/hicolor/${s}x${s}/apps/notely.png"
  fi
done
if [ -f "$HERE/icons/notely.svg" ]; then
  mkdir -p "$PREFIX/icons/hicolor/scalable/apps"
  cp -f "$HERE/icons/notely.svg" "$PREFIX/icons/hicolor/scalable/apps/notely.svg"
fi

sed "s|^Exec=.*|Exec=$APP_DIR/AppFlowy %U|" "$HERE/notely.desktop" > "$PREFIX/applications/notely.desktop"
chmod 644 "$PREFIX/applications/notely.desktop"

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/applications" >/dev/null 2>&1 || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$PREFIX/icons/hicolor" >/dev/null 2>&1 || true

echo "Notely installed — find it in your app launcher"
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "Note: add $BIN_DIR to PATH to run 'notely' from a terminal." ;; esac
