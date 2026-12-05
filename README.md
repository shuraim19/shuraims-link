# Shuraim's LINK

![LINK icon](assets/app-icon.png)

**Connect. Extend. Interact.**

An independent experimental Linux adaptation of [iPadScreen](https://github.com/demirfirat/ipadScreen), using a jailbroken legacy iPad as a wired extended display with native touch input.

## Status — v0.1.0-alpha

The original development setup worked on Ubuntu 24.04 / GNOME 46 / Wayland and an iPad 4. The independently branded receiver has been compiled; the revised installer and receiver require end-to-end testing before the first public release. iOS 6 is the build deployment target, not a tested compatibility guarantee. USB only; one connected iOS device; 1024×768; up to ten touch slots. FPS is host transmission throughput, not guaranteed iPad display FPS. Other desktops, iPads and configurations are unverified.

## Install the Linux host (clean installation)

```bash
bash install.sh --dry-run
bash install.sh
```

The installer refuses existing installations. It installs missing Ubuntu dependencies with sudo, but runs the application as your desktop user. It does not start services or change global desktop settings. The receiver is installed separately on a jailbroken iPad using a trusted package manager or local SSH workflow. Back up your device first and use only trusted packages. Open the receiver before running `ipad start`.

## Commands

```text
ipad start                 # start display (or simply ipad)
ipad stop
ipad restart
ipad status
ipad logs
ipad doctor
ipad config 0 60           # native capture, JPEG quality 60
ipad config 45 65          # optional FPS cap and quality
ipad layout on             # optional iPad-left layout, exactly two displays
ipad layout off
ipad autostart on          # optional startup at login
ipad autostart off
ipad version
ipad help
```

Run `ipad restart` after changing stream configuration. Layout off stops automatic layout enforcement; it does not restore previous monitor coordinates. The experimental GNOME dock helper is retained for development but not installed automatically. Monitor-specific application launching is not implemented in this repository. Use GNOME Display Settings for manual arrangement.

## Uninstall

```bash
bash ~/.local/share/shuraims-link/uninstall.sh
```

This removes managed host files and services only; dependencies, saved configuration, the legacy setup and the iOS app remain. Remove the receiver separately using your iPad package manager.

See [architecture](docs/architecture.md), [build guide](docs/build.md), [troubleshooting](docs/troubleshooting.md), [security](SECURITY.md) and [release checklist](docs/release-checklist.md).

## Credits

Original iPadScreen by George (MIT); Linux adaptation maintained by Shuraim Shaikh. See LICENSE, NOTICE and the libjpeg-turbo notices. Not affiliated with Apple or endorsed by the upstream project.
