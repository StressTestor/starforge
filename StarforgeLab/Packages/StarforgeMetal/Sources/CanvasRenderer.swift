import CoreGraphics
import Foundation
#if compiler(<6.2)
// Xcode 16's SDK lacks Sendable on immutable MTLRenderPipelineState.
// The lock below protects the table while the compiler callbacks fill it.
@preconcurrency import Metal
#else
import Metal
#endif
import QuartzCore
import StarforgeCore
import os

public enum CanvasError: LocalizedError {
    case unavailable, pipeline, badScene, texture, encode

    public var errorDescription: String? {
        switch self {
        case .unavailable: "No Metal device available."
        case .pipeline: "Starforge couldn't compile the light shader."
        case .badScene: "Check the composition, size and lighting values."
        case .texture: "Not enough graphics memory for this canvas."
        case .encode: "The graphics processor could not finish this frame."
        }
    }
}

// Preserve the original five draws exactly. Each layer can replay its
// own seed without advancing the camera, background or subject stream.
private struct SceneStream {
    private var state: UInt64
    private let opening: Bool

    init(_ seed: Int, salt: UInt64) {
        state = UInt64(seed) ^ salt
        opening = seed == 260613
    }

    mutating func draw() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return opening ? 0 : Float(state >> 40) / 8_388_608 - 1
    }
}

// Shared with the Metal fragment function. Keep color outside the layout stream.
struct Inputs {
    var resolutionPhaseSeed: SIMD4<Float>
    var camera: SIMD4<Float>
    var tint: SIMD4<Float>
    var sky: SIMD4<Float>
    var framing: SIMD4<Float>
    var features: SIMD4<Float> // form, amount, sky, meteors
    var divider = SIMD2<Float>.zero // pixel column and pixels per point, zero for clean renders

    init(scene: SceneRecipe, width: Int, height: Int, phase: Double) {
        let art = scene.art
        let index: Float
        let tilt: Float
        let start: Float
        switch scene.subject {
        case .blackHole: (index, tilt, start) = (0, 0.19, 7)
        case .neutronStar: (index, tilt, start) = (1, -0.595, 2)
        case .lensedGalaxy: (index, tilt, start) = (2, 0.68, 19)
        case .wormhole: (index, tilt, start) = (3, -0.35, 3)
        case .ringedPlanet: (index, tilt, start) = (4, 0, 3)
        case .binaryStars: (index, tilt, start) = (5, 0, 3)
        case .supernova: (index, tilt, start) = (6, 0, 3)
        case .comet: (index, tilt, start) = (7, 0, 3)
        case .eclipse: (index, tilt, start) = (8, 0, 3)
        }
        let detail = scene.details
        let extended = index >= 4
        let salt = extended ? UInt64(index) &* 0x9e3779b97f4a7c15 : 0
        var subject = SceneStream(scene.subjectSeed, salt: salt)
        var stars = SceneStream(scene.skySeed, salt: extended ? salt ^ 0x61747261 : 0)
        var lens = SceneStream(scene.cameraSeed, salt: extended ? salt ^ 0x6c656e73 : 0)
        let grain = start + subject.draw() * 146
        let backdrop = start + stars.draw() * 146
        _ = lens.draw()
        let slant = tilt + lens.draw() * (extended ? 0.23 : 0.64) + Float(art.angle) * .pi / 180
        let radius: Float = (extended ? 1 : 1.07) + lens.draw() * (extended ? 0.105 : 0.22)
        let aspect = Float(width) / Float(height)
        // The binary, rings and shell span more than a square. Fit those
        // silhouettes in narrow frames before applying the artist's zoom.
        let span: Float = switch scene.subject {
        case .ringedPlanet: 1.74
        case .binaryStars: 1.52
        case .supernova: 1.50
        case .comet: 1.21
        default: 1
        }
        let scale = radius * min(1, aspect / span) * Float(art.zoom)
        let dx = (Float(art.panX) + lens.draw() * (extended ? 0.075 : 0.20)) * aspect
        let dy = Float(art.panY) + lens.draw() * (extended ? 0.095 : 0.22)
        let moment = detail.reverse ? -phase : phase
        let cycle = Float(moment - floor(moment)) * (2 * Float.pi)
        resolutionPhaseSeed = [Float(width), Float(height), cycle, grain]
        camera = [slant, scale, Float(exp2(art.exposure)), Float(art.glow)]
        framing = [dx, dy, index, backdrop]
        features = [Float(scene.subject.forms.firstIndex(of: detail.form) ?? 0), Float(detail.amount),
                    Float(SkyStyle.allCases.firstIndex(of: detail.sky) ?? 0), detail.meteors ? 1 : 0]
        switch scene.preset {
        case .eventHorizon:
            tint = [1, 0.264, 0.039, 0]
            sky = [0.22, 0.51, 1, 0]
        case .neonCollapse:
            tint = [1, 0.042, 0.275, 0]
            sky = [0.035, 0.73, 1, 0]
        case .coldSingularity:
            tint = [0.044, 0.52, 1, 0]
            sky = scene.subject == .lensedGalaxy ? [1, 0.37, 0.12, 0] : [0.44, 0.1, 0.7, 0]
        case .solarWound:
            tint = [1, 0.085, 0.012, 0]
            sky = [1, 0.43, 0.135, 0]
        case .deepField:
            tint = [0.47, 0.14, 1, 0]
            sky = [0.06, 0.59, 1, 0]
        }
        tint.w = scene.preset == .eventHorizon ? 0 : 1
    }
}

