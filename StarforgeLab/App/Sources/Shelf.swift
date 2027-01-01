import StarforgeCore
import SwiftUI

/// The strip and the large browser use the same immutable shots. The first
/// variation slot is always the parent, even after choosing another card.
struct Shelf: View {
    @Bindable var studio: Studio
    var expanded = false

    var body: some View {
        VStack(spacing: expanded ? 14 : 9) {
            ShelfControls(studio: studio, expanded: expanded)
            if studio.exploring && !studio.variationOptions.canVary {
                VStack(spacing: 6) {
                    Text("All five layers are locked.").fontWeight(.medium)
                    Button("Restore default locks") {
                        var options = studio.variationOptions
                        options.locked = VariationOptions().locked
                        studio.setVariationOptions(options)
                    }.buttonStyle(ToolStyle(compact: true))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let columns = expanded ? 3 : 9
                let gap: CGFloat = expanded ? 13 : 7
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 1), spacing: gap),
                                         count: columns), spacing: gap) {
                    if let base = studio.variantBase {
                        card(base, name: "Original", selected: studio.current == base)
                        ForEach(Array(studio.variants.enumerated()), id: \.offset) { index, candidate in
                            card(candidate, name: "Take \(index + 1)", selected: studio.current == candidate)
                        }
                    } else if studio.showingFeatured {
                        ForEach(Featured.all, id: \.name) { study in
                            let shot = study.frame(on: studio.library.active)
                            card(shot, name: study.name, selected: studio.current == shot)
                        }
                    } else {
                        ForEach(Subject.shelf, id: \.self) { subject in
                            card(studio.scene(subject), name: subject.shortName, selected: subject == studio.current.recipe.subject)
                        }
                    }
                }
            }
        }
        .padding(.top, expanded ? 0 : 10)
        .frame(height: expanded ? 522 : 135, alignment: .top)
    }

    private func card(_ shot: Composition, name: String, selected: Bool) -> some View {
        let subject = shot.recipe.subject
        let isStudy = studio.showingFeatured
        let label = studio.exploring || isStudy ? name : subject.name
        let detail = studio.variationOptions.locked.contains(.subject)
            ? shot.recipe.details.sky.name + " · " + shot.recipe.preset.name : shot.recipe.caption
        let longName = studio.exploring ? name + "  ·  " + detail : (isStudy ? name : subject.title) + "  ·  " + subject.name
        return Button {
            if studio.exploring { studio.selectVariation(shot) }
            else if isStudy { studio.chooseFeatured(shot) }
            else { studio.chooseSubject(subject) }
            if expanded { studio.panel = nil }
        } label: {
            VStack(spacing: 0) {
                Thumbnail(renderer: studio.renderer, shot: shot, crop: !expanded && shot.size.aspect >= 1.3)
                    .frame(height: expanded ? 124 : 65)
                    .clipped()
                Text(expanded ? longName : name)
                    .font(.system(size: expanded ? 12 : 11.5, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.79)
                    .foregroundStyle(selected ? Color.ember : Color.paper)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity).frame(height: expanded ? 26 : 24)
            }
            .background(selected ? Color.ember.opacity(0.13) : Color.well)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.ember : Color.hairline,
                                                                   lineWidth: selected ? 1.7 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(longName)
        .accessibilityLabel(label)
        .accessibilityValue(shot.recipe.caption)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Compare with canvas") {
                if expanded { studio.panel = nil }
                studio.open(shot, compare: true)
            }
            Button("Set as reference") { studio.setReference(shot) }
            Button("Save composition") { studio.pin(shot) }
            Button("More like this") {
                studio.open(shot)
                studio.moreVariations()
            }
        }
    }
}

private struct ShelfControls: View {
    @Bindable var studio: Studio
    let expanded: Bool
    private var host: Studio.LockPopover { expanded ? .browser : .strip }
    private var showLocks: Binding<Bool> {
        Binding(get: { studio.lockPopover == host }, set: { shown in
            if shown { studio.lockPopover = host }
            else if studio.lockPopover == host { studio.lockPopover = nil }
        })
    }

    var body: some View {
        HStack(spacing: 5) {
            Button("Scenes") { studio.showScenes() }
                .buttonStyle(ToolStyle(selected: !studio.exploring && !studio.showingFeatured, compact: true))
                .keyboardShortcut(!expanded && studio.escapeTarget == .scenes ? .cancelAction : nil)
            Button { studio.moreVariations() } label: {
                Label("More like this", systemImage: "wand.and.stars")
            }.buttonStyle(ToolStyle(selected: studio.exploring, compact: true))
                .help("Make eight variations around this frame (⌘G)")
            if studio.exploring {
                Picker("Variation strength", selection: Binding(get: { studio.variationOptions.level }, set: { level in
                    var options = studio.variationOptions
                    options.level = level
                    studio.setVariationOptions(options)
                })) {
                    ForEach(VariationLevel.allCases, id: \.self) { level in
                        Text(level.rawValue.capitalized).tag(level)
                    }
                }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
                    .fixedSize().padding(.leading, 5)
                    .accessibilityLabel("Variation strength")
                IconButton("chevron.backward", "Previous variations") { studio.previousVariations() }
                    .disabled(!studio.canGoBack)
                IconButton("arrow.clockwise", "Generate another eight (⌘G)") { studio.moreVariations() }
                    .disabled(!studio.variationOptions.canVary)
            } else {
                Button { studio.showFeatured() } label: {
                    Label("Featured", systemImage: "moon.stars")
                }.buttonStyle(ToolStyle(selected: studio.showingFeatured, compact: true))
                    .help("Nine hand-picked starting points, fitted to your canvas")
            }
            Spacer(minLength: 1)
            Button { showLocks.wrappedValue.toggle() } label: {
                Label("Locks \(studio.variationOptions.locked.count)", systemImage: "lock")
            }.buttonStyle(ToolStyle(compact: true))
                .help("Choose what stays fixed in variations")
                .keyboardShortcut(studio.escapeTarget == .locks && showLocks.wrappedValue ? .cancelAction : nil)
                .popover(isPresented: showLocks, arrowEdge: .top) { LockPanel(studio: studio) }
            if !expanded {
                Button { studio.show(.search) } label: {
                    if studio.exploring { Image(systemName: "sparkle.magnifyingglass") }
                    else { Label("Explore seeds", systemImage: "sparkle.magnifyingglass") }
                }.buttonStyle(ToolStyle(compact: true)).disabled(studio.progress != nil)
                    .accessibilityLabel("Explore seeds").help("Rank a batch of seeds (⌘B)")
                IconButton("square.grid.3x3", "View larger thumbnails (⇧⌘G)") { studio.show(.browser) }
            }
        }
    }
}

struct SceneBrowser: View {
    @Bindable var studio: Studio
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(studio.exploring ? studio.current.recipe.subject.title : studio.showingFeatured ? "Featured" : "Scenes")
                    .font(.system(size: 26, weight: .medium, design: .serif))
                Spacer()
                Button("Done") { studio.panel = nil }
                    .keyboardShortcut(studio.lockPopover == nil ? .cancelAction : nil)
            }
            Shelf(studio: studio, expanded: true)
        }.padding(21).frame(width: 866).background(Color.panel)
    }
}
