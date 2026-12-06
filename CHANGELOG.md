# Changelog

## 0.5.1 — Spotify Integration & 60 Hz Cursor Responsiveness

- **Spotify Module (`host/link_core/spotify_service.py`, `host/link_hub.py`, `ios/IPSSpotifyVC.*`, `RoyalIconSpotify`)**: Added Spotify as the 11th workspace module in Royal Glass UI using Linux MPRIS D-Bus playback integration (MacBook playback, track/artist/album metadata, artwork streaming with JPEG/PNG normalization, progress & `SetPosition` seek, play/pause/prev/next, shuffle, repeat cycle, volume slider, graceful not-running card with **Open Spotify**, and automatic timer stop + artwork memory release whenever inactive).
- **60 Hz Independent Cursor & Sensitivity Parity (`extensions/ipad-dock@local`, `host/ipad-display.py`, `ios/StreamClient.m`, `ios/IPSViewController.m`, `ios/IPSInputVC.m`)**: Added GNOME Shell `Meta.CursorTracker` + `Cogl.Texture` push over `com.shuraim.Link.Dock` (`cursor-mode=0` when active to eliminate duplicate cursors and static-screen cursor dirty tiles, with `cursor-mode=1` automatic fallback), pixel-accurate Mirror letterbox + `100%–200%` fractional-scale cursor & sprite coordinate mapping, faster touch bounds calibration, and 1:1 unmultiplied `1.0x` (`60 Hz`) Trackpad motion matching native GNOME MacBook pointer acceleration without modifying global host pointer settings.

## 0.5.0 — Maximum Performance Engine

- **Streaming Engine & Zero-Copy Host Pipeline (`host/link_tile.c`, `host/ipad-display.py`)**: Added zero-copy GStreamer `Gst.MapInfo.data` (`PyObject_GetBuffer` -> raw pointer, eliminating 12.5 MB per-frame copies), 64-bit fast scan in `diff_bgrx_tiles`, Solid-Color 4-byte RLE (`codec=4`), LZ4 fast lossless UI/text tile compression (`liblz4.so.1`, `codec=3`, ~32× faster than Zlib-1), C-side direct `BGRx->RGB` tile extraction (`extract_tile_rgb`), dirty-tile-only persistent snapshot updates (`copy_bgrx_frame_dirty`), 4-thread parallel tile JPEG encoding, and `K_BATCH_KF` keyframe tile batches.
- **Dual-Core Parallel iPad Decoder & Ordered Commit (`ios/IPSLZ4.*`, `ios/StreamClient.*`, `ios/IPSGLCanvas.*`)**: Implemented bounded bounds-checked `IPS_LZ4_decompress_safe`, 4-byte solid fill via `memset_pattern4` `uploadSolidBGRX:`, capability negotiation (`cap=tiles,lz4,solid,kf`), byte-weighted concurrent tile decoding across both Apple A6X ARMv7s CPU cores via GCD `dispatch_group_t`, and sequential ticketed commit (`_completedCommits` / `_nextCommitTicket`) on `_commitQueue` preserving strict frame ordering and zero grey-block artifacts.
- **Tuned Performance Profiles**: `retina` defaults updated to `60 FPS` cap, `Q=80` (`min_q=44`, adaptive), preserving `2048×1536` native resolution and `125%` default Wayland scaling (`100–200%` preserved); `retina-performance` uses `4:2:0` chroma subsampling for faster high-motion JPEG tile encoding.

## 0.4.1 — Retina Defaults & Display Navigation Refinement

