import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LayoutView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(model.settingsPage.title).font(.title2.weight(.semibold))
                    Spacer()
                    if model.stage == .arrangement && model.enabled && model.settingsPage == .arrangement {
                        Button(L10n.t("刷新")) { Task { await model.refresh() } }.disabled(model.isMoving)
                    }
                }
                if model.settingsPage == .general {
                    GeneralSettingsView(model: model)
                    Spacer(minLength: 0)
                } else {
                    if model.stage != .arrangement { setupProgress }
                    switch model.stage {
                    case .permission: permissionStep; Spacer(minLength: 0)
                    case .conflict: conflictStep; Spacer(minLength: 0)
                    case .arrangement:
                        if model.enabled {
                            ScrollView(showsIndicators: false) {
                                if model.settingsPage == .arrangement { arrangement }
                                else { SpacingView(app: model, model: model.spacing) }
                            }
                        } else { pausedStep; Spacer(minLength: 0) }
                    }
                }
                if model.settingsPage != .spacing {
                    SpacingActivityFooter(app: model, spacing: model.spacing)
                    if model.isMoving && !model.spacing.refreshing {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("正在调整图标…")).font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Button(L10n.t("停止调整")) { model.cancelArrangement() }
                        }
                    }
                }
                if model.stage == .arrangement && model.enabled && model.settingsPage == .arrangement,
                   let message = model.message {
                    Text(message).font(.callout).foregroundStyle(model.messageIsError ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 860, minHeight: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.teal)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(nsImage: BrandAssets.logo).resizable().scaledToFit().frame(width: 32, height: 32)
                Text("TuckBar").font(.headline)
            }.padding(.horizontal, 8).padding(.top, 8)
            VStack(spacing: 5) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    Button { model.settingsPage = page } label: {
                        Label(page.title, systemImage: page.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 10)
                            .background(model.settingsPage == page ? Color.teal.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(model.settingsPage == page ? .isSelected : [])
                }
            }
            Spacer()
        }.padding(14).frame(width: 158)
            .frame(maxHeight: .infinity)
            .background(.primary.opacity(0.025))
    }

    private var setupProgress: some View {
        HStack(spacing: 14) {
            ForEach(SetupFlow.Stage.allCases, id: \.rawValue) { step in
                let completed = step.rawValue < model.stage.rawValue
                let current = step == model.stage
                HStack(spacing: 7) {
                    Image(systemName: completed ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle.fill")
                    Text(step.title).fontWeight(current ? .semibold : .regular)
                }
                .foregroundStyle(completed || current ? Color.teal : Color.secondary)
                .accessibilityLabel(L10n.t("%@，%@", step.title, completed ? L10n.t("已完成") : current ? L10n.t("当前步骤") : L10n.t("待完成")))
                if step != .arrangement {
                    Rectangle().fill(.secondary.opacity(0.2)).frame(height: 1)
                }
            }
        }.font(.subheadline).padding(.vertical, 12)
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.t("先允许收纳栏显示和整理图标")).font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 8) {
                Label(model.trusted ? L10n.t("辅助功能已开启") : L10n.t("辅助功能：用于拖动和调整图标"), systemImage: model.trusted ? "checkmark.circle.fill" : "hand.point.up.left")
                    .foregroundStyle(model.trusted ? Color.teal : Color.primary)
                Label(model.screenCaptureTrusted ? L10n.t("屏幕录制权限已开启") : L10n.t("屏幕录制：用于显示菜单栏实际图像"), systemImage: model.screenCaptureTrusted ? "checkmark.circle.fill" : "menubar.rectangle")
                    .foregroundStyle(model.screenCaptureTrusted ? Color.teal : Color.primary)
            }.font(.callout)
            Text(L10n.t("预览只读取菜单栏区域，不录制音频、不保存截图。授权后返回这里，收纳栏会自动继续。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !model.trusted {
                Button(L10n.t("开启辅助功能权限")) { model.requestPermission() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Text(L10n.t("在系统设置 → 隐私与安全性 → 辅助功能中，打开 %@。", BrandAssets.applicationName))
                    .font(.caption).foregroundStyle(.secondary)
            } else if !model.screenCaptureTrusted {
                Button(L10n.t("开启屏幕录制权限")) { model.requestScreenCapturePermission() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Text(L10n.t("在系统设置的屏幕录制权限页允许 %@。如系统要求重新打开应用，请按系统提示操作。", BrandAssets.applicationName))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text(L10n.t("两项权限就绪后再检查其他菜单栏管理器。"))
                .font(.caption).foregroundStyle(.secondary)
        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private var conflictStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(L10n.t("所需权限已开启"), systemImage: "checkmark.circle.fill")
                .font(.subheadline).foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t("先退出其他菜单栏管理器")).font(.title2.weight(.semibold))
                Text(L10n.t("同时管理菜单栏会互相影响图标位置。请从以下应用的菜单中选择退出："))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.conflictingApps, id: \.self) { name in
                Label(name, systemImage: "app.badge").font(.headline)
            }
            Label(L10n.t("退出后自动继续，进入图标整理。"), systemImage: "arrow.triangle.2.circlepath")
                .font(.callout).foregroundStyle(.secondary)
            Button(L10n.t("重新检查")) { model.updateEnvironment() }
        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private var pausedStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(L10n.t("收纳已暂停"), systemImage: "pause.circle").font(.title2.weight(.semibold))
            Text(L10n.t("权限和运行环境已就绪。恢复后，可以继续整理和收起菜单栏图标。"))
                .foregroundStyle(.secondary)
            Button(L10n.t("恢复收纳")) { model.enable() }.buttonStyle(.borderedProminent).controlSize(.large)
        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private var arrangement: some View {
        VStack(alignment: .leading, spacing: 18) {
            LiveMenuBarView(model: model)
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t("展开与收起")).font(.subheadline.weight(.semibold))
                Toggle(L10n.t("点击 TuckBar 图标切换"), isOn: $model.triggerPreferences.click)
                Toggle(L10n.t("在菜单栏上下滑动切换"), isOn: $model.triggerPreferences.scroll)
                Text(L10n.t("两种方式可独立开启，滑动方向跟随系统滚动设置。右键菜单始终可用。"))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L10n.t("展开后 10 秒自动收起"), isOn: $model.autoHide)
            }.toggleStyle(.checkbox).font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
    }
}

private struct SpacingActivityFooter: View {
    @ObservedObject var app: AppModel
    @ObservedObject var spacing: SpacingModel
    var body: some View {
        if spacing.refreshing {
            HStack {
                ProgressView().controlSize(.small)
                Text(spacing.progress ?? L10n.t("正在刷新间距…")).font(.callout)
                Spacer()
                Button(L10n.t("停止后续刷新")) { app.cancelArrangement() }
            }
        }
    }
}
