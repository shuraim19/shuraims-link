#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/.local/share/shuraims-link"
BIN="$HOME/.local/bin"
UNITS="$HOME/.config/systemd/user"
DRY=false
case "${1:-}" in --dry-run) DRY=true;; '') ;; *) echo 'Usage: bash install.sh [--dry-run]'; exit 1;; esac
[[ $EUID != 0 ]] || { echo 'Run as your desktop user, not root'; exit 1; }
. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 && "${XDG_SESSION_TYPE:-}" == wayland ]] || { echo 'Requires Ubuntu 24.04 GNOME Wayland'; exit 1; }
gnome-shell --version | grep -q 'GNOME Shell 46\.' || { echo 'Requires GNOME 46'; exit 1; }
packages=(python3 python3-dbus python3-gi gir1.2-gstreamer-1.0 python3-gst-1.0 libimobiledevice-utils libusbmuxd-tools usbmuxd gstreamer1.0-tools gstreamer1.0-pipewire gstreamer1.0-plugins-base gstreamer1.0-plugins-good)
missing=()
for pkg in "${packages[@]}"; do
  if [[ "$(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null || true)" == installed ]]; then echo "[OK] $pkg"; else echo "[MISSING] $pkg"; missing+=("$pkg"); fi
done
for f in host/ipad-auto host/ipad-display.py host/ipad-layout.py host/link_hub.py host/link_tile.c host/link_core/__init__.py scripts/ipad systemd/shuraims-link-display.service systemd/shuraims-link-layout.service systemd/shuraims-link-hub.service LICENSE uninstall.sh; do
  [[ -f "$ROOT/$f" ]] || { echo "Missing $f"; exit 1; }
done
echo '[OK] Repository files'
conflict=false
for f in "$DEST" "$BIN/ipad" "$BIN/shuraims-link" "$UNITS/ipad-display.service" "$UNITS/ipad-layout.service" "$UNITS/shuraims-link-display.service" "$UNITS/shuraims-link-layout.service" "$UNITS/shuraims-link-hub.service"; do
  if [[ -e "$f" || -L "$f" ]]; then echo "[EXISTS] $f"; conflict=true; fi
done
if $DRY; then
  echo 'DRY RUN COMPLETE — no system files modified.'
  if $conflict; then echo 'Existing installation detected. Migration required before actual installation.'; fi
  exit 0
fi
if $conflict; then echo 'Refusing to overwrite existing files.'; exit 1; fi
if ((${#missing[@]})); then sudo apt-get update; sudo apt-get install -y "${missing[@]}"; fi
/usr/bin/python3 -c 'import dbus,gi; gi.require_version("Gst","1.0"); from gi.repository import Gst'
for plugin in pipewiresrc videoconvert videoscale jpegenc appsink videorate; do gst-inspect-1.0 "$plugin" >/dev/null; done
mkdir -p "$BIN" "$UNITS" "$DEST/host/link_core"
printf '%s\n' 'com.shuraim.link' > "$DEST/.link-installation"
install -m 644 "$ROOT/host/ipad-display.py" "$ROOT/host/ipad-layout.py" "$ROOT/host/link_hub.py" "$ROOT/host/link_tile.c" "$DEST/host/"
install -m 644 "$ROOT/host/link_core/"*.py "$DEST/host/link_core/"
install -m 755 "$ROOT/host/ipad-auto" "$DEST/host/"
install -m 644 "$ROOT/LICENSE" "$DEST/LICENSE"
install -m 755 "$ROOT/uninstall.sh" "$DEST/uninstall.sh"
mkdir -p "$DEST/extensions/ipad-dock@local" "$HOME/.local/share/gnome-shell/extensions/ipad-dock@local"
install -m 644 "$ROOT/extensions/ipad-dock@local/extension.js" "$ROOT/extensions/ipad-dock@local/metadata.json" "$DEST/extensions/ipad-dock@local/"
install -m 644 "$ROOT/extensions/ipad-dock@local/extension.js" "$ROOT/extensions/ipad-dock@local/metadata.json" "$HOME/.local/share/gnome-shell/extensions/ipad-dock@local/"
install -m 755 "$ROOT/scripts/ipad" "$BIN/shuraims-link"
ln -s shuraims-link "$BIN/ipad"
install -m 644 "$ROOT/systemd/shuraims-link-display.service" "$ROOT/systemd/shuraims-link-layout.service" "$ROOT/systemd/shuraims-link-hub.service" "$UNITS/"
systemctl --user daemon-reload
echo 'Installed. Open a new terminal if ~/.local/bin is not on PATH. Run ipad doctor, then ipad start.'
echo 'No services started. Install the receiver separately on your jailbroken iPad.'
