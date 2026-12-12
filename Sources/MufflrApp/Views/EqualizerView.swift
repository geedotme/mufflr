import MufflrCore
import SwiftUI

struct EqualizerView: View {
    @Environment(HeadphonesController.self) private var controller
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Equalizer", back: navigate.pop) {
                Button("Reset") { controller.setEqualizer(Array(repeating: 0, count: bands.count)) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tint)
                    .font(.system(size: 12.5))
                    .disabled(equalizer?.isFlat ?? true)
            }
            if let equalizer {
                Tile(padding: EdgeInsets(top: 10, leading: 8, bottom: 8, trailing: 8)) {
                    HStack(spacing: 0) {
                        ForEach(equalizer.bands) { band in
                            VStack(spacing: 1) {
                                Text(band.name).font(.system(size: 11)).foregroundStyle(.secondary)
                                Text(band.value.formatted(.number.sign(strategy: .always(includingZero: false))))
                                    .font(.system(size: 16))
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.bottom, 4)
                    EqualizerWave(bands: equalizer.bands) { index, value in
                        var values = equalizer.values
                        values[index] = value
                        controller.setEqualizer(values)
                    }
                    .frame(height: 150)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible())], spacing: 7) {
                    ForEach(equalizer.presets) { preset in
                        PresetChip(title: preset.name, isSelected: equalizer.matchingPreset == preset) {
                            controller.setEqualizer(preset.values)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.horizontal, 2)
            }
        }
    }

    private var equalizer: Equalizer? { controller.state?.equalizer }
    private var bands: [EqualizerBand] { equalizer?.bands ?? [] }
}

private struct PresetChip: View {
    var title: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .foregroundStyle(isSelected ? .white : .primary)
                .glassEffect(
                    isSelected ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule
                )
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A smooth curve through one draggable knob per band, like the Bose app's equalizer.
struct EqualizerWave: View {
    var bands: [EqualizerBand]
    /// Called with the band's position in `bands` (not its id) and the new value.
    var onChange: (_ index: Int, _ value: Int) -> Void

    @State private var dragging: Int?

    // Geometry in a 300 × 150 design space, scaled to the view's size.
    private static let designSize = CGSize(width: 300, height: 150)
    private static let zeroY: CGFloat = 72
    private static let swing: CGFloat = 56
    private static let labelY: CGFloat = 142

    var body: some View {
        GeometryReader { proxy in
            let scale = CGSize(
                width: proxy.size.width / Self.designSize.width, height: proxy.size.height / Self.designSize.height)
            let points = knobPoints(scale: scale)
            ZStack(alignment: .topLeading) {
                grid(scale: scale)
                fill(points: points, scale: scale)
                curve(points: points, scale: scale)
                    .stroke(.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                        .frame(width: 18, height: 18)
                        .scaleEffect(dragging == index ? 1.15 : 1)
                        .position(point)
                    Text(bands[index].name)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .position(x: point.x, y: Self.labelY * scale.height)
                }
            }
            .contentShape(.rect)
            .gesture(drag(points: points, scale: scale))
            .animation(.snappy(duration: 0.15), value: dragging)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Equalizer")
        .accessibilityChildren {
            ForEach(Array(bands.enumerated()), id: \.element.id) { index, band in
                Slider(
                    value: Binding(get: { Double(band.value) }, set: { onChange(index, Int($0.rounded())) }),
                    in: Double(band.range.lowerBound)...Double(band.range.upperBound), step: 1
                ) { Text(band.name) }
            }
        }
    }

    private func stepHeight(for band: EqualizerBand) -> CGFloat {
        Self.swing / CGFloat(max(abs(band.range.lowerBound), abs(band.range.upperBound), 1))
    }

    private func knobPoints(scale: CGSize) -> [CGPoint] {
        let count = CGFloat(bands.count)
        return bands.enumerated().map { index, band in
            // Spread knobs evenly between x = 55 and x = 245 for three bands.
            let x = count > 1 ? 55 + (245 - 55) * CGFloat(index) / (count - 1) : 150
            let y = Self.zeroY - CGFloat(band.value) * stepHeight(for: band)
            return CGPoint(x: x * scale.width, y: y * scale.height)
        }
    }

    private func curve(points: [CGPoint], scale: CGSize) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: 8 * scale.width, y: first.y))
            path.addLine(to: first)
            for (previous, next) in zip(points, points.dropFirst()) {
                let handle = (next.x - previous.x) / 2
                path.addCurve(
                    to: next,
                    control1: CGPoint(x: previous.x + handle, y: previous.y),
                    control2: CGPoint(x: next.x - handle, y: next.y))
            }
            path.addLine(to: CGPoint(x: 292 * scale.width, y: last.y))
        }
    }

    private func fill(points: [CGPoint], scale: CGSize) -> some View {
        var area = curve(points: points, scale: scale)
        area.addLine(to: CGPoint(x: 292 * scale.width, y: Self.zeroY * scale.height))
        area.addLine(to: CGPoint(x: 8 * scale.width, y: Self.zeroY * scale.height))
        area.closeSubpath()
        return area.fill(
            LinearGradient(
                stops: [
                    .init(color: .accentColor.opacity(0.28), location: 0),
                    .init(color: .accentColor.opacity(0.05), location: 0.48),
                    .init(color: .accentColor.opacity(0.05), location: 0.52),
                    .init(color: .accentColor.opacity(0.22), location: 1),
                ],
                startPoint: .top, endPoint: .bottom))
    }

    private func grid(scale: CGSize) -> some View {
        Path { path in
            for y in [16, 44, 100, 128] as [CGFloat] {
                path.move(to: CGPoint(x: 8 * scale.width, y: y * scale.height))
                path.addLine(to: CGPoint(x: 292 * scale.width, y: y * scale.height))
            }
        }
        .stroke(.quaternary, lineWidth: 1)
        .overlay {
            Path { path in
                path.move(to: CGPoint(x: 8 * scale.width, y: Self.zeroY * scale.height))
                path.addLine(to: CGPoint(x: 292 * scale.width, y: Self.zeroY * scale.height))
            }
            .stroke(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
    }

    private func drag(points: [CGPoint], scale: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                if dragging == nil {
                    // Grab the knob nearest to where the drag started.
                    dragging = points.indices.min {
                        abs(points[$0].x - drag.startLocation.x) < abs(points[$1].x - drag.startLocation.x)
                    }
                }
                guard let index = dragging else { return }
                let band = bands[index]
                let designY = drag.location.y / scale.height
                let value = band.range.clamp(Int(((Self.zeroY - designY) / stepHeight(for: band)).rounded()))
                if value != band.value { onChange(index, value) }
            }
            .onEnded { _ in dragging = nil }
    }
}
