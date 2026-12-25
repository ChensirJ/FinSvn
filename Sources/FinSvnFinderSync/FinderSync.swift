import Cocoa
import FinderSync

@objc(FinderSync)
public class FinderSync: FIFinderSync {
    private var badgeMap: [String: String] = [:]
    private var watchedRoots: Set<URL> = []
    private var observer: NSObjectProtocol?

    public override init() {
        super.init()
        registerBadges()
        reloadSnapshot(refreshBadges: false)

        observer = DistributedNotificationCenter.default().addObserver(
            forName: SharedStore.statusDidUpdateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reloadSnapshot(refreshBadges: true)
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    private func registerBadges() {
        let controller = FIFinderSyncController.default()
        for desc in BadgeIcons.allBadges {
            let image = BadgeIcons.image(for: desc, size: 32)
            controller.setBadgeImage(image, label: desc.label, forBadgeIdentifier: desc.identifier)
        }
    }

    private func reloadSnapshot(refreshBadges: Bool) {
        let snapshot = SharedStore.loadSnapshot()
        let oldKeys = Set(badgeMap.keys)
        badgeMap = snapshot.badges

        let roots = Set(snapshot.watchedRoots.map { URL(fileURLWithPath: $0).standardizedFileURL })
        if roots != watchedRoots {
            watchedRoots = roots
            FIFinderSyncController.default().directoryURLs = roots
        }

        if refreshBadges {
            let controller = FIFinderSyncController.default()
            let allKeys = oldKeys.union(badgeMap.keys)
            for path in allKeys {
                let url = URL(fileURLWithPath: path)
                let badgeId = badgeMap[path] ?? ""
                controller.setBadgeIdentifier(badgeId, for: url)
            }
        }
    }

    // MARK: - FIFinderSync Observing

    public override func beginObservingDirectory(at url: URL) {
        SharedStore.requestRefreshFromExtension(path: url.standardizedFileURL.path)
        applyBadgeIfKnown(for: url)
    }

    public override func endObservingDirectory(at url: URL) {
        // No-op: snapshot stays lightweight in memory
    }

    public override func requestBadgeIdentifier(for url: URL) {
        applyBadgeIfKnown(for: url)
    }

    private func applyBadgeIfKnown(for url: URL) {
        let stdPath = url.standardizedFileURL.path
        let badgeId = badgeMap[stdPath] ?? ""
        FIFinderSyncController.default().setBadgeIdentifier(badgeId, for: url)
    }

    // MARK: - Finder Toolbar Item

    public override var toolbarItemName: String {
        "FinSvn"
    }

    public override var toolbarItemToolTip: String {
        L10n.t("FinSvn SVN 快捷操作", "FinSvn SVN Actions")
    }

    public override var toolbarItemImage: NSImage {
        if let img = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "FinSvn") {
            img.isTemplate = true
            return img
        }
        return BadgeIcons.image(forStatus: .normal, size: 20)
    }

    // MARK: - Finder Context Menu

    public override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let rootMenu = NSMenu(title: "FinSvn")

        let actionMenu: NSMenu
        if menuKind == .toolbarItemMenu {
            actionMenu = rootMenu
        } else {
            let parentItem = NSMenuItem(title: "FinSvn", action: nil, keyEquivalent: "")
            parentItem.image = BadgeIcons.image(forStatus: .normal, size: 16)
            let submenu = NSMenu(title: "FinSvn")
            parentItem.submenu = submenu
            rootMenu.addItem(parentItem)
            actionMenu = submenu
        }

        addItem(to: actionMenu, title: L10n.t("更新 (Update)", "SVN Update"), action: #selector(handleUpdate(_:)), symbol: "arrow.down.to.line")
        addItem(to: actionMenu, title: L10n.t("提交... (Commit)", "SVN Commit..."), action: #selector(handleCommit(_:)), symbol: "checkmark.circle")
        actionMenu.addItem(.separator())
        addItem(to: actionMenu, title: L10n.t("查看差异 (Diff)", "SVN Diff"), action: #selector(handleDiff(_:)), symbol: "doc.text.magnifyingglass")
        addItem(to: actionMenu, title: L10n.t("提交日志 (Log)", "SVN Log"), action: #selector(handleLog(_:)), symbol: "clock.arrow.circlepath")
        actionMenu.addItem(.separator())
        addItem(to: actionMenu, title: L10n.t("添加到 SVN (Add)", "SVN Add"), action: #selector(handleAdd(_:)), symbol: "plus.circle")
        addItem(to: actionMenu, title: L10n.t("还原更改 (Revert)", "SVN Revert"), action: #selector(handleRevert(_:)), symbol: "arrow.uturn.backward")
        addItem(to: actionMenu, title: L10n.t("清理 (Cleanup)", "SVN Cleanup"), action: #selector(handleCleanup(_:)), symbol: "sparkles")
        actionMenu.addItem(.separator())
        addItem(to: actionMenu, title: L10n.t("刷新状态图标", "Refresh Status Badges"), action: #selector(handleRefresh(_:)), symbol: "arrow.clockwise")

        return rootMenu
    }

    private func addItem(to menu: NSMenu, title: String, action: Selector, symbol: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            img.isTemplate = true
            item.image = img
        }
        menu.addItem(item)
    }

    private func targetPaths() -> [String] {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return selected.map { $0.standardizedFileURL.path }
        }
        if let targeted = controller.targetedURL() {
            return [targeted.standardizedFileURL.path]
        }
        return []
    }

    private func triggerMainApp(action: String) {
        let paths = targetPaths()
        guard let url = SharedStore.makeActionURL(action: action, paths: paths) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleUpdate(_ sender: AnyObject?) { triggerMainApp(action: "update") }
    @objc private func handleCommit(_ sender: AnyObject?) { triggerMainApp(action: "commit") }
    @objc private func handleDiff(_ sender: AnyObject?) { triggerMainApp(action: "diff") }
    @objc private func handleLog(_ sender: AnyObject?) { triggerMainApp(action: "log") }
    @objc private func handleAdd(_ sender: AnyObject?) { triggerMainApp(action: "add") }
    @objc private func handleRevert(_ sender: AnyObject?) { triggerMainApp(action: "revert") }
    @objc private func handleCleanup(_ sender: AnyObject?) { triggerMainApp(action: "cleanup") }
    @objc private func handleOpen(_ sender: AnyObject?) { triggerMainApp(action: "open") }

    @objc private func handleRefresh(_ sender: AnyObject?) {
        SharedStore.requestRefreshFromExtension(path: targetPaths().first)
        reloadSnapshot(refreshBadges: true)
    }
}
