import AppKit
import Observation
import QuartzCore
import StarforgeCore
import StarforgeEngine
import StarforgeMetal
import StarforgePersistence

enum Workspace: String, CaseIterable {
    case canvas = "Canvas", compare = "Compare", library = "Library"
    var symbol: String {
        switch self {
        case .canvas: "rectangle.inset.filled"
        case .compare: "rectangle.split.2x1"
        case .library: "square.grid.2x2"
        }
    }
}

enum Panel: String, Identifiable {
    case export, search, classic, size, shortcuts, picks
    var id: String { rawValue }
}

struct Playback: Equatable {
    var started: CFTimeInterval?
    var isPlaying: Bool { started != nil }

    func phase(_ composition: Composition, at time: CFTimeInterval = CACurrentMediaTime()) -> Double {
        guard let started else { return composition.recipe.art.phase }
        let phase = composition.recipe.art.phase + max(0, time - started) / composition.seconds
        return phase - floor(phase)
    }
}

struct ProgressState {
    let id = UUID()
    let name: String
    var percent = 0
    var stage = "Starting export"
    var cancelling = false
}

@MainActor
@Observable
final class Studio {
    var renderer: CanvasRenderer?
    var loading = true
    var loadError: String?
    var error: String?
    var workspace = Workspace.canvas
    var panel: Panel?
    var focused = false
    var playback = Playback()
    var current = Composition()
    var library = StudioLibrary()
    var exports = [RenderRecord]()
    var legacy = [RenderRecord]()
    var edits = EditHistory()
    var variants: [Composition] = []
    private(set) var comparison = Composition()
    private var comparisonOrigin = 0.0
    var split = 0.5
    var progress: ProgressState?
    var completed: RenderRecord?
    var reviewing: SelectionReview?
    var notice: String?
    var lastKind = ExportKind.still
    var hasFFmpeg = false
    var hasMovieWriter = false

    func canExport(_ kind: ExportKind) -> Bool {
        switch kind {
        case .still, .gif: true
        case .movie: hasMovieWriter || hasFFmpeg
        case .video: hasFFmpeg
        }
    }

    var encoderNote: String {
        hasMovieWriter ? "WebM needs FFmpeg. PNG, MP4 and GIF are available."
                       : "MP4 and All formats require FFmpeg. PNG and GIF are available."
    }

    @ObservationIgnored private let storage: LibraryStore
    @ObservationIgnored private let service = RenderService()
    private var beforeGesture: Composition?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var dismissNotice: Task<Void, Never>?
    private(set) var writable = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(storage: LibraryStore = LibraryStore()) { self.storage = storage }

    var destination: URL { library.destination ?? OutputLayout.defaultLibraryRoot() }
    var isPinned: Bool { library.pins.contains(current) && !playback.isPlaying }
    var editing: Bool { beforeGesture != nil }

    // Only the frontmost layer should register a window-level cancel shortcut.
    enum EscapeTarget { case exitFocus, canvas }
    var escapeTarget: EscapeTarget? {
        guard panel == nil, error == nil else { return nil }
        if focused { return .exitFocus }
        return workspace == .canvas ? nil : .canvas
    }

    // Scrubbing, stepping and pausing move both sides together without editing a saved pin.
    var referenceFrame: Composition {
        var frame = comparison
        let offset = current.recipe.art.phase - comparisonOrigin
        if offset != 0 {
            let phase = frame.recipe.art.phase + offset
            frame.recipe.art.phase = phase - floor(phase)
        }
        return frame
    }

    var wipe: CanvasComparison? {
        workspace == .compare ? CanvasComparison(reference: referenceFrame.recipe, split: split) : nil
    }

    func moveDivider(to x: CGFloat, width: CGFloat) {
        guard workspace == .compare, width > 0 else { return }
        split = min(1, max(0, x / width))
    }

    func start() async {
        guard renderer == nil, loadError == nil else { return }
        let pipeline = Task.detached(priority: .userInitiated) { try CanvasRenderer() }
        let encoder = Task.detached {
            let locations = try? EngineLocator.locate()
            return (EngineLocator.hasFFmpeg, locations?.environment["STARFORGE_MOVIE_WRITER"] != nil)
        }
        do {
            (library, exports) = try await storage.load()
            writable = true
            current = library.active
            do {
                legacy = try await storage.legacyRecords()
            } catch {
                self.error = "The earlier export index couldn’t be opened. Your files are untouched. \(error.localizedDescription)"
            }
        } catch {
            self.error = "Couldn’t read your library. Editing is available, but saving changes is disabled. \(error.localizedDescription)"
        }
        (hasFFmpeg, hasMovieWriter) = await encoder.value
        do {
            renderer = try await pipeline.value
        } catch {
            loadError = error.localizedDescription
        }
        loading = false
    }

