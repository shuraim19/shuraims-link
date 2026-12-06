# Independent Computing & Developer Tools on iPad 4

This document separates **Linux host-powered workflows** from **on-device iPad 4 (`iPad3,4`, iOS 10.3.4 ARMv7s) standalone capabilities**.

## 1. Standalone Capabilities Built Into LINK by Shuraim

These modules run 100% locally on the iPad's Apple A6X CPU without an active host connection:

- **Programmer Calculator (`IPSCalculatorVC`)**: 64-bit DEC / HEX / OCT / BIN conversion and bitwise operations (`AND`, `OR`, `XOR`, `NOT`, bit shifts) in Royal Glass espresso/champagne UI.
- **Pomodoro Focus Timer (`IPSPomodoroVC`)**: Circular antique-gold `CAShapeLayer` focus ring with 25m / 5m / 15m presets, wall-clock persistence across backgrounding, and optional `AudioToolbox` chime.
- **On-Device Terminal & SSH Diagnostics (`IPSTerminalVC`)**: Probes local `/usr/bin/ssh`, `/usr/sbin/sshd`, and Python binaries, and provides quick setup guidance for local VT100 shells alongside the authenticated host shell.

## 2. Jailbroken iOS 10.3.4 On-Device Tools (32-bit ARMv7)

Verified environment capabilities on a rootful jailbroken `iPad3,4` (`iOS 10.3.4`):

- **SSH Server (`sshd`)**: Reachable over USB via `inetcat 22` (`ssh -o 'ProxyCommand=inetcat 22' root@localhost`).
- **Interactive On-Device Terminal**: Supports iOS 10-compatible **MTerminal** or **NewTerm 2** packages for a local VT100 shell.
- **Shell Scripting**: `/bin/sh` and `/bin/bash` (via Cydia `bash` + `coreutils`) execute locally on-device.
- **Heavy Compilation & Host Workloads**: Native `gcc`/`g++` compilation, Python workflows, Git management, Docker inspection, and HTTP API probing are offloaded to the Ubuntu host over the USB Hub bridge (`18768 -> 8768`) via LINK's **Developer Hub** and **Terminal** modules.
