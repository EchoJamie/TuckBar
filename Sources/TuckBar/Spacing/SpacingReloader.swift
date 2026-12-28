import AppKit

/// Production-only application lifecycle operations. Never invoked by self-checks.
struct SpacingRefreshTarget: Codable, Identifiable, Equatable {
    let bundleID: String
    let name: String
    let pid: pid_t
    let launchedAt: Date?
    let path: String
    var id: String { bundleID }
    var isSelf: Bool { bundleID == "local.tuckbar.preview" }
    var isControlCenter: Bool { bundleID == "com.apple.controlcenter" }
}

struct SpacingRefreshReceipt: Codable {
    let id: String
    let value: SpacingPair
    let targets: [SpacingRefreshTarget]
    var completed: Set<String> = []
    var problems: [String: String] = [:]
    var pending: [SpacingRefreshTarget] { targets.filter { !completed.contains($0.id) } }
}

struct SpacingReloadFailure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

@MainActor
enum SpacingReloader {
    static func targets(for items: [MenuItem]) -> [SpacingRefreshTarget] {
        var applications: [String: NSRunningApplication] = [:]
        for item in items {
            guard let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated,
                  let bundle = app.bundleIdentifier, !bundle.isEmpty,
                  bundle == item.bundleID, app.bundleURL != nil else { continue }
            applications[bundle] = app
        }
        if let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first {
            applications["com.apple.controlcenter"] = center
        }
        applications["local.tuckbar.preview"] = .current
        return applications.values.compactMap { app in
            guard let bundle = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            return SpacingRefreshTarget(bundleID: bundle, name: bundle == "local.tuckbar.preview" ? "TuckBar" : app.localizedName ?? bundle,
                                        pid: app.processIdentifier, launchedAt: app.launchDate, path: url.path)
        }.sorted {
            let left = $0.isSelf ? 2 : $0.isControlCenter ? 1 : 0
            let right = $1.isSelf ? 2 : $1.isControlCenter ? 1 : 0
            if left != right { return left < right }
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.bundleID < $1.bundleID : comparison == .orderedAscending
        }
    }

    static func unresolvedNames(for items: [MenuItem]) -> [String] {
        Array(Set(items.compactMap { item -> String? in
            guard let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated,
                  app.bundleIdentifier == item.bundleID, !item.bundleID.isEmpty, app.bundleURL != nil else {
                return item.appName.isEmpty ? item.title : item.appName
            }
            return nil
        })).filter { !$0.isEmpty }.sorted()
    }

    private static func instances(_ target: SpacingRefreshTarget) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).filter {
            !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == URL(fileURLWithPath: target.path).standardizedFileURL.path
        }
    }

    // Once quit has been requested, finish reopening that application even after cancellation.
    private static func settle() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { continuation.resume() }
        }
    }

    static func reopen(_ target: SpacingRefreshTarget) async throws {
        try Task.checkCancellation()
        guard !target.isSelf else { throw SpacingReloadFailure(reason: L10n.t("TuckBar 将在最后重新打开。")) }
        let matchingBundle = NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).filter { !$0.isTerminated }
        let running = instances(target)
        guard matchingBundle.count == running.count else { throw SpacingReloadFailure(reason: L10n.t("应用位置已变化，请重新读取应用列表。")) }
        guard running.count <= 1 else { throw SpacingReloadFailure(reason: L10n.t("存在多个应用实例，请手动重新打开。")) }
        if let app = running.first {
            // A replacement PID/launch date already picked up the saved configuration.
            if app.processIdentifier != target.pid || app.launchDate != target.launchedAt {
                let deadline = Date().addingTimeInterval(12)
                while !app.isFinishedLaunching && !app.isTerminated && Date() < deadline { await settle() }
                guard app.isFinishedLaunching && !app.isTerminated else {
                    throw SpacingReloadFailure(reason: L10n.t("新的应用实例尚未完成启动，请稍后重试。"))
                }
                return
            }
            let requested = app.terminate()
            if !requested && !app.isTerminated { throw SpacingReloadFailure(reason: L10n.t("应用未接受退出请求，已保留运行。")) }
            let deadline = Date().addingTimeInterval(8)
            while !app.isTerminated && Date() < deadline { await settle() }
            guard app.isTerminated else { throw SpacingReloadFailure(reason: L10n.t("应用尚未退出，请处理它的保存提示后重试。")) }
        }
        if target.isControlCenter {
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                if instances(target).contains(where: { $0.processIdentifier != target.pid && $0.isFinishedLaunching }) { return }
                await settle()
            }
            throw SpacingReloadFailure(reason: L10n.t("尚未确认 Control Center 重新加载，请稍后重试。"))
        }
        if instances(target).contains(where: { $0.isFinishedLaunching }) { return }
        guard let bundle = Bundle(path: target.path), bundle.bundleIdentifier == target.bundleID else {
            throw SpacingReloadFailure(reason: L10n.t("应用路径已变化，请手动重新打开。"))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        @MainActor final class LaunchResult { var error: Error? }
        let result = LaunchResult()
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: target.path), configuration: configuration) { _, error in
            Task { @MainActor in result.error = error }
        }
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline {
            if instances(target).contains(where: { $0.isFinishedLaunching }) { return }
            if let error = result.error { throw error }
            await settle()
        }
        throw SpacingReloadFailure(reason: L10n.t("应用尚未完成启动，请手动检查后重试。"))
    }
}

/// A short-lived child waits for this instance to exit, then reopens the signed bundle
/// through Launch Services. It never terminates a process or changes preferences.
enum SpacingSelfRelaunch {
    static func prepare(token: String) throws {
        guard let executable = Bundle.main.executableURL else { throw SpacingReloadFailure(reason: L10n.t("无法找到 TuckBar 可执行文件。")) }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--spacing-relaunch-helper", String(getpid()), token]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    static func runHelper() {
        guard CommandLine.arguments.count == 4, let pid = pid_t(CommandLine.arguments[2]),
              UUID(uuidString: CommandLine.arguments[3]) != nil else { exit(1) }
        let deadline = Date().addingTimeInterval(12)
        while kill(pid, 0) == 0 && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        guard kill(pid, 0) != 0 else { exit(1) }
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = ["-n", "-a", Bundle.main.bundleURL.path, "--args", "--spacing-resume", CommandLine.arguments[3]]
        do { try opener.run(); opener.waitUntilExit(); exit(opener.terminationStatus) }
        catch { exit(1) }
    }
}
