#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="0.5.1"
PKG="shuraims-link-host"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/DEBIAN" \
         "$STAGE/usr/share/shuraims-link/host/link_core" \
         "$STAGE/usr/bin" \
         "$STAGE/usr/lib/systemd/user" \
         "$STAGE/usr/share/doc/shuraims-link-host"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Section: utils
Priority: optional
Architecture: all
Depends: python3, python3-dbus, python3-gi, gir1.2-gstreamer-1.0, libimobiledevice-utils, libusbmuxd-tools, usbmuxd, gstreamer1.0-tools, gstreamer1.0-pipewire, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good
Maintainer: Shuraim Shaikh
Description: Shuraim's LINK Ultimate Edition — Linux Host Ecosystem
 Wired USB and authenticated Wi-Fi extended/mirrored display engine,
 Wayland input controller, system dashboard telemetry, programmable control deck,
 developer hub, network lab, and sandboxed file hub for legacy jailbroken iPads.
EOF

install -m 644 "$ROOT/host/ipad-display.py" "$ROOT/host/ipad-layout.py" "$ROOT/host/link_hub.py" "$ROOT/host/link_tile.c" \
  "$STAGE/usr/share/shuraims-link/host/"
install -m 644 "$ROOT/host/link_core/"*.py "$STAGE/usr/share/shuraims-link/host/link_core/"
install -m 755 "$ROOT/host/ipad-auto" "$STAGE/usr/share/shuraims-link/host/"
mkdir -p "$STAGE/usr/share/shuraims-link/extensions/ipad-dock@local"
install -m 644 "$ROOT/extensions/ipad-dock@local/extension.js" "$ROOT/extensions/ipad-dock@local/metadata.json" \
  "$STAGE/usr/share/shuraims-link/extensions/ipad-dock@local/"

cat > "$STAGE/usr/bin/shuraims-link" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
exec /usr/share/shuraims-link/bin/ipad "$@"
EOF
mkdir -p "$STAGE/usr/share/shuraims-link/bin"
install -m 755 "$ROOT/scripts/ipad" "$STAGE/usr/share/shuraims-link/bin/ipad"
chmod 755 "$STAGE/usr/bin/shuraims-link"
ln -s shuraims-link "$STAGE/usr/bin/ipad"

for unit in shuraims-link-display.service shuraims-link-layout.service shuraims-link-hub.service; do
  sed 's|%h/.local/share/shuraims-link|/usr/share/shuraims-link|g' \
    "$ROOT/systemd/$unit" > "$STAGE/usr/lib/systemd/user/$unit"
  chmod 644 "$STAGE/usr/lib/systemd/user/$unit"
done

install -m 644 "$ROOT/LICENSE" "$ROOT/README.md" "$ROOT/CHANGELOG.md" \
  "$STAGE/usr/share/doc/shuraims-link-host/"

mkdir -p "$ROOT/dist"
OUT="$ROOT/dist/${PKG}_${VERSION}_all.deb"
dpkg-deb --build --root-owner-group "$STAGE" "$OUT"
echo "Built host Debian package: $OUT"
