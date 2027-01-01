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
    case export, search, classic, size, shortcuts, picks, browser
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

// The toolbar, menus and inspector only need to know when a job starts
// or ends. Keep per-frame observations local to the progress view.
@MainActor
@Observable
final class ProgressState {
    let name: String
    var percent = 0
    var stage = "Starting export"
    var cancelling = false

    init(name: String) { self.name = name }
}

@MainActor
@Observable
final class Studio {
    var renderer: CanvasRenderer?
    var loading = true
    var loadError: String?
    var error: String?
    var workspace = Workspace.canvas
    var panel: Panel? {
        didSet { if oldValue != panel { lockPopover = nil } }
    }
    // The strip remains mounted behind the browser. Only one can own the popover.
    enum LockPopover { case strip, browser }
    var lockPopover: LockPopover?
    var focused = false {
        didSet { if focused { lockPopover = nil } }
    }
    var playback = Playback()
    var current = Composition()
    var library = StudioLibrary()
    var exports = [RenderRecord]()
    var legacy = [RenderRecord]()
    var edits = EditHistory()
    private(set) var variants: [Composition] = []
    private(set) var variantBase: Composition?
    private(set) var showingFeatured = false
    private var previousBatches: [(base: Composition, page: Int)] = []
    private var variantPage = 0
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
    enum EscapeTarget { case locks, exitFocus, canvas, scenes }
    var escapeTarget: EscapeTarget? {
        guard error == nil else { return nil }
        if lockPopover != nil { return .locks }
        guard panel == nil else { return nil }
        if focused { return .exitFocus }
        if workspace != .canvas { return .canvas }
        return exploring || showingFeatured ? .scenes : nil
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
        lockPopover = nil
        focused = false
        if mode == .library { pause() }
        if mode == .compare && workspace != .compare {
            // Start with a meaningful difference even on the very first launch.
            var alternate = current
            alternate.recipe.preset = current.recipe.preset == .coldSingularity ? .eventHorizon : .coldSingularity
            let parent = variantBase != current ? variantBase : nil
            comparison = library.reference ?? parent ?? library.pins.first(where: { $0 != current }) ?? edits.last ?? alternate
            comparisonOrigin = current.recipe.art.phase
            split = 0.5
        }
        workspace = mode
    }

    func playPause() {
        guard workspace != .library else { return }
        if playback.isPlaying { pause() } else { playback.started = CACurrentMediaTime() }
    }

    func pause(refresh: Bool = true) {
        guard playback.isPlaying else { return }
        current.recipe.art.phase = playback.phase(current)
        playback.started = nil
        if refresh { refreshVariations() }
        persist()
    }

    func step(_ direction: Int) {
        pause()
        let count = current.frameCount
        let frame = Int((current.recipe.art.phase * Double(count)).rounded())
        current.recipe.art.phase = Double((frame + direction + count) % count) / Double(count)
        refreshVariations()
        persist()
    }

    func beginChange() {
        if beforeGesture == nil { beforeGesture = current }
    }

    func endChange() {
        guard let beforeGesture else { return }
        self.beforeGesture = nil
        guard beforeGesture != current else { return }
        alignReference(after: beforeGesture)
        edits.record(from: beforeGesture, to: current)
        refreshVariations()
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
        let previous = current
        current = change.shot
        alignReference(after: previous)
        refreshVariations()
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
            showScenes()
            change { $0 = value }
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
        showScenes()
        guard current.recipe.subject != subject else { return }
        let shot = scene(subject)
        change { $0 = shot }
    }

    func roll(_ seed: Int? = nil) {
        let options = variationOptions
        guard options.canRoll else { message("Unlock Camera, Subject or Sky to roll a new seed"); return }
        change { $0.recipe.reseed(seed ?? Int.random(in: SceneRecipe.seeds), keeping: options.locked) }
    }

