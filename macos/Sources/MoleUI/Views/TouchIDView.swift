import SwiftUI

struct TouchIDView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: TouchIDViewModel

    var body: some View {
        Form {
            Section("sudo 的 Touch ID") {
                statusRow
                Text("启用后，在终端中运行 sudo 时可使用 Touch ID 指纹，不必手动输入管理员密码。此设置不改变登录或解锁 Mac 的 Touch ID 配置。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("修改设置") {
                HStack(spacing: 10) {
                    Button {
                        model.openEnableInTerminal(bridge: bridge)
                    } label: {
                        Label("在终端中启用", systemImage: "touchid")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isEnabled == true || model.isLoading || !bridge.isCLIAvailable)

                    Button {
                        model.openDisableInTerminal(bridge: bridge)
                    } label: {
                        Label("在终端中禁用", systemImage: "touchid.slash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isEnabled != true || model.isLoading || !bridge.isCLIAvailable)

                    if model.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                }

                Text("启用或禁用会修改 macOS 的 sudo 配置，需要管理员授权，因此保留在“终端”中由你确认。")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if let message = model.terminalMessage {
                    Label(message, systemImage: "terminal")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                if let error = model.terminalError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Touch ID")
        .navigationSubtitle("查看并配置 sudo 的指纹认证")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.load(bridge: bridge) }
                }
                .disabled(model.isLoading)
            }
        }
        .task { await model.load(bridge: bridge) }
    }

    @ViewBuilder
    private var statusRow: some View {
        if model.isLoading && model.isEnabled == nil {
            ProgressView("正在读取 Touch ID 配置…")
        } else if let enabled = model.isEnabled {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: enabled ? "checkmark.shield.fill" : "touchid")
                    .font(.title2)
                    .foregroundStyle(enabled ? .green : .secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(enabled ? "已为 sudo 启用 Touch ID" : "尚未为 sudo 启用 Touch ID")
                        .font(.headline)
                    Text(enabled ? "sudo 现在可以使用 Touch ID 认证。" : "sudo 仍使用密码或其他已配置的认证方式。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        } else if let error = model.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .textSelection(.enabled)
        } else {
            Label("状态未知", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}
