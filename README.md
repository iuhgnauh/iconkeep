# IconKeep

[简体中文](README.zh-CN.md)

Zero-dependency, zero-background native macOS application and standalone CLI (`iconkeep`) for applying, previewing, backing up, and repairing custom `.app` icons across application updates.

## Overview

IconKeep replaces and preserves custom macOS application icons without leaving any background daemon running:

- **Zero-background on-demand design**: Closing the window quits `IconKeep.app` completely with zero resident processes, zero LaunchAgents, zero Login Items, and zero macOS Background Activity entries. Managed icons reset by app updates are automatically repaired on launch or anytime via standalone `iconkeep heal`.
- **Studio canvas & real-scale Dock comparison**: Searchable single-column app list, drag-and-drop hero canvas, `⌘V` clipboard paste, 4-size floating preview, Mini macOS Dock comparison tray (Finder, App Store, selected app, Mail, System Settings) with System/Light/Dark backdrop toggle, and press-and-hold Compare Original.
- **Automatic smart squircle framing**: Full-bleed opaque images (such as `.jpg` or full-canvas `.png`) are automatically cropped to macOS `824/1024` squircle proportions; `.icns` files and pre-shaped transparent-margin PNG icons are preserved untouched.
- **Icon adoption & portable backups**: Extracts `.icns` payloads from existing `Icon\r` ResourceForks into XDG storage and exports or imports portable backup folders (`manifest.json` + `icons/`).
- **Opt-in deep compatibility**: Single optional setting (`deepCompatibility`, off by default) for syncing internal `.icns` and Neutralino `resources.neu` on completely unsigned bundles (with automatic backup and restore, never modifying sealed code signatures), plus runtime icon configs for apps such as Ghostty (`~/.config/ghostty`) and Kitty (`~/.config/kitty/kitty.app.icns`).
- **Native UX & Agent-friendly CLI**: Standalone Settings (`⌘,`) and About windows (manual GitHub Releases update check), System/Light/Dark appearance, EN/ZH UI, zero `UserDefaults`, strict XDG paths (`~/.config/iconkeep`, `~/.local/share/iconkeep`, `~/.local/state/iconkeep`), and zero symbolic links.

## Quick start

Requirements: macOS 14.0+ on Apple Silicon (`arm64`).

### Install via Homebrew Tap

```sh
brew tap iuhgnauh/tap
brew trust iuhgnauh/tap
brew install --cask iconkeep
```

Releases are ad-hoc signed without an Apple Developer ID. If Gatekeeper blocks the first launch, run:

```sh
xattr -dr com.apple.quarantine /Applications/IconKeep.app
```

or allow it in **System Settings > Privacy & Security**.

### Build from source

Requires Swift 6.0+. Installs `/Applications/IconKeep.app` and copies `~/.local/bin/iconkeep` without symbolic links:

```sh
make install
export PATH="$HOME/.local/bin:$PATH"
iconkeep status
```

## Usage

Open `/Applications/IconKeep.app` or use the standalone `iconkeep` CLI directly without launching the GUI:

```sh
iconkeep status --json
iconkeep list --json
iconkeep set /Applications/SomeApp.app ~/Icons/custom.icns
iconkeep heal --refresh
iconkeep restore /Applications/SomeApp.app
iconkeep export ~/Desktop/IconKeep-Backup
iconkeep import ~/Desktop/IconKeep-Backup
iconkeep settings --auto-heal on --deep-compat on
iconkeep ui settings
iconkeep reset
```

Run `iconkeep --help` or `iconkeep help <command>` for full CLI usage. Pass `--json` for structured output and stderr JSON errors, `--offline` to bypass RPC, and `--non-interactive` in scripts or AI agents to fail immediately instead of prompting for administrator authorization.

### AI Agent & external image workflow

IconKeep intentionally stays offline without embedding third-party icon stores or image-generation APIs. Generate or download an icon using your preferred tool or AI agent, then apply and persist it in one command (or paste directly into the canvas with `⌘V`):

```sh
iconkeep set /Applications/SomeApp.app ~/Downloads/generated-icon.png --non-interactive --json
```

## Permissions

| Capability | Required permission | When requested |
| :--- | :--- | :--- |
| Replace writable app icons | None (macOS App Management if prompted by system) | Only when modifying an app bundle |
| Replace root-owned or App Store app icons | One-time administrator elevation on top-level `.app` directory | Only when customizing a non-writable app |

## Architecture

- **`IconKeepCore`**: Pure Foundation and AppKit core library handling XDG paths, JSON config and state ledger, Finder `kHasCustomIcon` and ResourceFork inspection, automatic corner-alpha squircle framing, standalone `IconApplier`, unsigned bundle and Ghostty/Kitty runtime icon compatibility, portable backup archives, and `0600` UNIX socket JSON-RPC 2.0 (`iconkeep.sock`).
- **`IconKeepCLI` (`iconkeep`)**: Standalone CLI bundled in `IconKeep.app/Contents/MacOS/iconkeep` that executes icon operations directly without launching the GUI.
- **`IconKeepUI` & `IconKeepApp`**: Native SwiftUI and AppKit Studio interface with async thumbnail caching, real-scale Mini Dock preview, and standalone Settings and About windows.

## Documentation

- [Changelog](CHANGELOG.md)
- [Contributing](CONTRIBUTING.md)
- [Security](SECURITY.md)
- [Releasing](RELEASING.md)
- Companion suite utilities: [ProcKeep](https://github.com/iuhgnauh/prockeep) and [KeyWash](https://github.com/iuhgnauh/keywash)

## License

[MITNC-1.0](LICENSE) (MIT + NO CLAUDE; Anthropic, PBC and its affiliates, personnel, and automated systems are excluded from all rights).
