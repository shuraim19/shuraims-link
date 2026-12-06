<p align="center">
  <img src="assets/app-icon.png" alt="LINK by Shuraim — Royal Glass Edition" width="140" />
</p>

<h1 align="center">LINK by Shuraim</h1>

<p align="center">
  <strong>Reimagining Legacy Hardware</strong><br/>
  <em>A native cross-device computing ecosystem transforming a legacy iPad into a 2048×1536 Retina secondary display and multifunction workstation for Linux.</em>
</p>

<p align="center">
  <img alt="Version" src="https://img.shields.io/badge/version-v0.5.1--alpha-B88B4A?style=flat-square" />
  <img alt="Host" src="https://img.shields.io/badge/host-Ubuntu%2024.04%20GNOME%2046%20Wayland-1A1816?style=flat-square" />
  <img alt="Client" src="https://img.shields.io/badge/client-iOS%2010.3.4%20ARMv7%20(iPad%204)-5E5448?style=flat-square" />
  <img alt="Tests" src="https://img.shields.io/badge/tests-16%2F16%20passing-2E7D4F?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/license-MIT-8F6B34?style=flat-square" />
</p>

---

## Overview

**LINK by Shuraim** turns an Ubuntu 24.04 LTS (GNOME 46 Wayland) Linux workstation and a jailbroken 32-bit **iPad 4 (`iPad3,4`, iOS 10.3.4 ARMv7s)** into a tightly integrated two-device computing ecosystem over **USB (`usbmuxd` / `iproxy`)** and optional **authenticated Wi-Fi**.

Rather than relying on generic VNC/RDP mirrors or web wrappers, LINK combines a **zero-copy PipeWire + GStreamer + C (`-O3`) adaptive tile streaming engine**, a **native Objective-C OpenGL ES 2.0 receiver** with dual-core NEON decoding, an **independent 60 Hz-targeted cursor compositing pipeline**, and **eleven integrated workspace modules** styled in the custom **Royal Glass** interface.

> **Status (`v0.5.1-alpha`)**: Tested on Ubuntu 24.04 GNOME 46 Wayland (MacBook Pro A1398) and jailbroken iPad 4 (`iPad3,4`, iOS 10.3.4). Pre-release alpha software intended for trusted local USB and authenticated LAN use.

---

## Measured Engineering Achievements

All metrics below reflect verified code, automated test runs, and host-side measurements in `v0.5.0`–`v0.5.1`:

| Metric | Verified Result | Implementation Mechanism |
|---|---|---|
| **Synthetic Keyframe Encoding Speed** | **~5× faster** | `K_BATCH_KF` keyframe tile batches with Solid RLE, LZ4, and 4-thread parallel JPEG encoding replacing monolithic full-frame 4:4:4 keyframes |
| **Synthetic Keyframe Payload Size** | **~89% reduction** | 4-byte Solid-Color RLE (`codec=4`) + LZ4 lossless UI tiles (`codec=3`) + per-tile adaptive encoding |
| **Host-Side Streaming Benchmark** | **27.03 FPS** (12s run) | Measured local host-side pipeline benchmark (`ipad-display.py --benchmark 12`) over PipeWire → C tile encoder → local sink |
| **Automated Regression Suite** | **16 / 16 passing** | `bash tests/check.sh` covering auth/HMAC/replay, PIN lockout, telemetry, Control Deck, NetLab, DevHub, profiles, scaling, LZ4/Solid/KF, Spotify MPRIS, and cursor mapping |
| **Independent Cursor Rendering** | **Targeting 60 Hz** | `Meta.CursorTracker` + `Cogl.Texture` pushed via `com.shuraim.Link.Dock` (`cursor-mode=0`) to `_cursorLayer` synced with `CADisplayLink` |

> **Honesty Note**: The `27.03 FPS` figure is a measured host-side benchmark over 12 seconds, and `60 Hz` describes the independent cursor layer (`CADisplayLink`) and profile cap. Full-desktop streaming throughput on physical iPad 4 hardware varies with USB 2.0 bandwidth, scene motion, and A6X thermal headroom—LINK does not claim 60 FPS full-desktop streaming on the iPad 4.

---

## System Architecture

