import MetalKit
import StarforgeCore
import StarforgeMetal
import SwiftUI
import os

/// Completion callbacks can arrive out of order or share a display refresh.
/// A zero timestamp does not establish that a frame was shown.
struct PresentationSample {
    private var timestamps = Set<Double>()
    private(set) var callbacks = 0

    mutating func record(_ time: Double) {
        callbacks += 1
        if time.isFinite && time > 0 { timestamps.insert(time) }
    }

    var intervals: [Double] {
        let times = timestamps.sorted()
        return zip(times, times.dropFirst()).map { ($1 - $0) * 1000 }
    }
}

/// Only enabled by the local frame pacing check.
private final class PresentationMeter: Sendable {
    let subject: Subject

    init(_ subject: Subject) { self.subject = subject }

    private struct Trace {
        var start: Double?
        var sample = PresentationSample()
        var size: FrameSize?
        var resized = false
    }
    private let trace = OSAllocatedUnfairLock(initialState: Trace())

    func sample(_ timestamp: Double, width: Int, height: Int) {
        let summary = trace.withLock { trace -> String? in
            if trace.start == nil { trace.start = CACurrentMediaTime() }
            let size = FrameSize(width, height)
            if let previous = trace.size, previous != size { trace.resized = true }
            trace.size = size
            trace.sample.record(timestamp)
            guard trace.sample.callbacks == 121 else { return nil }
            defer { trace = Trace() }
            let intervals = trace.sample.intervals.sorted()
            let now = CACurrentMediaTime()
            let mode = trace.resized ? "resized" : "steady"
            let label = subject.rawValue + String(format: " %.3f %dx%d", now, width, height) + " " + mode
            // Partial windows must not be reported as sustained playback.
            guard intervals.count == 120 else {
                let callbackRate = 120 / max(0.001, now - (trace.start ?? 0))
                return label + String(format: " %.2f callbacks/s · %d of 120 distinct intervals",
                                      callbackRate, intervals.count)
            }
            return label + String(format: " %.2f fps · p50 %.2f ms · p95 %.2f ms · max %.2f ms · %d over 25 ms",
                                  120_000 / intervals.reduce(0, +), intervals[59], intervals[113],
                                  intervals[119], intervals.filter { $0 > 25 }.count)
        }
        if let summary { FileHandle.standardOutput.write(Data((summary + "\n").utf8)) }
    }
}

/// Keep a Retina-sized still. Bound the number of shaded pixels during motion on large displays.
final class PreviewSurface: MTKView {
    var motionBudget: CGFloat? {
        didSet {
            if motionBudget != oldValue { updateResolution() }
        }
    }

    // A split frame costs as much as its more expensive side at the end of a wipe.
    // Budget only live work. Paused frames and exports always use the requested size.
    static func budget(for recipe: SceneRecipe) -> CGFloat {
        let sky = recipe.details.sky != .original || recipe.details.meteors
        switch recipe.subject {
        case .blackHole: return sky ? 1920 * 1080 : 2560 * 1440
        case .lensedGalaxy, .neutronStar: return sky ? 1536 * 864 : 1920 * 1080
        case .wormhole: return sky ? 1280 * 720 : 1920 * 1080
        case .ringedPlanet, .comet: return 1536 * 864
        case .binaryStars, .supernova: return 1280 * 720
        case .eclipse: return 1920 * 1080
        }
    }

    static func resolution(_ native: CGSize, interactive: Bool, budget: CGFloat = 2560 * 1440) -> CGSize {
        let pixels = native.width * native.height
        guard interactive, pixels > budget else { return native }
        let scale = (budget / pixels).squareRoot()
        return CGSize(width: max(1, (native.width * scale).rounded()),
                      height: max(1, (native.height * scale).rounded()))
    }

    override func layout() {
        super.layout()
        updateResolution()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateResolution()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        updateResolution()
    }

    private func updateResolution() {
        let native = preferredDrawableSize
        guard native.width >= 1, native.height >= 1 else { return }
        let target = Self.resolution(native, interactive: motionBudget != nil || inLiveResize,
                                     budget: motionBudget ?? 1280 * 720)
        // Keep manual sizing throughout playback, even when the smaller
        // canvas fits the budget. Otherwise Focus allocates an intermediate
        // native drawable before shrinking it to the motion resolution.
        let followsView = motionBudget == nil && !inLiveResize
        guard target != drawableSize || autoResizeDrawable != followsView else { return }
        if !followsView {
            if autoResizeDrawable { autoResizeDrawable = false }
            if drawableSize != target { drawableSize = target }
        } else {
            if drawableSize != native { drawableSize = native }
            if !autoResizeDrawable { autoResizeDrawable = true }
        }
    }
}

struct MetalCanvas: NSViewRepresentable {
    let renderer: CanvasRenderer
    let shot: Composition
    let playback: Playback
    let comparison: CanvasComparison?
    let editing: Bool
    let failure: (String) -> Void

    func makeCoordinator() -> Driver { Driver(self) }

