/// A graphic equalizer with any number of bands.
public struct Equalizer: Sendable, Equatable {
    public var bands: [EqualizerBand]
    public var presets: [EqualizerPreset]

    public init(bands: [EqualizerBand], presets: [EqualizerPreset] = []) {
        self.bands = bands
        self.presets = presets
    }

    public var values: [Int] { bands.map(\.value) }

    public var isFlat: Bool { bands.allSatisfy { $0.value == 0 } }

    /// The preset whose values match the current bands, if any.
    public var matchingPreset: EqualizerPreset? {
        presets.first { $0.values == values }
    }

    /// Returns a copy with new band values, clamped to each band's range.
    public func with(values: [Int]) -> Equalizer {
        var copy = self
        for (index, value) in values.enumerated() where copy.bands.indices.contains(index) {
            copy.bands[index].value = copy.bands[index].range.clamp(value)
        }
        return copy
    }
}

public struct EqualizerBand: Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var value: Int
    public var range: ClosedRange<Int>

    public init(id: Int, name: String, value: Int, range: ClosedRange<Int>) {
        self.id = id
        self.name = name
        self.range = range
        self.value = range.clamp(value)
    }
}

public struct EqualizerPreset: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var values: [Int]

    public init(name: String, values: [Int]) {
        self.name = name
        self.values = values
    }
}
