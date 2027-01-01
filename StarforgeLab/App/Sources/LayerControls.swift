import StarforgeCore
import SwiftUI

struct LayerLock: View {
    let studio: Studio
    let layer: VariationLock

    var body: some View {
        let locked = studio.variationOptions.locked.contains(layer)
        let action = (locked ? "Unlock " : "Lock ") + layer.rawValue + " for variations"
        IconButton(locked ? "lock.fill" : "lock.open", action, highlighted: locked) {
            studio.toggleLock(layer)
        }
        .accessibilityValue(locked ? "Locked" : "Unlocked")
    }
}

struct LockPanel: View {
    let studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Variation locks").font(.headline)
            Text("Choose what stays fixed in More like this. New seeds respect Camera, Subject and Sky. You can still edit any control.")
                .font(.callout).foregroundStyle(Color.ash).fixedSize(horizontal: false, vertical: true)
            ForEach(VariationLock.allCases, id: \.self) { layer in
                let locked = studio.variationOptions.locked.contains(layer)
                Button { studio.toggleLock(layer) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: locked ? "lock.fill" : "lock.open").frame(width: 18)
                            .foregroundStyle(locked ? Color.ember : Color.ash)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(layer.rawValue.capitalized).fontWeight(.medium)
                            Text(layer.subtitle).font(.caption).foregroundStyle(Color.ash)
                        }
                        Spacer()
                        if locked { Image(systemName: "checkmark").foregroundStyle(Color.ember) }
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layer.rawValue.capitalized)
                .accessibilityValue(locked ? "Locked" : "Unlocked")
            }
            Hairline()
            HStack {
                Button("Defaults") { update(VariationOptions().locked) }
                Spacer()
                Button("Unlock all") { update([]) }
            }
        }.padding(18).frame(width: 304).preferredColorScheme(.dark).foregroundStyle(Color.paper)
    }

    private func update(_ locks: Set<VariationLock>) {
        var options = studio.variationOptions
        options.locked = locks
        studio.setVariationOptions(options)
    }
}

struct SubjectControls: View {
    let studio: Studio
    private var subject: Subject { studio.current.recipe.subject }
    private var amount: Double { studio.current.recipe.details.amount }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Cap("Form")
                Spacer(minLength: 4)
                Picker("Subject form", selection: Binding(get: { studio.current.recipe.details.form }, set: { form in
                    studio.change { $0.recipe.details.form = form }
                })) {
                    ForEach(subject.forms, id: \.self) { form in Text(form.name).tag(form) }
                }.labelsHidden().fixedSize().accessibilityLabel("Subject form")
                LayerLock(studio: studio, layer: .subject)
            }
            HStack {
                Text(subject.amountName).font(.system(size: 13, weight: .medium))
                Spacer()
                Button(String(format: "%+.0f%%", amount * 100)) { studio.change { $0.recipe.details.amount = 0 } }
                    .buttonStyle(.plain).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.ash)
                    .help("Reset " + subject.amountName.lowercased())
            }
            Slider(value: Binding(get: { amount }, set: { studio.current.recipe.details.amount = $0 }),
                   in: -1...1, onEditingChanged: { dragging in
                if dragging { studio.beginChange() } else { studio.endChange() }
            }).controlSize(.small).accessibilityLabel(subject.amountName)
        }
    }
}

struct SkyControls: View {
    let studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Cap("Sky")
                Spacer()
                Picker("Sky", selection: Binding(get: { studio.current.recipe.details.sky }, set: { sky in
                    studio.change { $0.recipe.details.sky = sky }
                })) {
                    ForEach(SkyStyle.allCases, id: \.self) { sky in Text(sky.name).tag(sky) }
                }.labelsHidden().fixedSize().accessibilityLabel("Sky")
                LayerLock(studio: studio, layer: .sky)
            }
            HStack {
                Toggle("Meteors", isOn: Binding(get: { studio.current.recipe.details.meteors }, set: { on in
                    studio.change { $0.recipe.details.meteors = on }
                })).toggleStyle(.checkbox)
                Spacer()
                IconButton("shuffle", "Shuffle only the sky") {
                    studio.change { $0.recipe.details.skySeed = Int.random(in: SceneRecipe.seeds) }
                }
            }
        }
    }
}
