import StarforgeCore
import StarforgeMetal
import SwiftUI

struct CanvasColumn: View {
    @Bindable var studio: Studio
    @Environment(\.scenePhase) private var activity

    var body: some View {
        VStack(spacing: 0) {
            if studio.workspace == .compare {
                ComparisonBar(studio: studio).padding(.bottom, 10)
                    .collapseForFocus(studio.focused, axis: .vertical)
            }
            GeometryReader { proxy in
                let aspect = studio.current.size.aspect
                let width = min(proxy.size.width, proxy.size.height * aspect)
                let height = width / aspect
                ZStack {
                    Color.black.opacity(0.45)
                    Stage(studio: studio, size: CGSize(width: width, height: height), comparison: studio.wipe)
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: studio.focused ? 0 : 11))
                }
            }
            .background(Color.ink)
            .clipShape(RoundedRectangle(cornerRadius: studio.focused ? 0 : 11))
            .overlay(RoundedRectangle(cornerRadius: studio.focused ? 0 : 11).strokeBorder(Color.hairline))
            VStack(spacing: 0) {
                Transport(studio: studio).frame(height: 52)
                Hairline()
                Shelf(studio: studio)
            }.collapseForFocus(studio.focused, axis: .vertical)
        }
        .padding(studio.focused ? 0 : 18)
        .onChange(of: activity) { _, new in
            if new == .background { studio.pause() }
        }
    }
}

struct Stage: View, Animatable {
    @Bindable var studio: Studio
    let size: CGSize
    nonisolated var comparison: CanvasComparison?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var origin: ArtDirection?
    @GestureState private var dragging = false

    // One interpolated split drives the Metal canvas and the palette labels.
    nonisolated var animatableData: Double {
        get { comparison?.split ?? 0.5 }
        set {
            if let current = comparison {
                comparison = CanvasComparison(reference: current.reference, split: newValue)
            }
        }
    }

    var body: some View {
        ZStack {
            if let renderer = studio.renderer {
                MetalCanvas(renderer: renderer, shot: studio.current, playback: studio.playback, comparison: comparison,
                            editing: dragging || studio.editing,
                            failure: { studio.loadError = $0 })
                    .accessibilityLabel("\(studio.current.recipe.subject.name) canvas")
                if let comparison {
                    let position = size.width * comparison.split
                    if size.height >= 90 {
                        ComparisonLabels(left: studio.comparison.recipe.preset, right: studio.current.recipe.preset,
                                         width: size.width, divider: position,
                                         leftName: studio.comparison.recipe.caption,
                                         rightName: studio.current.recipe.caption)
                            .padding(.top, 13).frame(maxHeight: .infinity, alignment: .top)
                    }
                    Color.clear.frame(width: 32, height: 32)
                        .accessibilityElement()
                        .accessibilityLabel("Comparison divider")
                        .accessibilityValue("\(Int((comparison.split * 100).rounded())) percent")
                        .position(x: position, y: size.height / 2)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).updating($dragging) { _, active, _ in
            active = true
        }.onChanged { value in
            if studio.workspace == .compare {
                studio.moveDivider(to: value.location.x, width: size.width)
            } else {
                if origin == nil {
                    studio.beginChange()
                    origin = studio.current.recipe.art
                }
                guard let origin else { return }
                let x = origin.panX + 2 * value.translation.width / max(1, size.width)
                let y = origin.panY - 2 * value.translation.height / max(1, size.height)
                studio.current.recipe.art.panX = min(1, max(-1, x))
                studio.current.recipe.art.panY = min(1, max(-1, y))
            }
        }.onEnded { _ in
            origin = nil
            studio.endChange()
        })
        .onTapGesture(count: 2) { studio.focused.toggle() }
        .onTapGesture { point in
            guard let comparison else { return }
            let distance = abs(point.x / max(1, size.width) - comparison.split)
            let glide = Animation.easeInOut(duration: 0.13 + 0.54 * distance)
            withAnimation(reduceMotion ? nil : glide) {
                studio.moveDivider(to: point.x, width: size.width)
            }
        }
        .accessibilityHint(comparison != nil ? "Click or drag to compare versions. Double-click to focus." : "Drag to reframe. Double-click to focus.")
        .accessibilityAdjustableAction { direction in
            if studio.workspace == .compare {
                studio.split = min(1, max(0, studio.split + (direction == .increment ? 0.05 : -0.05)))
            }
        }
    }
}

/// A portrait wipe can leave either palette only a few points of space.
struct ComparisonLabels: View {
    let left: Preset
    let right: Preset
    let width: CGFloat
    let divider: CGFloat
    var leftName: String?
    var rightName: String?

    var body: some View {
        HStack(spacing: 0) {
            badge("A", leftName ?? left.name).frame(width: divider, alignment: .leading)
            badge("B", rightName ?? right.name).frame(width: width - divider, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium))
        .allowsHitTesting(false)
    }

