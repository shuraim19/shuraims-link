# Design System — LINK by Shuraim (Royal Glass Edition v0.3.1)

Translated into native Objective-C UIKit / CoreGraphics / QuartzCore (`iPhoneOS6.1.sdk` compatible, `-fno-objc-arc`) for ARMv7 Retina iPad displays (`iPad3,4`, iOS 10.3.4).

## 1. Color Tokens (`ios/RoyalTheme.h`, `ios/RoyalTheme.m`)

| Token | Hex / Value | Usage |
|---|---|---|
| `bgIvory` | `#FAF8F2` | Primary light-mode warm ivory canvas |
| `bgRoyalBeige` | `#F5EFE5` | Secondary warm parchment surface |
| `bgChampagne` | `#EAE4D7` | Frosted sidebar & dock active selection pill |
| `bgGlassFill` | `#FAF6EE` @ `88%` | Translucent card base layer |
| `bgGlassElevated` | `#FFFDF9` @ `94%` | Elevated display modal & floating capsule dock |
| `bgEspresso` | `#1A1816` | Deep espresso launch emblem tile, HUD drawer, Calculator readout |
| `bgWalnut` | `#241B16` | Walnut terminal/command bar surface |
| `bgTerminal` | `#1E1713` | Authenticated host shell & code console canvas |
| `textPrimary` | `#1A1816` | High-contrast espresso ink copy |
| `textSecondary` | `#5E5448` | Warm taupe muted descriptions |
| `textTertiary` | `#8C7F6E` | Eyebrows, captions, hints |
| `accentGold` | `#B88B4A` | Antique gold primary action & brand accent |
| `accentGoldDeep` | `#8F6B34` | Deep bronze-gold hover/pressed & active glyphs |
| `accentChampagne` | `#D5BFA0` | Metallic champagne highlight / dark-mode accent |
| `borderGold` | `#B88B4A` @ `28%` | Hairline borders around glass cards |
| `borderPearl` | `#FFFFFF` @ `84%` | Crisp top edge specular highlight (`_pearlTopRim`) |
| `statusConnected` | `#2E7D4F` | Verified USB/Hub connection |
| `statusDanger` | `#9E342D` | Destructive confirmation / error tint |

## 2. Native Typography Mapping

- **Editorial Serif Headings**: `Baskerville-SemiBold` & `Baskerville` (fallback `Georgia-Bold` / `Georgia`) — launch signature `"LINK by Shuraim"`, module headings, display modal titles.
- **UI Body & Labels**: `HelveticaNeue-Medium` & `HelveticaNeue` — sidebar labels, action buttons, module cards.
- **Tabular Monospace**: `Menlo-Bold` & `Menlo-Regular` — System Dashboard readouts, Calculator 64-bit bases, Terminal, Dev Hub logs, Network Lab.

## 3. CoreGraphics Vector Iconography (`ios/RoyalIcon.h/.m`)

Zero emoji characters or unsupported SF Symbols. All icons are rendered at screen Retina scale via CoreGraphics (`CGContextRef`) and cached in `NSCache` for crisp monochrome antique-gold and espresso styling across 25 glyphs (`Overview`, `Display`, `Extend`, `Mirror`, `ControlDeck`, `Dashboard`, `DevHub`, `Terminal`, `NetworkLab`, `Trackpad`, `Camera`, `Calculator`, `Pomodoro`, `LinkMonogram`, `SoundOn/Off`, `Menu`, `Close`, `Refresh`, `Expand`, `ChevronRight`, `Plus`, `Power`, `PlayPause`, `Reset`).

## 4. Workspace & Interaction Patterns

- **macOS-Style Adaptive Split Shell (`IPSLauncherViewController`)**: Persistent 248 pt champagne glass sidebar on wide landscape (`>= 820 pt`); slide-over drawer + compact top bar in portrait.
- **Floating Capsule Dock (`RoyalDock`)**: Anchored near bottom of workspace (`Overview`, `Display Mode`, `Control Deck`, `Terminal`, `Trackpad`); auto-hides cleanly in Trackpad, Camera, and full-screen Display Mode.
- **Centered Frosted Display Picker (`RoyalDisplayPopup`)**: Single Display Mode trigger opens `Extended Display`, `Mirrored Display`, and `Cancel`; streaming starts only after selection.
- **Cinematic Core Animation Launch**: 0–1300 ms non-blocking orbit stroke + emblem + serif reveal, skippable via tap and bypassed when `UIAccessibilityIsReduceMotionEnabled()` returns `YES` (`dlsym` runtime lookup).
- **Audio Feedback**: Optional subtle `AudioServicesPlaySystemSound` clicks & Pomodoro completion chime controlled via sidebar/top-bar sound toggle (respects no-Taptic-Engine iPad 4 hardware).
