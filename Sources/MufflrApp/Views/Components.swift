import SwiftUI

/// Layout constants shared by the panel's pages.
enum Metrics {
    static let panelWidth: CGFloat = 320
    static let tileRadius: CGFloat = 20
    static let rowHeight: CGFloat = 34
    static let rowInset: CGFloat = 12
}

/// A rounded, translucent group, like the tiles in Control Center.
struct Tile<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.fill.quaternary, in: .rect(cornerRadius: Metrics.tileRadius))
    }
}

/// Header of a sub-page: back button, centered title, optional trailing action.
struct PageHeader<Trailing: View>: View {
    var title: String
    var back: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            Text(title).font(.system(size: 13.5, weight: .semibold))
            HStack {
                Button(action: back) {
                    Label("Back", systemImage: "chevron.left")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tint)
                .keyboardShortcut(.cancelAction)
                Spacer()
                trailing
            }
        }
        .frame(height: 28)
        .padding(.bottom, 8)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, back: @escaping () -> Void) {
        self.init(title: title, back: back) { EmptyView() }
    }
}

/// Section label inside a tile, e.g. "HEADPHONES".
struct SectionLabel: View {
    var title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .medium))
            .tracking(0.4)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Metrics.rowInset)
            .padding(.top, 6)
            .padding(.bottom, 4)
    }
}

/// A small (i) that shows a hint on hover.
struct InfoButton: View {
    var hint: String
    @State private var isHovering = false

    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(size: 12))
            .foregroundStyle(isHovering ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .frame(width: 16, height: 16)
            .contentShape(.rect)
            .onHover { isHovering = $0 }
            .popover(isPresented: $isHovering, arrowEdge: .trailing) {
                Text(hint)
                    .font(.system(size: 11))
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
            }
            .accessibilityLabel(hint)
    }
}

/// The headphone icon inside a ring that shows the battery level.
struct BatteryRing: View {
    /// 0…1, or nil when unknown or disconnected.
    var level: Double?

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 4.5)
            if let level {
                Circle()
                    .trim(from: 0, to: level)
                    .stroke(.green, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: "headphones")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(level == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green))
        }
        .frame(width: 72, height: 72)
        .accessibilityElement()
        .accessibilityLabel(level.map { "Battery \(Int(($0 * 100).rounded())) percent" } ?? "Not connected")
    }
}

/// A capsule slider like the volume slider in Control Center.
struct CapsuleSlider: View {
    var value: Int
    var range: ClosedRange<Int>
    var systemImage: String
    var label: String
    var onChange: (Int) -> Void

    private var fraction: CGFloat {
        guard range.upperBound > range.lowerBound else { return 0 }
        return CGFloat(value - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    .frame(width: max(32, proxy.size.width * fraction))
                HStack {
                    Image(systemName: systemImage).foregroundStyle(.black.opacity(0.65))
                    Spacer()
                    Text("\(value)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
            }
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let fraction = min(max(drag.location.x / proxy.size.width, 0), 1)
                    let span = Double(range.upperBound - range.lowerBound)
                    let newValue = range.lowerBound + Int((Double(fraction) * span).rounded())
                    if newValue != value { onChange(newValue) }
                }
            )
        }
        .frame(height: 32)
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { Double(value) }, set: { onChange(Int($0.rounded())) }),
                in: Double(range.lowerBound)...Double(range.upperBound), step: 1
            ) { Text(label) }
        }
    }
}

/// A full-width row that opens another page.
struct NavigationRow<Accessory: View>: View {
    var title: String
    var systemImage: String
    var value: String
    var action: () -> Void
    @ViewBuilder var accessory: Accessory
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage).frame(width: 20)
                Text(title)
                Spacer()
                accessory
                Text(value).foregroundStyle(.secondary).font(.system(size: 12))
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .contentShape(.rect)
            .background(
                isHovering ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

extension NavigationRow where Accessory == EmptyView {
    init(title: String, systemImage: String, value: String, action: @escaping () -> Void) {
        self.init(title: title, systemImage: systemImage, value: value, action: action) { EmptyView() }
    }
}

/// A small icon in a circle, used in mode lists.
struct SymbolCircle: View {
    var systemImage: String
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5))
            .frame(width: size, height: size)
            .background(.fill.secondary, in: .circle)
    }
}
