import AppKit
import Combine
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
}

@MainActor
private struct SystemLoginItemService: LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() async throws { try await SMAppService.mainApp.unregister() }
}

@MainActor
final class LoginItemModel: ObservableObject {
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var isUpdating = false
    @Published private(set) var error: String?
    private let service: any LoginItemService

    init(service: (any LoginItemService)? = nil) {
        let source = service ?? SystemLoginItemService()
        self.service = source
        status = source.status
    }

    var isOn: Bool { status == .enabled || status == .requiresApproval }
    var statusText: String {
        switch status {
        case .enabled: return L10n.t("已开启，下次登录时自动启动。")
        case .notRegistered: return L10n.t("未开启。")
        case .requiresApproval: return L10n.t("等待系统批准，请在系统设置的登录项中允许 TuckBar。")
        case .notFound: return L10n.t("尚无可用的登录项，开启后将向系统注册。")
        @unknown default: return L10n.t("暂时无法确认登录项状态。")
        }
    }

    func refresh() {
        let current = service.status
        if status != current { error = nil }
        status = current
    }

    func setEnabled(_ enabled: Bool) async {
        guard !isUpdating else { return }
        isUpdating = true
        error = nil
        defer { status = service.status; isUpdating = false }
        do {
            if enabled {
                if service.status != .enabled && service.status != .requiresApproval { try service.register() }
            } else if service.status != .notRegistered {
                try await service.unregister()
            }
        } catch {
            self.error = enabled ? L10n.t("无法开启登录时启动：%@", error.localizedDescription)
                : L10n.t("无法关闭登录时启动：%@", error.localizedDescription)
        }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

enum LaunchContext {
    static func isLoginItem(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == kAEOpenApplication &&
        event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
