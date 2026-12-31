import StarforgeCore
import SwiftUI

struct SelectionReview {
    let shots: [Composition]
    let record: RenderRecord?
}

/// A search is a separate document. Review any rank without changing the editable canvas.
struct PicksSheet: View {
    @Bindable var studio: Studio
    let selection: SelectionReview
    @State private var all = false
    private var keep: Int { selection.record?.manifest.topK ?? selection.shots.count }
    private var rows: [Composition] {
        all ? selection.shots : Array(selection.shots.prefix(max(1, keep)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(selection.record == nil ? "Studio pins" : "Search results")
                    .font(.system(size: 26, weight: .medium, design: .serif))
                Spacer()
                if keep < selection.shots.count {
                    Picker("Show", selection: $all) {
                        Text("Top \(keep)").tag(false)
                        Text("All \(selection.shots.count)").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
            }
            Text(selection.record == nil ? "Choose a frame to open it, compare it with the canvas or save it to your library."
                 : "Ranked within each subject. The poster is marked. Choose any frame to continue.")
                .foregroundStyle(Color.ash)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                    ForEach(rows, id: \.self) { shot in tile(shot) }
                }
            }
            HStack {
                if let record = selection.record {
                    Button("Open in browser") { studio.reveal(record, studio: true) }
                }
                Spacer()
                Button("Done") { studio.panel = nil }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 818, height: 562).background(Color.panel)
    }

    private func tile(_ shot: Composition) -> some View {
        let seed = String(shot.recipe.seed)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                studio.open(shot)
                studio.panel = nil
            } label: {
                ZStack(alignment: .topLeading) {
                    Thumbnail(renderer: studio.renderer, shot: shot)
                    if shot.recipe.seed == selection.record?.manifest.selectedSeed {
                        Text("Poster").font(.caption.bold()).foregroundStyle(Color.ink)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.ember, in: Capsule()).padding(7)
                    }
                }.frame(height: 130).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use " + shot.recipe.subject.name + " " + seed)
            .help("Open on canvas")
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(shot.recipe.subject.name).fontWeight(.medium)
                    Text(shot.recipe.preset.name + " · " + seed)
                        .font(.caption).foregroundStyle(Color.ash).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                IconButton("rectangle.split.2x1", "Compare with canvas") {
                    studio.open(shot, compare: true)
                    studio.panel = nil
                }
                let pinned = studio.library.pins.contains(shot)
                IconButton(pinned ? "bookmark.fill" : "bookmark", pinned ? "Remove from saved" : "Save this pick",
                           highlighted: pinned) {
                    if pinned { studio.unpin(shot) } else { studio.pin(shot) }
                }
            }.padding(.horizontal, 9).padding(.bottom, 9)
        }
        .background(Color.ink)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.hairline))
    }
}
