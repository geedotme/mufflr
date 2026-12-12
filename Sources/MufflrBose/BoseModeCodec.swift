import MufflrCore

/// A listening-mode record as stored in slot `1F.06`.
///
/// Read layout (47 bytes):
/// ```
/// [0] slot  [1] flag (00)  [2] preset id  [3] deletable  [4] ?  [5] in use
/// [6..37] name, ASCII, zero padded   [41] 0x09   [42] noise level (0 = strongest)
/// [43] [44] unknown   [46] Wind Block
/// ```
struct BoseModeRecord: Equatable, Sendable {
    static let readLength = 47
    static let writeLength = 39
    static let nameLength = 32
    /// Stored noise levels run from 0 (strongest cancelling) to this value (none).
    static let maxNoiseLevel = 10

    var slot: UInt8
    var presetID: UInt8
    var isDeletable: Bool
    var isInUse: Bool
    var name: String
    /// 0 = strongest cancelling, 10 = none.
    var noiseLevel: UInt8
    var windBlock: Bool
    /// Bytes 43 and 44, kept as they are when writing.
    var reserved: (UInt8, UInt8)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.slot == rhs.slot && lhs.presetID == rhs.presetID && lhs.isDeletable == rhs.isDeletable
            && lhs.isInUse == rhs.isInUse && lhs.name == rhs.name && lhs.noiseLevel == rhs.noiseLevel
            && lhs.windBlock == rhs.windBlock && lhs.reserved == rhs.reserved
    }

    init(
        slot: UInt8, presetID: UInt8, isDeletable: Bool, isInUse: Bool, name: String, noiseLevel: UInt8,
        windBlock: Bool, reserved: (UInt8, UInt8) = (0, 0)
    ) {
        self.slot = slot
        self.presetID = presetID
        self.isDeletable = isDeletable
        self.isInUse = isInUse
        self.name = name
        self.noiseLevel = noiseLevel
        self.windBlock = windBlock
        self.reserved = reserved
    }

    init(payload: [UInt8]) throws {
        guard payload.count >= Self.readLength else { throw BMAPError.malformedReply(BoseFunction.modeRecord) }
        slot = payload[0]
        presetID = payload[2]
        isDeletable = payload[3] != 0
        isInUse = payload[5] != 0
        name = BoseQCCodec.ascii(payload[6..<(6 + Self.nameLength)])
        noiseLevel = payload[42]
        reserved = (payload[43], payload[44])
        windBlock = payload[46] != 0
    }

    /// The 39-byte SET_GET payload:
    /// `[slot] [00] [preset] [name ×32] [noise] [43] [44] [wind]`.
    var writePayload: [UInt8] {
        var nameBytes = Array(name.utf8.prefix(Self.nameLength))
        nameBytes += Array(repeating: 0, count: Self.nameLength - nameBytes.count)
        return [slot, 0x00, presetID] + nameBytes + [noiseLevel, reserved.0, reserved.1, windBlock ? 1 : 0]
    }
}

/// Mode presets of the QC Headphones, confirmed in the Bose app.
enum BoseModeCatalog {
    static let quiet: UInt8 = 1
    static let aware: UInt8 = 2
    /// Slots 0 and 1 always hold Quiet and Aware.
    static let builtInSlots = 0..<2
    static let slotCount = 4

    private static let all: [ModePreset] = [
        ModePreset(id: 1, name: "Quiet", symbol: "person"),
        ModePreset(id: 2, name: "Aware", symbol: "sun.max"),
        ModePreset(id: 7, name: "Commute", symbol: "tram"),
        ModePreset(id: 8, name: "Outdoor", symbol: "mountain.2"),
        ModePreset(id: 9, name: "Workout", symbol: "dumbbell"),
        ModePreset(id: 10, name: "Home", symbol: "house"),
        ModePreset(id: 11, name: "Work", symbol: "briefcase"),
        ModePreset(id: 12, name: "Music", symbol: "music.note"),
        ModePreset(id: 13, name: "Focus", symbol: "lightbulb"),
        ModePreset(id: 14, name: "Relax", symbol: "face.smiling"),
        ModePreset(id: 20, name: "Run", symbol: "figure.run"),
        ModePreset(id: 21, name: "Walk", symbol: "figure.walk"),
    ]

    /// Presets a user can add, sorted by name like the Bose app.
    static let addable: [ModePreset] = all.filter { $0.id > Int(aware) }.sorted { $0.name < $1.name }

    static func preset(_ id: UInt8) -> ModePreset? {
        all.first { $0.id == Int(id) }
    }

    static func summary(for presetID: UInt8) -> String? {
        switch presetID {
        case quiet: "Full noise cancelling"
        case aware: "Hear your surroundings"
        default: nil
        }
    }
}

enum BoseModeCodec {
    /// `1F.08`: `slotCount filledMask`.
    static func slotMask(_ payload: [UInt8]) throws -> (count: Int, mask: UInt8) {
        guard payload.count >= 2 else { throw BMAPError.malformedReply(BoseFunction.modeSlots) }
        return (Int(payload[0]), payload[1])
    }

    static func mode(from record: BoseModeRecord) -> ListeningMode {
        let preset = BoseModeCatalog.preset(record.presetID)
        let isBuiltIn = !record.isDeletable
        return ListeningMode(
            presetID: Int(record.presetID),
            name: preset?.name ?? (record.name.isEmpty ? "Mode \(record.slot + 1)" : record.name),
            symbol: preset?.symbol ?? "circle",
            noiseCancelling: isBuiltIn ? nil : BoseModeRecord.maxNoiseLevel - Int(record.noiseLevel),
            windBlock: isBuiltIn ? nil : record.windBlock,
            summary: BoseModeCatalog.summary(for: record.presetID)
        )
    }

    /// Builds the record to write for `mode` in `slot`, keeping unknown bytes from `existing`.
    ///
    /// Returns nil for presets outside the catalog or an out-of-range noise level: the headphones
    /// accept such records but the Bose app then hides the mode.
    static func record(for mode: ListeningMode, slot: UInt8, existing: BoseModeRecord?) -> BoseModeRecord? {
        guard BoseModeCatalog.addable.contains(where: { $0.id == mode.presetID }) else { return nil }
        let cancelling = mode.noiseCancelling ?? BoseModeRecord.maxNoiseLevel
        guard (0...BoseModeRecord.maxNoiseLevel).contains(cancelling) else { return nil }
        let presetID = UInt8(mode.presetID)
        return BoseModeRecord(
            slot: slot,
            presetID: presetID,
            isDeletable: true,
            isInUse: true,
            name: BoseModeCatalog.preset(presetID)?.name ?? "",
            noiseLevel: UInt8(BoseModeRecord.maxNoiseLevel - cancelling),
            windBlock: mode.windBlock ?? false,
            reserved: existing?.presetID == presetID ? existing?.reserved ?? (0, 0) : (0, 0)
        )
    }

    static func modes(records: [BoseModeRecord], mask: UInt8, current: Int?) -> ListeningModes {
        let slots = records.map { record in
            let filled = mask & (1 << record.slot) != 0 && record.isInUse
            return ModeSlot(
                id: Int(record.slot),
                mode: filled ? mode(from: record) : nil,
                isEditable: record.isDeletable
            )
        }
        return ListeningModes(
            slots: slots,
            currentSlot: current,
            catalog: BoseModeCatalog.addable,
            noiseCancellingRange: 0...BoseModeRecord.maxNoiseLevel
        )
    }
}
