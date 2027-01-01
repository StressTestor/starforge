import StarforgeCore
import SwiftUI

struct SizeSheet: View {
    @Bindable var studio: Studio
    @State private var width: String
    @State private var height: String
    private var size: FrameSize { FrameSize(Int(width) ?? 0, Int(height) ?? 0) }

    init(studio: Studio) {
        self.studio = studio
        _width = State(initialValue: String(studio.current.size.width))
        _height = State(initialValue: String(studio.current.size.height))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Canvas size").font(.title2).fontWeight(.semibold)
            HStack {
                TextField("Width", text: $width)
                Text("×")
                TextField("Height", text: $height)
                Text("px")
            }
            Text("Use 64 to 5000 pixels per side.").foregroundStyle(Color.ash)
            HStack {
                Spacer()
                Button("Cancel") { studio.panel = nil }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    studio.change { $0.size = size }
                    studio.panel = nil
                }.keyboardShortcut(.defaultAction).disabled(!size.isValid)
            }
        }.padding(24).frame(width: 340)
    }
}

struct ShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Brand()
            Hairline()
            LabeledContent("Play or pause", value: "Space")
            LabeledContent("Step one frame", value: ",   or   .")
            LabeledContent("Focus canvas", value: "F   or   double-click")
            LabeledContent("Exit Focus, Compare or Library", value: "Esc")
            LabeledContent("Switch workspace", value: "⌘1    ⌘2    ⌘3")
            LabeledContent("New seed", value: "⌘R")
            LabeledContent("More like this", value: "⌘G")
            LabeledContent("Large thumbnails", value: "⇧⌘G")
            LabeledContent("Copy or paste recipe", value: "⇧⌘C   /   ⇧⌘V")
            LabeledContent("Save composition", value: "⌘S")
            LabeledContent("Set reference A", value: "⇧⌘A")
            LabeledContent("Explore seeds", value: "⌘B")
            LabeledContent("Canvas size", value: "⌘K")
            LabeledContent("Export", value: "⌘E")
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 360)
    }
}
