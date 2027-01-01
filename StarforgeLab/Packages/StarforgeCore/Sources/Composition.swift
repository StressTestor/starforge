import Foundation

public struct FrameSize: Hashable, Codable, Sendable {
    public var width: Int
    public var height: Int

    public init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    public static let landscape = Self(1920, 1080)
    public static let formats: [Self] = [.landscape, Self(1920, 1440), Self(1920, 1920),
                                        Self(1536, 1920), Self(1080, 1920)]
    public var isValid: Bool { (64...5000).contains(width) && (64...5000).contains(height) }
    public var aspect: Double { Double(width) / Double(max(1, height)) }
    public var ratio: String {
        guard isValid else { return "Custom" }
        var x = width
        var y = height
        while y > 0 { (x, y) = (y, x % y) }
        return "\(width / x):\(height / x)"
    }

    public func scaled(to longEdge: Int) -> Self {
        let scale = Double(longEdge) / Double(max(width, height, 1))
        return Self(Int((Double(width) * scale).rounded()), Int((Double(height) * scale).rounded()))
    }
}

/// One editable still and its loop. Search and export options never mutate the source scene.
public struct Composition: Hashable, Codable, Sendable {
    public var recipe: SceneRecipe
    public var size: FrameSize
    public var seconds: Double
    public var sourceFPS: Int?

    public init(recipe: SceneRecipe = .init(), size: FrameSize = .landscape, seconds: Double = 4) {
        self.recipe = recipe
        self.size = size
        self.seconds = seconds
    }

    public var isValid: Bool {
        recipe.isValid && size.isValid && (1...60).contains(sourceFPS ?? 24)
            && (2...360).contains((seconds * Double(sourceFPS ?? 24)).rounded())
    }
    public var durationLabel: String { String(format: "%.4gs", seconds) }
    public var frameCount: Int { Int((seconds * Double(sourceFPS ?? 24)).rounded()) }

    public static func opening(_ subject: Subject) -> Self {
        let palette: Preset
        switch subject {
        case .blackHole, .ringedPlanet, .binaryStars, .supernova, .comet, .eclipse: palette = .eventHorizon
        case .lensedGalaxy, .neutronStar: palette = .coldSingularity
        case .wormhole: palette = .deepField
        }
        return Self(recipe: SceneRecipe(subject: subject, preset: palette))
    }

    public func variation(_ index: Int) -> Self {
        var new = self
        new.recipe.seed = (recipe.seed + 7919 * index) % 9_007_199_254_740_992
        return new
    }

    public func request(_ kind: ExportKind, longEdge: Int? = nil, supersample: Int = 1,
                        movieFPS: Int? = nil) -> RenderRequest {
        let dimensions = longEdge.map { size.scaled(to: $0) } ?? size
        var rate = sourceFPS ?? 24
        if kind == .movie, let movieFPS { rate = movieFPS }
        if (kind == .gif || kind == .video) && rate > 50 { rate = 24 }
        var job = RenderRequest(width: dimensions.width, height: dimensions.height,
                                frames: Int((seconds * Double(rate)).rounded()), seed: recipe.seed,
                                preset: recipe.preset.rawValue, subject: recipe.subject.rawValue,
                                supersample: supersample)
        job.clean = true
        job.format = kind
        job.fps = rate
        job.art = recipe.art
        job.layers = recipe.layers
        return job
    }

    public init?(manifest: Manifest, pick: StudioRank? = nil) {
        guard let art = manifest.art, art.look == "cinema",
              let subject = Subject(rawValue: pick?.subject ?? manifest.selectedSubject),
              let preset = Preset(rawValue: pick?.preset ?? manifest.selectedPreset) else { return nil }
        let recipe = SceneRecipe(subject: subject, seed: pick?.seed ?? manifest.selectedSeed,
                                 preset: preset, art: art, layers: manifest.layers)
        let fps = manifest.fps ?? 24
        guard (1...60).contains(fps), (2...360).contains(manifest.frames) else { return nil }
        self.init(recipe: recipe, size: FrameSize(manifest.width, manifest.height),
                  seconds: Double(manifest.frames) / Double(fps))
        sourceFPS = fps == 24 ? nil : fps
        guard isValid else { return nil }
    }
}

