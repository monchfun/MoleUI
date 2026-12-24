import AppKit
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case disk
    case apps
    case history
    case tools
    case touchid
    case config

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "概览"
        case .disk: return "磁盘"
        case .apps: return "应用卸载"
        case .history: return "历史记录"
        case .tools: return "工具"
        case .touchid: return "Touch ID"
        case .config: return "配置"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .disk: return "internaldrive"
        case .apps: return "shippingbox"
        case .history: return "clock.arrow.circlepath"
        case .tools: return "wrench.and.screwdriver"
        case .touchid: return "touchid"
        case .config: return "gearshape"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @State private var section: AppSection? = .overview
    @StateObject private var diskModel = DiskViewModel()
    @StateObject private var uninstallModel = UninstallViewModel()
    @StateObject private var historyModel = HistoryViewModel()
    @StateObject private var consoleModel = ConsoleViewModel()
    @StateObject private var touchIDModel = TouchIDViewModel()

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach(AppSection.allCases) { item in
                    Label(item.title, systemImage: item.symbol)
                        .tag(item)
                }
            }
            .navigationTitle("MoleUI")
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Divider()
                    Label(connectionLabel, systemImage: connectionSymbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(bridge.cliVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text("非官方 Mole CLI 界面")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        } detail: {
            NavigationStack {
                detail
            }
        }
        .frame(minWidth: 980, minHeight: 660)
        .onAppear { bridge.startStatusStream() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            bridge.stopStatusStream()
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch section ?? .overview {
        case .overview:
            OverviewView(goTo: { destination in section = destination })
        case .disk:
            DiskView(model: diskModel)
        case .apps:
            UninstallView(model: uninstallModel)
        case .history:
            HistoryView(model: historyModel)
        case .tools:
            CommandCenterView(model: consoleModel)
        case .touchid:
            TouchIDView(model: touchIDModel)
        case .config:
            ConfigView()
        }
    }

    private var connectionSymbol: String {
        switch bridge.streamState {
        case .live: return "checkmark.circle"
        case .starting: return "arrow.triangle.2.circlepath"
        case .stopped: return "circle"
        case .failed: return "exclamationmark.triangle"
        }
    }

    private var connectionLabel: String {
        switch bridge.streamState {
        case .live: return "状态流已连接"
        case .starting: return "正在连接…"
        case .stopped: return "状态流已断开"
        case .failed: return "连接失败"
        }
    }
}
