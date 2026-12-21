import SwiftUI

struct CommandCenterView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: ConsoleViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageTitle("清理与工具", "预览由 Mole CLI 执行；真正的写操作保留在终端中确认") {
                Pill(text: "只在终端中执行写入", color: .moleAmber, symbol: "lock.fill")
            }

            HStack(alignment: .top, spacing: 14) {
                commandList
                consolePanel
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 22)
    }

    private var commandList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择工具")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .tracking(1.1)
                .padding(.horizontal, 3)
            ForEach(model.commands) { command in
                Button {
                    model.select(command)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: command.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(model.selectedID == command.id ? Color.black.opacity(0.8) : command.tint)
                            .frame(width: 32, height: 32)
                            .background(
                                model.selectedID == command.id
                                    ? AnyShapeStyle(command.tint)
                                    : AnyShapeStyle(command.tint.opacity(0.12)),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(command.title)
                                .font(.system(size: 12, weight: .semibold))
                            Text(command.summary)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(model.selectedID == command.id
                                  ? Color.primary.opacity(0.085)
                                  : Color.primary.opacity(0.025))
                    )
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(model.selectedID == command.id
                                      ? command.tint.opacity(0.28)
                                      : Color.primary.opacity(0.06), lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 282)
    }

    private var consolePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.selected.title)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text(model.selected.note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 3)
                if model.isRunning {
                    Button("停止") { model.stop() }
                        .buttonStyle(SecondaryButtonStyle(tint: .moleRose))
                } else {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label("运行预览", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!bridge.isCLIAvailable)
                }
                Button {
                    model.openInTerminal(bridge: bridge)
                } label: {
                    Label("在终端中运行", systemImage: "terminal")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.isRunning || !bridge.isCLIAvailable)
                .help("实际执行 \(model.liveCommandLine)，保留 CLI 自己的确认与授权流程")
            }

            terminal
                .frame(maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)

            if let message = model.terminalMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.moleAccent)
                    .textSelection(.enabled)
            }
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.moleRose)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
            if let duration = model.duration, !model.isRunning {
                HStack(spacing: 5) {
                    Image(systemName: model.exitCode == 0 ? "checkmark.circle" : "info.circle")
                    Text(model.exitCode.map { "预览结束 · 退出码 \($0)" } ?? "预览已结束")
                    Text("·")
                    Text(String(format: "%.1f 秒", duration))
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .shadow(color: .black.opacity(0.07), radius: 18, y: 7)
    }

    private var terminal: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(Color.moleRose.opacity(0.85)).frame(width: 8, height: 8)
                Circle().fill(Color.moleAmber.opacity(0.85)).frame(width: 8, height: 8)
                Circle().fill(Color.moleAccent.opacity(0.85)).frame(width: 8, height: 8)
                Spacer()
                Text("$ \(model.previewCommandLine)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
                Spacer()
                if model.isRunning {
                    ProgressView().controlSize(.small).tint(Color.moleAccent)
                } else {
                    Text("PREVIEW")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.26))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.035))

            Divider().overlay(Color.white.opacity(0.08))

            ScrollViewReader { proxy in
                ScrollView {
                    if model.output.isEmpty {
                        terminalPlaceholder
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(model.output)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(red: 0.83, green: 0.88, blue: 0.86))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Color.clear.frame(height: 1).id("terminal-bottom")
                        }
                        .padding(15)
                    }
                }
                .scrollIndicators(.automatic)
                .onChange(of: model.output) { _, _ in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo("terminal-bottom", anchor: .bottom)
                    }
                }
            }
        }
        .background(Color(red: 0.045, green: 0.062, blue: 0.068), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
            .strokeBorder(Color.white.opacity(0.075), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var terminalPlaceholder: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("MoleUI 将在这里显示预览输出。")
                .foregroundStyle(.white.opacity(0.7))
            Text("点击“运行预览”执行：")
                .foregroundStyle(.white.opacity(0.34))
            Text("$ \(model.previewCommandLine)")
                .foregroundStyle(Color.moleAccent.opacity(0.9))
            Spacer(minLength: 16)
            Text("只读预览 · 不会删除文件\n实际执行请在“终端”中由你确认")
                .foregroundStyle(.white.opacity(0.28))
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
