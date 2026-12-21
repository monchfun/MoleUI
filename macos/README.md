# MoleUI — Mole CLI 的原生 macOS 界面

MoleUI 是开源命令行工具 [Mole](https://github.com/tw93/Mole) 的非官方 SwiftUI
界面。它不是官方 Mole Mac 应用的替代品，也不包含官方 Mac 应用的代码或品牌标识。

界面代码全部位于 `macos/`，不会改动上游 CLI 文件。这样可以让同步上游
（`git merge upstream/main`，或稳定发布标签）时的改动尽可能少。

## 环境要求

- macOS 14 或更高版本
- Xcode 命令行工具（Swift 5.10 / SwiftUI）
- Go 1.26+（仅在构建内置 CLI 辅助程序时需要）

## 构建并打开

```sh
./macos/scripts/build-app.sh
open macos/build/MoleUI.app
```

脚本会构建 Mole 现有的 Go 辅助程序（`status-go`、`analyze-go`），构建
SwiftUI 目标，将 CLI 文件嵌入 `Contents/Resources/MoleCLI`，并以便于本地使用
的 ad-hoc 方式为结果签名。

如需分发，请提供你的 Developer ID 身份：

```sh
MOLEUI_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./macos/scripts/build-app.sh
```

这种情况下，构建会启用强化运行时（hardened runtime）。要在你自己的 Mac 之外
分发，仍然需要公证（notarization）和 Developer ID 证书。

## 已实现功能

- **系统概览** — 实时读取 `mo status --watch --interval 2s` 的 JSON 流：
  健康评分、CPU、内存、磁盘、网络、电池和占用最高的进程。
- **磁盘空间** — 使用 `mo analyze --json <folder>` 显示容量条、文件夹逐级
  下钻和大文件列表。双击交互由点击列表行触发。
- **活动** — 通过 `mo history --json --limit 100` 查看会话记录以及最近的
  废纸篓条目。
- **清理与工具** — 在原生日志控制台中运行只读预览（`clean --dry-run`、
  `optimize --dry-run`、`purge --dry-run`、`installer --dry-run`、
  `slim --dry-run`）。实际写入操作会在 Terminal 中打开 `.command`，完整保留
  Mole 自身的确认和 sudo 流程。

应用不会调用 `mo update`，也不会尝试替换用户已安装的 Mole。内置的 CLI 是这个
fork 自己的副本。

## 同步上游

本 fork 将 `main` 保持为 `tw93/Mole` 的干净镜像，所有 MoleUI 工作都在
`moleui` 分支上进行。这样可以在同步上游更新时，不把它们和 UI 提交混在一起。
新增的 UI 文件请继续放在 `macos/` 中。

如果尚未配置 `upstream` 远程仓库：

```sh
git remote add upstream https://github.com/tw93/Mole.git
git fetch upstream --tags
```

同步 `main`，将 UI 提交变基到其上，然后重新构建：

```sh
git switch main
git merge --ff-only upstream/main
git push origin main
git switch moleui
git rebase main
git push --force-with-lease origin moleui
./macos/scripts/build-app.sh
```

如需固定到某个经过审核的上游发布版本，请将 `upstream/main` 替换为该发布标签。
推送前先解决 `moleui` 上的变基冲突。带租约保护的强制推送仅适用于 `moleui`，
切勿对 `main` 强制推送。

集成只读取以下现有的机器可读接口：

- `mo status --watch --interval 2s`（NDJSON）
- `mo analyze --json -- <folder>`
- `mo history --json --limit 100`

如果上游更改了其中任一字段，请更新 `Sources/MoleUI/Models/` 中对应的
`Decodable` 模型。缺失的 JSON 字段为可选并显示为 `—`；未知字段会被
`Codable` 忽略。

## 设计边界

- 不启用 App Sandbox，和其他需要检查任意用户文件夹的工具一样。应用本身不申请
  完全磁盘访问权限（Full Disk Access）；如果内置 CLI 需要扫描受保护位置，请
  在“系统设置”中授予。
- `status --watch` 是一个长期运行的子进程。退出应用即可停止它。
- 写入命令有意保留在 Terminal 中执行。未来的 GUI 写入流程应增加结构化的 CLI
  计划/审批协议，而不是解析 ANSI 文本。
- 这不是官方 Mole Mac 应用。请参阅根目录的 `TRADEMARK.md`；公开分发时请使用
  独立的产品名称和图标。
