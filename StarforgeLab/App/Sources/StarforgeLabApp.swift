import StarforgeCore
import SwiftUI

@main
struct StarforgeLabApp: App {
    @State private var studio = Studio()
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Starforge", id: "workspace") {
            RootView(studio: studio)
                .frame(minWidth: 955, minHeight: 654)
                .preferredColorScheme(.dark)
                .tint(.ember)
                .task {
                    delegate.studio = studio
                    await studio.start()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1220, height: 802)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Recipe…") { studio.openRecipe() }.keyboardShortcut("o")
                Button("Copy Recipe") { studio.copyRecipe() }.keyboardShortcut("c", modifiers: [.shift, .command])
                    .disabled(studio.loading || studio.panel != nil)
                Button("Paste Recipe") { studio.pasteRecipe() }.keyboardShortcut("v", modifiers: [.shift, .command])
                    .disabled(studio.loading || studio.panel != nil)
                Button("New Seed") { studio.roll() }.keyboardShortcut("r")
                Button("Save Composition") { studio.saveComposition() }.keyboardShortcut("s")
                Button("Set Comparison Reference") { studio.pause(); studio.setReference(studio.current); studio.message("Set as reference A") }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("More Like This") { studio.moreVariations() }.keyboardShortcut("g")
                    .disabled(studio.loading || studio.panel != nil)
                Button("Browse Scenes and Variations…") { studio.show(.browser) }
                    .keyboardShortcut("g", modifiers: [.shift, .command])
                    .disabled(studio.loading || studio.panel != nil || studio.workspace == .library)
                Button("Explore Seeds…") { studio.show(.search) }.keyboardShortcut("b")
                    .disabled(studio.progress != nil)
                Button("Classic Render…") { studio.show(.classic) }.disabled(studio.progress != nil)
                Divider()
                Button("Export…") { studio.show(.export) }.keyboardShortcut("e").disabled(studio.progress != nil)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { studio.undo() }.keyboardShortcut("z").disabled(!studio.edits.canUndo)
                Button("Redo") { studio.redo() }.keyboardShortcut("z", modifiers: [.shift, .command])
                    .disabled(!studio.edits.canRedo)
            }
            CommandMenu("Canvas") {
                Button("Canvas") { studio.navigate(to: .canvas) }.keyboardShortcut("1")
                Button("Compare") { studio.navigate(to: .compare) }.keyboardShortcut("2")
                Button("Library") { studio.navigate(to: .library) }.keyboardShortcut("3")
                Divider()
                Button("Canvas Size…") { studio.show(.size) }.keyboardShortcut("k")
                Divider()
                Group {
                    Button(studio.playback.isPlaying ? "Pause" : "Play") { studio.playPause() }
                        .keyboardShortcut(.space, modifiers: [])
                    Button("Previous Frame") { studio.step(-1) }.keyboardShortcut(",", modifiers: [])
                    Button("Next Frame") { studio.step(1) }.keyboardShortcut(".", modifiers: [])
                    Button(studio.focused ? "Exit Focus" : "Focus Canvas") { studio.focused.toggle() }
                        .keyboardShortcut("f", modifiers: [])
                }
                .disabled(studio.workspace == .library || studio.panel != nil || studio.loading)
            }
            CommandGroup(replacing: .help) {
                Button("Starforge Shortcuts") { studio.show(.shortcuts) }.keyboardShortcut("/")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var studio: Studio?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio else { return .terminateNow }
        if studio.progress != nil {
            let dialog = NSAlert()
            dialog.messageText = "An export is still running"
            dialog.informativeText = "Quitting will cancel this export."
            dialog.addButton(withTitle: "Keep Exporting")
            dialog.addButton(withTitle: "Cancel Export and Quit")
            if dialog.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        Task {
            await studio.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct RootView: View {
    @Bindable var studio: Studio

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    Toolbar(studio: studio)
                    Hairline()
                }.collapseForFocus(studio.focused, axis: .vertical)
                if let failure = studio.loadError {
                    ContentUnavailableView("Canvas unavailable", systemImage: "exclamationmark.triangle",
                                           description: Text(failure))
                    Button("Try again") {
                        studio.loadError = nil
                        studio.renderer = nil
                        Task { await studio.start() }
                    }.padding()
                } else if studio.loading {
                    VStack(spacing: 18) { Brand(); ProgressView().controlSize(.small) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if studio.workspace == .library {
                    LibraryView(studio: studio)
                } else {
                    HStack(spacing: 0) {
                        CanvasColumn(studio: studio)
                        HStack(spacing: 0) {
                            Color.hairline.frame(width: 1)
                            VStack(spacing: 0) {
                                Inspector(studio: studio)
                                if !studio.focused && (studio.progress != nil || studio.completed != nil) {
                                    Hairline()
                                    ExportStatus(studio: studio)
                                }
                            }.frame(width: 272).background(Color.panel)
                        }.collapseForFocus(studio.focused, axis: .horizontal)
                    }
                }
            }
            if (studio.focused || studio.workspace == .library) && (studio.progress != nil || studio.completed != nil) {
                ExportStatus(studio: studio)
                    .frame(width: 274).background(Color.panel.opacity(0.97), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.hairline))
                    .shadow(color: .black.opacity(0.4), radius: 12)
                    .padding(.trailing, 24).padding(.bottom, 22)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if studio.focused {
                IconButton("arrow.down.right.and.arrow.up.left", "Exit focus (Esc)") { studio.focused = false }
                    .keyboardShortcut(studio.escapeTarget == .exitFocus ? .cancelAction : nil)
                    .padding(4).background(.black.opacity(0.6), in: Circle()).padding(16)
            }
            if let notice = studio.notice {
                Text(notice).font(.system(size: 13, weight: .medium)).padding(.horizontal, 17).padding(.vertical, 9)
                    .background(.thickMaterial, in: Capsule()).shadow(color: .black.opacity(0.35), radius: 8)
                    .padding(.top, 72).frame(maxWidth: .infinity).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink.ignoresSafeArea())
        .foregroundStyle(Color.paper)
        .sheet(item: $studio.panel) { panel in
            Group {
                switch panel {
                case .picks:
                    if let selection = studio.reviewing { PicksSheet(studio: studio, selection: selection) }
                case .export: ExportSheet(studio: studio)
                case .search, .classic: SearchSheet(studio: studio, classic: panel == .classic)
                case .browser: SceneBrowser(studio: studio)
                case .size: SizeSheet(studio: studio)
                case .shortcuts: ShortcutsSheet()
                }
            }.preferredColorScheme(.dark).tint(.ember)
        }
        .alert("Starforge", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("OK") { studio.error = nil }
        } message: {
            Text(studio.error ?? "")
        }
        .ignoresSafeArea(.container, edges: .top)
    }
}

private struct Toolbar: View {
    @Bindable var studio: Studio
    var body: some View {
        ZStack {
            HStack {
                Brand().padding(.leading, 82)
                Spacer()
                if studio.workspace != .library {
                    HStack(spacing: 2) {
                        IconButton("arrow.uturn.backward", "Undo (⌘Z)") { studio.undo() }.disabled(!studio.edits.canUndo)
                        IconButton("arrow.uturn.forward", "Redo (⇧⌘Z)") { studio.redo() }.disabled(!studio.edits.canRedo)
                        Color.hairline.frame(width: 1, height: 19).padding(.horizontal, 7)
                        IconButton(studio.isPinned ? "bookmark.fill" : "bookmark",
                                   studio.isPinned ? "Remove saved composition" : "Save composition (⌘S)",
                                   highlighted: studio.isPinned) { studio.togglePin() }
                    }.padding(.trailing, 6)
                }
                if studio.workspace == .library {
                    Button("Open recipe…") { studio.openRecipe() }.buttonStyle(PrimaryStyle())
                } else {
                    Button { studio.show(.export) } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }.buttonStyle(PrimaryStyle()).disabled(studio.progress != nil || studio.renderer == nil)
                        .help("Export the current canvas (⌘E)")
                }
            }
            HStack(spacing: 3) {
                ForEach(Workspace.allCases, id: \.self) { mode in
                    Button { studio.navigate(to: mode) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.symbol)
                            Text(mode.rawValue)
                        }
                    }.buttonStyle(ToolStyle(selected: mode == studio.workspace))
                        .keyboardShortcut(mode == .canvas && studio.escapeTarget == .canvas ? .cancelAction : nil)
                        .accessibilityAddTraits(mode == studio.workspace ? .isSelected : [])
                }
            }.padding(3).background(Color.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.trailing, 18)
        .frame(height: 62)
        .background(Color.panel)
        .disabled(studio.loading)
    }
}

