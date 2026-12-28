import Foundation

struct SpacingPair: Codable, Equatable {
    var spacing: Int?
    var padding: Int?
    static let inherited = SpacingPair()

    var summary: String {
        if self == .inherited { return L10n.t("系统设置") }
        let gap = spacing.map(String.init) ?? L10n.t("沿用系统")
        if let spacing, padding == spacing / 2 { return L10n.t("间距 %@", gap) }
        return L10n.t("间距 %@，留白 %@", gap, padding.map(String.init) ?? L10n.t("沿用系统"))
    }
}

struct SpacingSnapshot: Equatable {
    let host: SpacingPair
    let global: SpacingPair
}

enum SpacingChoice: String, CaseIterable {
    case system, compact, balanced, spacious, custom
    static let customRange = 0...12
    var title: String {
        switch self {
        case .system: return L10n.t("系统设置")
        case .compact: return L10n.t("紧凑")
        case .balanced: return L10n.t("适中")
        case .spacious: return L10n.t("宽松")
        case .custom: return L10n.t("自定义")
        }
    }
    var presetGap: Int? {
        switch self {
        case .compact: return 2
        case .balanced: return 6
        case .spacious: return 10
        default: return nil
        }
    }
    func values(customGap: Int) throws -> SpacingPair {
        if self == .system { return .inherited }
        let gap = presetGap ?? customGap
        guard Self.customRange.contains(gap) else { throw SpacingFailure.invalidValue }
        return SpacingPair(spacing: gap, padding: gap / 2)
    }
}

enum SpacingFailure: LocalizedError {
    case invalidValue, unreadable, backupUnavailable, changedExternally, writeFailed, rollbackFailed
    var errorDescription: String? {
        switch self {
        case .invalidValue: return L10n.t("请选择 0 到 12 之间的间距。")
        case .unreadable: return L10n.t("无法读取当前间距设置。请重新读取后再试。")
        case .backupUnavailable: return L10n.t("无法保存或读取本轮调整前的恢复记录。")
        case .changedExternally: return L10n.t("间距已被其他工具修改。请重新读取，再确认要应用的设置。")
        case .writeFailed: return L10n.t("设置未能保存，已恢复本次操作前的值。")
        case .rollbackFailed: return L10n.t("设置保存失败，且未能完整恢复。本轮起点仍已保留，请重新读取后使用“恢复本轮调整前”。")
        }
    }
}

protocol SpacingStore {
    func read() throws -> SpacingSnapshot
    func writeHost(_ pair: SpacingPair) throws
}

/// Only two current-user, current-host global preferences are writable here.
/// Runtime application refresh is handled separately after an explicit Apply action.
final class SystemSpacingStore: SpacingStore {
    private let spacingKey = "NSStatusItemSpacing" as CFString
    private let paddingKey = "NSStatusItemSelectionPadding" as CFString

    func read() throws -> SpacingSnapshot {
        guard CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost),
              CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw SpacingFailure.unreadable
        }
        return try SpacingSnapshot(host: pair(host: kCFPreferencesCurrentHost), global: pair(host: kCFPreferencesAnyHost))
    }

    private func pair(host: CFString) throws -> SpacingPair {
        try SpacingPair(spacing: number(spacingKey, host: host), padding: number(paddingKey, host: host))
    }

    private func number(_ key: CFString, host: CFString) throws -> Int? {
        guard let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, host) else { return nil }
        guard CFGetTypeID(value) == CFNumberGetTypeID(), let number = value as? NSNumber,
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue > Double(Int.min), number.doubleValue < Double(Int.max) else { throw SpacingFailure.unreadable }
        return number.intValue
    }

    func writeHost(_ pair: SpacingPair) throws {
        CFPreferencesSetValue(spacingKey, pair.spacing.map { NSNumber(value: $0) },
                              kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSetValue(paddingKey, pair.padding.map { NSNumber(value: $0) },
                              kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        guard CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) else {
            throw SpacingFailure.writeFailed
        }
    }
}

enum SpacingTransaction {
    static func apply(_ target: SpacingPair, expected: SpacingSnapshot, store: SpacingStore) throws -> SpacingSnapshot {
        let before = try store.read()
        guard before == expected else { throw SpacingFailure.changedExternally }
        if before.host == target { return before }
        do {
            try store.writeHost(target)
            let saved = try store.read()
            guard saved.host == target else { throw SpacingFailure.writeFailed }
            return saved
        } catch {
            do {
                try store.writeHost(before.host)
                guard try store.read().host == before.host else { throw SpacingFailure.rollbackFailed }
            } catch { throw SpacingFailure.rollbackFailed }
            throw SpacingFailure.writeFailed
        }
    }
}
