/// Listening modes (noise cancelling presets) stored on the headphones.
///
/// Modes live in a fixed number of slots. Some slots hold built-in modes that cannot be changed;
/// the others can be filled from a catalog of presets, edited and emptied.
public struct ListeningModes: Sendable, Equatable {
    public var slots: [ModeSlot]
    /// `ModeSlot.id` of the mode in use. Slot ids are stable identifiers, not array positions.
    public var currentSlot: Int?
    /// Modes the user can add to an empty slot.
    public var catalog: [ModePreset]
    /// Range of `ListeningMode.noiseCancelling`, where the upper bound is the strongest cancelling.
    public var noiseCancellingRange: ClosedRange<Int>

    public init(
        slots: [ModeSlot],
        currentSlot: Int?,
        catalog: [ModePreset] = [],
        noiseCancellingRange: ClosedRange<Int> = 0...10
    ) {
        self.slots = slots
        self.currentSlot = currentSlot
        self.catalog = catalog
        self.noiseCancellingRange = noiseCancellingRange
    }

    /// Slots that hold a mode, in order.
    public var filledSlots: [ModeSlot] { slots.filter { $0.mode != nil } }

    public var current: ListeningMode? {
        currentSlot.flatMap { slot(id: $0)?.mode }
    }

    public func slot(id: Int) -> ModeSlot? {
        slots.first { $0.id == id }
    }

    /// Replaces the mode in the slot with the given id.
    public mutating func setMode(_ mode: ListeningMode?, inSlot id: Int) {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[index].mode = mode
    }

    /// Catalog presets that are not already used by a slot.
    public var availablePresets: [ModePreset] {
        let used = Set(slots.compactMap { $0.mode?.presetID })
        return catalog.filter { !used.contains($0.id) }
    }
}

public struct ModeSlot: Sendable, Equatable, Identifiable {
    public var id: Int
    public var mode: ListeningMode?
    /// `false` for built-in modes.
    public var isEditable: Bool

    public init(id: Int, mode: ListeningMode?, isEditable: Bool) {
        self.id = id
        self.mode = mode
        self.isEditable = isEditable
    }
}

public struct ListeningMode: Sendable, Equatable {
    /// Driver-specific preset identifier.
    public var presetID: Int
    public var name: String
    /// SF Symbol name.
    public var symbol: String
    /// Noise cancelling strength, `nil` if the mode has no adjustable level.
    public var noiseCancelling: Int?
    /// Wind noise reduction, `nil` if not supported.
    public var windBlock: Bool?
    /// A short description for built-in modes.
    public var summary: String?

    public init(
        presetID: Int,
        name: String,
        symbol: String,
        noiseCancelling: Int? = nil,
        windBlock: Bool? = nil,
        summary: String? = nil
    ) {
        self.presetID = presetID
        self.name = name
        self.symbol = symbol
        self.noiseCancelling = noiseCancelling
        self.windBlock = windBlock
        self.summary = summary
    }
}

/// A mode the user can add from the catalog.
public struct ModePreset: Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var symbol: String

    public init(id: Int, name: String, symbol: String) {
        self.id = id
        self.name = name
        self.symbol = symbol
    }
}
