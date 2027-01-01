import Foundation
import ImageIO
import Metal
import QuartzCore
import StarforgeCore
import StarforgeEngine
import StarforgeMetal
import StarforgePersistence
import os

enum CanvasChecks {
    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw CheckFailure(message) }
    }

    static func run() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Starforge checks \(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }

        try validateCommands()
        try await checkPersistence(root)
        try await checkOutputSafety(root)
        try await checkProgressAndCancellation(root)
        if ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1" {
            try await checkRenderedPixels(root)
        }
    }

    private static func validateCommands() throws {
        var value = Composition()
        let start = value
        var undo = EditHistory()
        value.recipe.preset = .coldSingularity
        value.recipe.art.angle = 18
        value.recipe.art.panY = -0.25
        value.recipe.art.panX = 0.22
        value.recipe.art.phase = 0.8
        value.recipe.art.glow = 1.42
        value.recipe.art.exposure = -0.91
        value.recipe.art.zoom = 1.7
        undo.record(from: start, to: value)
        try check(undo.undo(value, comparing: start)?.shot == start && undo.redo(start, comparing: start)?.shot == value,
                  "Undo must restore both seed and camera")
        let variant = value.variation(1)
        try check(value.recipe.seed != variant.recipe.seed && value.recipe.art == variant.recipe.art,
                  "Trying a seed must not edit the original camera")
        try check(FrameSize(960,540).ratio == "16:9" && FrameSize(1080,1920).scaled(to: 960) == FrameSize(540,960),
                  "Aspect scaling")
        for format in ExportKind.allCases {
            let job = value.request(format, longEdge: 960)
            let args = try ArgumentBuilder.arguments(for: job, outputDirectory: URL(fileURLWithPath: "/tmp/not used"))
            try check(args.contains("--clean") && args.contains("--progress") &&
                      args.contains("--pan-y=-0.25") && args.contains("--pan-x=0.22") && args.contains("--phase=0.8")
                      && args.contains("96") && args.contains("24") && args.contains("cinema"), "Movie settings")
            let flags = args.filter { ["--still", "--movie", "--video"].contains($0) }
            try check(flags == (format == .gif ? [] : ["--" + format.rawValue]), "Mutually exclusive export format")
        }
        var invalid = RenderRequest()
        invalid.studio = true
        try check((try? invalid.validated()) == nil, "Reject a Studio without a batch")
        invalid = value.request(.gif, longEdge: 3840)
        try check((try? invalid.validated()) == nil, "GIF size validation")
        invalid = value.request(.movie, longEdge: 3840)
        try check((try? invalid.validated()) != nil, "Streaming MP4 has no GIF budget")
        let smooth = value.request(.movie, movieFPS: 60)
        try check(try smooth.validated().frames == 240 && smooth.fps == 60, "4s high frame rate export")
        invalid = smooth
        invalid.format = .gif
        try check((try? invalid.validated()) == nil, "A GIF cannot use the movie-only rate")
    }

    private static func checkPersistence(_ root: URL) async throws {
        let store = LibraryStore(root: root)
        var (library, history) = try await store.load()
        try check(history.isEmpty, "New library is empty")
        let edit = Composition.opening(.neutronStar).variation(4)
        library.remember(edit)
        library.pins = [edit]
        library.reference = edit
        library.remember(.opening(.wormhole))
        try await store.save(library)
        let restored = try await LibraryStore(root: root).load().0
        try check(restored.pins == [edit] && restored.reference == edit && restored.last(.neutronStar) == edit,
                  "Persist saved compositions and per-subject state")
        let session = root.appendingPathComponent("Canvas/studio-v2.json")
        let damaged = Data("unrecognized data".utf8)
        try damaged.write(to: session)
        let recovery = LibraryStore(root: root)
        try check((try? await recovery.load()) == nil, "Damaged index must not load")
        do {
            try await recovery.save(StudioLibrary())
            throw CheckFailure("Damaged index overwritten")
        } catch is CocoaError {}
        try check(try Data(contentsOf: session) == damaged, "Prior index is safe")
    }

    private static func checkOutputSafety(_ root: URL) async throws {
        let service = RenderService()
        let keep = root.appendingPathComponent("keep-existing.txt")
        let contents = Data("keep".utf8)
        try contents.write(to: keep, options: .withoutOverwriting)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        let request = RenderRequest(width: 96, height: 96, frames: 2)
        for url in [root, keep, link] {
            do {
                _ = try await service.render(request, into: url) { _ in }
                throw CheckFailure("RenderService accepted an occupied path")
            } catch EngineError.validation {}
        }
        try check(try Data(contentsOf: keep) == contents, "Existing file was overwritten")
        let empty = root.appendingPathComponent("empty folder")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
        let record = try await service.render(request, into: empty) { _ in }
        try check(record.manifest.width == 96, "Render to an empty folder with spaces")
        let store = HistoryStore(indexURL: root.appendingPathComponent("history-test.json"))
        try store.save([record])
        try check(try store.load().first?.manifest == record.manifest, "Round trip completed export")
        let profile = root.appendingPathComponent("test profile")
        let oldIndex = profile.appendingPathComponent("history.json")
        try HistoryStore(indexURL: oldIndex).save([record])
        let oldBytes = try Data(contentsOf: oldIndex)
        let current = LibraryStore(root: profile)
        try check(try await current.load().1.isEmpty, "Do not mix the two export indexes")
        try check(try await current.legacyRecords().first?.id == record.id, "Read earlier export history")
        try await current.save(StudioLibrary(), exports: [record])
        try check(try Data(contentsOf: oldIndex) == oldBytes, "Never rewrite earlier export history")
    }

    private static func checkProgressAndCancellation(_ root: URL) async throws {
        let parent = root.appendingPathComponent("cancel")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        let folder = OutputLayout.freshRenderDirectory(in: parent)
        let (stream, events) = AsyncStream.makeStream(of: Int.self)
        let task = Task {
            defer { events.finish() }
            return try await RenderService().render(RenderRequest(width: 480, height: 270, frames: 100), into: folder) {
                if case .progress(let percent, _) = $0 { events.yield(percent) }
            }
        }
        var progress = [Int]()
        let start = CACurrentMediaTime()
        for await percent in stream {
            progress.append(percent)
            if percent >= 16 { task.cancel(); break }
        }
        do {
            _ = try await task.value
            throw CheckFailure("Cancellation arrived too late or failed to reach the renderer")
        } catch EngineError.cancelled {}
        try check(progress.count >= 3 && progress == progress.sorted(), "Progress must arrive before completion")
        try check(try FileManager.default.contentsOfDirectory(atPath: parent.path).isEmpty,
                  "Cancellation left files behind")
        print("Observed progress and cancelled mid-frame after \(Int((CACurrentMediaTime()-start)*1000)) ms")
    }

    private static func checkRenderedPixels(_ root: URL) async throws {
        let renderer = try CanvasRenderer()
        var shot = Composition.opening(.wormhole).variation(7)
        shot.size = FrameSize(640, 360)
        shot.recipe.art.panX = 0.13
        shot.recipe.art.panY = -0.06
        shot.recipe.art.angle = 14
        shot.recipe.art.glow = 0.89
        shot.recipe.art.exposure = 0.08
        shot.recipe.art.zoom = 1.12
        shot.recipe.art.phase = 0.47
        let folder = OutputLayout.freshRenderDirectory(in: root)
        let record = try await RenderService().render(shot.request(.still), into: folder) { _ in }
        try check(Composition(manifest: record.manifest) == shot, "Camera and phase round trip")
        let metadata = try Manifest.decode(from: Manifest.encode(record.manifest))
        try check(metadata == record.manifest, "Cinema manifest round trip")
        var short = shot
        short.seconds = 1.75
        short.recipe.art.panY = -1e-5
        let shortFolder = OutputLayout.freshRenderDirectory(in: root)
        let shortRecord = try await RenderService().render(short.request(.still), into: shortFolder) { _ in }
        try check(Composition(manifest: shortRecord.manifest) == short, "Preserve fractional recipe durations")
        try check(shortRecord.manifest.frames == 42 && shortRecord.manifest.fps == 24, "Exact recipe time base")
        let poster = folder.appendingPathComponent("starforge_poster.png")
        guard let source = CGImageSourceCreateWithURL(poster as CFURL, nil),
              let exported = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CheckFailure("Missing export image")
        }
        let preview = try renderer.image(shot.recipe, width: shot.size.width, height: shot.size.height)
        let pixels = try rgba(preview)
        try check(try rgba(exported) == pixels, "Metal preview differs from the native PNG")
        var layered = Composition.opening(.ringedPlanet)
        layered.size = FrameSize(360, 640)
        layered.recipe.details.form = .steep
        layered.recipe.details.sky = .nebula
        layered.recipe.details.amount = -0.25
        layered.recipe.details.meteors = true
        layered.recipe.details.reverse = true
        layered.recipe.details.cameraSeed = 0
        layered.recipe.details.subjectSeed = 12_345_678
        layered.recipe.details.skySeed = SceneRecipe.seeds.upperBound
        let destination = OutputLayout.freshRenderDirectory(in: root)
        let result = try await RenderService().render(layered.request(.still), into: destination) { _ in }
        try check(result.manifest.recipeVersion == 2 && Composition(manifest: result.manifest) == layered,
                  "A layered frame must survive a real export and reopen")
        let rendered = destination.appendingPathComponent("starforge_poster.png")
        guard let image = CGImageSourceCreateWithURL(rendered as CFURL, nil),
              let png = CGImageSourceCreateImageAtIndex(image, 0, nil) else { throw CheckFailure("Missing layered PNG") }
        let portrait = try renderer.image(layered.recipe, width: layered.size.width, height: layered.size.height)
        try check(try rgba(png) == rgba(portrait), "Layered export differs from the portrait canvas")
        let card = try renderer.thumbnail(shot)
        var resized = shot
        resized.size = .landscape
        resized.seconds = 3
        try check(try renderer.thumbnail(resized) === card, "Reuse thumbnails at the same aspect and phase")
        resized.recipe.art.phase += 0.1
        try check(try renderer.thumbnail(resized) !== card, "A different frame needs a fresh preview")
        resized = shot
        resized.size = FrameSize(1080, 1920)
        try check(try renderer.thumbnail(resized).height == 480, "A portrait must not reuse landscape pixels")
        try checkComparison(renderer)
        try checkExportBands(renderer)
        for subject in Subject.allCases {
            var sample = Composition.opening(subject).recipe
            sample.art.phase = 0
            let first = try rgba(renderer.image(sample, width: 320, height: 180))
            sample.art.phase = 1
            try check(try rgba(renderer.image(sample, width: 320, height: 180)) == first, "\(subject) loop seam")
            sample.art.phase = 0.5
            try check(try rgba(renderer.image(sample, width: 320, height: 180)) != first, "\(subject) static loop")
        }
        print("Metal preview and exported PNG match at every pixel. All \(Subject.allCases.count) subjects animate and loop.")
    }

    // Exercise a partial final band, non-square derivatives and the 4K
    // portrait path that used to monopolize the GPU during playback.
    private static func checkExportBands(_ renderer: CanvasRenderer) throws {
        var shot = Composition.opening(.supernova).recipe
        shot.details.form = .torn
        shot.details.sky = .nebula
        shot.details.meteors = true
        shot.art.angle = 43
        for (width, height) in [(1943, 1057), (2160, 3840)] {
            func render(_ yielding: Bool) throws -> Data {
                var bytes = Data(count: width * height * 4)
                try bytes.withUnsafeMutableBytes { buffer in
                    try renderer.pixels(shot, width: width, height: height, phase: 0.37,
                                        into: buffer.baseAddress!, capacity: buffer.count,
                                        yieldToPreview: yielding)
                }
                return bytes
            }
            try check(try render(false) == render(true), "Export bands changed the image at \(width) × \(height)")
        }
    }

    private static func checkComparison(_ renderer: CanvasRenderer) throws {
        let reference = Composition.opening(.lensedGalaxy).recipe
        var scene = Composition.opening(.blackHole).variation(7).recipe
        scene.art.phase = 0.91
        let w = 413, h = 231
        let a = try rgba(renderer.image(reference, width: w, height: h))
        let b = try rgba(renderer.image(scene, width: w, height: h))
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        spec.usage = .renderTarget
        spec.storageMode = .shared
        guard let live = renderer.device.makeTexture(descriptor: spec) else { throw CanvasError.texture }
        for split in [0.0, 0.35, 0.5, 1.0] {
            let wipe = CanvasComparison(reference: reference, split: split)
            let actual = try rgba(renderer.image(scene, width: w, height: h, comparison: wipe))
            let end = Int((Double(w) * split).rounded()) * 4
            var expected = b
            for row in 0..<h {
                let start = row * w * 4
                expected[start..<(start + end)] = a[start..<(start + end)]
            }
            try check(actual == expected, "The wipe changed pixels at split \(split)")
            // Verify the visible handle shares the exact scissor boundary, also at the edges.
            let command = try renderer.encode(scene, phase: scene.art.phase, comparison: wipe,
                                              into: live, dividerScale: 2)
            command.commit()
            command.waitUntilCompleted()
            if let error = command.error { throw error }
            let column = min(end / 4, w - 1)
            var pixel = [UInt8](repeating: 0, count: 4)
            live.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(column, h / 2, 1, 1), mipmapLevel: 0)
            try check(pixel.prefix(3).allSatisfy { $0 == 255 }, "Live handle missed column \(column)")
        }
        print("Compare preserves every pixel on both sides, including at the edges.")
    }

    private static func rgba(_ image: CGImage) throws -> Data {
        var data = Data(count: image.width * image.height * 4)
        try data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw CheckFailure("RGBA readback failed") }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return data
    }

    /// Exercise the view encoder at 60 Hz, with a moving split and animated light.
    /// A private texture excludes readback. These are GPU timings, not display timestamps.
    static func pace(width: Int, height: Int) throws {
        let renderer = try CanvasRenderer()
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        spec.usage = .renderTarget
        spec.storageMode = .private
        guard let texture = renderer.device.makeTexture(descriptor: spec) else { throw CanvasError.texture }
        let a = Composition.opening(.lensedGalaxy).recipe
        var b = Composition.opening(.blackHole).recipe
        var gpu = [Double](), elapsed = [Double]()
        let start = CACurrentMediaTime()
        for i in 0..<252 {
            let due = start + Double(i)/60
            let delay = due - CACurrentMediaTime()
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            let phase = Double(i % 240)/240
            let offset = sin(2 * .pi * phase)
            let comparison = CanvasComparison(reference: a, split: 0.5 + 0.4 * offset)
            b.art.exposure = 0.5 * offset
            let submitted = CACurrentMediaTime()
            let command = try renderer.encode(b, phase: phase, comparison: comparison, into: texture, dividerScale: 2)
            command.commit()
            command.waitUntilCompleted()
            if let error = command.error { throw error }
            if i >= 12 {
                elapsed.append((CACurrentMediaTime() - submitted) * 1000)
                gpu.append((command.gpuEndTime - command.gpuStartTime) * 1000)
            }
        }
        for (name, values) in [("GPU", gpu), ("Submit to completion", elapsed)] {
            let times = values.sorted()
            print(String(format: "%@ %dx%d 240 paced frames p50 %.2f ms p95 %.2f ms max %.2f ms · %d over 16.67 ms",
                         name, width, height, (times[119] + times[120]) / 2, times[227], times[239],
                         times.filter { $0 > 1000.0 / 60 }.count))
        }
    }

    static func benchmark() async throws {
        let start = CACurrentMediaTime()
        let renderer = try CanvasRenderer()
        _ = try renderer.image(Composition().recipe, width: 1920, height: 1080)
        print(String(format: "%@ first 1080p offscreen frame %.2f ms", renderer.device.name, 1000*(CACurrentMediaTime()-start)))
        for subject in Subject.allCases {
            for (width, height) in [(320, 440), (1920, 1080)] {
                var shot = Composition.opening(subject)
                var samples = [Double]()
                for index in -6..<120 {
                    shot.recipe.art.phase = Double(index+6)/126
                    let started = CACurrentMediaTime()
                    _ = try autoreleasepool { try renderer.image(shot.recipe, width: width, height: height) }
                    if index >= 0 { samples.append((CACurrentMediaTime()-started)*1000) }
                }
                samples.sort()
                print(String(format: "%@ %dx%d 120 offscreen frames median %.2f ms p95 %.2f ms max %.2f ms",
                             subject.rawValue, width, height, (samples[59]+samples[60])/2, samples[113], samples[119]))
            }
        }
        try benchmarkComparison(renderer)
    }

    private static func benchmarkComparison(_ renderer: CanvasRenderer) throws {
        var a = Composition.opening(.neutronStar).recipe
        var b = Composition.opening(.blackHole).recipe
        for (width, height) in [(1920, 1080), (2560, 1440), (3840, 2160)] {
            for separate in [true, false] {
                var samples = [Double]()
                for index in -6..<120 {
                    a.art.phase = Double(index + 6) / 126
                    b.art.phase = a.art.phase
                    let comparison = CanvasComparison(reference: a, split: a.art.phase)
                    let started = CACurrentMediaTime()
                    try autoreleasepool {
                        if separate { _ = try renderer.image(a, width: width, height: height) }
                        _ = try renderer.image(b, width: width, height: height, comparison: separate ? nil : comparison)
                    }
                    if index >= 0 { samples.append((CACurrentMediaTime() - started) * 1000) }
                }
                samples.sort()
                print(String(format: "%@ %dx%d 120 offscreen pairs median %.2f ms p95 %.2f ms max %.2f ms",
                             separate ? "Separate" : "Compare", width, height,
                             (samples[59] + samples[60])/2, samples[113], samples[119]))
            }
        }
    }
}
