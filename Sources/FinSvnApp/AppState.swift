import AppKit
import Combine
import FinSvnCore
import Foundation
import SwiftUI

public enum MainTab: String, CaseIterable, Identifiable {
    case changes = "变更"
    case history = "日志"
    case info = "信息"

    public var id: String { rawValue }
    public var systemImage: String {
        switch self {
        case .changes: return "doc.badge.gearshape"
        case .history: return "clock.arrow.circlepath"
        case .info: return "info.circle"
        }
    }
}

public enum StatusFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case modified = "已修改"
    case unversioned = "未跟踪"
    case conflicted = "冲突"

    public var id: String { rawValue }
}

@MainActor
public final class AppState: ObservableObject {
    @Published public var repositories: [WatchedRepository] = []
    @Published public var selectedRepoID: String?
    @Published public var activeTab: MainTab = .changes
    @Published public var statusFilter: StatusFilter = .all

    @Published public var statusItems: [SVNStatusItem] = []
    @Published public var checkedPaths: Set<String> = []
    @Published public var selectedFilePath: String?
    @Published public var activeDiff: String = ""

    @Published public var logEntries: [SVNLogEntry] = []
    @Published public var selectedLogRev: Int?
    @Published public var logDiff: String = ""

    @Published public var repoInfo: SVNInfo?
    @Published public var repoChangeCounts: [String: Int] = [:]

    @Published public var commitMessage: String = ""
    @Published public var isBusy: Bool = false
    @Published public var toastMessage: String?
    @Published public var errorMessage: String?

    @Published public var showCheckoutSheet: Bool = false
    @Published public var settings: SharedStore.AppSettings = SharedStore.loadSettings()
    @Published public var svnVersion: String = ""
    @Published public var finderExtensionEnabled: Bool = false

    private var refreshTimer: Timer?
    private var notificationObserver: NSObjectProtocol?

    public var client: SVNClient {
        SVNClient(svnBinaryPath: settings.svnBinaryPath)
    }

    public var selectedRepo: WatchedRepository? {
        repositories.first(where: { $0.id == selectedRepoID })
    }

