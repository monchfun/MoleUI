# MoleUI — Mole CLI 的原生 macOS 界面

MoleUI 是开源命令行工具 [Mole](https://github.com/tw93/Mole) 的非官方 SwiftUI
界面。它不是官方 Mole Mac 应用的替代品，也不包含官方 Mac 应用的代码或品牌标识。

界面代码全部位于 `macos/`，不会改动上游 CLI 文件。这样可以让同步上游
（`git merge upstream/main`，或稳定发布标签）时的改动尽可能少。

界面采用轻量仪表盘风格：鼠尾草灰绿画布、暖白大圆角卡片、桃色与奶油色强调、
窄图标侧栏和低对比度细线。概览、状态卡片与主要页面共享 `MoleTheme` 中的
颜色、圆角、胶囊标签和进度条组件。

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
  健康评分、CPU（含性能核/能效核与全部核心）、GPU、内存、磁盘 I/O 与
  废纸篓、各网络接口、电池、温度/风扇/供电、僵尸进程诊断和占用最高的进程。
- **磁盘空间** — 使用 `mo analyze --json <folder>` 显示容量条、文件夹逐级
  下钻和大文件列表。双击交互由点击列表行触发。
- **应用卸载** — 使用 `mo uninstall --list` 读取已安装应用，可按名称、
  Bundle ID 或路径搜索并按大小或名称排序。选中应用后会自动运行只读的
  `mo uninstall --json-plan -- <app_path>`，选择有 350ms 防抖，切换应用会取消
  旧预览；本次会话会复用已生成计划，刷新列表会清空缓存。列表支持多选
  （Command 点按逐项加减，Shift 点按连续选择），一次为所选应用生成整体计划。
  计划以原生列表显示应用、自动发现的残留、个人数据的选中/保留状态和仅审阅
  项目，并可逐项切换每个应用的个人数据。“卸载”会先显示确认框，再由
  `mo uninstall --apply-plan <fingerprint> --select-data <app:indices>` 重新扫描
  并校验整体计划指纹，通过后直接在 App 内移入废纸篓。
  需要管理员权限、Homebrew cask、应用正在运行或计划不支持的场景会说明原因，
  并继续使用“在终端中卸载”。在终端中仍可逐项调整个人数据并由 Mole CLI 完成
  确认和授权。
- **活动** — 通过 `mo history --json --limit N` 查看最近 50 / 100 / 200 个
  会话以及最近的废纸篓条目，可搜索命令名称、日期、状态和路径。
- **Touch ID** — 通过 `mo touchid status --json` 显示 sudo 的 Touch ID 状态；
  启用或禁用会修改系统 sudo 配置，因此仍通过“终端”由你完成管理员确认。
- **配置** — 提供 `clean --whitelist`、`optimize --whitelist`、`purge --paths`、
  `clean --external <volume>` 和 shell `completion` 的入口；这些交互式 CLI
  流程仍在“终端”中完成。
- **清理与工具** — 在原生日志控制台中运行只读预览（`clean --dry-run`、
  `optimize --json-plan`、`purge --dry-run`、`installer --json-plan`、
  `slim --json-plan`）。`optimize --json-plan` 的预览会解析为原生任务列表，
  显示将执行、无需处理、跳过、不可用、需留意和失败的结果，并可展开原始日志。
  优化计划可在确认后通过 `optimize --apply-plan <fingerprint>` 重新校验并在
  App 内执行；如果计划变化或预览有失败任务则拒绝。`installer --json-plan`
  会列出可清理的安装包，App 原生勾选后通过 `installer --apply-plan <fingerprint>
  --select <indices>` 重新校验并永久删除所选文件。`slim --json-plan` 会列出
  可瘦身的通用应用，App 勾选后通过 `slim --apply-plan <fingerprint> --select
  <indices>` 重新校验并执行；原 CLI 的副本签名/Gatekeeper 校验逻辑保持不变。
  `clean --dry-run` 与 `purge --dry-run` 也可在 App 内确认后，分别通过内置 CLI
  的 `clean` / `purge --yes` 重新扫描并执行；终端交互入口仍保留为兜底。
  其他写入操作仍会在 Terminal 中打开 `.command`，完整保留 Mole 自身的确认和
  sudo 流程。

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
- `mo uninstall --list`（JSON）
- `mo uninstall --json-plan -- <uninstall_name>`（结构化只读计划）
- `mo uninstall --apply-plan <fingerprint> -- <uninstall_name>`（校验计划后执行）
- `mo history --json --limit N`
- `mo touchid status --json`
- `mo optimize --json-plan`（只读结构化任务计划）
- `mo optimize --apply-plan <fingerprint>`（校验计划后执行）
- `mo installer --json-plan`（只读安装包候选列表）
- `mo installer --apply-plan <fingerprint> --select <indices>`（校验后清理所选）
- `mo slim --json-plan`（只读可瘦身应用列表）
- `mo slim --apply-plan <fingerprint> --select <indices>`（校验后瘦身所选）

如果上游更改了其中任一字段，请更新 `Sources/MoleUI/Models/` 中对应的
`Decodable` 模型。缺失的 JSON 字段为可选并显示为 `—`；未知字段会被
`Codable` 忽略。

## 设计边界

- 不启用 App Sandbox，和其他需要检查任意用户文件夹的工具一样。应用本身不申请
  完全磁盘访问权限（Full Disk Access）；如果内置 CLI 需要扫描受保护位置，请
  在“系统设置”中授予。
- `status --watch` 是一个长期运行的子进程。退出应用即可停止它。
- 卸载使用结构化的 CLI 计划/审批协议：App 只展示计划，用户确认后由 CLI
  重新校验计划指纹和原有安全边界，再执行移入废纸篓。需要额外权限、逐项调整
  个人数据或其他尚无结构化协议的写入操作仍保留在“终端”中执行。
- 这不是官方 Mole Mac 应用。请参阅根目录的 `TRADEMARK.md`；公开分发时请使用
  独立的产品名称和图标。
