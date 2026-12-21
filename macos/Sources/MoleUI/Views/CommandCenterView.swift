import AppKit
import SwiftUI

struct CommandCenterView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: ConsoleViewModel

    var body: some View {
        HSplitView {
            commandList
            consolePane
        }
        .navigationTitle("工具")
        .navigationSubtitle("预览 Mole CLI 的只读命令")
    }

    private var selection: Binding<String?> {
        Binding(
            get: { model.selectedID },
            set: { id in
                guard let id,
                      let command = model.commands.first(where: { $0.id == id }) else {
                    return
                }
                model.select(command)
            }
        )
    }

    private var commandList: some View {
        List(selection: selection) {
            Section("预览命令") {
                ForEach(model.commands) { command in
                    Label(command.title, systemImage: command.symbol)
                        .tag(command.id)
                        .help(command.summary)
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 190, idealWidth: 220, maxWidth: 300)
    }

    private var consolePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.selected.title)
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(model.selected.summary)
                    .foregroundStyle(.secondary)
                Text(model.selected.note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    model.runPreview(bridge: bridge)
                } label: {
                    Label("运行预览", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isRunning || !bridge.isCLIAvailable)

                Button("停止") { model.stop() }
                    .disabled(!model.isRunning)
                    .keyboardShortcut(.cancelAction)

                Button {
                    model.openInTerminal(bridge: bridge)
                } label: {
                    Label("在终端中运行", systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .disabled(model.isRunning || !bridge.isCLIAvailable)
                .help("在终端中运行 \(model.liveCommandLine)，由 Mole CLI 完成确认和授权")

                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            HStack(spacing: 6) {
                Text("预览命令")
                    .foregroundStyle(.secondary)
                Text("$ \(model.previewCommandLine)")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Spacer()
            }
            .font(.callout)

            GroupBox("预览输出") {
                outputView
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message = model.terminalMessage {
                Label(message, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            if let duration = model.duration, !model.isRunning {
                HStack(spacing: 5) {
                    Image(systemName: model.exitCode == 0 ? "checkmark.circle" : "info.circle")
                    Text(model.exitCode.map { "预览结束，退出码 \($0)" } ?? "预览已结束")
                    Text("·")
                    Text(String(format: "%.1f 秒", duration))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var outputView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if model.output.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("尚未运行预览")
                            .font(.headline)
                        Text("点按“运行预览”执行只读命令，输出会显示在这里。")
                            .foregroundStyle(.secondary)
                        Text("实际执行请在终端中由你确认。")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.output)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("console-bottom")
                    }
                    .padding(8)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: model.output) { _, _ in
                proxy.scrollTo("console-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
