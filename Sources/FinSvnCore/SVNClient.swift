import Foundation

/// High-level async wrapper around the native `svn` CLI.
public final class SVNClient: Sendable {
    public let svnBinaryPath: String

    public init(svnBinaryPath: String? = nil) {
        self.svnBinaryPath = svnBinaryPath ?? Self.detectSVNBinary() ?? "/opt/homebrew/bin/svn"
    }

    /// Searches common macOS locations for the `svn` binary.
    public static func detectSVNBinary() -> String? {
        let candidates = [
            "/opt/homebrew/bin/svn",
            "/usr/local/bin/svn",
            "/opt/local/bin/svn",
            "/usr/bin/svn"
        ]
        let fm = FileManager.default
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    public func version() async throws -> String {
        let out = try await run(["--version", "--quiet"])
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func isWorkingCopy(at path: String) async -> Bool {
        do {
            _ = try await info(at: path)
            return true
        } catch {
            return false
        }
    }

    public func info(at path: String) async throws -> SVNInfo {
        let data = try await runData(["info", "--xml", path])
        return try SVNInfoXMLParser().parse(data)
    }

    /// Returns status entries for a working copy.
    /// - Parameter includeUnchanged: When true, passes `-v` so all versioned files are returned (needed for green normal badges).
    public func status(at path: String, includeUnchanged: Bool = false, includeIgnored: Bool = false) async throws -> [SVNStatusItem] {
        var args = ["status", "--xml"]
        if includeUnchanged {
            args.append("-v")
        }
        if includeIgnored {
            args.append("--no-ignore")
        }
        args.append(path)
        let data = try await runData(args)
        return try SVNStatusXMLParser(rootPath: path).parse(data)
    }

    /// Computes a complete badge map (`absolutePath -> badgeIdentifier`) for a working copy,
    /// bubbling modified/conflicted/added/deleted states up to ancestor folders.
    public func computeBadgeMap(at rootPath: String, showIgnored: Bool = false) async throws -> [String: String] {
        let stdRoot = URL(fileURLWithPath: rootPath).standardizedFileURL.path
        let items = try await status(at: stdRoot, includeUnchanged: true, includeIgnored: showIgnored)

        var statusByPath: [String: SVNFileStatus] = [stdRoot: .normal]
        for item in items {
            if item.status == .ignored && !showIgnored { continue }
            statusByPath[item.absolutePath] = item.status
        }

        // Bubble child statuses up to parent directories within the working copy root.
        for item in items {
            guard item.status != .normal && item.status != .ignored else { continue }
            var current = URL(fileURLWithPath: item.absolutePath).deletingLastPathComponent().standardizedFileURL.path
            while current.hasPrefix(stdRoot) {
                let existing = statusByPath[current] ?? .normal
                if item.status.bubblePriority > existing.bubblePriority {
                    statusByPath[current] = item.status
                }
                if current == stdRoot { break }
                let parent = URL(fileURLWithPath: current).deletingLastPathComponent().standardizedFileURL.path
                if parent == current { break }
                current = parent
            }
        }

        var badges: [String: String] = [:]
        badges.reserveCapacity(statusByPath.count)
        for (path, st) in statusByPath {
            badges[path] = st.badgeIdentifier
        }
        return badges
    }

    public func diff(at path: String, revision: Int? = nil) async throws -> String {
        var args = ["diff"]
        if let rev = revision {
            args.append(contentsOf: ["-c", "\(rev)"])
        }
        args.append(path)
        return try await run(args)
    }

    public func log(at path: String, limit: Int = 50) async throws -> [SVNLogEntry] {
        let data = try await runData(["log", "--xml", "-v", "-l", "\(limit)", path])
        return try SVNLogXMLParser().parse(data)
    }

    public func update(at path: String) async throws -> String {
        try await run(["update", "--non-interactive", path])
    }

    public func add(paths: [String]) async throws -> String {
        guard !paths.isEmpty else { return "" }
        return try await run(["add", "--parents"] + paths)
    }

    public func delete(paths: [String]) async throws -> String {
        guard !paths.isEmpty else { return "" }
        return try await run(["delete", "--force"] + paths)
    }

    public func revert(paths: [String], recursive: Bool = false) async throws -> String {
        guard !paths.isEmpty else { return "" }
        var args = ["revert"]
        if recursive {
            args.append("-R")
        }
        args.append(contentsOf: paths)
        return try await run(args)
    }

    public func cleanup(at path: String) async throws -> String {
        try await run(["cleanup", path])
    }

    public func resolve(paths: [String], accept: String = "working") async throws -> String {
        guard !paths.isEmpty else { return "" }
        return try await run(["resolve", "--accept", accept] + paths)
    }

    public func commit(paths: [String], message: String) async throws -> String {
        guard !paths.isEmpty else { return "" }
        return try await run(["commit", "--non-interactive", "-m", message] + paths)
    }

    public func checkout(
        url: String,
        destination: String,
        username: String? = nil,
        password: String? = nil
    ) async throws -> String {
        var args = ["checkout", "--non-interactive"]
        if let u = username, !u.isEmpty {
            args.append(contentsOf: ["--username", u])
        }
        if let p = password, !p.isEmpty {
            args.append(contentsOf: ["--password", p])
        }
        args.append(contentsOf: [url, destination])
        return try await run(args)
    }

    // MARK: - Process Runner

    private func run(_ arguments: [String]) async throws -> String {
        let data = try await runData(arguments)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    private func runData(_ arguments: [String]) async throws -> Data {
        guard FileManager.default.isExecutableFile(atPath: svnBinaryPath) else {
            throw SVNError.binaryNotFound
        }

        let executablePath = svnBinaryPath
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                env["LC_ALL"] = "en_US.UTF-8"
                env["LANG"] = "en_US.UTF-8"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: SVNError.commandFailed(exitCode: -1, stderr: error.localizedDescription))
                    return
                }

                // Read stdout & stderr concurrently to avoid pipe deadlocks on large diffs/logs.
                var stdoutData = Data()
                var stderrData = Data()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                if process.terminationStatus == 0 {
                    continuation.resume(returning: stdoutData)
                } else {
                    let errStr = String(data: stderrData, encoding: .utf8) ?? ""
                    continuation.resume(throwing: SVNError.commandFailed(exitCode: process.terminationStatus, stderr: errStr))
                }
            }
        }
    }
}
