import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var loginItem: LoginItemModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("启动").font(.headline)
            Toggle("登录时启动 TuckBar", isOn: Binding(
                get: { loginItem.isOn },
                set: { value in Task { await loginItem.setEnabled(value) } }
            )).toggleStyle(.switch).disabled(loginItem.isUpdating)
            Text("开机登录后自动驻留菜单栏，不弹出设置窗口。")
                .font(.callout).foregroundStyle(.secondary)
            if loginItem.isUpdating {
                ProgressView().controlSize(.small)
            } else {
                Text(loginItem.statusText).font(.callout).foregroundStyle(.secondary)
            }
            if let error = loginItem.error {
                Text(error).font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if loginItem.status == .requiresApproval {
                Button("打开系统登录项设置") { loginItem.openSystemSettings() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}
