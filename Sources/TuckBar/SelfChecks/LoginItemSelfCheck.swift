import AppKit
import ServiceManagement

@MainActor
enum LoginItemSelfCheck {
    private final class FakeService: LoginItemService {
        var status: SMAppService.Status = .notRegistered
        var registeredStatus: SMAppService.Status = .enabled
        var registrations = 0
        var removals = 0
        var fails = false
        enum Failure: Error { case unavailable }
        func register() throws {
            registrations += 1
            if fails { throw Failure.unavailable }
            status = registeredStatus
        }
        func unregister() async throws {
            removals += 1
            if fails { throw Failure.unavailable }
            status = .notRegistered
        }
    }

    static func run() async -> Int {
        var passed = 0
        func check(_ value: Bool, _ title: String) {
            guard value else { fputs("FAIL: \(title)\n", stderr); exit(1) }
            print("PASS: \(title)"); passed += 1
        }
        let service = FakeService()
        let model = LoginItemModel(service: service)
        model.refresh()
        check(!model.isOn && service.registrations == 0, "读取登录项状态不擅自注册")
        await model.setEnabled(true)
        check(model.status == .enabled && service.registrations == 1, "显式开启登录项并回读系统状态")
        await model.setEnabled(true)
        check(service.registrations == 1, "已启用时不重复注册登录项")
        service.fails = true
        await model.setEnabled(false)
        check(model.isOn && model.error != nil && !model.isUpdating, "注销失败保留真实开启状态并允许再次操作")
        service.fails = false
        await model.setEnabled(false)
        check(!model.isOn && model.error == nil, "关闭后回读未注册状态")
        service.fails = true
        await model.setEnabled(true)
        check(!model.isOn && model.error != nil, "注册失败不显示虚假开启")
        service.fails = false
        service.registeredStatus = .requiresApproval
        await model.setEnabled(true)
        check(model.isOn && model.status == .requiresApproval, "注册待批准时显示待批准而非已生效")
        let count = service.registrations
        model.refresh()
        await model.setEnabled(true)
        check(service.registrations == count, "待系统批准时不循环重新注册")
        service.status = .enabled
        model.refresh()
        check(model.status == .enabled, "返回应用时同步系统批准结果")
        service.status = .notRegistered
        model.refresh()
        check(!model.isOn && service.registrations == count, "系统移除登录项后不自动加回")
        service.status = .notFound
        model.refresh()
        check(!model.isOn, "系统未找到登录项时不声称开启")
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                          targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                          transactionID: AETransactionID(kAnyTransactionID))
        check(!LaunchContext.isLoginItem(nil) && !LaunchContext.isLoginItem(event), "普通启动保留设置入口")
        event.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        check(LaunchContext.isLoginItem(event), "登录启动事件识别为后台驻留")
        event.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsServiceItem), forKeyword: keyAEPropData)
        check(!LaunchContext.isLoginItem(event), "其他系统启动来源不冒充登录项")
        check(!SettingsPage.general.needsPreview && SettingsPage.arrangement.needsPreview && SettingsPage.spacing.needsPreview,
              "通用页无需图像，两页菜单栏编辑预览继续保留")
        return passed
    }
}