    func makeNSView(context: Context) -> PreviewSurface {
        let view = PreviewSurface(frame: .zero, device: renderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: PreviewSurface, context: Context) {
        let driver = context.coordinator
        let changed = driver.source.shot != shot || driver.source.playback != playback || driver.source.editing != editing
            || driver.source.comparison != comparison
        driver.source = self
        let budget = PreviewSurface.budget(for: shot.recipe)
        let other = comparison.map { PreviewSurface.budget(for: $0.reference) } ?? budget
        view.motionBudget = editing || playback.isPlaying ? min(budget, other) : nil
        if view.isPaused == playback.isPlaying {
            if playback.isPlaying {
                view.enableSetNeedsDisplay = false
                view.isPaused = false
            } else {
                view.isPaused = true
                view.enableSetNeedsDisplay = true
            }
        }
        if !playback.isPlaying && (changed || !driver.hasDrawn) { view.needsDisplay = true }
    }

    static func dismantleNSView(_ view: PreviewSurface, coordinator: Driver) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Driver: NSObject, MTKViewDelegate {
        var source: MetalCanvas
        var hasDrawn = false
        private var meter: PresentationMeter?
        private let metrics = ProcessInfo.processInfo.environment["STARFORGE_FRAME_METRICS"] == "1"
        private var recordedFirstFrame = false
        private var displayRetries = 0
        private weak var preview: MTKView?

        init(_ source: MetalCanvas) { self.source = source }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            hasDrawn = false
            if view.isPaused { view.needsDisplay = true }
        }

        private func offscreenReason(_ view: MTKView) -> String? {
            if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return "display asleep" }
            // A background verification window can be entirely covered.
            // Allow time for it to appear before consulting the compositor.
            guard displayRetries >= 3, let window = view.window, window.isVisible,
                  !view.isHiddenOrHasHiddenAncestor, !window.occlusionState.contains(.visible)
            else { return nil }
            return "window occluded"
        }

        func draw(in view: MTKView) {
            guard view.bounds.width > 1, view.bounds.height > 1,
                  let drawable = view.currentDrawable else { return }
            let phase = source.playback.phase(source.shot)
            do {
                var display: (@Sendable (CFTimeInterval) -> Void)?
                var completion: (@Sendable (Bool) -> Void)?
                if metrics && source.playback.isPlaying {
                    let subject = source.shot.recipe.subject
                    if meter?.subject != subject { meter = nil }
                    let tracker = meter ?? PresentationMeter(subject)
                    meter = tracker
                    let w = drawable.texture.width, h = drawable.texture.height
                    display = { tracker.sample($0, width: w, height: h) }
                } else if metrics, !recordedFirstFrame, let reason = offscreenReason(view) {
                    // Report GPU completion separately from screen presentation.
                    completion = { [weak self] success in
                        Task { @MainActor in
                            guard let self, !self.recordedFirstFrame else { return }
                            self.recordedFirstFrame = true
                            let line = success ? "GPU frame complete (\(reason))" : "GPU frame failed"
                            FileHandle.standardOutput.write(Data((line + "\n").utf8))
                        }
                    }
                } else if metrics && !recordedFirstFrame {
                    preview = view
                    let submitted = CACurrentMediaTime()
                    display = { [weak self] time in
                        let end = CACurrentMediaTime()
                        Task { @MainActor in
                            guard let self, !self.recordedFirstFrame else { return }
                            // During window creation the compositor can discard
                            // the first drawable before it reaches the screen.
                            guard time.isFinite && time > 0 else {
                                guard self.displayRetries < 12 else { return }
                                self.displayRetries += 1
                                try? await Task.sleep(for: .milliseconds(80))
                                if !self.recordedFirstFrame { self.preview?.needsDisplay = true }
                                return
                            }
                            self.recordedFirstFrame = true
                            let line = String(format: "First drawable callback at %.6f · %.2f ms after submit · presented %.6f\n",
                                              end, (end - submitted) * 1000, time)
                            FileHandle.standardOutput.write(Data(line.utf8))
                        }
                    }
                } else {
                    meter = nil
                }
                try source.renderer.present(source.shot.recipe, phase: phase, comparison: source.comparison,
                                            on: drawable, dividerScale: Double(drawable.texture.width) / view.bounds.width,
                                            completed: completion, displayed: display)
                hasDrawn = true
            } catch {
                view.isPaused = true
                Task { @MainActor in self.source.failure(error.localizedDescription) }
            }
        }
    }
}

/// Avoid queuing an entire library ahead of the next interactive frame. An
/// obsolete task can be discarded before submitting any more Metal work.
private actor ThumbnailQueue {
    static let shared = ThumbnailQueue()

    func frame(_ shot: Composition, with renderer: CanvasRenderer) throws -> CGImage {
        try Task.checkCancellation()
        return try renderer.thumbnail(shot)
    }
}

struct Thumbnail: View {
    let renderer: CanvasRenderer?
    let shot: Composition
    var crop: Bool = false
    @State private var image: CGImage?
    @State private var rendered: Composition?
    @State private var failed = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.ink
                if let image, rendered == shot {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: crop ? .fill : .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else if failed {
                    Image(systemName: "exclamationmark.triangle").accessibilityLabel("Preview unavailable")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .task(id: shot) {
            guard let renderer else { return }
            failed = false
            do {
                let frame = try await ThumbnailQueue.shared.frame(shot, with: renderer)
                if !Task.isCancelled { image = frame; rendered = shot }
            } catch {
                if !Task.isCancelled { image = nil; failed = true }
            }
        }
    }
}
