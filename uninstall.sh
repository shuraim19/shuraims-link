#!/usr/bin/env bash
set -euo pipefail
DEST="$HOME/.local/share/shuraims-link"
BIN="$HOME/.local/bin"
UNITS="$HOME/.config/systemd/user"
[[ $EUID != 0 ]] || { echo 'Run as your desktop user'; exit 1; }
[[ -f "$DEST/.link-installation" && "$(cat "$DEST/.link-installation")" == com.shuraim.link ]] || { echo 'No managed LINK installation found; nothing removed'; exit 1; }
for name in shuraims-link-layout.service shuraims-link-display.service shuraims-link-hub.service; do
  systemctl --user stop "$name" 2>/dev/null || true
  systemctl --user disable "$name" 2>/dev/null || true
  rm -f -- "$UNITS/$name"
done
if [[ -L "$BIN/ipad" && "$(readlink "$BIN/ipad")" == shuraims-link ]]; then rm -- "$BIN/ipad"; fi
rm -rf -- "$BIN/shuraims-link" "$DEST/host" "$DEST/LICENSE" "$DEST/uninstall.sh" "$DEST/.link-installation"
rmdir "$DEST" 2>/dev/null || true
systemctl --user daemon-reload
echo 'LINK removed. User settings, system dependencies, iPad app and legacy installation retained.'
