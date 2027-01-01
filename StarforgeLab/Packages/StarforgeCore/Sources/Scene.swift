import Foundation

public struct ArtDirection: Codable, Sendable, Hashable {
    public var look = "cinema"
    public var exposure = 0.0
    public var glow = 1.0
    public var zoom = 1.0
    public var angle = 0.0
    public var phase = 0.12
    public var panX = 0.0
    public var panY = 0.0

    public init() {}

    public var isValid: Bool {
        ["cinema", "classic"].contains(look) && (-2...2).contains(exposure)
            && (0...2).contains(glow) && (0.5...2.5).contains(zoom)
            && (-180...180).contains(angle) && (0...1).contains(phase)
            && (-1...1).contains(panX) && (-1...1).contains(panY)
    }
}

/// A composition is independent of the output path, resolution, palette and search.
public struct SceneRecipe: Codable, Hashable, Sendable {
    public static let seeds = 0...9_007_199_254_740_991
    public var subject: Subject
    public var seed: Int
    public var preset: Preset
    public var art: ArtDirection
    public private(set) var layers: SceneLayers?

    /// No extra data is needed for the original render path.
    public var details: SceneLayers {
        get { layers ?? SceneLayers() }
        set { layers = newValue == SceneLayers() ? nil : newValue }
    }

    public init(subject: Subject = .blackHole, seed: Int = 260613,
                preset: Preset = .eventHorizon, art: ArtDirection = ArtDirection(), layers: SceneLayers? = nil) {
        self.subject = subject
        self.seed = seed
        self.preset = preset
        self.art = art
        self.details = layers ?? SceneLayers()
    }

    public var isValid: Bool {
        art.isValid && art.look == "cinema" && Self.seeds.contains(seed) && layers?.isValid(for: subject) != false
    }

    public var signature: String {
        "\(subject.rawValue) · \(preset.rawValue) · \(seed)"
    }
}

public enum ExportKind: String, CaseIterable, Codable, Sendable {
    case still, movie, gif, video
}