    var variationOptions: VariationOptions { library.variationOptions ?? VariationOptions() }
    var exploring: Bool { variantBase != nil }

    func setVariationOptions(_ options: VariationOptions) {
        guard variationOptions != options else { return }
        library.variationOptions = options
        previousBatches.removeAll()
        if exploring { generateVariations(page: 0) }
        persist()
    }

    func toggleLock(_ lock: VariationLock) {
        var options = variationOptions
        if !options.locked.insert(lock).inserted { options.locked.remove(lock) }
        setVariationOptions(options)
    }

    func showScenes() {
        showingFeatured = false
        previousBatches.removeAll()
        variantBase = nil
        variants = []
    }

    func showFeatured() {
        showScenes()
        showingFeatured = true
    }

    func chooseFeatured(_ shot: Composition) {
        pause(refresh: false)
        change { $0 = shot }
    }

    func moreVariations() {
        pause(refresh: false)
        focused = false
        showingFeatured = false
        if workspace == .library { navigate(to: .canvas) }
        if let variantBase, variationOptions.canVary {
            previousBatches.append((variantBase, variantPage))
            if previousBatches.count > 32 { previousBatches.removeFirst() }
        }
        generateVariations(page: variantBase == current ? variantPage &+ 1 : 0)
    }

    var canGoBack: Bool { !previousBatches.isEmpty }

    func previousVariations() {
        guard let previous = previousBatches.popLast() else { return }
        variantBase = previous.base
        variantPage = previous.page
        variants = previous.base.variations(variationOptions, page: previous.page)
    }

    func selectVariation(_ shot: Composition) {
        guard shot == variantBase || variants.contains(shot) else { return }
        pause(refresh: false)
        change { $0 = shot }
    }

    private func generateVariations(page: Int) {
        variantBase = current
        variantPage = page
        variants = current.variations(variationOptions, page: page)
    }

    // Keep the original and siblings visible while auditioning. A manual edit
    // starts a new batch only when the gesture commits, never on each drag tick.
    private func refreshVariations() {
        guard exploring, current != variantBase, !variants.contains(current) else { return }
        previousBatches.removeAll()
        generateVariations(page: 0)
    }

    func reverseLoop() {
        let resume = playback.isPlaying
        pause(refresh: false)
        change {
            $0.recipe.details.reverse.toggle()
            $0.recipe.art.phase = 1 - $0.recipe.art.phase
        }
        if resume { playPause() }
    }

    // Flipping B remaps its clock without advancing A. Scrubbing and
    // stepping still move both sides, including after undo and redo.
    private func alignReference(after previous: Composition) {
        guard workspace == .compare, previous.recipe.details.reverse != current.recipe.details.reverse else { return }
        comparisonOrigin += current.recipe.art.phase - previous.recipe.art.phase
    }

    func copyRecipe() {
        pause()
        do {
            let data = try RecipeDocument.encodePin(current)
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string) else {
                error = "Couldn’t write to the clipboard."
                return
            }
            message("Full recipe copied")
        } catch {
            self.error = "Couldn’t copy this recipe. \(error.localizedDescription)"
        }
    }

    func pasteRecipe() {
        guard let text = NSPasteboard.general.string(forType: .string), text.utf8.count <= 16_000_000 else {
            error = "Copy one Cinema recipe under 16 MB first."
            return
        }
        do {
            switch try RecipeDocument.decode(Data(text.utf8)) {
            case .frame(let shot): open(shot)
            case .pins(let pins):
                guard pins.count == 1, let shot = pins.first else {
                    error = "To browse multiple picks, use Open Recipe."
                    return
                }
                open(shot)
            }
        } catch {
            self.error = "Couldn’t open the clipboard as a Cinema recipe. \(error.localizedDescription)"
        }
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
        refreshVariations()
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
                            guard self?.progress === work, !work.cancelling, percent >= work.percent else { return }
                            work.percent = percent
                            work.stage = stage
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
