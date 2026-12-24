import AppKit
import SwiftUI

struct ConfigView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @State private var externalVolumePath = ""
    @State private var statusMessage: String?
    @State private var statusIsError = false

    var body: some View {
        Form {
            Section("保护白名单") {
                Text("在终端中打开交互式清单，选择不希望被 Mole 清理的缓存或维护项。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button {
                        openInTerminal(["clean", "--whitelist"], label: "清理白名单")
                    } label: {
                        Label("管理清理白名单…", systemImage: "checklist")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!bridge.isCLIAvailable)

                    Button {
                        openInTerminal(["optimize", "--whitelist"], label: "优化白名单")
                    } label: {
                        Label("管理优化白名单…", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!bridge.isCLIAvailable)
                    Spacer()
                }
            }

            Section("项目扫描路径") {
                Text("使用 `mo purge --paths` 的交互式菜单配置项目目录；没有自定义配置时使用 Mole 默认目录。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button {
                    openInTerminal(["purge", "--paths"], label: "项目扫描路径")
                } label: {
                    Label("管理项目扫描路径…", systemImage: "folder.badge.gearshape")
                }
                .buttonStyle(.bordered)
                .disabled(!bridge.isCLIAvailable)
            }

            Section("外置卷元数据") {
                Text("选择已挂载的外置卷，在终端中清理 `.DS_Store`、`._*` 和 `.TemporaryItems` 等系统元数据。不会清空外置卷的废纸篓。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Text(externalVolumePath.isEmpty ? "尚未选择外置卷" : externalVolumePath)
                        .font(.callout)
                        .foregroundStyle(externalVolumePath.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button("选择卷…", systemImage: "externaldrive") {
                        chooseExternalVolume()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 4)

                Button {
                    openInTerminal(["clean", "--external", externalVolumePath], label: "外置卷元数据清理")
                } label: {
                    Label("在终端中清理外置卷", systemImage: "externaldrive.badge.minus")
                }
                .buttonStyle(.bordered)
                .disabled(externalVolumePath.isEmpty || !bridge.isCLIAvailable)
            }

            Section("Shell 补全") {
                Text("为 Bash、Zsh 或 Fish 配置 `mo` 和 `mole` 命令补全。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button {
                    openInTerminal(["completion"], label: "Shell 补全")
                } label: {
                    Label("在终端中配置补全…", systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .disabled(!bridge.isCLIAvailable)
            }

            if let statusMessage {
                Section("状态") {
                    Label(
                        statusMessage,
                        systemImage: statusIsError ? "exclamationmark.triangle" : "terminal"
                    )
                    .font(.callout)
                    .foregroundStyle(statusIsError ? .red : .secondary)
                    .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("配置")
        .navigationSubtitle("管理交互式 Mole CLI 配置与附加维护入口")
    }

    private func openInTerminal(_ arguments: [String], label: String) {
        do {
            try bridge.openInTerminal(arguments: arguments)
            statusIsError = false
            statusMessage = "已在“终端”中打开 \(label) 命令。请按 Mole CLI 的提示完成操作。"
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func chooseExternalVolume() {
        let panel = NSOpenPanel()
        panel.title = "选择外置卷"
        panel.message = "请选择已挂载的外置卷；Mole 只会清理该卷根目录下的 OS 元数据文件。"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        if FileManager.default.fileExists(atPath: volumes.path) {
            panel.directoryURL = volumes
        }
        if panel.runModal() == .OK, let url = panel.url {
            externalVolumePath = url.path
        }
    }
}