    public var filteredStatusItems: [SVNStatusItem] {
        statusItems.filter { item in
            switch statusFilter {
            case .all:
                return item.status != .normal && item.status != .ignored
            case .modified:
                return [.modified, .added, .deleted, .replaced, .missing].contains(item.status)
            case .unversioned:
                return item.status == .unversioned
            case .conflicted:
                return item.status == .conflicted || item.status == .obstructed
            }
        }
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
            checkFinderExtensionStatus()
            await refreshAllBadges()
            await refreshSelectedRepo()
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
            svnVersion = "未检测到"
        }
    }

    public func checkFinderExtensionStatus() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        proc.arguments = ["-m", "-v", "-i", "com.finsvn.app.FinderSync"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8) ?? ""
            finderExtensionEnabled = out.contains("+")
        } catch {
            finderExtensionEnabled = false
        }
    }

    public func enableFinderExtension() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        proc.arguments = ["-e", "use", "-i", "com.finsvn.app.FinderSync"]
        try? proc.run()
        proc.waitUntilExit()
        checkFinderExtensionStatus()
        if finderExtensionEnabled {
            showToast("Finder 扩展已启用，重启 Finder 或重新打开目录即可看到图标")
        } else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?Extensions") {
                NSWorkspace.shared.open(url)
            }
            showToast("请在系统设置 → 扩展 → 访达扩展 中勾选 FinSvn")
        }
    }

    // MARK: - Repository Management

    public func pickAndAddRepository() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "添加 SVN 工作副本"
        panel.message = "选择一个已检出的 SVN 本地目录"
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
            await refreshSelectedRepo()
            showToast("已添加工作副本：\(URL(fileURLWithPath: root).lastPathComponent)")
        } catch {
            errorMessage = "所选目录不是有效的 SVN 工作副本：\n\(error.localizedDescription)"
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
            await refreshSelectedRepo()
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
                // Keep existing state if a repo is temporarily inaccessible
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

    public func refreshSelectedRepo() async {
        guard let repo = selectedRepo else {
            statusItems = []
            repoInfo = nil
            logEntries = []
            activeDiff = ""
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            async let statusTask = client.status(at: repo.path, includeUnchanged: false)
            async let infoTask = client.info(at: repo.path)
            async let logTask = client.log(at: repo.path, limit: 60)

            let items = try await statusTask
            let info = try await infoTask
            let logs = (try? await logTask) ?? []

            statusItems = items
            repoInfo = info
            logEntries = logs
            repoChangeCounts[repo.path] = items.filter { $0.status != .normal && $0.status != .ignored }.count

            // Default check all modified/added/deleted items
            let validPaths = Set(items.map(\.absolutePath))
            checkedPaths = checkedPaths.intersection(validPaths)
            if checkedPaths.isEmpty {
                checkedPaths = Set(items.filter { $0.status != .unversioned && $0.status != .ignored }.map(\.absolutePath))
            }

            if let sel = selectedFilePath, validPaths.contains(sel) {
                await loadDiff(for: sel)
            } else if let first = filteredStatusItems.first {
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
                activeDiff = "(未版本控制的文件或目录，添加到 SVN 后即可提交)"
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

    public func updateSelectedRepo(targetPaths: [String]? = nil) async {
        guard let repo = selectedRepo else { return }
        let targets = targetPaths ?? [repo.path]
        isBusy = true
        defer { isBusy = false }
        do {
            var lastOut = ""
            for p in targets {
                lastOut = try await client.update(at: p)
            }
            await refreshAllBadges()
            await refreshSelectedRepo()
            let summary = lastOut.split(separator: "\n").last.map(String.init) ?? "更新完成"
            showToast(summary)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func commitCheckedFiles() async {
        guard selectedRepo != nil else { return }
        let msg = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else {
            errorMessage = "请输入提交说明（Commit Message）。"
            return
        }
        let targets = Array(checkedPaths)
        guard !targets.isEmpty else {
            errorMessage = "请至少勾选一个要提交的文件。"
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            // Auto-add any checked unversioned files so committing is effortless!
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
            await refreshSelectedRepo()
            let summary = output.split(separator: "\n").last.map(String.init) ?? "提交成功"
            showToast(summary)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addFiles(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.add(paths: paths)
            await refreshAllBadges()
            await refreshSelectedRepo()
            showToast("已添加到版本控制（\(paths.count) 项）")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func revertFiles(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.revert(paths: paths, recursive: true)
            await refreshAllBadges()
            await refreshSelectedRepo()
            showToast("已还原（\(paths.count) 项）")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func resolveConflict(_ paths: [String], accept: String = "working") async {
        guard !paths.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.resolve(paths: paths, accept: accept)
            await refreshAllBadges()
            await refreshSelectedRepo()
            showToast("冲突已标记为解决")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func cleanupSelectedRepo() async {
        guard let repo = selectedRepo else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await client.cleanup(at: repo.path)
            await refreshAllBadges()
            await refreshSelectedRepo()
            showToast("Cleanup 清理完成")
        } catch {
            errorMessage = error.localizedDescription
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
            showToast("检出成功！")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Finder URL Deep-Link Handler

    public func handleDeepLink(_ url: URL) {
        guard url.scheme == SharedStore.urlScheme else { return }
        let action = url.host ?? "open"
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let paths = components?.queryItems?.filter { $0.name == "path" }.compactMap(\.value) ?? []

        NSApp.activate(ignoringOtherApps: true)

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
                activeTab = .changes
                await updateSelectedRepo(targetPaths: paths.isEmpty ? nil : paths)
            case "commit":
                activeTab = .changes
                await refreshSelectedRepo()
                if !paths.isEmpty {
                    checkedPaths = Set(statusItems.filter { item in
                        paths.contains(where: { item.absolutePath == $0 || item.absolutePath.hasPrefix($0 + "/") })
                    }.map(\.absolutePath))
                }
            case "revert":
                activeTab = .changes
                await revertFiles(paths)
            case "add":
                activeTab = .changes
                await addFiles(paths)
            case "diff":
                activeTab = .changes
                await refreshSelectedRepo()
                if let first = paths.first {
                    await loadDiff(for: first)
                }
            case "log":
                activeTab = .history
                await refreshSelectedRepo()
            case "cleanup":
                await cleanupSelectedRepo()
            case "checkout":
                showCheckoutSheet = true
            default:
                await refreshSelectedRepo()
            }
        }
    }

    public func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toastMessage == text {
                toastMessage = nil
            }
        }
    }
}
