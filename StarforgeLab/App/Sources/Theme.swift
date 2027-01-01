import StarforgeCore
import SwiftUI

extension Color {
    static let ember = Color(red: 1, green: 0.65, blue: 0.39)
    static let ink = Color(red: 0.055, green: 0.055, blue: 0.064)
    static let panel = Color(red: 0.091, green: 0.092, blue: 0.104)
    static let well = Color.white.opacity(0.058)
    static let hairline = Color.white.opacity(0.10)
    static let ash = Color(red: 0.66, green: 0.66, blue: 0.70)
    static let paper = Color(white: 0.95)
}

extension Preset {
    var colors: [Color] {
        switch self {
        case .eventHorizon: [.init(red: 1, green: 0.91, blue: 0.61), .orange, .init(red: 0.66, green: 0.21, blue: 0.12)]
        case .neonCollapse: [.init(red: 1, green: 0.61, blue: 0.74), .pink, .purple]
        case .coldSingularity: [.init(red: 0.72, green: 0.98, blue: 1), .cyan, .init(red: 0.19, green: 0.32, blue: 0.94)]
        case .solarWound: [.init(red: 1, green: 0.75, blue: 0.45), .init(red: 0.98, green: 0.29, blue: 0.12), .init(red: 0.70, green: 0.06, blue: 0.17)]
        case .deepField: [.init(red: 0.91, green: 0.75, blue: 1), .init(red: 0.62, green: 0.33, blue: 1), .indigo]
        }
    }
}

struct StarMark: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let cx = rect.midX, cy = rect.midY
        var mark = Path()
        for i in 0..<4 {
            let a = Double(i) * .pi / 2
            func at(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: cx + r * (cos(a) * x - sin(a) * y), y: cy + r * (sin(a) * x + cos(a) * y))
            }
            if i == 0 { mark.move(to: at(0,-1)) }
            mark.addCurve(to: at(1,0), control1: at(0.16,-0.24), control2: at(0.24,-0.16))
        }
        mark.closeSubpath()
        return mark
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Ellipse().stroke(Color.ember, lineWidth: 1.3)
                    .frame(width: 36, height: 13).rotationEffect(.degrees(-33))
                StarMark().fill(.linearGradient(colors: [.white, .ember], startPoint: .top, endPoint: .bottom))
                    .frame(width: 24, height: 30)
            }.frame(width: 34, height: 32)
            Text("Starforge").font(.system(size: 20, weight: .semibold)).tracking(-0.7)
        }
    }
}

struct Cap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(1.35)
            .foregroundStyle(Color.ash)
    }
}

struct Hairline: View {
    var body: some View { Color.hairline.frame(height: 1) }
}

struct ToolStyle: ButtonStyle {
    var selected = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Chrome(configuration: configuration, selected: selected, compact: compact)
    }

    private struct Chrome: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let compact: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12 : 13, weight: .medium))
                .foregroundStyle(selected || hover ? Color.white : Color(white: 0.78))
                .padding(.horizontal, compact ? 6 : 11)
                .frame(minHeight: compact ? 26 : 31)
                .background(Color.white.opacity(configuration.isPressed ? 0.20 : selected ? 0.13 : hover ? 0.07 : 0),
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.32)
                .onHover { hover = $0 }
        }
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var highlighted = false
    let action: () -> Void

    init(_ symbol: String, _ label: String, highlighted: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.highlighted = highlighted
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(highlighted ? Color.ember : Color.paper)
                .frame(width: 17, height: 20)
        }
        .buttonStyle(ToolStyle(compact: true))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct PrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 17)
            .frame(height: 34)
            .background(configuration.isPressed ? Color.ember.opacity(0.78) : Color.ember,
                        in: RoundedRectangle(cornerRadius: 9))
            .opacity(enabled ? 1 : 0.45)
    }
}

extension View {
    // Preserve the inspector and loaded thumbnails across Focus changes. They
    // should take no room or input while the canvas occupies the whole window.
    func collapseForFocus(_ hidden: Bool, axis: Axis) -> some View {
        // Keep the contents at their usual size. Collapsing the outer frame
        // avoids relaying out every picker and slider at zero width.
        fixedSize(horizontal: axis == .horizontal, vertical: axis == .vertical)
            .frame(width: hidden && axis == .horizontal ? 0 : nil,
                   height: hidden && axis == .vertical ? 0 : nil)
            .opacity(hidden ? 0 : 1)
            // Keep hidden controls out of the key loop as well as hit testing.
            .disabled(hidden)
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
    }

    func fieldBackground(_ radius: CGFloat = 8) -> some View {
        background(Color.well, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.hairline))
    }
}