private struct ExportStatus: View {
    @Bindable var studio: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let work = studio.progress {
                HStack {
                    Text(work.name).fontWeight(.medium)
                    Spacer()
                    Button("Cancel") { studio.cancelExport() }.disabled(work.cancelling)
                }
                let waiting = work.percent == 0 || work.cancelling
                ProgressView(value: waiting ? nil : Double(work.percent), total: 100)
                    .progressViewStyle(.linear)
                HStack {
                    Text(work.stage).lineLimit(1)
                    Spacer()
                    if !waiting { Text("\(work.percent)%").monospacedDigit() }
                }.font(.callout).foregroundStyle(Color.ash)
            } else if let record = studio.completed {
                let search = !record.manifest.studio.isEmpty
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.ember)
                    Text(search ? "Search complete" : "Export complete").fontWeight(.medium)
                    Spacer()
                    IconButton("xmark", "Dismiss") { studio.completed = nil }
                }
                let subject = record.manifest.selectedSubject
                Text((Subject(rawValue: subject)?.name ?? subject) + " · " + String(record.manifest.selectedSeed))
                    .font(.callout).foregroundStyle(Color.ash).lineLimit(1).minimumScaleFactor(0.8)
                HStack {
                    if search {
                        Button("Review") { studio.review(record) }
                    }
                    Button("Show in Finder") { studio.reveal(record) }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }
}