    private func persist(includeExports: Bool = false) {
        library.remember(current)
        guard writable else { return }
        let snapshot = library
        let records = includeExports ? exports : nil
        saving = Task { [saving, storage] in
            await saving?.value
            do { try await storage.save(snapshot, exports: records) }
            catch { self.error = "Couldn’t save the library. \(error.localizedDescription)" }
        }
    }

    func message(_ text: String) {
        dismissNotice?.cancel()
        notice = text
        dismissNotice = Task {
            do { try await Task.sleep(for: .seconds(2.8)) } catch { return }
            notice = nil
        }
    }

    func navigate(to mode: Workspace) {
        focused = false
        if mode == .library { pause() }
        if mode == .compare && workspace != .compare {
            // Start with a meaningful difference even on the very first launch.
            var alternate = current
            alternate.recipe.preset = current.recipe.preset == .coldSingularity ? .eventHorizon : .coldSingularity
            comparison = library.reference ?? library.pins.first(where: { $0 != current }) ?? edits.last ?? alternate
            comparisonOrigin = current.recipe.art.phase
            split = 0.5
        }
        workspace = mode
    }

    func playPause() {
        guard workspace != .library else { return }
        if playback.isPlaying { pause() } else { playback.started = CACurrentMediaTime() }
    }

    func pause() {
        guard playback.isPlaying else { return }
        current.recipe.art.phase = playback.phase(current)
        playback.started = nil
        persist()
    }

    func step(_ direction: Int) {
        pause()
        let count = current.frameCount
        let frame = Int((current.recipe.art.phase * Double(count)).rounded())
        current.recipe.art.phase = Double((frame + direction + count) % count) / Double(count)
        persist()
    }

    func beginChange() {
        if beforeGesture == nil { beforeGesture = current }
    }

    func endChange() {
        guard let beforeGesture else { return }
        self.beforeGesture = nil
        guard beforeGesture != current else { return }
        edits.record(from: beforeGesture, to: current)
        persist()
    }

    func change(_ transform: (inout Composition) -> Void) {
        beginChange()
        transform(&current)
        endChange()
    }

    func undo() {
        pause()
        restore(edits.undo(current, comparing: referenceFrame))
    }

    func redo() {
        pause()
        restore(edits.redo(current, comparing: referenceFrame))
    }

    private func restore(_ change: EditHistory.Change?) {
        guard let change else { return }
        current = change.shot
        if let reference = change.reference { setReference(reference) }
        else { persist() }
    }

    func open(_ value: Composition, compare: Bool = false) {
        guard value.isValid else { error = "This composition has unsupported settings."; return }
        pause()
        if compare {
            setReference(value)
            navigate(to: .compare)
        } else {
            change { $0 = value }
            variants = []
            if workspace == .library { navigate(to: .canvas) }
        }
    }

    func scene(_ subject: Subject) -> Composition {
        var shot = library.last(subject)
        // Shelf and selection use the same committed framing and playhead.
        let canvas = library.active
        shot.size = canvas.size
        shot.seconds = canvas.seconds
        shot.sourceFPS = canvas.sourceFPS
        shot.recipe.art.phase = canvas.recipe.art.phase
        return shot
    }

    func chooseSubject(_ subject: Subject) {
        guard current.recipe.subject != subject else { return }
        let shot = scene(subject)
        change { $0 = shot }
    }

    func roll() {
        change { $0.recipe.seed = Int.random(in: 100_000...9_999_999) }
    }

    func moreVariations() {
        let base = variants.last?.recipe.seed ?? current.recipe.seed
        var origin = current
        origin.recipe.seed = base
        variants = (1...4).map { origin.variation($0) }
    }