- **Removed Obstructive Workspace Overlay**: Removed the top-left floating `Back to Workspace` button over the Display Mode framebuffer and placed **Back to Workspace** prominently at the top of the right-side tray for immediate teardown/navigation even if streaming freezes or disconnects.
- **Refined Right-Side Tray & Edge Handle**: Added a compact, semi-transparent Royal antique-gold right-edge handle (`16×62pt`) supporting tap and inward edge swipe without stealing nearby remote touchscreen taps; tapping outside or swiping right collapses the tray. Reordered tray controls cleanly: Back to Workspace, Streaming profile, Desktop scaling (`100%`, `125%`, `150%`, `175%`, `200%`), Stats Overlay, Display/Input/Host settings, and Disconnect & Stop Display.
- **Permanent Retina Defaults (`125%` Scaling)**: Migrated implicit legacy `balanced` / `2.0x` defaults to `retina` (`2048×1536`) + `125%` (`1.25x`), preserving manual profile/scale choices across restarts and rejecting unsupported Mutter scaling explicitly without silent substitution.
- **Mirror Aspect Integrity & System Dashboard Geometry**: Enforced square-pixel letterboxing (`videoscale add-borders=true`, `pixel-aspect-ratio=1/1`) and un-letterboxed mirror touch mapping; audited Royal Glass layer `contentsScale` sharpness and added physical/logical/scale/stream resolution telemetry to System Dashboard.
- **Extended Display Dock Work Area (`extensions/ipad-dock@local`)**: Added per-monitor Mutter strut reservation (`affectsStruts: true`, `affectsInputRegion: false`) dynamically sized to the rendered Ubuntu dock height on the `Meta-*` virtual monitor so maximized windows (WhatsApp, Chrome, VS Code, Terminal) stop cleanly above the visible dock at all scaling levels, while automatically yielding to genuine fullscreen windows and leaving the MacBook display untouched.
- **Retina Framebuffer Synchronization Fix (`StreamClient`, `IPSGLCanvas`, `TileEncoder`)**: Fixed out-of-order keyframe/tile decoding and initial grey-block texture artifacts by serializing tile-session decode order, preventing `drainBuffer` from dropping initial full-frame keyframes when tiles arrive in the same burst, gating OpenGL `uploadTileBGRX:`/`renderNow` behind `_hasValidBaseFrame`, verifying contiguous tile wire sequence numbers with automatic throttled `req_sync` recovery, and waking `_sender_loop` cleanly from `last_raw_frame` even on a stationary desktop.

## 0.4.0 — Native Retina Streaming Engine (`2048×1536`)

- **True Native `2048×1536` Retina Profiles**: Added `ipad retina` (`2048×1536`, `Q=82` adaptive, lossless Zlib text tiles + 4:4:4 JPEG) and `ipad retina-performance` (`2048×1536`, `60 FPS` cap, `Q=66` adaptive), plus Mutter Wayland UI scaling (`ipad scale 100|150|200` and `/api/v1/display/scale`) with logical-to-physical touch synchronization.
- **Adaptive Tile Engine (`host/link_tile.c`, `TileEncoder`)**: Compiled C `-O3` dirty-tile scanner (`128/256/512`) and Zlib-1 lossless encoder eliminates idle bandwidth (`0 KB/s`), removes JPEG chroma artifacts on terminal/code/documentation text, and dynamically switches to full-frame JPEG during >58% motion video.
- **OpenGL ES 2.0 `GL_BGRA_EXT` GPU Canvas (`IPSGLCanvas`)**: Replaced `CALayer` full-frame backing swaps with a resident `2048×1536` OpenGL ES 2.0 GPU texture updated via `glTexSubImage2D`, preserving v0.3.1 Display Performance Mode, independent cursor overlay, and 10-slot multitouch.
- **Display Settings & Diagnostics**: Added `Retina Quality`, `Retina Perf`, `Scale 100%|150%|200%`, actual streaming resolution, actual FPS, and active compression codec indicators to `IPSSettingsPanel` and the optional stats overlay; added runtime `IPSVideoToolboxProbe`.

## 0.3.1 — Performance Recovery & Optimization

- **Dedicated Display Performance Mode**: Entering Extended or Mirrored Display suspends Royal Glass launcher rendering, detaches inactive child modules/timers, releases the uncompressed `RoyalBg*.png` texture (`imageWithContentsOfFile:`), and hides sidebar/dock layers until exit while keeping `[IPSHubClient]` heartbeats active.
- **Royal Glass GPU Fill-Rate Optimization**: Removed offscreen `CALayer` drop shadows from scrolling/background `RoyalGlassView` cards and panels (retaining hairline antique-gold borders and pearl top highlights; keeping cached `shadowPath` only on dock and floating modals).
- **Latest-Frame-First iPad Decode (`StreamClient`, `TurboDecoder`)**: Bounded dual-core JPEG decode queues (`_pendingDecodes` cap + pre-decode `_latestEnqueuedSeq` stale-frame skip), increased `TurboDecoder` pool to 5 page-aligned buffers per core, enabled `ack=` telemetry over both USB and Wi-Fi, and marked Display canvas opaque.
- **Thermal-Aware Host Pipeline (`host/ipad-display.py`)**: Replaced incompatible `videorate` element with a zero-assertion GStreamer `Gst.PadProbeType.BUFFER` pre-encode frame gate that drops excess/unconsumed PipeWire frames before `jpegenc`, added dedicated low-latency `performance` profile (`1024x768`, Q56 adaptive, 60 FPS cap), dynamically scales capture rate to match iPad draw FPS, and tightened USB `SO_SNDBUF` (`96 KB`) to curb buffer bloat.
- **Optional Diagnostics Overlay & Telemetry**: Added off-by-default lightweight streaming stats overlay toggle inside Display Mode settings panel and CPU thermal/throttle reporting in `ipad status` and `ipad doctor`.

