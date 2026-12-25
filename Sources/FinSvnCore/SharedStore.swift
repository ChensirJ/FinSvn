import Foundation

/// Shared persistence & cross-process signaling between FinSvn.app and FinSvnFinderSync.appex.
public enum SharedStore {
    public static let statusDidUpdateNotification = Notification.Name("com.finsvn.statusDidUpdate")
    public static let requestRefreshNotification = Notification.Name("com.finsvn.requestRefresh")
    public static let urlScheme = "finsvn"

    /// Base directory accessible to both the main app and Finder Sync Extension.
    /// Uses `~/Library/Application Support/FinSvn` (real user home, even when called from a sandboxed extension).
    public static var sharedDirectoryURL: URL {
        let homePath: String
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            homePath = String(cString: dir)
        } else {
            homePath = NSHomeDirectory()
        }
        return URL(fileURLWithPath: homePath)
            .appendingPathComponent("Library/Application Support/FinSvn", isDirectory: true)
    }

    public static var repositoriesFileURL: URL {
        sharedDirectoryURL.appendingPathComponent("repositories.json")
    }

    public static var snapshotFileURL: URL {
        sharedDirectoryURL.appendingPathComponent("status_snapshot.json")
    }

    public static var settingsFileURL: URL {
        sharedDirectoryURL.appendingPathComponent("settings.json")
    }

    public struct AppSettings: Codable, Equatable, Sendable {
        public var svnBinaryPath: String
        public var autoRefreshSeconds: Int
        public var showIgnoredBadges: Bool
        public var showUnversionedBadges: Bool
        public var language: AppLanguage

        public init(
            svnBinaryPath: String = SVNClient.detectSVNBinary() ?? "/opt/homebrew/bin/svn",
            autoRefreshSeconds: Int = 5,
            showIgnoredBadges: Bool = false,
            showUnversionedBadges: Bool = true,
            language: AppLanguage = .system
        ) {
            self.svnBinaryPath = svnBinaryPath
            self.autoRefreshSeconds = autoRefreshSeconds
            self.showIgnoredBadges = showIgnoredBadges
            self.showUnversionedBadges = showUnversionedBadges
            self.language = language
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            svnBinaryPath = try c.decodeIfPresent(String.self, forKey: .svnBinaryPath) ?? (SVNClient.detectSVNBinary() ?? "/opt/homebrew/bin/svn")
            autoRefreshSeconds = try c.decodeIfPresent(Int.self, forKey: .autoRefreshSeconds) ?? 5
            showIgnoredBadges = try c.decodeIfPresent(Bool.self, forKey: .showIgnoredBadges) ?? false
            showUnversionedBadges = try c.decodeIfPresent(Bool.self, forKey: .showUnversionedBadges) ?? true
            language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        }
    }

    private static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: sharedDirectoryURL, withIntermediateDirectories: true)
    }

    public static func loadRepositories() -> [WatchedRepository] {
        guard let data = try? Data(contentsOf: repositoriesFileURL),
              let repos = try? JSONDecoder().decode([WatchedRepository].self, from: data) else {
            return []
        }
        return repos
    }

    public static func saveRepositories(_ repos: [WatchedRepository]) {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(repos) {
            try? data.write(to: repositoriesFileURL, options: .atomic)
        }
    }

    public static func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    public static func saveSettings(_ settings: AppSettings) {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    public static func loadSnapshot() -> RepositoryStatusSnapshot {
        guard let data = try? Data(contentsOf: snapshotFileURL),
              let snapshot = try? JSONDecoder().decode(RepositoryStatusSnapshot.self, from: data) else {
            return RepositoryStatusSnapshot()
        }
        return snapshot
    }

    public static func saveSnapshot(_ snapshot: RepositoryStatusSnapshot) {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: snapshotFileURL, options: .atomic)
        }
        DistributedNotificationCenter.default().postNotificationName(
            statusDidUpdateNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    public static func requestRefreshFromExtension(path: String? = nil) {
        DistributedNotificationCenter.default().postNotificationName(
            requestRefreshNotification,
            object: path,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    /// Builds a `finsvn://` deep-link URL to invoke an action in the main app from Finder.
    public static func makeActionURL(action: String, paths: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = action
        components.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
        return components.url
    }
}
