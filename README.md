# KeyRemapper

A lightweight, native macOS menu-bar utility for remapping **any keyboard key, mouse button, or scroll wheel gesture**—and binding one-press **Quick Actions**—built with **Swift, SwiftUI, and Quartz Event Services (`CGEventTap`)**.

## Features

- **Universal Input Triggers**
  - Any keyboard key, shortcut combo, or standalone modifier (`Right ⌥`, `Right ⌘`, `F1`–`F20`, etc.)
  - Any mouse button (`Left`, `Right`, `Middle`, `Mouse 4`, `Mouse 5`, etc.) with optional modifiers
  - Scroll wheel directions (`Up`, `Down`, `Left`, `Right`)
- **Direct 1:1 Remapping**
  - Remap to any keyboard key or shortcut (with press/release tracking and key-repeat forwarding)
  - Remap to any mouse click + modifiers
- **One-Key Quick Actions**
  - **App** — Launch or focus any macOS application
  - **Link / File** — Open a URL, local file, or folder
  - **Text / Keys** — Type a Unicode text snippet (without overwriting your clipboard) or replay a multi-step key sequence
  - **Script** — Run any `/bin/zsh` command asynchronously with live output logging
- **Minimal macOS 27 Frosted-Glass UI**
  - Lives quietly in the top menu bar (`LSUIElement`, no Dock icon) with a floating behind-window blurred popover
  - Clean, sidebar-free configuration window (`[Trigger] → [Action]`) and JSON import/export
- **Opens at Login**
  - On by default, so your shortcuts are back after every restart. Switch it off from the gear menu (**Open at Login**). The login item repairs itself if you move the app.
- **Input Safety First**
  - **Isolated Event Thread**: Runs `CGEventTap` on a dedicated `.userInteractive` background `CFRunLoop` so UI work never stalls mouse or keyboard input
  - **Auto-Off When Idle**: Completely disables the hardware tap when paused or when no shortcuts are enabled
  - **Left-Click Exclusion**: Never intercepts `leftMouseDown`/`leftMouseUp` unless you explicitly enable a Left-Click rule
  - **Loop Prevention & Circuit Breaker**: Tags synthesized `CGEvent`s (`0x4B524D50`) to prevent recursive loops and trips a timeout circuit breaker if macOS ever flags repeated tap timeouts
  - **Emergency Pause**: Hardcoded **`⌃⌥⌘⎋`** (`Ctrl + Option + Cmd + Escape`) immediately pauses all remapping

## Requirements

- A Mac with Apple silicon or Intel
- macOS 14.0+ (optimized for macOS 26/27 frosted glass & menu bar styling)
- Swift 5.10+ / Xcode Command Line Tools (Xcode 26+ also compiles the adaptive app icon; without it the build uses a flat icon)

## Build & Install

```bash
# Run unit tests
swift test

# Build, ad-hoc sign, and install to /Applications/KeyRemapper.app
chmod +x scripts/build-app.sh
./scripts/build-app.sh

# Launch
open /Applications/KeyRemapper.app
```

On first launch, click **Allow** in the Accessibility banner and enable **KeyRemapper** in **System Settings → Privacy & Security → Accessibility**.

> **Note on ad-hoc rebuilds**: Because `scripts/build-app.sh` uses ad-hoc code signing (`codesign --sign -`), it automatically stops any running instance safely and resets the stale TCC Accessibility entry (`tccutil reset Accessibility com.rafaykhan.KeyRemapper`) so macOS prompts cleanly for the new binary.

## Project Structure

```text
Sources/
├── KeyRemapperCore/
│   ├── Models/          # InputTrigger, MappingAction, MappingRule, KeyCodeCatalog, RuleStore
│   └── Engine/          # EventTapEngine, EventSynthesizer, ActionExecutor, PermissionManager
└── KeyRemapperApp/
    ├── KeyRemapperApp.swift
    ├── AppEnvironment.swift
    ├── StatusBarPanelController.swift
    └── Views/           # MainWindowView, RuleEditorSheet, InputRecorderButton, LiquidGlassStyle
Tests/
└── KeyRemapperTests/    # Unit tests for triggers, persistence, URL/shell actions, and loop tags
Resources/
├── AppIcon.icon/        # Icon Composer icon (Default, Dark, Clear and Tinted styles), compiled by the build
└── AppIcon.icns         # Flat fallback for builds without Xcode
scripts/
└── build-app.sh         # Builds, signs, and installs /Applications/KeyRemapper.app
```