```mermaid
flowchart LR
    subgraph HOST["Ubuntu 24.04 Host (GNOME 46 Wayland)"]
        direction TB
        PW["Mutter ScreenCast & RemoteDesktop<br/>(Extend / Mirror + 10-pt Touch + Kbd)"]
        GST["Zero-Copy GStreamer PipeWire Capture<br/>(PyObject_GetBuffer memoryview)"]
        TILE["host/link_tile.c (-O3)<br/>64-bit Diff · Solid RLE · LZ4 · 4-Thread JPEG"]
        EXT["GNOME Extension: ipad-dock@local<br/>Meta.CursorTracker + Mutter Dock Struts"]
        HUB["host/link_hub.py + link_core/*<br/>AuthManager (HMAC-SHA256) · SystemMonitor<br/>ControlDeck · DevHub · Spotify MPRIS · NetLab"]
        PW --> GST --> TILE
    end

    subgraph TRANSPORT["USB Bridge & Authenticated Wi-Fi"]
        direction TB
        DISP_CH["18766 → 8766 (USB) / :8765 (Wi-Fi)<br/>IPSCRN03 Tiles, Keyframes & Cursor Sprites<br/>◄─ 10-Slot Touch, Trackpad & Ack"]
        HUB_CH["18768 → 8768 (USB) / :8767 (Wi-Fi)<br/>Length-Prefixed HMAC/Token JSON & Binary RPC"]
    end

    subgraph IPAD["iPad 4 Receiver (iOS 10.3.4, ARMv7s, Dual-Core A6X)"]
        direction TB
        STRM["StreamClient + IPSLZ4 + TurboDecoder<br/>Dual-Core GCD Parallel Decode (NEON)"]
        GL["IPSGLCanvas (OpenGL ES 2.0)<br/>Resident 2048×1536 GL_BGRA_EXT Texture"]
        CUR["CADisplayLink 60 Hz _cursorLayer<br/>Independent Hardware-Synced Pointer"]
        UI["IPSLauncherViewController (Royal Glass)<br/>11 Modules · Sidebar · Floating Capsule Dock"]
        STRM --> GL
        STRM --> CUR
    end

    TILE --> DISP_CH --> STRM
    EXT --> DISP_CH
    HUB <--> HUB_CH <--> UI
```

### Wire & Subsystem Topology

```text
+--------------------------------------------+        USB (usbmuxd / iproxy)        +--------------------------------------------+
|         Ubuntu 24.04 GNOME Wayland         |                                      |       iPad 4 (iOS 10.3.4, ARMv7s)          |
|                                            |  18766 -> 8766 (Display + Cursor)    |                                            |
|  host/ipad-display.py + host/link_tile.c   | ===================================> |  StreamClient + IPSLZ4 + TurboDecoder      |
|   - Mutter ScreenCast (Extend / Mirror)    | <=================================== |   - Dual-Core A6X Parallel Tile Decode     |
|   - Zero-copy GStreamer PipeWire capture   |  10-pt Touch, Keyboard, Trackpad     |   - OpenGL ES 2.0 Resident 2048x1536 Canvas|
|   - C -O3 Solid RLE / LZ4 / 4-thread JPEG  |                                      |   - CADisplayLink 60 Hz _cursorLayer       |
|   - extensions/ipad-dock@local (Cursor/Dck)|  18768 -> 8768 (USB Hub Bridge)      |                                            |
|                                            | <==================================> |  IPSLauncherViewController (Royal Glass)   |
|  host/link_hub.py + host/link_core/*       |  Signed JSON/Binary RPC (HMAC/Token) |   - Overview + Display Mode Modal          |
|   - AuthManager (HMAC-SHA256 + 120s nonce) |                                      |   - Control Deck, Dashboard, DevHub, Term  |
|   - SystemMonitor, ControlDeck, DevHub     |  Optional Auth Wi-Fi (:8765 / :8767) |   - Trackpad, Camera, NetLab, Spotify      |
|   - SpotifyService (MPRIS D-Bus), Camera   | <----------------------------------> |   - Offline Calculator & Pomodoro Timer    |
+--------------------------------------------+                                      +--------------------------------------------+
```

---

## Eleven Integrated Modules (Royal Glass Workspace)

Organized inside an adaptive macOS-style split sidebar (`IPSLauncherViewController`) and floating capsule dock (`RoyalDock`) with an **Overview** workspace landing page:

