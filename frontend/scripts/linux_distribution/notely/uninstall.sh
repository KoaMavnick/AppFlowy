#!/usr/bin/env bash
# Removes the user-level Notely install (user data is kept).
set -euo pipefail
PREFIX="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -rf "$PREFIX/notely"
rm -f "$HOME/.local/bin/notely" "$PREFIX/applications/notely.desktop"
for s in 16 32 48 64 128 256 512; do rm -f "$PREFIX/icons/hicolor/${s}x${s}/apps/notely.png"; done
rm -f "$PREFIX/icons/hicolor/scalable/apps/notely.svg"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$PREFIX/applications" >/dev/null 2>&1 || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$PREFIX/icons/hicolor" >/dev/null 2>&1 || true
echo "Notely uninstalled"
