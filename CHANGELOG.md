# Changelog

All notable changes to IconKeep are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.0.1] - 2026-12-30

### Added

- Initial zero-background `IconKeep` macOS app and standalone `iconkeep` CLI (`IconKeepCore`, `IconKeepUI`, `IconKeepCLI`, `IconKeepApp`) for Apple Silicon (`arm64`).
- Studio workspace with searchable single-column app list, drag-and-drop hero canvas, `⌘V` clipboard paste, 4-size floating preview, Mini macOS Dock real-scale comparison tray (with System/Light/Dark backdrop toggle), and press-and-hold Compare Original.
- Automatic corner-alpha squircle framing for full-bleed opaque images while preserving `.icns` files and transparent-margin PNG icons untouched.
- External custom icon adoption (`Icon\r` ResourceFork extraction), auto-repair on launch, standalone `iconkeep heal`, and portable backup folder export/import (`manifest.json` + `icons/`).
- Opt-in `deepCompatibility` mode (`--deep-compat on|off`) supporting unsigned bundle internal `.icns` and Neutralino `resources.neu` sync (with backup and restore) plus Ghostty and Kitty runtime icon configs.
- Standalone Settings (`⌘,`) and About windows (with manual GitHub Releases update check), bilingual English and Simplified Chinese UI, System/Light/Dark appearance, and agent-friendly CLI (`--json` stderr errors, `--non-interactive`, per-command `--help`).
