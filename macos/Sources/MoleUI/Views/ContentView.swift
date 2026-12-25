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

    var subtitle: String {
        switch self {
        case .overview: return "实时系统状态 · 健康评分 · 资源趋势"
        case .disk: return "查看文件夹占用并找出大文件"
        case .apps: return "选择应用，生成可审阅的卸载计划"
        case .history: return "最近的清理会话与移入废纸篓记录"
        case .tools: return "运行 Mole CLI 的维护命令"
        case .touchid: return "查看并配置 sudo 的指纹认证"
        case .config: return "白名单、扫描路径与附加配置"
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
        case .config: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @State private var section: AppSection = .overview
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @StateObject private var diskModel = DiskViewModel()
    @StateObject private var uninstallModel = UninstallViewModel()
    @StateObject private var historyModel = HistoryViewModel()
    @StateObject private var consoleModel = ConsoleViewModel()
    @StateObject private var touchIDModel = TouchIDViewModel()

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MoleSidebar(section: $section)
                .navigationSplitViewColumnWidth(min: 170, ideal: 198, max: 250)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MoleTheme.canvas)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                MoleNativeSegmentedControl(
                    segments: AppSection.allCases.map {
                        MoleNativeSegmentedControl<AppSection>.Segment(value: $0, title: $0.title)
                    },
                    selection: $section
                )
                .opacity(columnVisibility == .detailOnly ? 1 : 0)
                .frame(width: columnVisibility == .detailOnly ? nil : 0)
                .allowsHitTesting(columnVisibility == .detailOnly)
                .accessibilityHidden(columnVisibility != .detailOnly)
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
}

private struct MoleSidebarRow: View {
    let item: AppSection
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label(item.title, systemImage: item.symbol)
                .font(.system(size: 13))
                .foregroundStyle(MoleTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? MoleTheme.sidebarSelection : (isHovering ? MoleTheme.selectionHover : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct MoleSidebar: View {
    @EnvironmentObject private var bridge: MoleBridge
    @Binding var section: AppSection

    var body: some View {
        List {
            ForEach(AppSection.allCases) { item in
                MoleSidebarRow(item: item, isSelected: section == item) {
                    section = item
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            HStack(spacing: 9) {
                Image(systemName: connectionSymbol)
                    .foregroundStyle(connectionColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connectionLabel).font(.callout)
                    Text(bridge.cliVersion).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(16)
        }
    }

    private var connectionColor: Color {
        switch bridge.streamState {
        case .live: return MoleTheme.positive
        case .starting: return MoleTheme.warning
        case .stopped: return MoleTheme.muted
        case .failed: return MoleTheme.danger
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
