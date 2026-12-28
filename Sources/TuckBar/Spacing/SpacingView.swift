import SwiftUI

struct SpacingView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var model: SpacingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L10n.t("当前菜单栏")).font(.headline)
                    Spacer()
                    if model.hasDraft { Text(L10n.t("新间距待应用")).font(.caption).foregroundStyle(.secondary) }
                }
                if let preview = app.preview, let image = preview.image {
                    MenuBarImageStrip(image: image)
                    .frame(height: image.size.height)
                    .padding(3).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
                    Text(model.refreshing ? L10n.t("正在重新打开应用，画面暂时保留；完成后重新读取。") : L10n.t("保持实际图标、原始大小和当前间距，应用后刷新真实结果。"))
                        .font(.caption).foregroundStyle(.secondary)
                    if let note = app.previewError ?? preview.cacheDescription {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(app.previewError ?? (app.isMoving ? L10n.t("正在重新加载菜单栏，完成后更新预览。") : L10n.t("正在读取当前菜单栏…")))
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                }
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(L10n.t("间距设置")).font(.headline)
                    Spacer()
                    Text(L10n.t("已保存：%@", model.currentTitle)).font(.caption).foregroundStyle(.secondary)
                }
                Picker(L10n.t("间距"), selection: Binding(get: { model.choice }, set: { model.selectChoice($0) })) {
                    ForEach(SpacingChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().disabled(app.isMoving)
                if model.choice != .system {
                    if model.customValueOutsideRange {
                        HStack {
                            Text(L10n.t("已保存的旧间距为 %@，新范围为 0～12。", String(Int(model.customGap))))
                                .font(.caption).foregroundStyle(.secondary)
                            Button(L10n.t("从 12 开始调整")) { model.selectCustomGap(12) }.disabled(app.isMoving)
                        }
                    } else {
                        HStack {
                            Text("0").foregroundStyle(.secondary)
                            Slider(value: Binding(get: { model.customGap }, set: { model.selectCustomGap($0) }),
                                   in: Double(SpacingChoice.customRange.lowerBound)...Double(SpacingChoice.customRange.upperBound), step: 1)
                                .accessibilityLabel(L10n.t("自定义间距"))
                            Text("12").foregroundStyle(.secondary)
                            Text("\(Int(model.customGap))").monospacedDigit().frame(width: 26)
                        }.disabled(app.isMoving)
                    }
                } else {
                    Text(L10n.t("由 macOS 决定间距，没有固定数值。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(L10n.t("点击“应用并刷新”后保存间距，并自动重新打开菜单栏应用，包括 Control Center 和 TuckBar。应用的保存提示会保留；当前数值也可再次应用。"))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(L10n.t("应用并刷新")) { app.applySpacing() }
                        .buttonStyle(.borderedProminent).disabled(!model.canApply || !app.canRefreshSpacing)
                    Button(model.recoveryTitle) { app.applySpacing(restoring: true) }
                        .disabled(!model.canRestore || !app.canRefreshSpacing)
                    Spacer()
                    Button(L10n.t("重新读取")) { model.reload(); Task { await app.refresh() } }.disabled(app.isMoving)
                }
                Text(model.recoveryDescription).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !app.spacingUnresolved.isEmpty {
                    Text(L10n.t("无法确认所属应用：%@，可自行重新打开。", app.spacingUnresolved.joined(separator: L10n.t("、"))))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let progress = model.progress {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(progress).font(.callout)
                        Spacer()
                        Button(L10n.t("停止后续刷新")) { app.cancelArrangement() }
                    }
                } else if let message = model.message {
                    Text(message).font(.callout).foregroundStyle(model.isError ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let receipt = model.receipt, !receipt.pending.isEmpty {
                    ForEach(receipt.pending) { target in
                        Text("\(target.name)：\(receipt.problems[target.id] ?? L10n.t("待刷新"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button(L10n.t("仅重试待刷新应用")) { app.reopenSpacingApplications(retry: true) }
                        .disabled(!model.canRetry || !app.canRefreshSpacing || model.hasDraft)
                }
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 12))
        }.onAppear { model.loadIfNeeded() }
    }
}
