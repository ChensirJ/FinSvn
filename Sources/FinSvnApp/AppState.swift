import AppKit
import Combine
import FinSvnCore
import Foundation
import SwiftUI

public enum ActionPanelKind {
    case commit
    case diff
    case log
    case checkout
    case settings

    public var title: String {
        switch self {
        case .commit: return L10n.t("FinSvn — 提交更改 (Commit)", "FinSvn — Commit Changes")
        case .diff: return L10n.t("FinSvn — 查看差异 (Diff)", "FinSvn — Diff")
        case .log: return L10n.t("FinSvn — 提交日志 (Log)", "FinSvn — Commit Log")
        case .checkout: return L10n.t("FinSvn — 检出仓库 (Checkout)", "FinSvn — Checkout")
        case .settings: return L10n.t("FinSvn — 偏好设置", "FinSvn — Preferences")
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    public static let shared = AppState()

    @Published public var repositories: [WatchedRepository] = []
    @Published public var selectedRepoID: String?

    @Published public var statusItems: [SVNStatusItem] = []
    @Published public var checkedPaths: Set<String> = []
    @Published public var selectedFilePath: String?
    @Published public var activeDiff: String = ""

    @Published public var logEntries: [SVNLogEntry] = []
    @Published public var selectedLogRev: Int?
    @Published public var logDiff: String = ""

    @Published public var repoChangeCounts: [String: Int] = [:]

    @Published public var commitMessage: String = ""
    @Published public var isBusy: Bool = false
    @Published public var statusBanner: String?
    @Published public var errorMessage: String?

    @Published public var settings: SharedStore.AppSettings = SharedStore.loadSettings()
    @Published public var svnVersion: String = ""
    @Published public var finderExtensionEnabled: Bool = false

    private var refreshTimer: Timer?
    private var notificationObserver: NSObjectProtocol?
    private var panelWindows: [ActionPanelKind: NSWindow] = [:]

    public var client: SVNClient {
        SVNClient(svnBinaryPath: settings.svnBinaryPath)
    }

    public var selectedRepo: WatchedRepository? {
        repositories.first(where: { $0.id == selectedRepoID }) ?? repositories.first
    }

    public var changedStatusItems: [SVNStatusItem] {
        statusItems.filter { $0.status != .normal && $0.status != .ignored }
    }

    public init() {
        repositories = SharedStore.loadRepositories()
        selectedRepoID = repositories.first?.id

        notificationObserver = DistributedNotificationCenter.default().addObserver(
            forName: SharedStore.requestRefreshNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshAllBadges()
            }
        }

        Task {
            await checkSVNVersion()
            registerExtensionSilentlyIfNeeded()
            checkFinderExtensionStatus()
            await refreshAllBadges()
        }

        restartAutoRefreshTimer()
    }

    deinit {
        refreshTimer?.invalidate()
        if let obs = notificationObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
    }

    public func restartAutoRefreshTimer() {
        refreshTimer?.invalidate()
        let interval = max(2, settings.autoRefreshSeconds)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshAllBadges()
            }
        }
    }

    public func saveSettings() {
        SharedStore.saveSettings(settings)
        restartAutoRefreshTimer()
        Task {
            await checkSVNVersion()
            await refreshAllBadges()
        }
    }

    public func checkSVNVersion() async {
        do {
            svnVersion = try await client.version()
        } catch {
            svnVersion = L10n.t("未检测到", "Not Found")
        }
    }

    // MARK: - One-Click Finder Extension & Context Menu Authorization

    private var embeddedAppexPath: String? {
        Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("FinSvnFinderSync.appex")
            .path
    }

    private func runTool(_ path: String, args: [String]) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    public func registerExtensionSilentlyIfNeeded() {
        if let appex = embeddedAppexPath, FileManager.default.fileExists(atPath: appex) {
            _ = runTool("/usr/bin/pluginkit", args: ["-a", appex])
        }
    }

    public func checkFinderExtensionStatus() {
        let (_, out) = runTool("/usr/bin/pluginkit", args: ["-m", "-v", "-i", "com.finsvn.app.FinderSync"])
        // pluginkit outputs a leading "+" when enabled
        finderExtensionEnabled = out.split(separator: "\n").contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("+")
        }
    }

    /// One-click authorization for Finder Sync Extension + right-click context menu.
    public func authorizeFinderAndContextMenu(restartFinder: Bool = true) {
        // 1. Register embedded .appex
        if let appex = embeddedAppexPath, FileManager.default.fileExists(atPath: appex) {
            _ = runTool("/usr/bin/pluginkit", args: ["-a", appex])
        }

        // 2. Enable extension for Finder badges & right-click menu
        _ = runTool("/usr/bin/pluginkit", args: ["-e", "use", "-i", "com.finsvn.app.FinderSync"])
        checkFinderExtensionStatus()

        // 3. Push latest status snapshot
        Task { await refreshAllBadges() }

        // 4. Restart Finder so badges & context menu take effect immediately
        if finderExtensionEnabled {
            if restartFinder {
                _ = runTool("/usr/bin/killall", args: ["Finder"])
            }
            showBanner(L10n.t("已授权 Finder 图标与右键菜单！", "Finder badges & context menu authorized!"))
            notifyUser(
                title: L10n.t("FinSvn 授权成功", "FinSvn Authorized"),
                body: L10n.t("Finder 状态角标与鼠标右键菜单已启用", "Finder status badges and right-click menu are enabled")
            )
        } else {
            // Fallback: open macOS System Settings -> Extensions directly for user confirmation
            let urls = [
                "x-apple.systempreferences:com.apple.ExtensionsPreferences?Extensions",
                "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
            ]
            for str in urls {
                if let url = URL(string: str), NSWorkspace.shared.open(url) {
                    break
                }
            }
            showBanner(L10n.t("请在系统设置 → 访达扩展中勾选 FinSvn", "Enable FinSvn in System Settings → Finder Extensions"))
            notifyUser(
                title: L10n.t("请在系统设置中确认", "Confirm in System Settings"),
                body: L10n.t("勾选「FinSvn Finder 扩展」即可启用图标和右键菜单", "Check FinSvn Finder Extension to enable badges and context menu")
            )
        }
    }

    // MARK: - On-Demand Action Panels (No Main Window!)

    public func openPanel(_ kind: ActionPanelKind) {
        if let existing = panelWindows[kind], existing.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let contentView: AnyView
        let size: NSSize
        switch kind {
        case .commit:
            contentView = AnyView(CommitPanelView().environmentObject(self))
            size = NSSize(width: 720, height: 500)
        case .diff:
            contentView = AnyView(DiffPanelView().environmentObject(self))
            size = NSSize(width: 680, height: 480)
        case .log:
            contentView = AnyView(LogPanelView().environmentObject(self))
            size = NSSize(width: 760, height: 500)
        case .checkout:
            contentView = AnyView(CheckoutPanelView().environmentObject(self))
            size = NSSize(width: 500, height: 300)
        case .settings:
            contentView = AnyView(SettingsPanelView().environmentObject(self))
            size = NSSize(width: 480, height: 350)
        }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = kind.title
        window.contentView = NSHostingView(rootView: contentView)
        window.center()
        window.isReleasedWhenClosed = false
        panelWindows[kind] = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    public func closePanel(_ kind: ActionPanelKind) {
        panelWindows[kind]?.close()
    }

    // MARK: - Repository Management

    public func pickAndAddRepository() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.t("添加 SVN 工作副本", "Add Working Copy")
        panel.message = L10n.t("选择一个已检出的 SVN 本地目录，添加后 Finder 将自动显示状态图标", "Select a local SVN working copy folder to show status badges in Finder")
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await addRepository(at: url.path)
            }
        }
    }

    public func addRepository(at path: String) async {
        let stdPath = URL(fileURLWithPath: path).standardizedFileURL.path
        do {
            let info = try await client.info(at: stdPath)
            let root = info.workingCopyRoot.isEmpty ? stdPath : info.workingCopyRoot
            if !repositories.contains(where: { $0.path == root }) {
                let repo = WatchedRepository(path: root)
                repositories.append(repo)
                SharedStore.saveRepositories(repositories)
            }
            selectedRepoID = root
            await refreshAllBadges()
            let name = URL(fileURLWithPath: root).lastPathComponent
            showBanner(L10n.t("已添加：\(name)", "Added: \(name)"))
            notifyUser(title: "FinSvn", body: L10n.t("已监听工作副本「\(name)」，Finder 图标已同步", "Watching \"\(name)\" — Finder badges synced"))
        } catch {
            notifyUser(title: L10n.t("添加失败", "Failed to Add"), body: L10n.t("所选目录不是有效的 SVN 工作副本", "Selected folder is not a valid SVN working copy"))
            errorMessage = L10n.t("所选目录不是有效的 SVN 工作副本：\n\(error.localizedDescription)", "Not a valid SVN working copy:\n\(error.localizedDescription)")
        }
    }

    public func removeRepository(_ repo: WatchedRepository) {
        repositories.removeAll { $0.id == repo.id }
        SharedStore.saveRepositories(repositories)
        if selectedRepoID == repo.id {
            selectedRepoID = repositories.first?.id
        }
        Task {
            await refreshAllBadges()
        }
    }

    // MARK: - Refreshing Data & Finder Badges

    public func refreshAllBadges() async {
        var combinedBadges: [String: String] = [:]
        var counts: [String: Int] = [:]

        for repo in repositories {
            do {
                let map = try await client.computeBadgeMap(
                    at: repo.path,
                    showIgnored: settings.showIgnoredBadges
                )
                for (path, badge) in map {
                    if badge == "unversioned" && !settings.showUnversionedBadges {
                        continue
                    }
                    combinedBadges[path] = badge
                }
                let changes = try await client.status(at: repo.path, includeUnchanged: false)
                counts[repo.path] = changes.filter { $0.status != .normal && $0.status != .ignored }.count
            } catch {
                // Keep existing state if temporarily unavailable
            }
        }

        repoChangeCounts = counts
        let snapshot = RepositoryStatusSnapshot(
            updatedAt: Date(),
            badges: combinedBadges,
            watchedRoots: repositories.map(\.path)
        )
        SharedStore.saveSnapshot(snapshot)
    }

    public func loadSelectedRepoChanges() async {
        guard let repo = selectedRepo else {
            statusItems = []
            activeDiff = ""
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let items = try await client.status(at: repo.path, includeUnchanged: false)
            statusItems = items
            repoChangeCounts[repo.path] = items.filter { $0.status != .normal && $0.status != .ignored }.count

            let validPaths = Set(items.map(\.absolutePath))
            checkedPaths = checkedPaths.intersection(validPaths)
            if checkedPaths.isEmpty {
                checkedPaths = Set(items.filter { $0.status != .unversioned && $0.status != .ignored }.map(\.absolutePath))
            }

            if let sel = selectedFilePath, validPaths.contains(sel) {
                await loadDiff(for: sel)
            } else if let first = changedStatusItems.first {
                selectedFilePath = first.absolutePath
                await loadDiff(for: first.absolutePath)
            } else {
                selectedFilePath = nil
                activeDiff = ""
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadSelectedRepoLogs() async {
        guard let repo = selectedRepo else {
            logEntries = []
            logDiff = ""
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            logEntries = try await client.log(at: repo.path, limit: 60)
            if let first = logEntries.first {
                await loadLogDiff(for: first)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadDiff(for path: String) async {
        selectedFilePath = path
        if let item = statusItems.first(where: { $0.absolutePath == path }), item.status == .unversioned {
            if !item.isDirectory, let content = try? String(contentsOfFile: path, encoding: .utf8) {
                let preview = content.split(separator: "\n", omittingEmptySubsequences: false)
                    .prefix(200)
                    .map { "+\($0)" }
                    .joined(separator: "\n")
                activeDiff = "--- /dev/null\n+++ \(item.relativePath) (未版本控制)\n@@ -0,0 +1 @@\n\(preview)"
            } else {
                activeDiff = "(未版本控制的文件或目录，勾选提交时将自动添加到 SVN)"
            }
            return
        }

        do {
            let diff = try await client.diff(at: path)
            activeDiff = diff.isEmpty ? "(无文本差异或二进制文件)" : diff
        } catch {
            activeDiff = "无法获取差异：\(error.localizedDescription)"
        }
    }

    public func loadLogDiff(for entry: SVNLogEntry) async {
        guard let repo = selectedRepo else { return }
        selectedLogRev = entry.revision
        do {
            let diff = try await client.diff(at: repo.path, revision: entry.revision)
            logDiff = diff.isEmpty ? "(该提交无文本差异)" : diff
        } catch {
            logDiff = "无法加载 r\(entry.revision) 差异：\(error.localizedDescription)"
        }
    }

    // MARK: - SVN Actions

    public func update(paths: [String]) async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            var lastOut = ""
            for p in paths {
                lastOut = try await client.update(at: p)
            }
            await refreshAllBadges()
            let summary = lastOut.split(separator: "\n").last.map(String.init) ?? "更新完成"
            showBanner(summary)
            notifyUser(title: "SVN 更新完成", body: summary)
        } catch {
            notifyUser(title: "SVN 更新失败", body: error.localizedDescription)
            errorMessage = error.localizedDescription
        }
    }

    public func commitCheckedFiles() async -> Bool {
        let msg = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else {
            errorMessage = L10n.t("请输入提交说明（Commit Message）。", "Please enter a commit message.")
            return false
        }
        let targets = Array(checkedPaths)
        guard !targets.isEmpty else {
            errorMessage = L10n.t("请至少勾选一个要提交的文件。", "Please select at least one file to commit.")
            return false
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let unversioned = statusItems
                .filter { targets.contains($0.absolutePath) && $0.status == .unversioned }
                .map(\.absolutePath)
            if !unversioned.isEmpty {
                _ = try await client.add(paths: unversioned)
            }

            let output = try await client.commit(paths: targets, message: msg)
            commitMessage = ""
            checkedPaths.removeAll()
            await refreshAllBadges()
            await loadSelectedRepoChanges()
            let summary = output.split(separator: "\n").last.map(String.init) ?? L10n.t("提交成功", "Commit succeeded")
            showBanner(summary)
            notifyUser(title: L10n.t("SVN 提交成功", "SVN Commit Succeeded"), body: summary)
            return true
        } catch {
            notifyUser(title: L10n.t("SVN 提交失败", "SVN Commit Failed"), body: error.localizedDescription)
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func addFiles(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.add(paths: paths)
            await refreshAllBadges()
            notifyUser(title: "SVN 添加成功", body: "已添加 \(paths.count) 项到版本控制")
        } catch {
            notifyUser(title: "SVN 添加失败", body: error.localizedDescription)
        }
    }

    public func revertFiles(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.revert(paths: paths, recursive: true)
            await refreshAllBadges()
            await loadSelectedRepoChanges()
            notifyUser(title: "SVN 还原完成", body: "已还原 \(paths.count) 项更改")
        } catch {
            notifyUser(title: "SVN 还原失败", body: error.localizedDescription)
        }
    }

    public func cleanup(path: String) async {
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.cleanup(at: path)
            await refreshAllBadges()
            notifyUser(title: "SVN 清理完成", body: "Cleanup 已执行成功")
        } catch {
            notifyUser(title: "SVN 清理失败", body: error.localizedDescription)
        }
    }

    public func checkout(url: String, destination: String, username: String, password: String) async -> Bool {
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.checkout(
                url: url.trimmingCharacters(in: .whitespacesAndNewlines),
                destination: destination,
                username: username.isEmpty ? nil : username,
                password: password.isEmpty ? nil : password
            )
            await addRepository(at: destination)
            notifyUser(title: "SVN 检出成功", body: destination)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Finder Right-Click Deep-Link Handler

    public func handleDeepLink(_ url: URL) {
        guard url.scheme == SharedStore.urlScheme else { return }
        let action = url.host ?? "commit"
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let paths = components?.queryItems?.filter { $0.name == "path" }.compactMap(\.value) ?? []

        Task {
            if let firstPath = paths.first {
                if let matchedRepo = repositories.first(where: { firstPath == $0.path || firstPath.hasPrefix($0.path + "/") }) {
                    selectedRepoID = matchedRepo.id
                } else {
                    await addRepository(at: firstPath)
                }
            }

            switch action {
            case "update":
                let targets = paths.isEmpty ? (selectedRepo.map { [$0.path] } ?? []) : paths
                await update(paths: targets)
            case "add":
                await addFiles(paths)
            case "revert":
                await revertFiles(paths)
            case "cleanup":
                if let target = paths.first ?? selectedRepo?.path {
                    await cleanup(path: target)
                }
            case "commit", "open":
                await loadSelectedRepoChanges()
                if !paths.isEmpty {
                    let matched = statusItems.filter { item in
                        paths.contains(where: { item.absolutePath == $0 || item.absolutePath.hasPrefix($0 + "/") })
                    }.map(\.absolutePath)
                    if !matched.isEmpty {
                        checkedPaths = Set(matched)
                    }
                }
                openPanel(.commit)
            case "diff":
                await loadSelectedRepoChanges()
                if let first = paths.first {
                    await loadDiff(for: first)
                }
                openPanel(.diff)
            case "log":
                openPanel(.log)
                await loadSelectedRepoLogs()
            case "checkout":
                openPanel(.checkout)
            default:
                await refreshAllBadges()
            }
        }
    }

    // MARK: - Notifications & Banner

    public func showBanner(_ text: String) {
        statusBanner = text
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if statusBanner == text {
                statusBanner = nil
            }
        }
    }

    public func notifyUser(title: String, body: String) {
        let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ")
        let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\""
        DispatchQueue.global(qos: .utility).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            try? proc.run()
        }
    }
}