| # | Module | Category | Key Capabilities |
|---|---|---|---|
| 1 | **Display Mode** | Workspace | Centered frosted modal (**Extended Display** / **Mirrored Display** / **Cancel**), native `2048×1536` Retina OpenGL ES 2.0 canvas, 10-slot multitouch, `cursor-mode=0` independent cursor overlay, right-edge antique-gold drawer (`Back to Workspace`, profile, `100–200%` scale, stats overlay, settings, disconnect), and automatic Display Performance Mode suspension of background launcher UI. |
| 2 | **Control Deck** | Workspace | Authenticated non-root host controls: application launchers, terminal spawn, Git status/pull/push (with explicit confirmation), screenshots, volume, brightness, media transport, lock/reboot/shutdown (with destructive confirmation), and customizable action slots. |
| 3 | **System Dashboard** | Workspace | Real-time hardware monitor: aggregate & per-core CPU bars, `coretemp` thermals, `applesmc` fan speeds, RAM/Swap, GPU frequency, disk usage, battery, network RX/TX, uptime, top processes, Docker status (`N/A` for unavailable sensors), and live physical/logical/scale display geometry metrics. |
| 4 | **Developer Hub** | Development | Finder-inspired split-detail layout on landscape: project browser, Git status/branch/diff dashboard, Python & C/C++ compile/run, local dev server runner, live logs, and built-in HTTP API tester. |
| 5 | **Terminal** | Development | Dark walnut/espresso (`#1E1713`) authenticated host shell over the USB Hub bridge with ivory monospace output, quick-command chips, and on-device iOS SSH/tooling diagnostics (blocks `sudo`/`su` escalation). |
| 6 | **Network Lab** | Development | Host/device interface inspection, Ping, DNS lookup, authorized TCP/UDP echo experiments, link throughput benchmark, HTTP probe, and protocol reference. |
| 7 | **Trackpad** | Input & Hardware | Full-surface frosted champagne trackpad with `1.0x` unmultiplied `60 Hz` relative motion matching native GNOME pointer acceleration, Left/Middle/Right click, 2-finger scroll, virtual keyboard, shortcut keys, and media bar. |
| 8 | **Camera** | Input & Hardware | Full-bleed `AVFoundation` live webcam streaming and document scan capture saved to `~/ShuraimsLinkShared/Scans/` with floating Royal Glass controls. |
| 9 | **Spotify** | Media | Native Royal Glass MPRIS D-Bus controller for Linux Spotify on the host: track/artist/album metadata, normalized JPEG/PNG album artwork, progress & `SetPosition` seek, play/pause/prev/next, shuffle, repeat cycle, volume slider, graceful not-running launcher, and automatic timer/artwork memory release when inactive. |
| 10 | **Calculator** | Utilities *(Offline)* | Runs 100% locally on the iPad A6X CPU: espresso readout + champagne glass keypad supporting DEC, HEX, OCT, BIN bases and 64-bit bitwise operations. |
| 11 | **Pomodoro Timer** | Utilities *(Offline)* | Runs 100% locally on the iPad A6X CPU: circular antique-gold `CAShapeLayer` focus ring with 25m / 5m / 15m presets, wall-clock persistence across backgrounding, and optional `AudioToolbox` chime. |

---

## Technical Specifications

| Component | Specification |
|---|---|
| **Host OS & Desktop** | Ubuntu 24.04 LTS, GNOME Shell 46 on Wayland (`org.gnome.Mutter.ScreenCast` & `RemoteDesktop`) |
| **iPad Client Target** | iPad 4 (`iPad3,4`, Apple A6X dual-core 32-bit ARMv7s, PowerVR SGX554MP4, 1 GB RAM, iOS 10.3.4 rootful jailbreak) |
| **Native Display Resolution** | `2048×1536` physical Retina pixels (4:3) with Wayland scaling presets `100%`, `125%` (default), `150%`, `175%`, `200%` |
| **Streaming Profiles** | `retina` (default: `2048×1536`, Q80 adaptive, 4:4:4 JPEG + LZ4/Solid tiles), `retina-performance` (`2048×1536`, Q66 adaptive, 4:2:0 JPEG + tiles), `performance` (`1024×768`), `ultra` (`1280×960`), `balanced` (`1024×768`), `battery` (`1024×768`), `original` (legacy sync) |
| **Adaptive Tile Codecs** | Idle tile: `0 bytes`; Uniform tile: 4-byte Solid RLE (`codec=4`); Text/UI tile: LZ4 (`codec=3`) / Zlib-1 fallback; Photo/motion tile: 4-thread parallel `libjpeg-turbo` (`4:4:4` or `4:2:0`); Keyframes: `K_BATCH_KF` tile batches |
| **iOS GPU & Decode Pipeline** | Dual-core GCD (`dispatch_group_t`) + bounded `IPS_LZ4_decompress_safe` + `libjpeg-turbo` NEON SIMD → ordered ticketed commit → resident `2048×1536` OpenGL ES 2.0 `GL_BGRA_EXT` texture (`glTexSubImage2D`) |
| **Cursor Compositing** | `Meta.CursorTracker` + `Cogl.Texture` over D-Bus (`com.shuraim.Link.Dock`) → `_cursorLayer` (`CADisplayLink` 60 Hz), `cursor-mode=0` zero-duplication with automatic `cursor-mode=1` fallback |
| **Ports & Transports** | USB via `iproxy`: `18766 → 8766` (Display + Cursor), `18768 → 8768` (Hub RPC). Optional Wi-Fi: `:8765` (Display), `:8767` (Hub) |
| **Authentication** | Paired `device_id` + 32-byte `device_key`, HMAC-SHA256 (`X-Link-Signature`) with 120s replay window & nonce cache, short-lived `X-Link-Token` sessions, and 4-digit PIN lockout for Wi-Fi pairing |
| **Design Language** | **Royal Glass** (`RoyalTheme`, `RoyalIcon`): Warm Ivory (`#FAF8F2`), Royal Beige (`#F5EFE5`), Frosted Champagne (`#EAE4D7`), Espresso Ink (`#1A1816`), Antique Gold (`#B88B4A`), `Baskerville` + `HelveticaNeue` + `Menlo`, 25 Retina CoreGraphics vector glyphs |

