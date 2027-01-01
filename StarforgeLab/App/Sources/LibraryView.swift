import ImageIO
import StarforgeCore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Bindable var studio: Studio
    private let grid = [GridItem(.adaptive(minimum: 238, maximum: 360), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Library").font(.system(size: 32, weight: .medium, design: .serif))
                    Spacer()
                    Button("Back to canvas") { studio.navigate(to: .canvas) }.buttonStyle(PrimaryStyle())
                }
                if !studio.writable {
                    Label("The library couldn’t be opened. New pins are kept for this session only. Exports still save to disk.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.ember)
                }
                if studio.library.pins.isEmpty && studio.exports.isEmpty && studio.legacy.isEmpty {
                    VStack(spacing: 16) {
                        Thumbnail(renderer: studio.renderer, shot: studio.current)
                            .frame(width: 300, height: 169).clipShape(RoundedRectangle(cornerRadius: 10))
                        Text("Keep this frame?").font(.title2)
                        Text("Save a composition to revisit it or compare it with a new one.")
                            .foregroundStyle(Color.ash)
                        Button { studio.togglePin() } label: { Label("Save composition", systemImage: "bookmark") }
                            .buttonStyle(PrimaryStyle())
                    }.frame(maxWidth: .infinity).padding(.top, 60)
                }
                if !studio.library.pins.isEmpty {
                    Cap("Saved compositions")
                    LazyVGrid(columns: grid, spacing: 16) {
                        ForEach(studio.library.pins, id: \.self) { shot in
                            LibraryTile(studio: studio, shot: shot)
                        }
                    }
                }
                if !studio.exports.isEmpty || !studio.legacy.isEmpty {
                    Cap("Exports")
                    LazyVGrid(columns: grid, spacing: 16) {
                        ForEach(studio.exports + studio.legacy) { record in
                            LibraryTile(studio: studio, shot: Composition(manifest: record.manifest), record: record)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(28)
        }
    }
}

private struct LibraryTile: View {
    @Bindable var studio: Studio
    let shot: Composition?
    var record: RenderRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if let shot { studio.open(shot) }
                else if let record { studio.reveal(record) }
            } label: {
                Group {
                    if let record {
                        PosterThumbnail(url: URL(fileURLWithPath: record.outputDirectory).appendingPathComponent("starforge_poster.png"))
                    } else if let shot {
                        Thumbnail(renderer: studio.renderer, shot: shot)
                    }
                }
                .frame(height: 152).background(Color.black)
                .contentShape(Rectangle()).clipped()
            }.buttonStyle(.plain)
                .help(shot == nil ? "Show classic export in Finder" : "Open on canvas")
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shot?.recipe.caption ?? "Classic render").fontWeight(.medium)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if let shot {
                        Text(shot.recipe.details.sky.name + " sky · " + String(shot.recipe.seed))
                            .font(.caption).foregroundStyle(Color.ash).lineLimit(1).truncationMode(.middle)
                    }
                    if let record {
                        Text((record.manifest.format?.name ?? "v7") + " · " + record.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(Color.ash).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 2)
                if let shot {
                    IconButton("rectangle.split.2x1", "Compare with canvas") { studio.open(shot, compare: true) }
                }
                if let record {
                    if !record.manifest.studio.isEmpty {
                        IconButton("rectangle.grid.3x2", "Open selection studio") { studio.review(record) }
                    }
                    IconButton("folder", "Show in Finder") { studio.reveal(record) }
                } else if let shot {
                    IconButton("bookmark.fill", "Remove from saved", highlighted: true) { studio.unpin(shot) }
                }
            }.padding(.horizontal, 12).padding(.bottom, 12)
        }.background(Color.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.hairline))
    }
}

private struct PosterThumbnail: View {
    let url: URL
    @State private var preview: CGImage?
    @State private var missing = false
    var body: some View {
        ZStack {
            Color.black
            if let preview {
                Image(decorative: preview, scale: 1).resizable().scaledToFit()
            } else if missing {
                Label("File offline", systemImage: "folder.badge.questionmark").foregroundStyle(Color.ash)
            } else {
                ProgressView().controlSize(.small)
            }
        }.task(id: url) {
            let image = await Task.detached(priority: .utility) { [url] () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 640,
                ] as CFDictionary)
            }.value
            guard !Task.isCancelled else { return }
            preview = image
            missing = image == nil
        }
    }
}

extension Studio {
    func openRecipe() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json]
        picker.message = "Choose manifest.json or a set of Cinema pins exported from Studio."
        picker.prompt = "Open Recipe"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        Task {
            do {
                let document = try await Task.detached {
                    let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    guard values.isRegularFile == true, let size = values.fileSize, size <= 16_000_000
                    else { throw CocoaError(.fileReadTooLarge) }
                    return try RecipeDocument.decode(Data(contentsOf: url))
                }.value
                switch document {
                case .frame(let frame): open(frame)
                case .pins(let shots):
                    if shots.count == 1, let frame = shots.first {
                        open(frame)
                        return
                    }
                    reviewing = SelectionReview(shots: shots, record: nil)
                    show(.picks)
                }
            } catch {
                self.error = "Couldn’t open that recipe. \(error.localizedDescription)"
            }
        }
    }
}
