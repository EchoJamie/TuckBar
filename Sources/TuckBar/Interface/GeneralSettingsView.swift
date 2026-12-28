import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var model: AppModel

    private var loginItem: LoginItemModel { model.loginItem }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            interfaceCard
            startupCard
            versionCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    private var interfaceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("界面")).font(.headline)
            HStack {
                Text(L10n.t("界面语言"))
                Spacer()
                Picker(L10n.t("界面语言"), selection: $model.language) {
                    ForEach(InterfaceLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 180)
            }
            Text(L10n.t("界面语言即时生效，选择会保留。"))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(L10n.t("外观"))
                Spacer()
                Picker(L10n.t("外观"), selection: $model.appearance) {
                    ForEach(AppearanceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
        }
        .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private var startupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("启动")).font(.headline)
            Toggle(L10n.t("登录时启动 TuckBar"), isOn: Binding(
                get: { loginItem.isOn },
                set: { value in Task { await loginItem.setEnabled(value) } }
            )).toggleStyle(.switch).disabled(loginItem.isUpdating)
            Text(L10n.t("开机登录后自动驻留菜单栏，不弹出设置窗口。"))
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
                Button(L10n.t("打开系统登录项设置")) { loginItem.openSystemSettings() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("版本"))
                Spacer()
                Text(BuildInfo.displayText)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityLabel("\(L10n.t("版本")) \(BuildInfo.displayText)")
            }
        }
        .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }
}
