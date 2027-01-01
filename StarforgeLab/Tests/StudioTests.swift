import Foundation
import Observation
import os
import StarforgeCore
import StarforgePersistence
import SwiftUI
import Testing
@testable import StarforgeLab

// These tests exercise the actual editor state machine without opening a window or the user's library.
@MainActor
struct StudioTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1"))
    func sheetsFitTheSmallEditor() {
        @discardableResult
        func measure(_ name: String, _ view: some View) -> CGSize {
            let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
            let size = host.fittingSize
            print("Sheet \(name) fits at \(size)")
            #expect(size.height > 100 && size.height <= 610)
            #expect(size.width > 180 && size.width < 935)
            return size
        }
        let studio = Studio()
        studio.current.recipe.seed = 9_007_199_254_740_991
        studio.hasFFmpeg = true
        var heights = Set<CGFloat>()
        for format in ExportKind.allCases {
            studio.lastKind = format
            heights.insert(measure(format.rawValue, ExportSheet(studio: studio)).height)
        }
        // A resized sheet can keep its old origin and cut off the preview on macOS.
        #expect(heights.count == 1)
        studio.hasFFmpeg = false
        studio.lastKind = .movie
        measure("movie without encoder", ExportSheet(studio: studio))
        studio.hasMovieWriter = true
        let native = ExportKind.allCases.map { kind in
            studio.lastKind = kind
            return measure("native " + kind.rawValue, ExportSheet(studio: studio)).height
        }
        #expect(Set(native).count == 1)
        measure("search", SearchSheet(studio: studio, classic: false))
        measure("classic", SearchSheet(studio: studio, classic: true))
        measure("classic with search and movie", SearchSheet(studio: studio, classic: true,
                                                            classicSearch: true, kind: .video))
        measure("size", SizeSheet(studio: studio))
        measure("scenes", SceneBrowser(studio: studio))
        studio.moreVariations()
        measure("variations", SceneBrowser(studio: studio))
        measure("locks", LockPanel(studio: studio))
        measure("picks", PicksSheet(studio: studio, selection: .init(shots: [studio.current], record: nil)))
        measure("shortcuts", ShortcutsSheet())
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1"))
    func unreadableLibraryStaysIntact() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("Starforge recovery \(UUID())")
        let folder = root.appendingPathComponent("Canvas")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let previous = folder.appendingPathComponent("studio-v1.json")
        let original = Data("incomplete library".utf8)
        try original.write(to: previous, options: .withoutOverwriting)
        let studio = Studio(storage: LibraryStore(root: root))
        await studio.start()
        #expect(!studio.writable && studio.error != nil)
        studio.change { $0.recipe.art.exposure = 0.8 }
        studio.saveComposition()
        #expect(studio.notice == "Kept for this session only")
        await studio.finish()
        #expect(try Data(contentsOf: previous) == original)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1"))
    func searchPickExportAndReopen() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("Starforge workflow \(UUID())")
        let output = root.appendingPathComponent("Only test exports")
        try files.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let studio = Studio(storage: LibraryStore(root: root))
        await studio.start()
        try #require(studio.renderer != nil && studio.error == nil)
        studio.library.destination = output
        studio.change {
            $0.size = FrameSize(640, 360)
            $0.recipe.art.panX = 0.15
            $0.recipe.art.phase = 0.73
        }
        let initial = studio.current
        studio.export(initial.request(.gif), name: "Cancel")
        try await waitForExport(in: studio, cancelAt: 20)
        #expect(studio.completed == nil && studio.error == nil && studio.exports.isEmpty)
        #expect(try files.contentsOfDirectory(atPath: output.path).isEmpty)

        var search = initial.request(.still)
        search.batch = 20
        search.topK = 6
        search.curator = "studio"
        search.studio = true
        search.crossSubject = true
        studio.export(search, name: "Search")
        try await waitForExport(in: studio)
        let record = try #require(studio.completed)
        studio.review(record)
        let review = try #require(studio.reviewing)
        #expect(review.shots.count == 20)
        #expect(review.shots.first == Composition(manifest: record.manifest))
        #expect(studio.current == initial)

        let last = try #require(review.shots.last)
        #expect(last.recipe.seed != record.manifest.selectedSeed)
        #expect(last.recipe.art == initial.recipe.art)
        studio.open(last)
        studio.saveComposition()
        studio.export(last.request(.still), name: "Chosen")
        // Edits made before the worker starts must never change what it writes.
        studio.change { $0.recipe.art.angle += 17 }
        try await waitForExport(in: studio)
        await studio.finish()
        let (library, exports) = try await LibraryStore(root: root).load()
        #expect(library.pins == [last])
        #expect(library.active == studio.current && studio.current != last)
        #expect(exports.count == 2)
        let saved = try #require(exports.first)
        #expect(Composition(manifest: saved.manifest) == last)
        let url = URL(fileURLWithPath: saved.outputDirectory).appendingPathComponent("manifest.json")
        guard case .frame(let opened) = try RecipeDocument.decode(Data(contentsOf: url)) else {
            Issue.record("Expected a single selected scene")
            return
        }
        #expect(opened == last)
    }

    private func waitForExport(in studio: Studio, cancelAt percent: Int? = nil) async throws {
        let start = ContinuousClock.now
        var previous = start
        var intervals: [Duration] = []
        var stages: [Int] = []
        while let progress = studio.progress {
            if let percent, progress.percent >= percent, !progress.cancelling { studio.cancelExport() }
            stages.append(progress.percent)
            if start.duration(to: .now) > .seconds(45) {
                await studio.finish()
                throw CocoaError(.userCancelled)
            }
            try await Task.sleep(for: .milliseconds(10), tolerance: .milliseconds(1))
            let now = ContinuousClock.now
            intervals.append(previous.duration(to: now))
            previous = now
        }
        #expect(stages == stages.sorted())
        #expect(stages.count > 1)
        if let percent { #expect(stages.contains { $0 >= percent }) }
        if let largest = intervals.max() {
            print("Editor job \(start.duration(to: .now)), \(intervals.count) main actor samples, largest gap \(largest)")
        }
    }

    @Test func frameProgressDoesNotInvalidateJobAvailability() {
        let studio = Studio()
        let job = ProgressState(name: "Veil")
        studio.progress = job
        let availability = OSAllocatedUnfairLock(initialState: 0)
        let updates = OSAllocatedUnfairLock(initialState: 0)
        _ = withObservationTracking { studio.progress != nil } onChange: {
            availability.withLock { $0 += 1 }
        }
        _ = withObservationTracking { studio.progress?.percent } onChange: {
            updates.withLock { $0 += 1 }
        }
        job.percent = 19
        job.stage = "Frame 14 of 240"
        #expect(updates.withLock { $0 } == 1)
        #expect(availability.withLock { $0 } == 0)
        studio.progress = nil
        #expect(availability.withLock { $0 } == 1)
    }

    @Test func bundledWriterEnablesMP4WithoutOfferingWebM() {
        let studio = Studio()
        #expect(studio.canExport(.still) && studio.canExport(.gif))
        #expect(!studio.canExport(.movie) && !studio.canExport(.video))
        studio.hasMovieWriter = true
        #expect(studio.canExport(.movie) && !studio.canExport(.video))
        studio.hasFFmpeg = true
        #expect(ExportKind.allCases.allSatisfy { studio.canExport($0) })
    }

    @Test func pinnedFramesRetainCameraAndTiming() throws {
        let document = """
        {"project":"starforge-pins","recipe_version":1,"width":1080,"height":1920,
         "frames":240,"fps":60,"art":{"look":"cinema","angle":32,"pan_x":0.16,"pan_y":-0.11,
         "glow":1.1,"phase":0.3,"zoom":1.15,"exposure":-0.2},
         "pins":[{"subject":"neutron-star","preset":"event-horizon","seed":192},
                 {"subject":"wormhole","preset":"deep-field","seed":85333}]}
        """
        let imported = try RecipeDocument.decode(Data(document.utf8))
        guard case .pins(let shots) = imported, shots.count == 2 else {
            Issue.record("Expected two imported Studio pins")
            return
        }
        #expect(shots[1].recipe.art == shots[0].recipe.art)
        #expect(shots[1].recipe.subject == .wormhole && shots[1].recipe.seed == 85333)
        #expect(shots[1].recipe.art.panX == 0.16 && shots[0].size == FrameSize(1080, 1920))
        #expect(shots[0].seconds == 4 && shots[0].frameCount == 240)
        #expect(shots[0].request(.gif).frames == 96)
        for bad in ["-1", "10000000000000000"] {
            let invalid = document.replacingOccurrences(of: "85333", with: bad)
            #expect(throws: (any Error).self) { try RecipeDocument.decode(Data(invalid.utf8)) }
        }
    }

    @Test func previewCandidatesAreNonDestructive() {
        let studio = Studio()
        let initial = studio.current
        studio.navigate(to: .compare)
        #expect(studio.comparison.recipe.preset != initial.recipe.preset)
        #expect(studio.comparison.recipe.art == initial.recipe.art)
        studio.navigate(to: .canvas)
        studio.change {
            $0.recipe.art.zoom = 1.37
            $0.recipe.art.angle = 12
            $0.recipe.art.panX = 0.24
            $0.recipe.art.phase = 0.64
        }
        let source = studio.current
        studio.moreVariations()
        let first = Set(studio.variants)
        studio.moreVariations()
        #expect(studio.variants.count == 8)
        #expect(first.isDisjoint(with: studio.variants))
        #expect(studio.variants.allSatisfy {
            let art = $0.recipe.art
            return art.zoom == 1.37 && art.angle == 12 && art.panX == 0.24 && art.phase == 0.64
                && $0.recipe.cameraSeed == source.recipe.cameraSeed
        })
        studio.navigate(to: .compare)
        #expect(studio.comparison == initial)
        studio.navigate(to: .library)
        studio.navigate(to: .canvas)
        studio.show(.search)
        #expect(studio.current == source)
    }

    @Test func undoCoalescesDraggingAndPaletteChangesKeepTheFrame() {
        let studio = Studio()
        let original = studio.current
        studio.beginChange()
        for x in 1...200 { studio.current.recipe.art.panX = Double(x) / 300 }
        studio.endChange()
        let moved = studio.current
        studio.change { $0.recipe.preset = .coldSingularity }
        #expect(studio.current.recipe.art == moved.recipe.art)
        #expect(studio.current.recipe.seed == moved.recipe.seed)
        studio.undo()
        #expect(studio.current == moved)
        studio.undo()
        #expect(studio.current == original)
        #expect(!studio.edits.canUndo)
        studio.redo()
        #expect(studio.current == moved)
        studio.change { $0.size = FrameSize(1080, 1920) }
        #expect(studio.current.recipe == moved.recipe)
        #expect(!studio.edits.canRedo)
    }

    @Test func saveIsIdempotentAndRememberEachScene() {
        let studio = Studio()
        studio.change { $0.recipe.seed = 401 }
        studio.saveComposition()
        studio.saveComposition()
        let saved = studio.current
        #expect(studio.library.pins == [saved])
        studio.chooseSubject(.neutronStar)
        studio.change { $0.recipe.art.exposure = 1.2 }
        let second = studio.current
        studio.chooseSubject(.blackHole)
        #expect(studio.current == saved)
        studio.chooseSubject(.neutronStar)
        #expect(studio.current == second)
        studio.open(saved, compare: true)
        #expect(studio.current == second && studio.comparison == saved)
        studio.swap()
        #expect(studio.current == saved && studio.comparison == second)
        studio.undo()
        #expect(studio.current == second && studio.comparison == saved)
        studio.redo()
        #expect(studio.current == saved && studio.comparison == second)
    }

    @Test func steppingAndMovieRatesKeepTheLoopDuration() {
        let studio = Studio()
        studio.change { $0.seconds = 1.75; $0.recipe.art.phase = 0 }
        studio.step(-1)
        #expect(studio.current.recipe.art.phase == 41.0 / 42)
        studio.step(1)
        #expect(studio.current.recipe.art.phase == 0)
        let motion = Playback(started: 100)
        #expect(motion.phase(studio.current, at: 100.875) == 0.5)
        #expect(motion.phase(studio.current, at: 101.75) == 0)
        let shot = studio.current
        #expect(shot.request(.movie, movieFPS: 60).frames == 105)
        #expect(shot.request(.gif).frames == 42)
        #expect(studio.current == shot)
    }

    @Test func dividerSharesOnePositionWithTheRenderedSplit() throws {
        let studio = Studio()
        studio.navigate(to: .compare)
        let before = studio.current
        let reference = studio.referenceFrame
        studio.moveDivider(to: 900, width: 1200)
        var stage = Stage(studio: studio, size: CGSize(width: 1200, height: 675), comparison: studio.wipe)
        #expect(stage.animatableData == 0.75)
        stage.animatableData = 0.625
        #expect(stage.comparison?.split == 0.625)
        #expect(stage.comparison?.reference == reference.recipe)
        #expect(studio.split == 0.75)
        studio.moveDivider(to: 100, width: 0)
        #expect(studio.split == 0.75)
        studio.moveDivider(to: -1, width: 1200)
        #expect(studio.split == 0)
        studio.moveDivider(to: 1400, width: 1200)
        #expect(studio.split == 1)
        studio.navigate(to: .canvas)
        studio.moveDivider(to: 200, width: 1200)
        #expect(studio.split == 1)
        #expect(studio.referenceFrame == reference && studio.current == before)
    }

    @Test func comparisonKeepsTimeWithoutChangingTheSavedReference() throws {
        let studio = Studio()
        studio.change { $0.recipe.art.phase = 0.25 }
        var pin = Composition.opening(.neutronStar)
        pin.recipe.art.phase = 0.75
        studio.open(pin, compare: true)
        #expect(studio.wipe?.reference == pin.recipe)
        studio.change { $0.recipe.art.phase = 0.625 }
        let paused = try #require(studio.wipe?.reference)
        #expect(paused.art.phase == 0.125)
        #expect(studio.library.reference == pin)
        studio.step(1)
        #expect(abs(studio.referenceFrame.recipe.art.phase - (0.125 + 1.0 / 96)) < 1e-9)
        studio.step(-1)
        let right = studio.current
        studio.swap()
        #expect(studio.current.recipe == paused)
        #expect(studio.referenceFrame == right)
        studio.undo()
        #expect(studio.current == right)
        #expect(studio.referenceFrame.recipe == paused)
        studio.navigate(to: .canvas)
        #expect(studio.wipe == nil)
    }

    @Test func highDensityMotionKeepsShapeAndRestoresNativeResolution() {
        for size in [CGSize(width: 1810, height: 1018), CGSize(width: 2440, height: 1372)] {
            #expect(PreviewSurface.resolution(size, interactive: true) == size)
        }
        for size in [CGSize(width: 3840, height: 2160), CGSize(width: 3000, height: 3500)] {
            let motion = PreviewSurface.resolution(size, interactive: true)
            #expect(abs(motion.width / motion.height - size.width / size.height) < 0.001)
            #expect(motion.width * motion.height < 3_690_000)
            #expect(PreviewSurface.resolution(size, interactive: false) == size)
        }
    }

    @Test func displayTimingsCountOnlyDistinctPresentations() {
        var sample = PresentationSample()
        for time in [42.0, 0, 42.05, 42.05, 42.02, .nan] { sample.record(time) }
        #expect(sample.callbacks == 6)
        #expect(sample.intervals.map { Int($0.rounded()) } == [20, 30])
    }

    @Test func lockPopoverTakesPrecedenceOverTheStripAndBrowser() {
        let studio = Studio()
        studio.showFeatured()
        studio.lockPopover = .strip
        studio.toggleLock(.subject)
        #expect(studio.escapeTarget == .locks)
        studio.lockPopover = nil
        #expect(studio.escapeTarget == .scenes && studio.showingFeatured)
        studio.moreVariations()
        let batch = studio.variants
        studio.lockPopover = .strip
        studio.show(.browser)
        #expect(studio.lockPopover == nil && studio.escapeTarget == nil)
        studio.lockPopover = .browser
        #expect(studio.escapeTarget == .locks)
        studio.panel = nil
        #expect(studio.lockPopover == nil && studio.escapeTarget == .scenes)
        studio.lockPopover = .strip
        studio.focused = true
        #expect(studio.lockPopover == nil && studio.escapeTarget == .exitFocus)
        #expect(studio.variants == batch && studio.variationOptions.locked.contains(.subject))
    }

    @Test func escapeLeavesOneLayerAtATime() {
        let studio = Studio()
        let shot = studio.current
        #expect(studio.escapeTarget == nil)
        studio.navigate(to: .compare)
        #expect(studio.escapeTarget == .canvas)
        studio.focused = true
        #expect(studio.escapeTarget == .exitFocus)
        studio.show(.export)
        #expect(studio.escapeTarget == nil)
        studio.panel = nil
        #expect(studio.escapeTarget == .exitFocus)
        studio.focused = false
        #expect(studio.escapeTarget == .canvas)
        studio.navigate(to: .library)
        #expect(studio.escapeTarget == .canvas)
        studio.error = "Missing file"
        #expect(studio.escapeTarget == nil)
        #expect(studio.current == shot)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1"))
    func portraitComparisonLabelsStayOnTheirOwnSide() throws {
        // Sample the middle of the rendered badges, where the wipe crossed the text.
        for divider in [0, 25, 72, 132, 192, 239, 264] {
            let labels = ComparisonLabels(left: .eventHorizon, right: .coldSingularity,
                                          width: 264, divider: CGFloat(divider))
            let image = try #require(ImageRenderer(content: labels).cgImage)
            let bitmap = NSBitmapImageRep(cgImage: image)
            let ink = (0..<image.width).filter {
                (bitmap.colorAt(x: $0, y: image.height / 2)?.alphaComponent ?? 0) > 0.1
            }
            #expect(image.width == 264)
            #expect(!ink.contains { abs($0 - divider) < 8 })
            let left = ink.filter { $0 < divider }.count
            let right = ink.count - left
            #expect((left > 0) == (divider >= 47))
            #expect((right > 0) == (264 - divider >= 47))
            if divider == 72 { #expect(left < 30 && right > 90) }
            if divider == 192 { #expect(left > 90 && right < 30) }
        }
    }

    @Test func sceneTilesAndSmallMoviesPreserveThePortrait() throws {
        let studio = Studio()
        studio.change {
            $0.size = FrameSize(2160, 3840)
            $0.seconds = 5
            $0.recipe.art.phase = 0.42
        }
        let shown = studio.scene(.wormhole)
        studio.chooseSubject(.wormhole)
        #expect(shown == studio.current)
        #expect(shown.size == FrameSize(2160, 3840) && shown.recipe.art.phase == 0.42)
        var request = studio.current.request(.video)
        request.scalePreview = true
        try #require(request.validated().previewSize == FrameSize(540, 960))
        #expect(request.width == 2160 && request.height == 3840 && request.frames == 120)
        request.art = nil
        #expect(request.previewSize == FrameSize(506, 900))
    }
}