    func review(_ record: RenderRecord) {
        if Composition(manifest: record.manifest) == nil {
            reveal(record, studio: true)
            return
        }
        let shots = record.manifest.studio.compactMap { Composition(manifest: record.manifest, pick: $0) }
        guard !shots.isEmpty, shots.count == record.manifest.studio.count else {
            error = "This search has a damaged or unsupported pick."
            return
        }
        reviewing = SelectionReview(shots: shots, record: record)
        show(.picks)
    }

    func pin(_ shot: Composition) {
        guard !library.pins.contains(shot) else { return }
        library.pins.insert(shot, at: 0)
        persist()
    }

    func unpin(_ shot: Composition) {
        library.pins.removeAll { $0 == shot }
        persist()
    }

    func togglePin() {
        pause()
        if let index = library.pins.firstIndex(of: current) {
            library.pins.remove(at: index)
            message("Removed from saved compositions")
            persist()
        } else {
            saveComposition()
        }
    }

    func saveComposition() {
        pause()
        pin(current)
        message(writable ? "Saved to Library" : "Kept for this session only")
    }

    func setReference(_ value: Composition) {
        pause()
        library.reference = value
        comparison = value
        comparisonOrigin = current.recipe.art.phase
        split = 0.5
        persist()
    }

    func swap() {
        pause()
        let wasCurrent = current
        let wasReference = referenceFrame
        edits.record(from: wasCurrent, to: wasReference, reference: wasReference)
        current = wasReference
        setReference(wasCurrent)
    }

    func show(_ value: Panel) {
        pause()
        panel = value
    }

    func chooseDestination() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.allowsMultipleSelection = false
        picker.prompt = "Choose Folder"
        picker.message = "Starforge creates a new folder for each export."
        picker.directoryURL = destination
        if picker.runModal() == .OK, let folder = picker.url {
            library.destination = folder
            persist()
        }
    }

    func export(_ request: RenderRequest, name: String) {
        guard job == nil else { return }
        let folder = OutputLayout.freshRenderDirectory(in: destination, subject: name, seed: request.seed)
        panel = nil
        completed = nil
        notice = nil
        let work = ProgressState(name: name)
        progress = work
        job = Task { [self] in
            defer {
                job = nil
                progress = nil
            }
            do {
                let record = try await service.render(request, into: folder) { [weak self] event in
                    if case let .progress(percent, stage) = event {
                        Task { @MainActor in
                            guard let self, self.progress?.id == work.id, self.progress?.cancelling == false,
                                  percent >= (self.progress?.percent ?? 0) else { return }
                            self.progress?.percent = percent
                            self.progress?.stage = stage
                        }
                    }
                }
                completed = record
                exports.insert(record, at: 0)
                persist(includeExports: true)
            } catch EngineError.cancelled {
                message("Export cancelled")
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func finish() async {
        if job != nil {
            cancelExport()
            await job?.value
        }
        await saving?.value
    }

    func cancelExport() {
        progress?.stage = "Cancelling"
        progress?.cancelling = true
        job?.cancel()
    }

    func reveal(_ record: RenderRecord, studio: Bool = false) {
        let folder = URL(fileURLWithPath: record.outputDirectory)
        let name = studio ? "studio.html" : record.primaryAsset
        let asset = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: asset.path) else {
            error = "This export moved or its volume is offline. \(folder.path)"
            return
        }
        if studio { NSWorkspace.shared.open(asset) }
        else { NSWorkspace.shared.activateFileViewerSelecting([asset]) }
    }
}

extension RenderRecord {
    var primaryAsset: String {
        switch manifest.format {
        case .movie: "starforge.mp4"
        case .gif: "starforge.gif"
        default: "starforge_poster.png"
        }
    }
}

extension Subject {
    static let shelf: [Subject] = [.blackHole, .neutronStar, .lensedGalaxy, .wormhole]
    var name: String { rawValue.replacingOccurrences(of: "-", with: " ").capitalized }
    var title: String {
        switch self {
        case .blackHole: "Last Light"
        case .neutronStar: "Blue Hour"
        case .lensedGalaxy: "Afterglow"
        case .wormhole: "Elsewhere"
        }
    }
}

extension Preset {
    var name: String { rawValue.replacingOccurrences(of: "-", with: " ").capitalized }
}

extension ExportKind {
    var name: String {
        switch self {
        case .still: "PNG"
        case .movie: "MP4"
        case .gif: "GIF"
        case .video: "All formats"
        }
    }
}