    private func badge(_ label: String, _ name: String) -> some View {
        let letter = Text(label).fontWeight(.bold).foregroundStyle(Color.ember)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) {
                letter
                Text(name)
            }
            .fixedSize().padding(.horizontal, 10).frame(height: 27)
            .background(.black.opacity(0.64), in: Capsule())
            .padding(.horizontal, 10)
            letter.frame(width: 27, height: 27)
                .background(.black.opacity(0.64), in: Circle())
                .padding(.horizontal, 10)
                .accessibilityLabel(label + " " + name)
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

struct ComparisonBar: View {
    @Bindable var studio: Studio
    var body: some View {
        HStack(spacing: 8) {
            Cap("A")
            Menu {
                Button("Use this frame as A") {
                    studio.pause()
                    studio.setReference(studio.current)
                }
                if !studio.library.pins.isEmpty {
                    Divider()
                    ForEach(studio.library.pins, id: \.self) { pinned in
                        Button("\(pinned.recipe.caption) · \(String(pinned.recipe.seed))") {
                            studio.setReference(pinned)
                        }
                    }
                }
                Divider()
                ForEach(Subject.shelf, id: \.self) { subject in
                    Button(subject.name) { studio.setReference(studio.scene(subject)) }
                }
            } label: {
                Text(studio.comparison.recipe.subject.name + " · " + String(studio.comparison.recipe.seed))
            }.lineLimit(1).truncationMode(.middle).frame(maxWidth: 252, alignment: .leading)
            Spacer()
            Button { studio.swap() } label: {
                Label("Swap", systemImage: "arrow.left.arrow.right")
            }.buttonStyle(ToolStyle())
            Spacer()
            Cap("B")
            Text(studio.current.recipe.subject.name + " · " + String(studio.current.recipe.seed))
                .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 252, alignment: .trailing)
        }.frame(height: 30)
    }
}

struct Transport: View {
    @Bindable var studio: Studio
    var body: some View {
        HStack(spacing: 10) {
            IconButton(studio.playback.isPlaying ? "pause.fill" : "play.fill",
                       studio.playback.isPlaying ? "Pause (Space)" : "Play loop (Space)") { studio.playPause() }
            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: studio.focused || !studio.playback.isPlaying)) { _ in
                let phase = studio.playback.phase(studio.current)
                HStack(spacing: 12) {
                    Text(String(format: "%04.2fs", phase * studio.current.seconds))
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.paper)
                        .frame(width: 44)
                    ScrubBar(fraction: phase, studio: studio)
                }
            }
            IconButton("arrow.uturn.left.circle", studio.current.recipe.details.reverse ? "Play forward" : "Reverse loop",
                       highlighted: studio.current.recipe.details.reverse) { studio.reverseLoop() }
            Menu {
                ForEach([1, 2, 3, 4, 5, 6], id: \.self) { length in
                    Button("\(length) seconds") {
                        studio.pause()
                        studio.change {
                            $0.seconds = Double(length)
                            $0.sourceFPS = nil
                        }
                    }
                }
            } label: {
                Label(studio.current.durationLabel, systemImage: "repeat")
            }.menuStyle(.borderlessButton).fixedSize().help("Loop duration")
            LayerLock(studio: studio, layer: .motion)
            Color.hairline.frame(width: 1, height: 16)
            Menu {
                ForEach(FrameSize.formats, id: \.self) { size in
                    Button(size.ratio) { studio.change { $0.size = size } }
                }
                Divider()
                Button("Custom size…") { studio.show(.size) }
            } label: {
                Label(studio.current.size.ratio, systemImage: "aspectratio")
            }.menuStyle(.borderlessButton).fixedSize().help("Canvas aspect ratio")
            IconButton("arrow.up.left.and.arrow.down.right", "Focus canvas (F)") { studio.focused = true }
        }
    }
}

private struct ScrubBar: View {
    let fraction: Double
    @Bindable var studio: Studio

    var body: some View {
        GeometryReader { proxy in
            let length = max(1, proxy.size.width - 10)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 3)
                Capsule().fill(Color.ember).frame(width: fraction * length + 5, height: 3)
                Circle().fill(Color.ember).frame(width: 10, height: 10).offset(x: length * fraction)
            }.frame(height: 28)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    studio.pause()
                    studio.beginChange()
                    studio.current.recipe.art.phase = min(1, max(0, (value.location.x - 5) / length))
                }.onEnded { _ in studio.endChange() })
        }.frame(height: 28)
            .accessibilityElement()
            .accessibilityLabel("Playhead")
            .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
            .accessibilityAdjustableAction { studio.step($0 == .increment ? 1 : -1) }
    }
}
