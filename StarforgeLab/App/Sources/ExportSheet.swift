import StarforgeCore
import SwiftUI

struct ExportSheet: View {
    @Bindable var studio: Studio
    @State private var kind: ExportKind
    @State private var longEdge: Int?
    @State private var smallerLoop = true
    @State private var smooth = false
    @State private var movieFPS: Int

    init(studio: Studio) {
        self.studio = studio
        _kind = State(initialValue: studio.lastKind)
        _movieFPS = State(initialValue: studio.current.sourceFPS ?? 60)
    }

    private var canScale: Bool {
        (kind == .gif || kind == .video) && max(frame.width, frame.height) > 960 && min(frame.width, frame.height) > 64
    }
    private var rates: [Int] { Array(Set([24, 30, 60, studio.current.sourceFPS ?? 24])).sorted() }
    private var frame: FrameSize { longEdge.map { studio.current.size.scaled(to: $0) } ?? studio.current.size }
    private var canSample: Bool { max(frame.width, frame.height) <= 2500 }
    private var request: RenderRequest {
        var job = studio.current.request(kind, longEdge: longEdge, supersample: smooth && canSample ? 2 : 1,
                                         movieFPS: movieFPS)
        job.scalePreview = canScale && smallerLoop
        return job
    }
    private var description: String {
        switch kind {
        case .still: "A clean still of this frame, with its editable recipe."
        case .gif: "A repeating GIF, a PNG still and a contact sheet."
        case .movie: "An H.264 movie and a full-color PNG still."
        case .video: "PNG, MP4, WebM, GIF and a contact sheet."
        }
    }
    private var needsEncoder: Bool { kind == .movie || kind == .video }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 17) {
                Thumbnail(renderer: studio.renderer, shot: studio.current)
                    .frame(width: 144, height: 81).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Cap("Export")
                    Text(studio.current.recipe.subject.title).font(.system(size: 27, weight: .medium, design: .serif))
                    Text(studio.current.recipe.caption + " · " + String(studio.current.recipe.seed))
                        .lineLimit(1).minimumScaleFactor(0.76)
                        .foregroundStyle(Color.ash)
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                Picker("Format", selection: $kind) {
                    ForEach(ExportKind.allCases, id: \.self) { format in Text(format.name).tag(format) }
                }.labelsHidden().pickerStyle(.segmented)
                Text(description).font(.callout).foregroundStyle(Color.ash)
            }
            VStack(spacing: 12) {
                HStack {
                    Text(kind == .gif || kind == .video ? "PNG resolution" : "Resolution")
                    Spacer()
                    Picker("Resolution", selection: $longEdge) {
                        Text("Canvas · \(sizeLabel(studio.current.size))").tag(Int?.none)
                        Divider()
                        ForEach([960, 1920, 3840], id: \.self) { edge in
                            let option = studio.current.size.scaled(to: edge)
                            if option != studio.current.size && option.isValid {
                                Text(sizeLabel(option)).tag(Optional(edge))
                            }
                        }
                    }.labelsHidden().fixedSize()
                }
                if kind == .movie {
                    HStack {
                        Text("Frame rate")
                        Spacer()
                        Picker("Frame rate", selection: $movieFPS) {
                            ForEach(rates, id: \.self) { fps in Text("\(fps) fps").tag(fps) }
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                }
                if kind == .still {
                    let time = studio.current.recipe.art.phase * studio.current.seconds
                    LabeledContent("Frame", value: String(format: "%.2f s of %@", time, studio.current.durationLabel))
                        .foregroundStyle(Color.ash)
                    LabeledContent("Aspect ratio", value: frame.ratio)
                        .foregroundStyle(Color.ash)
                }
                if kind != .still {
                    let rate = request.fps ?? 24
                    let motion = request.previewSize
                    let duration = String(format: "%.4gs", Double(request.frames) / Double(rate))
                    if canScale {
                        Toggle("Make smaller loops and keep the full PNG", isOn: $smallerLoop)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    LabeledContent("Loop", value: "\(sizeLabel(motion))  ·  \(duration)  ·  \(rate) fps  ·  \(request.frames) frames")
                        .foregroundStyle(Color.ash)
                    if needsEncoder && (motion.width % 2 != 0 || motion.height % 2 != 0) {
                        Text("Movie edges will be padded to even dimensions.").font(.caption)
                    }
                }
                if canSample {
                    Toggle("Supersample the PNG at 2×", isOn: $smooth).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // Reserve the four-row movie layout across formats. Resizing an open
            // macOS sheet can otherwise slide the preview under the top corners.
            .frame(minHeight: 120, alignment: .top)
            Hairline()
            Destination(studio: studio)
            if !studio.hasFFmpeg {
                Text(studio.encoderNote)
                    .font(.callout).foregroundStyle(studio.canExport(kind) ? Color.ash : Color.ember)
            }
            SheetActions(studio: studio, request: request, title: "Export \(kind.name)",
                         disabled: !studio.canExport(kind)) {
                studio.lastKind = kind
                studio.export(request, name: studio.current.recipe.subject.title)
            }
        }
        .padding(26).frame(width: 486).background(Color.panel)
    }

    private func sizeLabel(_ size: FrameSize) -> String { "\(size.width) × \(size.height)" }
}

private struct Destination: View {
    @Bindable var studio: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: "folder").foregroundStyle(Color.ember)
                Text(studio.destination.path(percentEncoded: false).replacingOccurrences(
                    of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                    .lineLimit(1).truncationMode(.middle).help(studio.destination.path)
                Spacer()
                Button("Change…") { studio.chooseDestination() }
            }
            Text("Each export gets a new folder and a recipe you can reopen.")
                .foregroundStyle(Color.ash).font(.callout)
        }
    }
}

