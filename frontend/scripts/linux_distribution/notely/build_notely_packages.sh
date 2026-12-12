#!/usr/bin/env bash
# Usage: build_notely_packages.sh <release_bundle_dir> <version> <out_dir>
# Produces Notely-x86_64.AppImage, Notely-linux-x86_64.deb, Notely-linux-x86_64.tar.gz
set -euo pipefail

if [ $# -ne 3 ]; then
  echo "Usage: $0 <release_bundle_dir> <version> <out_dir>" >&2
  exit 1
fi
SRC_DIR="$(cd "$1" && pwd)"
VERSION="${2#v}"
mkdir -p "$3"
OUT_DIR="$(cd "$3" && pwd)"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN=AppFlowy
SIZES="16 32 48 64 128 256 512"

[ -x "$SRC_DIR/$BIN" ] || { echo "Executable $SRC_DIR/$BIN not found" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---------- tar.gz ----------
T="$WORK/tar"
mkdir -p "$T/Notely"
cp -a "$SRC_DIR/." "$T/Notely/"
cp -a "$HERE/install.sh" "$HERE/uninstall.sh" "$HERE/notely.desktop" "$T/"
cp -a "$HERE/icons" "$T/icons"
chmod -R u+rwX,go+rX,go-w "$T"
chmod +x "$T/install.sh" "$T/uninstall.sh"
tar -C "$T" -czf "$OUT_DIR/Notely-linux-x86_64.tar.gz" .
echo "Built $OUT_DIR/Notely-linux-x86_64.tar.gz"

# ---------- deb ----------
D="$WORK/deb"
mkdir -p "$D/DEBIAN" "$D/opt/notely" "$D/usr/bin" "$D/usr/share/applications"
cp -a "$SRC_DIR/." "$D/opt/notely/"
ln -s /opt/notely/$BIN "$D/usr/bin/notely"
sed 's|^Exec=.*|Exec=notely %U|' "$HERE/notely.desktop" > "$D/usr/share/applications/notely.desktop"
for s in $SIZES; do
  mkdir -p "$D/usr/share/icons/hicolor/${s}x${s}/apps"
  cp "$HERE/icons/notely_$s.png" "$D/usr/share/icons/hicolor/${s}x${s}/apps/notely.png"
done
mkdir -p "$D/usr/share/icons/hicolor/scalable/apps"
cp "$HERE/icons/notely.svg" "$D/usr/share/icons/hicolor/scalable/apps/notely.svg"
INSTALLED_KB="$(du -sk "$D" | cut -f1)"
cat > "$D/DEBIAN/control" <<EOF
Package: notely
Version: $VERSION
Section: utils
Priority: optional
Architecture: amd64
Maintainer: Notely <noreply@users.noreply.github.com>
Installed-Size: $INSTALLED_KB
Depends: libgtk-3-0, libkeybinder-3.0-0, libnotify4
Recommends: libmpv2 | libmpv1
Conflicts: appflowy
Replaces: appflowy
Description: Notely - notes, docs and knowledge in one place
 Notely is a desktop note-taking and workspace application.
EOF
cat > "$D/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -f -t /usr/share/icons/hicolor || true
exit 0
EOF
cp "$D/DEBIAN/postinst" "$D/DEBIAN/postrm"
chmod 755 "$D/DEBIAN/postinst" "$D/DEBIAN/postrm"
chmod -R u+rwX,go+rX,go-w "$D"
dpkg-deb --root-owner-group --build "$D" "$OUT_DIR/Notely-linux-x86_64.deb" >/dev/null
echo "Built $OUT_DIR/Notely-linux-x86_64.deb"

# ---------- AppImage ----------
A="$WORK/Notely.AppDir"
mkdir -p "$A/usr/bin" "$A/usr/share/icons/hicolor/256x256/apps"
cp -a "$SRC_DIR/." "$A/usr/bin/"
cp "$HERE/icons/notely_256.png" "$A/usr/share/icons/hicolor/256x256/apps/notely.png"
cp "$HERE/icons/notely_256.png" "$A/notely.png"
cp "$HERE/notely.desktop" "$A/notely.desktop"
sed -i 's|^Exec=.*|Exec=AppRun %U|' "$A/notely.desktop"
cat > "$A/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
BUNDLE="$HERE/usr/bin"
export LD_LIBRARY_PATH="$BUNDLE/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
cd "$BUNDLE"
exec "$BUNDLE/AppFlowy" "$@"
EOF
chmod -R u+rwX,go+rX,go-w "$A"
chmod +x "$A/AppRun"

TOOL="$WORK/appimagetool-x86_64.AppImage"
curl -fsSL -o "$TOOL" \
  https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
chmod +x "$TOOL"
ARCH=x86_64 "$TOOL" --appimage-extract-and-run --no-appstream "$A" "$OUT_DIR/Notely-x86_64.AppImage"
chmod +x "$OUT_DIR/Notely-x86_64.AppImage"
echo "Built $OUT_DIR/Notely-x86_64.AppImage"
