import Foundation
import StarforgeCore

public struct StudioLibrary: Codable, Sendable {
    public var active = Composition()
    public var subjects: [Composition] = []
    public var pins: [Composition] = []
    public var reference: Composition?
    public var destination: URL?
    public var variationOptions: VariationOptions?

    public init() {}

    public func last(_ subject: Subject) -> Composition {
        subjects.first { $0.recipe.subject == subject } ?? .opening(subject)
    }

    public mutating func remember(_ composition: Composition) {
        active = composition
        subjects.removeAll { $0.recipe.subject == composition.recipe.subject }
        subjects.append(composition)
    }

    public var isValid: Bool {
        active.isValid && subjects.allSatisfy(\.isValid) && pins.allSatisfy(\.isValid)
            && reference?.isValid != false && destination?.isFileURL != false
    }
}

/// The v7 index is read-only. New session state and completed exports use separate files.
/// Only save after a successful load so a malformed index is never replaced by an empty one.
public actor LibraryStore {
    private let root: URL
    private let session: URL
    private let history: HistoryStore
    private var writable = false

    public static var dataRoot: URL {
        if let root = ProcessInfo.processInfo.environment["STARFORGE_DATA_HOME"], !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appending(path: "StarforgeLab", directoryHint: .isDirectory)
    }

    public init(root: URL = LibraryStore.dataRoot) {
        self.root = root
        let folder = root.appending(path: "Canvas", directoryHint: .isDirectory)
        session = folder.appendingPathComponent("studio-v2.json")
        history = HistoryStore(indexURL: folder.appendingPathComponent("exports-v2.json"))
    }

    public func load() throws -> (StudioLibrary, [RenderRecord]) {
        writable = false
        let library: StudioLibrary
        // An older app cannot understand the new subjects. Import the old
        // session once, then write only the new files so downgrades stay safe.
        let folder = session.deletingLastPathComponent()
        let source = FileManager.default.fileExists(atPath: session.path)
            ? session : folder.appendingPathComponent("studio-v1.json")
        if FileManager.default.fileExists(atPath: source.path) {
            library = try JSONDecoder().decode(StudioLibrary.self, from: Data(contentsOf: source))
            guard library.isValid else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            library = StudioLibrary()
        }
        let index = FileManager.default.fileExists(atPath: history.indexURL.path)
            ? history : HistoryStore(indexURL: folder.appendingPathComponent("exports.json"))
        let records = try index.load()
        writable = true
        return (library, records)
    }

    public func legacyRecords() throws -> [RenderRecord] {
        try HistoryStore(indexURL: root.appendingPathComponent("history.json")).load()
    }

    public func save(_ library: StudioLibrary, exports: [RenderRecord]? = nil) throws {
        guard writable, library.isValid else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: session.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(library).write(to: session, options: [.atomic])
        if let exports { try history.save(exports) }
    }
}
