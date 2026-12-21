import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @State private var section: AppSection = .overview
    @StateObject private var diskModel = DiskViewModel()
    @StateObject private var historyModel = HistoryViewModel()
    @StateObject private var consoleModel = ConsoleViewModel()

    var body: some View {
        ZStack {
            AppBackground()
            HStack(spacing: 0) {
                SidebarView(section: $section)
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 1)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 1120, minHeight: 720)
        .onAppear { bridge.startStatusStream() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            bridge.stopStatusStream()
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .overview:
            OverviewView(goTo: { destination in section = destination })
        case .disk:
            DiskView(model: diskModel)
        case .history:
            HistoryView(model: historyModel)
        case .tools:
            CommandCenterView(model: consoleModel)
        }
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @Binding var section: AppSection
    @State private var hovered: AppSection?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [.moleAccent, .moleSky],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.10))
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text("MoleUI")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("make the CLI visible")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                }
            }
            .padding(.top, 31)

            Text("工作台")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.35))
                .textCase(.uppercase)
                .tracking(1.4)
                .padding(.top, 34)
                .padding(.bottom, 8)

            VStack(spacing: 5) {
                ForEach(AppSection.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 19)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: section == item ? .semibold : .medium))
                                Text(item.subtitle)
                                    .font(.system(size: 9.5))
                                    .opacity(section == item ? 0.66 : 0.38)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.white.opacity(section == item ? 0.98 : 0.68))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(section == item
                                      ? Color.white.opacity(0.13)
                                      : Color.white.opacity(hovered == item ? 0.055 : 0))
                        )
                        .overlay(alignment: .leading) {
                            if section == item {
                                Capsule()
                                    .fill(Color.moleAccent)
                                    .frame(width: 3, height: 22)
                                    .offset(x: -1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in hovered = inside ? item : (hovered == item ? nil : hovered) }
                }
            }

            Spacer(minLength: 16)

            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(connectionColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: connectionColor.opacity(0.8), radius: 5)
                    Text(connectionLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                Text(bridge.cliVersion)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.48))
                HStack(spacing: 5) {
                    Image(systemName: "link")
                    Text("非官方界面 · 使用 Mole CLI")
                }
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.32))
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(width: 228)
        .background(Color(red: 0.055, green: 0.075, blue: 0.078).ignoresSafeArea())
    }

    private var connectionColor: Color {
        if bridge.streamState.isLive { return .moleAccent }
        if case .failed = bridge.streamState { return .moleRose }
        return .moleAmber
    }

    private var connectionLabel: String {
        switch bridge.streamState {
        case .live: return "状态流已连接"
        case .starting: return "正在连接 CLI…"
        case .stopped: return "状态流已断开"
        case .failed: return "状态流连接失败"
        }
    }
}