/// Both shots share one drawable and one clock. Each shades only its visible columns.
public struct CanvasComparison: Equatable, Sendable {
    public let reference: SceneRecipe
    public let split: Double

    public init(reference: SceneRecipe, split: Double) {
        self.reference = reference
        self.split = split
    }
}

// Frame rate, export size and loop duration don't change a poster at the same aspect and phase.
private final class PreviewKey: NSObject {
    let recipe: SceneRecipe
    let size: FrameSize

    init(_ shot: Composition) {
        recipe = shot.recipe
        size = shot.size.scaled(to: 480)
    }

    override var hash: Int { recipe.hashValue ^ size.hashValue }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PreviewKey else { return false }
        return recipe == other.recipe && size == other.size
    }
}

/// Pipeline and noise texture are immutable. Every draw owns its commands and destination.
public final class CanvasRenderer: @unchecked Sendable {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipelines: [MTLRenderPipelineState]
    private let field: MTLTexture
    private let previews = NSCache<PreviewKey, CGImage>()

    public init() throws {
        previews.totalCostLimit = 48 * 1024 * 1024
        previews.countLimit = 128
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw CanvasError.unavailable
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: shaderSource, options: nil)
        // Build once off the main actor. Submitting these together avoids nine
        // sequential compiler waits on first launch or after a shader update.
        let group = DispatchGroup()
        let results = OSAllocatedUnfairLock(initialState: [Int: Result<MTLRenderPipelineState, Error>]())
        let vertex = library.makeFunction(name: "fullScreen")
        for index in Subject.allCases.indices {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            let constants = MTLFunctionConstantValues()
            var scene = Int32(index)
            constants.setConstantValue(&scene, type: .int, index: 0)
            descriptor.fragmentFunction = try library.makeFunction(name: "drawScene", constantValues: constants)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            group.enter()
            device.makeRenderPipelineState(descriptor: descriptor) { pipeline, error in
                results.withLock { $0[index] = pipeline.map { .success($0) } ?? .failure(error ?? CanvasError.pipeline) }
                group.leave()
            }
        }
        group.wait()
        pipelines = try results.withLock { states in
            try Subject.allCases.indices.map { index in
                guard let state = states[index] else { throw CanvasError.pipeline }
                return try state.get()
            }
        }

        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: 512, height: 512, mipmapped: true)
        spec.storageMode = .shared
        spec.usage = .shaderRead
        guard let noise = device.makeTexture(descriptor: spec) else { throw CanvasError.texture }
        field = noise
        var state: UInt32 = 101
        let bytes = (0..<(512 * 512)).map { _ -> UInt8 in
            state = state &* 1664525 &+ 1013904223
            return UInt8(state >> 24)
        }
        bytes.withUnsafeBytes { raw in
            noise.replace(region: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0,
                          withBytes: raw.baseAddress!, bytesPerRow: 512)
        }
        guard let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder()
        else { throw CanvasError.encode }
        blit.generateMipmaps(for: field)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        if let error = command.error { throw error }
    }

    package func encode(_ scene: SceneRecipe, phase: Double, comparison: CanvasComparison?,
                        into texture: MTLTexture, dividerScale: Double = 0,
                        rows: Range<Int>? = nil) throws -> MTLCommandBuffer {
        guard scene.isValid, phase.isFinite else { throw CanvasError.badScene }
        if let comparison {
            guard comparison.reference.isValid, (0...1).contains(comparison.split) else { throw CanvasError.badScene }
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        // Successive export passes preserve the rows that have already been drawn.
        pass.colorAttachments[0].loadAction = (rows?.lowerBound ?? 0) == 0 ? .dontCare : .load
        pass.colorAttachments[0].storeAction = .store
        guard let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { throw CanvasError.encode }
        encoder.setFragmentTexture(field, index: 0)
        let start = Int((Double(texture.width) * (comparison?.split ?? 0)).rounded())
        func draw(_ recipe: SceneRecipe, at moment: Double, columns: Range<Int>) {
            guard !columns.isEmpty else { return }
            // Keep the full resolution in both inputs so the divider never reframes either shot.
            var inputs = Inputs(scene: recipe, width: texture.width, height: texture.height, phase: moment)
            encoder.setRenderPipelineState(pipelines[Int(inputs.framing.z)])
            if comparison != nil && dividerScale > 0 {
                inputs.divider = SIMD2(Float(start), Float(dividerScale))
            }
            encoder.setFragmentBytes(&inputs, length: MemoryLayout<Inputs>.stride, index: 0)
            if comparison != nil || rows != nil {
                encoder.setScissorRect(MTLScissorRect(x: columns.lowerBound, y: rows?.lowerBound ?? 0,
                                                      width: columns.count, height: rows?.count ?? texture.height))
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if let comparison {
            let elapsed = phase - scene.art.phase
            draw(comparison.reference, at: comparison.reference.art.phase + elapsed, columns: 0..<start)
        }
        draw(scene, at: phase, columns: start..<texture.width)
        encoder.endEncoding()
        return command
    }

    public func present(_ scene: SceneRecipe, phase: Double, comparison: CanvasComparison? = nil,
                        on drawable: CAMetalDrawable, dividerScale: Double = 0,
                        completed: (@Sendable (Bool) -> Void)? = nil,
                        displayed: (@Sendable (CFTimeInterval) -> Void)? = nil) throws {
        let command = try encode(scene, phase: phase, comparison: comparison, into: drawable.texture,
                                 dividerScale: dividerScale)
        if let displayed { drawable.addPresentedHandler { displayed($0.presentedTime) } }
        if let completed { command.addCompletedHandler { completed($0.status == .completed) } }
        command.present(drawable)
        command.commit()
    }

    /// Offscreen reads run in the exporter process or thumbnail task, never on the view's display link.
    public func pixels(_ scene: SceneRecipe, width: Int, height: Int, phase: Double,
                       comparison: CanvasComparison? = nil,
                       into destination: UnsafeMutableRawPointer, capacity: Int,
                       yieldToPreview: Bool = false) throws {
        guard (1...5000).contains(width), (1...5000).contains(height),
              capacity >= width * height * 4 else { throw CanvasError.badScene }
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        spec.storageMode = .shared
        spec.usage = .renderTarget
        guard let texture = device.makeTexture(descriptor: spec) else { throw CanvasError.texture }
        // One 4K draw can occupy the GPU across several display ticks. Give
        // the canvas a turn between bands, keeping full-frame coordinates
        // for noise, lensing and derivatives. Read back only once.
        let budget = 576 * 1024
        let band = yieldToPreview && width * height > 2 * budget ? (budget / width / 32) * 32 : height
        for y in stride(from: 0, to: height, by: band) {
            let rows = band < height ? y..<min(height, y + band) : nil
            let command = try encode(scene, phase: phase, comparison: comparison, into: texture, rows: rows)
            command.commit()
            command.waitUntilCompleted()
            if let error = command.error { throw error }
        }
        texture.getBytes(destination, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    }

    public func image(_ scene: SceneRecipe, width: Int, height: Int,
                      comparison: CanvasComparison? = nil) throws -> CGImage {
        guard (1...5000).contains(width), (1...5000).contains(height) else { throw CanvasError.badScene }
        var data = Data(count: width * height * 4)
        try data.withUnsafeMutableBytes { bytes in
            try pixels(scene, width: width, height: height, phase: scene.art.phase, comparison: comparison,
                       into: bytes.baseAddress!, capacity: bytes.count)
        }
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let provider = CGDataProvider(data: data as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 4 * width, space: colorSpace, bitmapInfo: info,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CanvasError.texture }
        return image
    }

    public func thumbnail(_ shot: Composition) throws -> CGImage {
        guard shot.isValid else { throw CanvasError.badScene }
        let key = PreviewKey(shot)
        if let frame = previews.object(forKey: key) { return frame }
        let frame = try image(key.recipe, width: key.size.width, height: key.size.height)
        previews.setObject(frame, forKey: key, cost: frame.bytesPerRow * frame.height)
        return frame
    }
}

// Python owns orchestration and file formats. Check the ABI before rendering layered recipes.
private let exportRenderer = Result { try CanvasRenderer() }

@_cdecl("starforge_cinema_version")
public func cinemaVersion() -> Int32 { 2 }

@_cdecl("starforge_render_bgra")
public func renderBGRA(
    _ json: UnsafePointer<CChar>, _ width: Int32, _ height: Int32, _ phase: Double,
    _ bytes: UnsafeMutableRawPointer, _ capacity: Int, _ message: UnsafeMutablePointer<CChar>, _ length: Int
) -> Int32 {
    autoreleasepool {
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let recipe = try decoder.decode(SceneRecipe.self, from: Data(String(cString: json).utf8))
            try exportRenderer.get().pixels(recipe, width: Int(width), height: Int(height), phase: phase,
                                            into: bytes, capacity: capacity, yieldToPreview: true)
            return 0
        } catch {
            if length > 0 { _ = error.localizedDescription.withCString { strlcpy(message, $0, length) } }
            return 1
        }
    }
}

/// Expose exactly the geometry used by the shader to the gallery scorer and manifest.
@_cdecl("starforge_layout")
public func getLayout(_ json: UnsafePointer<CChar>, _ width: Int32, _ height: Int32,
                      _ values: UnsafeMutablePointer<Float>) -> Int32 {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let scene = try? decoder.decode(SceneRecipe.self, from: Data(String(cString: json).utf8)),
          scene.isValid, width > 0, height > 0 else { return 1 }
    let inputs = Inputs(scene: scene, width: Int(width), height: Int(height), phase: 0)
    values[0] = inputs.framing.x * Float(height) / Float(width)
    values[1] = -inputs.framing.y
    values[2] = inputs.camera.x
    values[3] = inputs.camera.y
    values[4] = inputs.resolutionPhaseSeed.w
    return 0
}