private struct SheetActions: View {
    @Bindable var studio: Studio
    let request: RenderRequest
    let title: String
    var disabled = false
    let action: () -> Void
    private var validation: String? {
        do { _ = try request.validated(); return nil }
        catch { return error.localizedDescription }
    }
    var body: some View {
        VStack(alignment: .leading) {
            if let message = validation { Text(message).foregroundStyle(Color.ember) }
            HStack {
                Spacer()
                Button("Cancel") { studio.panel = nil }.keyboardShortcut(.cancelAction)
                Button(title, action: action).buttonStyle(PrimaryStyle()).keyboardShortcut(.defaultAction)
                    .disabled(validation != nil || disabled || studio.progress != nil)
            }
        }
    }
}

struct SearchSheet: View {
    @Bindable var studio: Studio
    let classic: Bool
    @State private var batch = 20
    @State private var keep = 6
    @State private var allSubjects = true
    @State private var curator = Curator.studio
    @State private var gallery = 0
    @State var classicSearch = false
    @State private var classicSubject: Subject?
    @State var kind = ExportKind.still
    @State private var clean = false
    @State private var preview = true
    @State private var frames = 42
    @State private var samples = 1

    private var selected: Subject {
        let active = studio.current.recipe.subject
        return classic ? classicSubject ?? (Subject.classic.contains(active) ? active : .blackHole) : active
    }
    private var searching: Bool { !classic || classicSearch }
    private var missingEncoder: Bool { !studio.canExport(kind) }
    private var request: RenderRequest {
        var result = studio.current.request(kind)
        if searching {
            // A full seed sweep generates fresh subjects, skies and cameras.
            // The source composition and the editor locks stay untouched.
            result.layers?.subjectSeed = nil
            result.layers?.skySeed = nil
            result.layers?.cameraSeed = nil
            if allSubjects { result.layers?.form = .original }
            result.studio = true
            result.crossSubject = allSubjects
            result.batch = batch
            result.topK = min(keep, batch)
        }
        result.curator = curator.rawValue
        result.seedGallery = gallery
        if classic {
            result.art = nil
            result.layers = nil
            result.subject = selected.rawValue
            result.clean = clean
            result.frames = frames
            result.fps = 24
            result.scalePreview = preview && kind != .still
            result.supersample = samples
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: classic && searching ? 8 : 16) {
            Text(classic ? "Classic render" : "Explore seeds")
                .font(.system(size: 28, weight: .medium, design: .serif))
            Text(classic
                 ? "Use the original v7 engine. It pairs seed and palette to create its own framing and light. Your live canvas stays as it is."
                 : "Search fresh seeds and palettes independently of your locks. A search across scenes uses their original forms. Load a pick to change your canvas.")
                .foregroundStyle(Color.ash).fixedSize(horizontal: false, vertical: true)
            LabeledContent(selected.name + " · " + String(studio.current.recipe.seed),
                           value: "\(request.width) × \(request.height)")
            if classic {
                Picker("Scene", selection: Binding(get: { selected }, set: { classicSubject = $0 })) {
                    ForEach(Subject.classic, id: \.self) { subject in Text(subject.name).tag(subject) }
                }
                Picker("Format", selection: $kind) {
                    ForEach(ExportKind.allCases, id: \.self) { format in Text(format.name).tag(format) }
                }.pickerStyle(.segmented)
                HStack {
                    Toggle("Clean poster", isOn: $clean)
                    Spacer()
                    Stepper("Sample \(samples)×", value: $samples, in: 1...3)
                }
                if kind != .still {
                    HStack {
                        Stepper("\(frames) frames", value: $frames, in: 2...180)
                        Spacer()
                        Toggle("Limit loop to 900 px", isOn: $preview)
                    }
                }
                Toggle("Search a batch", isOn: $classicSearch)
            }
            if searching {
                Hairline()
                HStack {
                    Stepper("\(batch) candidates", value: $batch, in: 1...128)
                    Spacer()
                    Stepper("Keep \(min(keep, batch))", value: $keep, in: 1...min(32, batch))
                }
                Toggle("Search across scenes", isOn: $allSubjects)
                let scenes = allSubjects ? min(batch, classic ? Subject.classic.count : Subject.allCases.count) : 1
                let palettes = min(Preset.allCases.count, (batch + scenes - 1) / scenes)
                Text("\(scenes) \(scenes == 1 ? "scene" : "scenes")  ·  \(palettes) \(palettes == 1 ? "palette" : "palettes")  ·  Review every pick")
                    .font(.callout).foregroundStyle(Color.ash)
                Picker("Curator", selection: $curator) {
                    Text("Studio").tag(Curator.studio)
                    Text("Heuristic").tag(Curator.heuristic)
                }.pickerStyle(.segmented)
            }
            Stepper(gallery == 0 ? "Extra seed gallery off" : "Extra gallery of \(gallery) seeds", value: $gallery, in: 0...64)
            Hairline()
            Destination(studio: studio)
            if missingEncoder {
                Text(studio.encoderNote).foregroundStyle(Color.ember)
            }
            SheetActions(studio: studio, request: request, title: searching ? "Run search" : "Render classic",
                         disabled: missingEncoder) {
                studio.export(request, name: classic ? "Classic" : "Search")
            }
        }.padding(24).frame(width: 484).background(Color.panel)
            .onChange(of: batch) { _, value in keep = min(keep, value) }
    }
}