---

## Installation

### Option A: Install Pre-Built Release Packages (Recommended)

Download `shuraims-link-host_0.5.1_all.deb`, `shuraims-link-v0.5.1-ios-armv7.deb`, and `SHA256SUMS` from the [GitHub Releases](https://github.com/shuraim19/shuraims-link/releases) page and verify checksums:

```bash
sha256sum -c SHA256SUMS
```

#### 1. Ubuntu 24.04 Host (`shuraims-link-host_0.5.1_all.deb`)

```bash
sudo apt update
sudo apt install -y ./shuraims-link-host_0.5.1_all.deb
```

Enable the GNOME Shell extension for 60 Hz cursor pushing and per-monitor dock struts:

```bash
mkdir -p ~/.local/share/gnome-shell/extensions/ipad-dock@local
cp /usr/share/shuraims-link/extensions/ipad-dock@local/* ~/.local/share/gnome-shell/extensions/ipad-dock@local/
gnome-extensions enable ipad-dock@local
systemctl --user daemon-reload
```

*(Log out and back in once on GNOME Wayland if `ipad-dock@local` was newly installed so GNOME Shell loads it.)*

#### 2. Jailbroken iPad (`shuraims-link-v0.5.1-ios-armv7.deb`)

Connect the iPad via USB (`usbmuxd` running, OpenSSH active on iPad) and deploy over `inetcat 22`:

```bash
ssh -T -o 'ProxyCommand=inetcat 22' -o HostKeyAlias=ipad-usb root@localhost \
  'cat > /tmp/shuraims-link.deb' < shuraims-link-v0.5.1-ios-armv7.deb
ssh -t -o 'ProxyCommand=inetcat 22' -o HostKeyAlias=ipad-usb root@localhost \
  'dpkg -i /tmp/shuraims-link.deb && su mobile -c uicache'
```

### Option B: Install Host From Source

```bash
git clone https://github.com/shuraim19/shuraims-link.git
cd shuraims-link
bash install.sh --dry-run   # Inspect prerequisites & conflicts first
bash install.sh
```

Run `bash uninstall.sh` to remove a user-local source installation cleanly.

### Quick Start

1. Connect the iPad to your Ubuntu 24.04 machine with a USB cable and tap **Trust** if prompted.
2. Run diagnostics on the host:
   ```bash
   ipad doctor
   ```
3. Start the ecosystem:
   ```bash
   ipad start
   ```
4. Launch **LINK by Shuraim** on the iPad, open **Display Mode**, and choose **Extended Display** or **Mirrored Display**.

---

## CLI Reference (`ipad` / `shuraims-link`)

```text
Ecosystem Control:
  ipad                          Start complete ecosystem (Hub + Display + Layout)
  ipad start | stop | restart   Manage ecosystem systemd user services
  ipad status                   Show service states, link config, USB device & host thermals
  ipad doctor                   Check OS/Wayland, GStreamer plugins, ports, conflicts & iPad
  ipad logs [-f|--follow]       View or tail user service logs

Display Modes & Transports:
  ipad extend                   Activate extended virtual display mode
  ipad mirror                   Activate primary-monitor mirror mode (aspect-preserved)
  ipad hub                      Run Hub-only mode (stops display, keeps Hub services)
  ipad usb                      Use USB transport (default, 18766->8766 & 18768->8768)
  ipad wireless [off]           Enable (or disable) authenticated Wi-Fi transport

Quality Profiles & Scaling:
  ipad retina                   Native 2048x1536 Retina Quality profile [default]
  ipad retina-performance       Native 2048x1536 Retina 4:2:0 high-responsiveness profile
  ipad performance              Low-latency 1024x768 profile (60 FPS cap)
  ipad ultra                    1280x960 profile
  ipad balanced | battery       1024x768 balanced or battery-saving profile
  ipad original                 Legacy synchronous IPSCRN03 profile
  ipad scale 100|125|150|175|200  Configure Mutter Wayland fractional scaling (default 125%)
  ipad config FPS QUALITY       Save custom FPS (0-60) and JPEG quality (1-100)

Utilities:
  ipad benchmark [SEC]          Run local host display pipeline benchmark
  ipad benchmark-retina [SEC]   Compare balanced, JPEG Retina, and 128/256/512 tile Retina
  ipad layout on|off            Toggle automatic two-display arrangement
  ipad autostart on|off         Enable or disable login startup
  ipad pin                      Generate 4-digit Wi-Fi pairing PIN (printed in logs)
  ipad version | help           Show version or full CLI help
```

---

## Building From Source & Running Tests

```bash
# 1. Run static checks and all 16 automated ecosystem regression tests
bash tests/check.sh

# 2. Build the Ubuntu host .deb package -> dist/shuraims-link-host_0.5.1_all.deb
bash packaging/build-host-deb.sh

# 3. Build the ARMv7 iOS .deb package (requires Theos + local iOS SDK in $THEOS/sdks/)
cd ios
export THEOS="$HOME/theos"
make clean && make -j4 package FINALPACKAGE=1
```

See [Build Guide](docs/build.md) for full packaging instructions.

---

## Known Limitations

- **Host Platform Scope**: Requires **Ubuntu 24.04 LTS** with **GNOME Shell 46 on Wayland** (`org.gnome.Mutter.ScreenCast` and `RemoteDesktop`). X11 sessions and non-GNOME compositors are not supported.
- **Client Platform Scope**: The receiver targets **32-bit ARMv7 jailbroken iOS devices** (tested on `iPad3,4` running iOS 10.3.4). It is not built for App Store distribution or 64-bit-only iOS 11+ devices without repackaging.
- **Display Throughput vs. Cursor Rate**: The independent cursor layer targets **60 Hz** (`CADisplayLink`), whereas full-screen `2048×1536` video/motion streaming on USB 2.0 + Apple A6X is bounded by decode/USB throughput (host-side benchmark measured at **27.03 FPS** over 12s).
- **No Audio Streaming**: LINK streams video, cursor, touch, keyboard, camera, and Spotify MPRIS controls; system audio forwarding from host to iPad is not included.
- **Mutter Fractional Scaling**: Scales `125%`, `150%`, and `175%` require GNOME Mutter fractional scaling (`scale-monitor-framebuffer`) support; unsupported scales are rejected explicitly rather than silently substituted.
- **Security Posture**: Alpha software designed for **trusted local USB** and **authenticated local LAN** use. As noted in [SECURITY.md](SECURITY.md), the inherited display protocol and pairing layer have not undergone an independent third-party security audit; avoid exposing proxy ports (`8765`–`8768`) to untrusted networks.

---

## Documentation

- [Architecture Overview](docs/architecture.md)
- [Royal Glass Design System](docs/design-system.md)
- [Build Guide](docs/build.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Independent Computing on iPad 4](docs/independent-computing.md)
- [Future OS Compatibility Report](docs/future-os-compatibility.md)
- [Security Policy](SECURITY.md) & [Release Checklist](docs/release-checklist.md)

---

## License & Attribution

- **License**: [MIT License](LICENSE)
- **Upstream Attribution**: Independent Linux adaptation inspired by [iPadScreen](https://github.com/demirfirat/ipadScreen) (Copyright (c) 2026 George, MIT License retained in [LICENSE](LICENSE) and [NOTICE](NOTICE)).
- **Third-Party Libraries**: Uses prebuilt `libjpeg-turbo` (`ios/vendor/libjpeg-turbo/`) under its IJG and BSD-style licenses.
- Apple SDKs, private device identifiers, and signing credentials are **not** included in this repository.
