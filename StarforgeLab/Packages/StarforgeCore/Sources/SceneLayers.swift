import Foundation

/// Stable names in files. The position within the subject's forms is the shader selector.
public enum SceneForm: String, Codable, Sendable {
    case original
    case edgeOn = "edge-on"
    case openDisk = "open-disk"
    case cinders, warped, jets
    case magnetar, arcs, twin
    case steep, surge, torn, split, annular
}

public enum SkyStyle: String, CaseIterable, Codable, Sendable {
    case original, nebula, aurora
    case starRiver = "star-river"
}

extension Subject {
    public var forms: [SceneForm] {
        switch self {
        case .blackHole: [.original, .edgeOn, .openDisk, .cinders, .warped, .jets]
        case .neutronStar: [.original, .magnetar]
        case .lensedGalaxy: [.original, .arcs]
        case .wormhole: [.original, .twin]
        case .ringedPlanet: [.original, .steep]
        case .binaryStars: [.original, .surge]
        case .supernova: [.original, .torn]
        case .comet: [.original, .split]
        case .eclipse: [.original, .annular]
        }
    }
}

/// Nil seed overrides follow the main seed. Storing actual overrides makes a
/// variation reproducible after its parent or the editor's locks are gone.
public struct SceneLayers: Codable, Hashable, Sendable {
    public var form = SceneForm.original
    public var amount = 0.0
    public var sky = SkyStyle.original
    public var meteors = false
    public var reverse = false
    public var cameraSeed: Int?
    public var subjectSeed: Int?
    public var skySeed: Int?

    public init() {}

    public func isValid(for subject: Subject) -> Bool {
        subject.forms.contains(form) && (-1...1).contains(amount)
            && [cameraSeed, subjectSeed, skySeed].compactMap { $0 }.allSatisfy(SceneRecipe.seeds.contains)
    }
}
