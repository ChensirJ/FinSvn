import XCTest
@testable import FinSvnCore

final class SVNClientTests: XCTestCase {
    private var tempRoot: URL!
    private var repoURL: URL!
    private var wcURL: URL!
    private var client: SVNClient!

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard let svnPath = SVNClient.detectSVNBinary() else {
            throw XCTSkip("svn CLI not installed on this machine")
        }
        client = SVNClient(svnBinaryPath: svnPath)

        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinSvnTests-\(UUID().uuidString)", isDirectory: true)
        repoURL = tempRoot.appendingPathComponent("repo", isDirectory: true)
        wcURL = tempRoot.appendingPathComponent("wc", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        // Create local SVN repository with svnadmin
        let svnadminPath = URL(fileURLWithPath: svnPath).deletingLastPathComponent().appendingPathComponent("svnadmin").path
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: svnadminPath)
        proc.arguments = ["create", repoURL.path]
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0, "svnadmin create failed")
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testFullSVNWorkflowAndBadgeBubbling() async throws {
        // 1. Checkout
        _ = try await client.checkout(url: repoURL.absoluteString, destination: wcURL.path)
        let isWC = await client.isWorkingCopy(at: wcURL.path)
        XCTAssertTrue(isWC)

        // 2. Create nested file -> unversioned
        let srcDir = wcURL.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let fileURL = srcDir.appendingPathComponent("hello.txt")
        try "Hello FinSvn\n".write(to: fileURL, atomically: true, encoding: .utf8)

        var statuses = try await client.status(at: wcURL.path)
        XCTAssertTrue(statuses.contains(where: { $0.status == .unversioned }))

        // 3. Add & Commit
        _ = try await client.add(paths: [srcDir.path])
        _ = try await client.commit(paths: [wcURL.path], message: "Initial commit")

        let info = try await client.info(at: wcURL.path)
        XCTAssertEqual(info.revision, 0) // working copy base before update is 0, commit is rev 1
        _ = try await client.update(at: wcURL.path)
        let updatedInfo = try await client.info(at: wcURL.path)
        XCTAssertEqual(updatedInfo.revision, 1)

        // 4. Clean badge map should mark root, src, and hello.txt as normal
        let cleanBadges = try await client.computeBadgeMap(at: wcURL.path)
        XCTAssertEqual(cleanBadges[wcURL.standardizedFileURL.path], "normal")
        XCTAssertEqual(cleanBadges[srcDir.standardizedFileURL.path], "normal")
        XCTAssertEqual(cleanBadges[fileURL.standardizedFileURL.path], "normal")

        // 5. Modify file -> badge bubbles up to src and wc root!
        try "Hello FinSvn v2\n".write(to: fileURL, atomically: true, encoding: .utf8)
        let dirtyBadges = try await client.computeBadgeMap(at: wcURL.path)
        XCTAssertEqual(dirtyBadges[fileURL.standardizedFileURL.path], "modified")
        XCTAssertEqual(dirtyBadges[srcDir.standardizedFileURL.path], "modified")
        XCTAssertEqual(dirtyBadges[wcURL.standardizedFileURL.path], "modified")

        // 6. Diff
        let diff = try await client.diff(at: fileURL.path)
        XCTAssertTrue(diff.contains("-Hello FinSvn"))
        XCTAssertTrue(diff.contains("+Hello FinSvn v2"))

        // 7. Log
        let logs = try await client.log(at: wcURL.path, limit: 10)
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs.first?.revision, 1)
        XCTAssertEqual(logs.first?.message, "Initial commit")

        // 8. Revert
        _ = try await client.revert(paths: [fileURL.path])
        statuses = try await client.status(at: wcURL.path)
        XCTAssertTrue(statuses.isEmpty)
    }
}