## 0.3.0 — Royal Glass Edition (`LINK by Shuraim`)

- **Royal Glass Design System (`RoyalTheme`, `RoyalIcon`, `RoyalGlassView`, `RoyalButton`)**: Complete UIKit transformation using the royal beige, warm ivory (`#FAF8F2`), champagne glass (`#EAE4D7`), espresso ink (`#1A1816`), and antique gold (`#B88B4A`) visual language with `Baskerville`, `HelveticaNeue`, and `Menlo` typography and Retina Core Graphics vector icons.
- **macOS-Style Workspace & Floating Dock**: Added adaptive left Sidebar (`IPSLauncherViewController`), Floating Champagne Glass Dock (`RoyalDock`, auto-hidden during Display Mode, Camera, and Trackpad), Overview workspace landing view (`IPSOverviewVC`), and centered Display Selection modal (`RoyalDisplayPopup`) with **Extended Display**, **Mirrored Display**, and **Cancel**.
- **Brand Assets & Launch Sequence**: Added bespoke interlocked antique-gold/champagne app icons (`assets/app-icon.png`, iOS `Icon*.png`), sculptural champagne glass background (`RoyalBgLandscape.png` / `RoyalBgPortrait.png`), and non-blocking Core Animation launch reveal (`Reduce Motion` compliant).
- **10-Module Redesign**: Redesigned Control Deck, System Dashboard, Developer Hub (split-detail layout on landscape), Terminal (dark espresso/walnut shell), Trackpad, Camera (full-bleed preview + floating glass controls), Network Lab, standalone Calculator, and standalone Pomodoro Timer (circular `CAShapeLayer` gold ring + wall-clock persistence + optional tactile sound feedback).
- **Hardened Verification**: Added Dashboard malformed/null telemetry tests (`test_09_dashboard_malformed_and_null_telemetry`) and verified clean iOS ARMv7 & host Debian `.deb` builds.

## 0.2.1

- **System Dashboard Crash Fix**: Fixed `-fno-objc-arc` dangling autoreleased label pointers in `IPSSystemDashboardVC.m`, fixed invalid `%-7@` format specifier, added `NSNull`/type-safe JSON guards across all telemetry sections, and displayed `N/A` for unavailable sensors.
- **Focused 10-Module Ecosystem**: Retained Display Mode, Control Deck, System Dashboard, Developer Hub, Terminal, Trackpad, Camera, Network Lab, standalone offline Calculator, and standalone offline Pomodoro Timer; removed Multimedia, File Manager, Study Hub, Notes, Flashcards, Task manager, PDF reader, Independent Computing/HTTP server, and Settings/OS report launcher tiles along with unused host routes.
- **Display Mode Picker & Lifecycle**: Replaced separate launcher display buttons with a single prominent **Display Mode** button presenting **Extended Display**, **Mirrored Display**, and **Cancel**; activates host display via Hub and releases virtual display on exit while keeping Hub connected.
- **Stability & Memory**: Added `@autoreleasepool` and serial-queue session shutdown in `IPSCameraVC.m`; kept `IPSHubClient` `ping`/`pong` keepalive and `IPSInputVC` media routing through `ControlDeck`.

## 0.2.0-ultimate

- Initial Ultimate Edition multi-module implementation, USB Hub bridge (`18768->8768`), Display Engine profiles/mirroring, global `ipad` CLI commands, and Debian packaging.

## 0.1.0-alpha

- Linux GNOME Wayland extended display and USB JPEG streaming.
