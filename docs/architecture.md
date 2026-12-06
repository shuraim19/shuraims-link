# Architecture — LINK by Shuraim (v0.5.1)

## Overview

**LINK by Shuraim** is a native cross-device computing ecosystem that transforms an **Ubuntu 24.04 LTS (GNOME 46 Wayland)** host and a jailbroken legacy 32-bit **iPad 4 (`iPad3,4`, iOS 10.3.4 ARMv7s)** into a unified workstation over USB (`usbmuxd` / `iproxy`) and optional authenticated Wi-Fi.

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

## Key Subsystems

1. **Native Retina Tile & Display Engine (`host/ipad-display.py`, `host/link_tile.c`, `ios/StreamClient.m`, `ios/IPSLZ4.c`, `ios/TurboDecoder.m`, `ios/IPSGLCanvas.m`)**:
   - Zero-copy GStreamer `PipeWire` capture (`Gst.MapInfo.data` via `PyObject_GetBuffer`) feeds a C `-O3` 64-bit dirty-tile scanner (`128×128`, `256×256`, `512×512`).
   - Encodes idle tiles in 0 bytes, uniform regions via 4-byte Solid-Color RLE (`codec=4`), crisp UI/text tiles via lossless LZ4 (`codec=3`) or Zlib fallback, and mixed/photo tiles via 4-worker parallel JPEG encoding (`4:4:4` in `retina`, `4:2:0` in `retina-performance`), using `K_BATCH_KF` keyframe tile batches.
   - The iPad decodes tiles concurrently across both Apple A6X ARMv7s cores using GCD `dispatch_group_t` + `libjpeg-turbo` NEON SIMD and commits frames in strict sequence order to a resident `2048×1536` `GL_BGRA_EXT` OpenGL ES 2.0 texture (`glTexSubImage2D`).
   - Profiles: `retina` (default, `2048×1536`, `125%` scaling), `retina-performance` (`2048×1536`, `4:2:0`), `performance`, `ultra`, `balanced`, `battery`, and `original`.

2. **60 Hz Independent Cursor & Dock Integration (`extensions/ipad-dock@local`, `host/ipad-display.py`, `ios/IPSViewController.m`, `ios/IPSInputVC.m`)**:
   - GNOME Shell extension `ipad-dock@local` pushes `Meta.CursorTracker` coordinates and `Cogl.Texture` sprites over `com.shuraim.Link.Dock` (`cursor-mode=0` zero-duplication compositing, automatic `cursor-mode=1` fallback).
   - The iPad renders the cursor on a dedicated `_cursorLayer` synced to `CADisplayLink` targeting 60 Hz, with pixel-accurate `100–200%` fractional scale and Mirror letterbox mapping plus `1.0x` unmultiplied Trackpad motion parity.
   - Reserves per-monitor bottom dock struts exclusively on the `Meta-*` virtual monitor via Mutter `affectsStruts`.

3. **Authenticated Ecosystem Hub (`host/link_hub.py`, `host/link_core/*`, `ios/IPSHubClient.m`)**:
   - **USB Hub Bridge (`18768 -> 8768`)** and optional Wi-Fi (`8767`) require paired `device_id`, 32-byte `device_key`, HMAC-SHA256 request signatures (`X-Link-Signature`) with a 120-second replay window and nonce cache, or short-lived session tokens (`X-Link-Token`).
   - **Spotify MPRIS Integration (`host/link_core/spotify_service.py`, `ios/IPSSpotifyVC.m`)**: Controls Linux Spotify playback over MPRIS D-Bus with artwork normalization, seek, shuffle, repeat, volume, and automatic timer/artwork teardown when inactive.
   - **Non-Root Boundaries**: `ControlDeck` enforces an action allowlist and confirmation prompts for destructive operations; `DevHub` / `Terminal` block `sudo` and `su`.

4. **Royal Glass Native Shell & 11 Modules (`ios/RoyalTheme.*`, `ios/RoyalIcon.*`, `ios/RoyalDock.*`, `ios/RoyalDisplayPopup.*`)**:
   - Adaptive split sidebar + floating capsule dock hosting **11 functional modules** (Display Mode, Control Deck, System Dashboard, Developer Hub, Terminal, Trackpad, Camera, Network Lab, Spotify, offline Calculator, and offline Pomodoro Timer) plus the Overview workspace landing view.