/// Read data only. The document cannot nominate an output folder or launch a command.
public enum RecipeDocument: Sendable {
    case frame(Composition)
    case pins([Composition])

    private struct Header: Decodable { let project: String? }
    private struct PinList: Codable {
        struct Pin: Codable {
            let subject: Subject
            let preset: Preset
            let seed: Int
        }
        let recipeVersion, frames, fps, width, height: Int
        let art: ArtDirection
        let layers: SceneLayers?
        let pins: [Pin]
        var project: String? = "starforge-pins"
        var format: String? = "still"
        var clean: Bool? = true
    }

    /// A complete, single-pick Studio document works in both the app and the CLI.
    public static func encodePin(_ shot: Composition) throws -> Data {
        guard shot.isValid else { throw RenderRequest.ValidationError("This composition has unsupported settings.") }
        let recipe = shot.recipe
        let pin = PinList.Pin(subject: recipe.subject, preset: recipe.preset, seed: recipe.seed)
        let list = PinList(recipeVersion: 2, frames: shot.frameCount, fps: shot.sourceFPS ?? 24,
                           width: shot.size.width, height: shot.size.height, art: recipe.art,
                           layers: recipe.details, pins: [pin])
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(list)
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 16_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if try decoder.decode(Header.self, from: data).project == "starforge-pins" {
            let list = try decoder.decode(PinList.self, from: data)
            guard (list.recipeVersion == 1 && list.layers == nil || list.recipeVersion == 2 && list.layers != nil),
                  (1...512).contains(list.pins.count),
                  (1...60).contains(list.fps), (2...360).contains(list.frames)
            else { throw CocoaError(.fileReadCorruptFile) }
            guard list.art.look == "cinema" else { throw unsupported }
            let shots = try list.pins.map { pin in
                guard list.recipeVersion == 2 || Subject.classic.contains(pin.subject)
                else { throw CocoaError(.fileReadCorruptFile) }
                let scene = SceneRecipe(subject: pin.subject, seed: pin.seed, preset: pin.preset, art: list.art,
                                        layers: list.layers)
                var value = Composition(recipe: scene, size: FrameSize(list.width, list.height),
                                        seconds: Double(list.frames) / Double(list.fps))
                value.sourceFPS = list.fps == 24 ? nil : list.fps
                guard value.isValid else { throw CocoaError(.fileReadCorruptFile) }
                return value
            }
            guard Set(shots).count == shots.count else { throw CocoaError(.fileReadCorruptFile) }
            return .pins(shots)
        }
        let manifest = try Manifest.decode(from: data)
        guard let shot = Composition(manifest: manifest) else { throw unsupported }
        return .frame(shot)
    }

    private static var unsupported: RenderRequest.ValidationError {
        .init("Choose a Cinema recipe. Classic renders use a different camera.")
    }
}

/// Group a drag or scrub into one change. Keep only small recipes in undo history.
public struct EditHistory: Sendable {
    // Ordinary inspector changes affect B only. A swap is one edit to both sides.
    public struct Change: Sendable {
        public let shot: Composition
        public let reference: Composition?
    }
    private var previous: [Change] = []
    private var next: [Change] = []
    public init() {}
    public var canUndo: Bool { !previous.isEmpty }
    public var canRedo: Bool { !next.isEmpty }
    public var last: Composition? { previous.last?.shot }

    public mutating func record(from original: Composition, to edited: Composition,
                                reference: Composition? = nil) {
        guard original != edited else { return }
        previous.append(Change(shot: original, reference: reference))
        if previous.count > 80 { previous.removeFirst() }
        next.removeAll(keepingCapacity: true)
    }

    public mutating func undo(_ current: Composition, comparing reference: Composition) -> Change? {
        guard let value = previous.popLast() else { return nil }
        next.append(Change(shot: current, reference: value.reference == nil ? nil : reference))
        return value
    }

    public mutating func redo(_ current: Composition, comparing reference: Composition) -> Change? {
        guard let value = next.popLast() else { return nil }
        previous.append(Change(shot: current, reference: value.reference == nil ? nil : reference))
        return value
    }
}
