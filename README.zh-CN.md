# IconKeep

[English](README.md)

零第三方依赖、无常驻后台的原生 macOS 应用图标持久化工具（包含 `IconKeep.app` 与独立 `iconkeep` 命令行工具），用于替换、实景预览、备份并在应用更新后修复自定义 `.app` 图标。

## 概览

IconKeep 在不留驻任何后台进程的前提下完成应用图标的持久替换与维护：

- **无常驻后台的按需设计**：关闭窗口即彻底退出 `IconKeep.app`，零常驻进程、零 LaunchAgent、零登录项、不在系统「后台 App 活动」中留痕。打开 IconKeep 时自动修复因更新失效的图标，也可随时运行独立的 `iconkeep heal`。
- **工作台画布与 Dock 实景对比**：单列可搜索应用列表、拖拽替换主画布、`⌘V` 剪贴板粘贴、四档尺寸悬浮预览、Mini macOS Dock 实景对比托盘（访达、App Store、当前应用、邮件、系统设置，支持跟随系统/浅色/深色背景切换）以及按住「对比原图标」。
- **智能自动圆角裁切**：按图片四角透明度自动识别，四角不透明的满铺图片（如 `.jpg` 或满底色 `.png`）自动按 macOS `824/1024` 标准比例裁切为圆角矩形；`.icns` 与已带透明留白的成品 PNG 原样保留，避免二次缩小。
- **纳管现有图标与便携备份**：直接从现有 `Icon\r` ResourceFork 提取 `.icns` 归档至 XDG 目录，并支持导出与导入可跨机迁移的备份目录（`manifest.json` + `icons/`）。
- **可选的特殊应用深度兼容**：单一可选开关（`deepCompatibility`，默认关闭），为完全未签名的应用包同步内部 `.icns` 与 Neutralino `resources.neu`（自动备份原文件，绝不破坏已签名应用的代码签名），并同步 Ghostty（`~/.config/ghostty`）与 Kitty（`~/.config/kitty/kitty.app.icns`）等运行时自绘图标应用的配置。
- **原生体验与 Agent 友好独立 CLI**：提供独立「设置」（`⌘,`）与「关于」窗口（支持手动检查 GitHub Releases 更新）、跟随系统/浅色/深色外观、中英双语界面、零 `UserDefaults`、严格遵循 XDG 目录（`~/.config/iconkeep`、`~/.local/share/iconkeep`、`~/.local/state/iconkeep`）、不创建符号链接。

## 快速开始

环境要求：macOS 14.0+，仅支持 Apple Silicon (`arm64`)。

### 通过 Homebrew Tap 安装

```sh
brew tap iuhgnauh/tap
brew trust iuhgnauh/tap
brew install --cask iconkeep
```

发布版本使用本地 ad-hoc 签名，未经过 Apple Developer ID 公证。若首次启动被 Gatekeeper 拦截，请执行：

```sh
xattr -dr com.apple.quarantine /Applications/IconKeep.app
```

或在「系统设置 > 隐私与安全性」中选择仍要打开。

### 从源码构建

需要 Swift 6.0+ 工具链。以下命令会安装 `/Applications/IconKeep.app` 并将 `iconkeep` 直接复制到 `~/.local/bin/iconkeep`（不创建符号链接）：

```sh
make install
export PATH="$HOME/.local/bin:$PATH"
iconkeep status
```

## 使用

打开 `/Applications/IconKeep.app`，或直接运行独立的 `iconkeep` CLI（无需启动桌面窗口）：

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

运行 `iconkeep --help` 或 `iconkeep help <command>` 查看完整用法。在脚本或 AI Agent 中调用时，可使用 `--json` 获取结构化输出与标准错误 JSON 报错、`--offline` 跳过 RPC，以及 `--non-interactive` 避免触发交互式管理员密码弹窗。

### 搭配 AI Agent 或外部生图工具

IconKeep 保持纯离线定位，不内置第三方图库或生图 API。使用你偏好的 AI Agent 或生图工具生成图标后，执行一条命令即可完成持久化托管（或复制图片后在画布中直接按 `⌘V` 粘贴）：

```sh
iconkeep set /Applications/SomeApp.app ~/Downloads/generated-icon.png --non-interactive --json
```

## 权限说明

| 能力 | 所需权限 | 触发时机 |
| :--- | :--- | :--- |
| 替换当前用户可写的应用图标 | 无（如系统弹出则按提示允许 App 管理） | 仅在修改应用图标时 |
| 替换 root 归属或 App Store 应用图标 | 对 `.app` 顶层目录的一次性管理员授权 | 仅在修改不可写应用时 |

## 架构

- **`IconKeepCore`**：纯 Foundation 与 AppKit 核心库，负责 XDG 路径、JSON 配置与状态账本、Finder `kHasCustomIcon` 与 ResourceFork 校验、四角透明度自动圆角裁切、独立 `IconApplier`、无签名应用包及 Ghostty/Kitty 运行时图标兼容、便携备份归档以及 `0600` 权限 UNIX 套接字 JSON-RPC 2.0（`iconkeep.sock`）。
- **`IconKeepCLI`（`iconkeep`）**：打包在 `IconKeep.app/Contents/MacOS/iconkeep` 的独立命令行工具，无需启动桌面窗口即可直接执行全部图标管理操作。
- **`IconKeepUI` 与 `IconKeepApp`**：原生 SwiftUI 与 AppKit 工作台界面，包含异步缩略图缓存、实景 Mini Dock 对比预览以及独立「设置」与「关于」窗口。

## 相关文档

- [更新日志](CHANGELOG.md)
- [参与贡献](CONTRIBUTING.md)
- [安全策略](SECURITY.md)
- [发布流程](RELEASING.md)
- 同套件工具：[ProcKeep](https://github.com/iuhgnauh/prockeep) 与 [KeyWash](https://github.com/iuhgnauh/keywash)

## 许可证

[MITNC-1.0](LICENSE)（MIT + NO CLAUDE；禁止 Anthropic, PBC 及其关联方、人员和自动化系统以任何形式使用本代码）。
