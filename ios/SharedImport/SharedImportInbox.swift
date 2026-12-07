import Foundation

struct SharedImportCode: Codable, Hashable {
    let value: String
    let format: String
    let page: Int
    let seat: String

    var isQR: Bool { format == "qr" }
}

struct SharedImportDraft: Codable {
    let id: String
    var fileName: String
    var name: String
    var date: String
    var codes: [SharedImportCode]
    var approved: Bool
    var gift: Bool
    var incomplete: Bool
    var readFailed: Bool
}

enum SharedImportInbox {
    static let group = "group.nl.paskluis.app.shared-import"

    private static func folder() throws -> URL {
        let files = FileManager.default
        guard let container = files.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return container.appendingPathComponent("SharedImport", isDirectory: true)
    }

    static func save(_ draft: SharedImportDraft) throws {
        guard UUID(uuidString: draft.id) != nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        var directory = try folder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let file = directory.appendingPathComponent(draft.id).appendingPathExtension("json")
        try JSONEncoder().encode(draft).write(to: file, options: [.atomic, .completeFileProtection])
    }

    static func pending() throws -> [String] {
        let directory = try folder()
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else { return [] }
        let rows = try files.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        return try rows
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
            .sorted {
                let first = try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                let second = try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return (first ?? .distantPast) < (second ?? .distantPast)
            }
            .map { try String(contentsOf: $0, encoding: .utf8) }
    }

    static func remove(_ id: String) throws {
        guard UUID(uuidString: id) != nil else { throw CocoaError(.fileWriteInvalidFileName) }
        let file = try folder().appendingPathComponent(id).appendingPathExtension("json")
        let files = FileManager.default
        if files.fileExists(atPath: file.path) { try files.removeItem(at: file) }
    }
}
