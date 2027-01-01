import StarforgeCore
import SwiftUI

struct Inspector: View {
    @Bindable var studio: Studio
    private var subject: Subject { studio.current.recipe.subject }
    private var art: ArtDirection { studio.current.recipe.art }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Cap(subject.name)
                        Spacer()
                        IconButton("arrow.counterclockwise", "Reset light and framing") {
                            studio.change {
                                let phase = $0.recipe.art.phase
                                $0.recipe.art = ArtDirection()
                                $0.recipe.art.phase = phase
                            }
                        }
                    }
                    Text(subject.title)
                        .font(.system(size: 31, weight: .medium, design: .serif)).tracking(-1.05)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                SeedField(studio: studio)
                SubjectControls(studio: studio)
                Hairline()
                SkyControls(studio: studio)
                Hairline()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Cap("Palette")
                        Spacer()
                        Text(studio.current.recipe.preset.name).font(.system(size: 12, weight: .medium))
                        LayerLock(studio: studio, layer: .colors)
                    }
                    HStack(spacing: 0) {
                        ForEach(Preset.allCases, id: \.self) { palette in
                            if palette != .eventHorizon { Spacer(minLength: 3) }
                            let selected = palette == studio.current.recipe.preset
                            Button { studio.change { $0.recipe.preset = palette } } label: {
                                Circle().fill(.linearGradient(colors: palette.colors,
                                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 31, height: 31)
                                    .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(selected ? Color.white : .clear, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain).help(palette.name)
                            .accessibilityLabel(palette.name)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                Hairline()
                VStack(alignment: .leading, spacing: 9) {
                    Cap("Light")
                    control("Exposure", \.exposure, range: -2...2, neutral: 0,
                            value: String(format: "%+.2f EV", art.exposure))
                    control("Glow", \.glow, range: 0...2, neutral: 1,
                            value: "\(Int((art.glow * 100).rounded()))%")
                }
                Hairline()
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Cap("Camera")
                        Spacer()
                        Button("Recenter") {
                            studio.change { $0.recipe.art.panX = 0; $0.recipe.art.panY = 0 }
                        }.buttonStyle(ToolStyle(compact: true))
                            .disabled(art.panX == 0 && art.panY == 0)
                        LayerLock(studio: studio, layer: .camera)
                    }
                    control("Zoom", \.zoom, range: 0.5...2.5, neutral: 1,
                            value: String(format: "%.2f×", art.zoom))
                    control("Rotation", \.angle, range: -180...180, neutral: 0,
                            value: "\(Int(art.angle.rounded()))°")
                    Label(studio.workspace == .compare ? "Click or drag to compare" : "Drag the canvas to reframe",
                          systemImage: studio.workspace == .compare ? "arrow.left.and.right" : "hand.draw")
                        .font(.system(size: 12)).foregroundStyle(Color.ash)
                }
            }.padding(.horizontal, 21).padding(.top, 17).padding(.bottom, 20)
        }
        .scrollIndicators(.automatic)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 272)
        .background(Color.panel)
    }

    private func control(_ name: String, _ path: WritableKeyPath<ArtDirection, Double>,
                         range: ClosedRange<Double>, neutral: Double, value: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name).font(.system(size: 13, weight: .medium))
                Spacer()
                Button(value) { studio.change { $0.recipe.art[keyPath: path] = neutral } }
                    .buttonStyle(.plain).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.ash)
                    .help("Reset " + name.lowercased())
            }
            Slider(value: Binding(get: { art[keyPath: path] }, set: { newValue in
                studio.current.recipe.art[keyPath: path] = newValue
            }), in: range, onEditingChanged: { editing in
                if editing { studio.beginChange() } else { studio.endChange() }
            })
            .controlSize(.small)
            .accessibilityLabel(name)
            .accessibilityValue(value)
        }
    }
}

private struct SeedField: View {
    @Bindable var studio: Studio
    @State private var text = ""
    @FocusState private var focused: Bool
    private var seed: Int { studio.current.recipe.seed }
    private var valid: Bool {
        guard let value = Int(text), SceneRecipe.seeds.contains(value) else { return false }
        return true
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text("Seed").font(.system(size: 12)).foregroundStyle(Color.ash)
                    TextField("Seed", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: text.count > 12 ? 11 : 13, design: .monospaced))
                        .focused($focused)
                        .onSubmit { commit() }
                        .onExitCommand { text = String(seed); focused = false }
                        .onChange(of: focused) { _, active in if !active { commit() } }
                        .onChange(of: seed, initial: true) { _, new in text = String(new) }
                        .accessibilityLabel("Composition seed")
                        .help("Set the seed for unlocked layers")
                    Menu {
                        Button("Copy full recipe") { studio.copyRecipe() }
                        Button("Paste recipe") { studio.pasteRecipe() }
                        Divider()
                        Button("Copy seed") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(String(seed), forType: .string)
                            studio.message("Seed copied")
                        }
                        Button("Use seed for all layers") {
                            let value = seed
                            studio.change { $0.recipe.reseed(value, keeping: []) }
                        }.disabled(!hasOverrides)
                    } label: {
                        Image(systemName: "doc.on.doc").frame(width: 25, height: 26)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Recipe and seed").help("Copy or paste a full recipe, or copy just the seed")
                }
                .padding(.leading, 8).padding(.trailing, 2)
                .frame(height: 36).fieldBackground()
                Button { studio.roll() } label: {
                    Image(systemName: "dice").font(.system(size: 17)).foregroundStyle(Color.ember)
                        .frame(width: 36, height: 36).fieldBackground()
                }.buttonStyle(.plain)
                    .accessibilityLabel("New seed").help("Roll unlocked seeds (⌘R)")
            }
            if !valid && focused {
                Text("Use a whole number from 0 to 9007199254740991.").font(.caption).foregroundStyle(Color.ember)
            }
        }
    }
    private var hasOverrides: Bool {
        let details = studio.current.recipe.details
        return details.cameraSeed != nil || details.subjectSeed != nil || details.skySeed != nil
    }
    private func commit() {
        if valid, let number = Int(text), seed != number {
            studio.roll(number)
        }
        text = String(seed)
        focused = false
    }
}
