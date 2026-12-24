import Combine
import Foundation

@MainActor
final class TouchIDViewModel: ObservableObject {
    @Published private(set) var isEnabled: Bool?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var terminalMessage: String?
    @Published private(set) var terminalError: String?

    func load(bridge: MoleBridge) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let payload = try await bridge.runJSON(
                TouchIDStatusPayload.self,
                arguments: ["touchid", "status", "--json"]
            )
            guard payload.command == "touchid", let enabled = payload.enabled else {
                errorMessage = "无法解析 Touch ID 状态。"
                return
            }
            isEnabled = enabled
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openEnableInTerminal(bridge: MoleBridge) {
        open(arguments: ["touchid", "enable"], label: "启用 Touch ID", bridge: bridge)
    }

    func openDisableInTerminal(bridge: MoleBridge) {
        open(arguments: ["touchid", "disable"], label: "禁用 Touch ID", bridge: bridge)
    }

    private func open(arguments: [String], label: String, bridge: MoleBridge) {
        terminalMessage = nil
        terminalError = nil
        do {
            try bridge.openInTerminal(arguments: arguments)
            terminalMessage = "已在“终端”中打开 \(label) 命令。请按终端提示完成确认和授权，然后返回 App 点按“刷新”。"
        } catch {
            terminalError = error.localizedDescription
        }
    }
}
