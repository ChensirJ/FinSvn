import Foundation

/// Parses `svn status --xml` output.
final class SVNStatusXMLParser: NSObject, XMLParserDelegate {
    private let rootPath: String
    private(set) var items: [SVNStatusItem] = []

    private var currentPath: String?
    private var currentItemStatus: SVNFileStatus = .normal
    private var currentPropStatus: SVNFileStatus?
    private var currentRevision: Int?
    private var currentIsLocked = false

    init(rootPath: String) {
        self.rootPath = URL(fileURLWithPath: rootPath).standardizedFileURL.path
    }

    func parse(_ data: Data) throws -> [SVNStatusItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw SVNError.parseFailed(parser.parserError?.localizedDescription ?? "Unknown XML error")
        }
        return items
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "entry":
            currentPath = attributeDict["path"]
            currentItemStatus = .normal
            currentPropStatus = nil
            currentRevision = nil
            currentIsLocked = false
        case "wc-status":
            if let itemStr = attributeDict["item"] {
                currentItemStatus = Self.mapStatus(itemStr)
            }
            if let propStr = attributeDict["props"], propStr != "none" && propStr != "normal" {
                currentPropStatus = Self.mapStatus(propStr)
            }
            if let revStr = attributeDict["revision"], let rev = Int(revStr) {
                currentRevision = rev
            }
            if attributeDict["wc-locked"] == "true" {
                currentIsLocked = true
            }
        case "lock":
            currentIsLocked = true
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard elementName == "entry", let rawPath = currentPath else { return }

        let absURL: URL
        if rawPath.hasPrefix("/") {
            absURL = URL(fileURLWithPath: rawPath).standardizedFileURL
        } else {
            absURL = URL(fileURLWithPath: rootPath).appendingPathComponent(rawPath).standardizedFileURL
        }
        let absPath = absURL.path
        let relPath: String
        if absPath == rootPath {
            relPath = "."
        } else if absPath.hasPrefix(rootPath + "/") {
            relPath = String(absPath.dropFirst(rootPath.count + 1))
        } else {
            relPath = rawPath
        }

        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: absPath, isDirectory: &isDir)

        let effectiveStatus: SVNFileStatus
        if currentItemStatus == .normal, let prop = currentPropStatus {
            effectiveStatus = prop
        } else if currentItemStatus == .normal && currentIsLocked {
            effectiveStatus = .locked
        } else {
            effectiveStatus = currentItemStatus
        }

        items.append(SVNStatusItem(
            absolutePath: absPath,
            relativePath: relPath,
            status: effectiveStatus,
            propStatus: currentPropStatus,
            revision: currentRevision,
            isLocked: currentIsLocked,
            isDirectory: isDir.boolValue
        ))
        currentPath = nil
    }

    private static func mapStatus(_ raw: String) -> SVNFileStatus {
        switch raw {
        case "normal": return .normal
        case "modified": return .modified
        case "added": return .added
        case "deleted": return .deleted
        case "conflicted": return .conflicted
        case "unversioned": return .unversioned
        case "ignored": return .ignored
        case "missing": return .missing
        case "replaced": return .replaced
        case "obstructed": return .obstructed
        case "external": return .external
        default: return .normal
        }
    }
}

/// Parses `svn info --xml` output.
final class SVNInfoXMLParser: NSObject, XMLParserDelegate {
    private var elementStack: [String] = []
    private var textBuffer = ""

    private var workingCopyRoot = ""
    private var url = ""
    private var repositoryRoot = ""
    private var repositoryUUID = ""
    private var revision = 0
    private var lastChangedAuthor = ""
    private var lastChangedRev = 0
    private var lastChangedDate = ""

    func parse(_ data: Data) throws -> SVNInfo {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw SVNError.parseFailed(parser.parserError?.localizedDescription ?? "Unknown XML error")
        }
        return SVNInfo(
            workingCopyRoot: workingCopyRoot,
            url: url,
            repositoryRoot: repositoryRoot,
            repositoryUUID: repositoryUUID,
            revision: revision,
            lastChangedAuthor: lastChangedAuthor,
            lastChangedRev: lastChangedRev,
            lastChangedDate: lastChangedDate
        )
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        elementStack.append(elementName)
        textBuffer = ""
        if elementName == "entry", let revStr = attributeDict["revision"], let rev = Int(revStr) {
            revision = rev
        } else if elementName == "commit", let revStr = attributeDict["revision"], let rev = Int(revStr) {
            lastChangedRev = rev
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = elementStack.count >= 2 ? elementStack[elementStack.count - 2] : ""

        switch (parent, elementName) {
        case ("wc-info", "wcroot-abspath"):
            workingCopyRoot = trimmed
        case ("entry", "url"):
            url = trimmed
        case ("repository", "root"):
            repositoryRoot = trimmed
        case ("repository", "uuid"):
            repositoryUUID = trimmed
        case ("commit", "author"):
            lastChangedAuthor = trimmed
        case ("commit", "date"):
            lastChangedDate = trimmed
        default:
            break
        }

        _ = elementStack.popLast()
        textBuffer = ""
    }
}

/// Parses `svn log --xml -v` output.
final class SVNLogXMLParser: NSObject, XMLParserDelegate {
    private(set) var entries: [SVNLogEntry] = []

    private var currentRev = 0
    private var currentAuthor = ""
    private var currentDate = ""
    private var currentMessage = ""
    private var currentPaths: [SVNLogPath] = []
    private var currentPathAction = ""
    private var currentPathKind = ""
    private var textBuffer = ""

    func parse(_ data: Data) throws -> [SVNLogEntry] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw SVNError.parseFailed(parser.parserError?.localizedDescription ?? "Unknown XML error")
        }
        return entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        textBuffer = ""
        if elementName == "logentry" {
            currentRev = Int(attributeDict["revision"] ?? "0") ?? 0
            currentAuthor = ""
            currentDate = ""
            currentMessage = ""
            currentPaths = []
        } else if elementName == "path" {
            currentPathAction = attributeDict["action"] ?? ""
            currentPathKind = attributeDict["kind"] ?? ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "author":
            currentAuthor = value
        case "date":
            currentDate = value
        case "msg":
            currentMessage = textBuffer.trimmingCharacters(in: .newlines)
        case "path":
            currentPaths.append(SVNLogPath(action: currentPathAction, kind: currentPathKind, path: value))
        case "logentry":
            entries.append(SVNLogEntry(
                revision: currentRev,
                author: currentAuthor,
                date: currentDate,
                message: currentMessage,
                changedPaths: currentPaths
            ))
        default:
            break
        }
        textBuffer = ""
    }
}
