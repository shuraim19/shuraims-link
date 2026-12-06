# Future Operating System Compatibility Report (Module 12)

**Target Hardware Detected (`ideviceinfo`)**:
- **Device**: Apple iPad 4th Generation Wi-Fi (`ProductType: iPad3,4`, `HardwareModel: P101AP`, `ModelNumber: MD510`)
- **SoC**: Apple A6X (`S5L8955X`), Dual-core 32-bit Swift ARMv7s CPU @ 1.4 GHz
- **GPU**: PowerVR SGX554MP4 (quad-core)
- **Memory & Storage**: 1 GB LPDDR2 RAM, 16 GB NAND (~13.19 GB data capacity)
- **Installed OS**: iOS 10.3.4 (`BuildVersion: 14G61`), rootful jailbreak, OpenSSH over USB (`inetcat 22`)
- **Bootrom Exploit Status**: Vulnerable to `checkm8` (permanent unpatchable SecureROM USB DFU exploit)

> **Safety Policy**: Do **not** flash, repartition, restore, or erase iOS 10.3.4 on this device. All findings below are non-destructive compatibility evaluations.

---

## Compatibility Matrix

| Target OS / Project | Status on `iPad3,4` (A6X) | Technical Assessment |
|---|---|---|
| **Project Cascadia** (`rzxvx/Project-Cascadia`) | **Experimental / Incomplete** | Project Cascadia brought mainline Linux to A5 (iPad 2 / iPad mini 1) and explores A5–A13 devices. The A6X (`S5L8955X`) uses a distinct display controller, PMGR clock tree, and memory map that lack complete mainline Linux bring-up compared to A5 and A7–A11. |
| **Native Bare-Metal Linux** (Mainline / postmarketOS) | **Unsupported for daily use** | While `checkm8` allows tethered DFU payload loading, `S5L8955X` lacks upstream drivers for PowerVR SGX554MP4 3D acceleration, Wi-Fi/BT firmware loading, touch digitizer, backlight/PMU sleep, and audio. |
| **Alpine Linux (`armhf` ARM32)** | **Userspace / Chroot feasible; no bare-metal kernel** | Alpine `armhf` rootfs packages cannot run on a bare-metal Linux kernel on A6X without device drivers, **but** Alpine userspace tools can run via userland emulation (`iSH`) or restricted chroot/proot experiments under iOS. |
| **Debian ARM32 (`armhf`)** | **Userspace / Tooling only** | Same kernel constraint: iOS 10 runs the 32-bit XNU/Darwin Mach kernel, not Linux. Linux ELF `armhf` binaries cannot execute natively under XNU without a translation layer. |
| **Ubuntu ARM32 Userspace** | **Unsupported natively under XNU** | Requires either a Linux kernel (incomplete on A6X) or user-space emulation with substantial CPU/RAM overhead on 1 GB LPDDR2. |
| **Slate OS / Android (Project Sandcastle)** | **Incompatible** | Project Sandcastle (`corellium/projectsandcastle` / `linux-sandcastle`) targets 64-bit `checkm8` devices (primarily A10 Fusion / iPhone 7, iPad 6th/7th gen) via `pongoOS`. No Android kernel, Binder/HAL, or GPU driver exists for 32-bit Apple A6X (`iPad3,4`). |

---

## Recommendation

Keep **iOS 10.3.4 with rootful jailbreak** intact and run **Shuraim's LINK Ultimate Edition** natively on ARMv7s:
- Full hardware acceleration via CoreAnimation + `libjpeg-turbo` NEON SIMD (`~15–25 ms` decode).
- Full hardware access to the 2048×1536 Retina IPS display, 10-point multitouch, 5 MP / 1.2 MP cameras (`AVFoundation`), 3-axis accelerometer (`CoreMotion`), Wi-Fi, and USB `usbmuxd`.
- Zero risk of bricking iOS 10.3.4 (which is the final signed IPSW for `iPad3,4`).
