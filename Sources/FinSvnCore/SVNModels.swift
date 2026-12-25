import Foundation

/// Visual & semantic status of a file or directory in an SVN working copy.
public enum SVNFileStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case normal
    case modified
    case added
    case deleted
    case conflicted
    case unversioned
    case ignored
    case missing
    case replaced
    case obstructed
    case external
    case locked

    /// Badge identifier shared with Finder Sync Extension.
    public var badgeIdentifier: String {
        switch self {
        case .normal: return "normal"
        case .modified, .replaced: return "modified"
        case .added: return "added"
        case .deleted, .missing: return "deleted"
        case .conflicted, .obstructed: return "conflicted"
        case .unversioned: return "unversioned"
        case .ignored: return "ignored"
        case .external: return "normal"
        case .locked: return "locked"
        }
    }

    public var displayName: String {
        switch self {
        case .normal: return "已同步"
        case .modified: return "已修改"
        case .added: return "已添加"
        case .deleted: return "已删除"
        case .conflicted: return "冲突"
        case .unversioned: return "未版本控制"
        case .ignored: return "已忽略"
        case .missing: return "已丢失"
        case .replaced: return "已替换"
        case .obstructed: return "受阻"
        case .external: return "外部"
        case .locked: return "已锁定"
        }
    }

    public var shortCode: String {
        switch self {
        case .normal: return " "
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .conflicted: return "C"
        case .unversioned: return "?"
        case .ignored: return "I"
        case .missing: return "!"
        case .replaced: return "R"
        case .obstructed: return "~"
        case .external: return "X"
        case .locked: return "K"
        }
    }

    /// Priority when bubbling child status up to parent directories.
    public var bubblePriority: Int {
        switch self {
        case .conflicted, .obstructed: return 100
        case .modified, .replaced: return 80
        case .added: return 70
        case .deleted, .missing: return 65
        case .locked: return 50
        case .unversioned: return 20
        case .normal, .external: return 10
        case .ignored: return 0
        }
    }

    public var isCommittable: Bool {
        switch self {
        case .modified, .added, .deleted, .replaced, .missing, .unversioned:
            return true
        default:
            return false
        }
    }
}

public struct SVNStatusItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { absolutePath }
    public let absolutePath: String
    public let relativePath: String
    public let status: SVNFileStatus
    public let propStatus: SVNFileStatus?
    public let revision: Int?
    public let isLocked: Bool
    public let isDirectory: Bool

    public init(
        absolutePath: String,
        relativePath: String,
        status: SVNFileStatus,
        propStatus: SVNFileStatus? = nil,
        revision: Int? = nil,
        isLocked: Bool = false,
        isDirectory: Bool = false
    ) {
        self.absolutePath = absolutePath
        self.relativePath = relativePath
        self.status = status
        self.propStatus = propStatus
        self.revision = revision
        self.isLocked = isLocked
        self.isDirectory = isDirectory
    }
}

public struct SVNInfo: Codable, Hashable, Sendable {
    public let workingCopyRoot: String
    public let url: String
    public let repositoryRoot: String
    public let repositoryUUID: String
    public let revision: Int
    public let lastChangedAuthor: String
    public let lastChangedRev: Int
    public let lastChangedDate: String

    public init(
        workingCopyRoot: String,
        url: String,
        repositoryRoot: String,
        repositoryUUID: String,
        revision: Int,
        lastChangedAuthor: String,
        lastChangedRev: Int,
        lastChangedDate: String
    ) {
        self.workingCopyRoot = workingCopyRoot
        self.url = url
        self.repositoryRoot = repositoryRoot
        self.repositoryUUID = repositoryUUID
        self.revision = revision
        self.lastChangedAuthor = lastChangedAuthor
        self.lastChangedRev = lastChangedRev
        self.lastChangedDate = lastChangedDate
    }
}

public struct SVNLogPath: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(action):\(path)" }
    public let action: String
    public let kind: String
    public let path: String

    public init(action: String, kind: String, path: String) {
        self.action = action
        self.kind = kind
        self.path = path
    }
}

public struct SVNLogEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { revision }
    public let revision: Int
    public let author: String
    public let date: String
    public let message: String
    public let changedPaths: [SVNLogPath]

    public init(
        revision: Int,
        author: String,
        date: String,
        message: String,
        changedPaths: [SVNLogPath]
    ) {
        self.revision = revision
        self.author = author
        self.date = date
        self.message = message
        self.changedPaths = changedPaths
    }
}

public struct WatchedRepository: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public var name: String
    public var addedAt: Date

    public init(path: String, name: String? = nil, addedAt: Date = Date()) {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        self.path = normalized
        self.name = name ?? URL(fileURLWithPath: normalized).lastPathComponent
        self.addedAt = addedAt
    }
}

public struct RepositoryStatusSnapshot: Codable, Sendable {
    public let updatedAt: Date
    /// Map of standardized absolute file/folder path -> badge identifier ("normal", "modified", etc.)
    public let badges: [String: String]
    /// Registered working copy root paths
    public let watchedRoots: [String]

    public init(updatedAt: Date = Date(), badges: [String: String] = [:], watchedRoots: [String] = []) {
        self.updatedAt = updatedAt
        self.badges = badges
        self.watchedRoots = watchedRoots
    }
}

public enum SVNError: LocalizedError, Sendable {
    case binaryNotFound
    case commandFailed(exitCode: Int32, stderr: String)
    case invalidWorkingCopy(String)
    case parseFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "未找到 svn 命令行工具。请通过 Homebrew 安装（brew install svn）或在设置中指定 svn 路径。"
        case .commandFailed(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "SVN 命令执行失败（退出码 \(code)）。" : trimmed
        case .invalidWorkingCopy(let path):
            return "目录不是有效的 SVN 工作副本：\(path)"
        case .parseFailed(let detail):
            return "解析 SVN 输出失败：\(detail)"
        }
    }
}
