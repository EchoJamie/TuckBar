import SwiftUI

struct LiveMenuBarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("拖动图标，整理菜单栏")).font(.headline)
            ForEach(MenuSection.allCases, id: \.self) { section in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(section.title).font(.subheadline.weight(.semibold))
                        Text("\(model.editorItems(in: section).count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Text(description(section)).font(.caption).foregroundStyle(.secondary)
                    }
                    EditorIconStrip(section: section, model: model)
                        .frame(height: model.editorRowHeight).padding(.horizontal, 5).padding(.vertical, 3)
                        .background(model.editorDrag?.destination == section ? Color.teal.opacity(0.09) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
                }
            }
            Text(L10n.t("拖动时空位跟随位置，松手后应用。拖到区域外或按 Esc 取消。TuckBar 可在显示区排序，收纳组在它左侧展开。"))
                .font(.caption).foregroundStyle(.secondary)
            if model.layoutPending {
                HStack {
                    Text(model.isMoving ? L10n.t("正在调整收纳区域，分组归属已保留。") : L10n.t("分组记录已保留；可主动整理或重试。"))
                        .font(.caption).foregroundStyle(.orange)
                    Spacer()
                    Button(L10n.t("恢复收纳区域")) { model.retryArrangement() }.disabled(model.isMoving)
                }
            }
            if let note = model.previewError ?? model.preview?.cacheDescription {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
    private func description(_ section: MenuSection) -> String {
        switch section {
        case .visible: return L10n.t("始终显示 · TuckBar 也可排序")
        case .hidden: return model.triggerPreferences.click ? L10n.t("点击 TuckBar 展开") : model.triggerPreferences.scroll ? L10n.t("在菜单栏滑动展开") : L10n.t("通过右键菜单展开")
        case .disabled: return L10n.t("普通展开仍隐藏 · 整理时可移回")
        }
    }
}
