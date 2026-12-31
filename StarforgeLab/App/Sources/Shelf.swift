import StarforgeCore
import SwiftUI

struct Shelf: View {
    @Bindable var studio: Studio
    private var exploring: Bool { !studio.variants.isEmpty }
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 4) {
                Button("Scenes") { studio.variants = [] }
                    .buttonStyle(ToolStyle(selected: !exploring, compact: true))
                Button("Variations") { if !exploring { studio.moreVariations() } }
                    .buttonStyle(ToolStyle(selected: exploring, compact: true))
                    .help("See four other seeds without changing the canvas")
                Spacer()
                if exploring {
                    Button { studio.moreVariations() } label: {
                        Label("More", systemImage: "shuffle")
                    }.buttonStyle(ToolStyle(compact: true))
                }
                Button { studio.show(.search) } label: {
                    Label("Explore seeds", systemImage: "sparkle.magnifyingglass")
                }.buttonStyle(ToolStyle(compact: true)).disabled(studio.progress != nil)
            }.padding(.top, 10)
            HStack(spacing: 11) {
                if exploring {
                    ForEach(studio.variants, id: \.recipe.seed) { candidate in
                        let seed = candidate.recipe.seed
                        let shot = studio.library.active
                        let variant = replacingSeed(shot, with: seed)
                        tile(variant, label: String(seed), selected: seed == studio.current.recipe.seed) {
                            studio.change { $0.recipe.seed = seed }
                        }
                    }
                } else {
                    ForEach(Subject.shelf, id: \.self) { subject in
                        tile(studio.scene(subject), label: subject.name, selected: subject == studio.current.recipe.subject) {
                            studio.chooseSubject(subject)
                        }
                    }
                }
            }.frame(height: 96)
        }
    }

    private func replacingSeed(_ shot: Composition, with seed: Int) -> Composition {
        var copy = shot
        copy.recipe.seed = seed
        return copy
    }

    private func tile(_ composition: Composition, label: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                Thumbnail(renderer: studio.renderer, shot: composition, crop: true)
                LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .center, endPoint: .bottom)
                HStack {
                    Text(label).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.ink, Color.ember)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.ember : Color.hairline,
                                                                    lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Compare with canvas") { studio.open(composition, compare: true) }
            Button("Set as reference") { studio.setReference(composition) }
        }
    }
}
