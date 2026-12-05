# Architecture

GNOME Mutter RemoteDesktop / ScreenCast creates a virtual output. PipeWire supplies BGRx video. GStreamer converts and JPEG-encodes frames into a single-buffer appsink; the Python host writes length-prefixed JPEG frames via a localhost iproxy USB tunnel. The ARMv7 Objective-C receiver decodes frames using libjpeg-turbo and sends normalized touch events back to the host. The host validates event coordinates and slots, and injects them through Mutter D-Bus.

The `IPSCRN03` protocol and receiver originate from iPadScreen. The host uses USB port forwarding (local 18766, device 8766). No network mode is supported by the Linux host. The current GLib frame sender is synchronous; congestion may affect touch responsiveness. Optional layout management is limited to exactly two active non-mirrored displays, and its virtual-output identification is heuristic.
