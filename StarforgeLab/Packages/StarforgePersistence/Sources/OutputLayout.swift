import Foundation

public enum OutputLayout {
    public static func defaultLibraryRoot() -> URL {
        let base = ProcessInfo.processInfo.environment["STARFORGE_DATA_HOME"] == nil
            ? URL.picturesDirectory : LibraryStore.dataRoot
        return base.appendingPathComponent("Starforge", isDirectory: true)
    }

    /// Names are readable in Finder. A unique suffix also prevents same-second collisions.
    public static func freshRenderDirectory(in root: URL, subject: String = "Starforge", seed: Int? = nil) -> URL {
        let name = subject.filter { $0.isLetter || $0 == " " || $0 == "-" }.prefix(40)
        let number = seed.map { " \($0)" } ?? ""
        let suffix = UUID().uuidString.prefix(8)
        return root.appendingPathComponent("\(name)\(number) - \(suffix)", isDirectory: true)
    }
}
