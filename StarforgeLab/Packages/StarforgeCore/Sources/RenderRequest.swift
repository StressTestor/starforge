import Foundation

public enum Preset: String, CaseIterable, Codable, Sendable {
    case eventHorizon = "event-horizon"
    case neonCollapse = "neon-collapse"
    case coldSingularity = "cold-singularity"
    case solarWound = "solar-wound"
    case deepField = "deep-field"

    public static let allNames = allCases.map(\.rawValue)
}

public enum Subject: String, CaseIterable, Codable, Sendable {
    case blackHole = "black-hole"
    case lensedGalaxy = "lensed-galaxy"
    case neutronStar = "neutron-star"
    case wormhole
    case ringedPlanet = "ringed-planet"
    case binaryStars = "binary-stars"
    case supernova = "supernova-remnant"
    case comet
    case eclipse

    public static let classic: [Subject] = [.blackHole, .lensedGalaxy, .neutronStar, .wormhole]

    public static let allNames = allCases.map(\.rawValue)
}

public enum Curator: String, CaseIterable, Codable, Sendable {
    case heuristic
    case studio

    public static let allNames = allCases.map(\.rawValue)
}

public struct RenderRequest: Codable, Sendable, Hashable {
    public var width: Int
    public var height: Int
    public var frames: Int
    public var seed: Int
    public var preset: String
    public var subject: String
    public var supersample: Int
    public var seedGallery: Int
    public var batch: Int
    public var topK: Int
    public var crossSubject: Bool
    public var studio: Bool
    public var video: Bool
    public var scalePreview: Bool
    public var curator: String
    public var art: ArtDirection?
    public var layers: SceneLayers?
    public var fps: Int?
    public var format: ExportKind?
    public var clean: Bool?

    public init(
        width: Int = 1600,
        height: Int = 2200,
        frames: Int = 42,
        seed: Int = 260613,
        preset: String = "neon-collapse",
        subject: String = "black-hole",
        supersample: Int = 1,
        seedGallery: Int = 0,
        batch: Int = 0,
        topK: Int = 0,
        crossSubject: Bool = false,
        studio: Bool = false,
        video: Bool = false,
        scalePreview: Bool = false,
        curator: String = "heuristic"
    ) {
        self.width = width
        self.height = height
        self.frames = frames
        self.seed = seed
        self.preset = preset
        self.subject = subject
        self.supersample = supersample
        self.seedGallery = seedGallery
        self.batch = batch
        self.topK = topK
        self.crossSubject = crossSubject
        self.studio = studio
        self.video = video
        self.scalePreview = scalePreview
        self.curator = curator
    }

    public var previewSize: FrameSize {
        let canvas = FrameSize(width, height)
        guard scalePreview && canvas.isValid else { return canvas }
        let longEdge = art?.look == "cinema" ? 960.0 : 900.0
        let scale = min(1, max(longEdge / Double(max(width, height)), 64 / Double(min(width, height))))
        return FrameSize(Int((Double(width) * scale).rounded(.toNearestOrEven)),
                         Int((Double(height) * scale).rounded(.toNearestOrEven)))
    }

    public func validated() throws -> RenderRequest {
        try Self.require((64...5000).contains(width), "width must be 64...5000")
        try Self.require((64...5000).contains(height), "height must be 64...5000")
        let maxFrames = art?.look == "cinema" ? 360 : 180
        try Self.require((2...maxFrames).contains(frames), "Use 2 to \(maxFrames) frames or a lower frame rate.")
        try Self.require((1...3).contains(supersample), "supersample must be 1...3")
        try Self.require(max(width, height) * supersample <= 5000, "Reduce the supersample factor or canvas size.")
        try Self.require((0...9_007_199_254_740_991).contains(seed), "Seed is out of range.")
        try Self.require((1...60).contains(fps ?? 24), "Choose a frame rate from 1 to 60.")
        try Self.require(art?.isValid != false, "Camera or light settings are out of range.")
        let kind = format ?? (video ? .video : .gif)
        if kind == .gif || kind == .video {
            try Self.require((fps ?? 24) <= 50, "Use at most 50 fps for GIFs.")
            let preview = previewSize
            try Self.require(preview.width * preview.height * frames <= 240_000_000,
                             "Reduce the GIF size or export an MP4.")
        }
        try Self.require((0...128).contains(seedGallery), "Use up to 128 seeds.")
        try Self.require((0...512).contains(batch), "Use up to 512 candidates.")
        try Self.require((0...batch).contains(topK), "Top K must fit in the batch.")
        try Self.require(batch > 0 || !(crossSubject || studio), "Choose a batch size to explore the Studio.")
        try Self.require(Preset.allNames.contains(preset), "unknown preset: \(preset)")
        guard let scene = Subject(rawValue: subject) else { throw ValidationError("Unknown subject: \(subject)") }
        try Self.require(art?.look == "cinema" || (Subject.classic.contains(scene) && layers == nil),
                         "This composition needs the Cinema renderer.")
        try Self.require(layers?.isValid(for: scene) != false, "Incompatible scene settings.")
        try Self.require(Curator.allNames.contains(curator), "unknown curator: \(curator)")
        return self
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw ValidationError(message)
        }
    }

    public struct ValidationError: LocalizedError, Equatable, Sendable {
        public let message: String

        public init(_ message: String) {
            self.message = message
        }

        public var errorDescription: String? { message }
    }
}

public struct RenderRecord: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let request: RenderRequest
    public let manifest: Manifest
    public let outputDirectory: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        request: RenderRequest,
        manifest: Manifest,
        outputDirectory: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.request = request
        self.manifest = manifest
        self.outputDirectory = outputDirectory
        self.createdAt = createdAt
    }
}
