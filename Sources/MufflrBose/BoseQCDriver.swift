public import MufflrCore
import os

/// Driver for the Bose QuietComfort Headphones (2023), product ID 0x4075.
public actor BoseQCDriver: HeadphoneDriver {
    public static let descriptor = DriverDescriptor(
        id: "bose.qc-headphones",
        displayName: "Bose QuietComfort Headphones",
        supportLevel: .supported,
        devices: [DeviceIdentity(vendorID: 0x009E, productID: 0x4075)],
        serviceUUID: 0x1101  // BMAP runs on the Serial Port Profile channel.
    ) { transport in
        BoseQCDriver(client: BMAPClient(transport: transport))
    }

    private static let logger = Logger(subsystem: "app.mufflr", category: "BoseQCDriver")

    private let client: BMAPClient
    /// How long to wait for the headphones to apply a change that has no direct reply.
    private let settleDelay: Duration
    private var state = DeviceState(info: DeviceInfo(name: "Bose QC Headphones", model: descriptor.displayName))
    private var records: [Int: BoseModeRecord] = [:]
    private var slotMask: UInt8 = 0
    private var slotCount = 4

    public init(client: BMAPClient, settleDelay: Duration = .milliseconds(300)) {
        self.client = client
        self.settleDelay = settleDelay
    }

    // MARK: Reading

    public func refresh(_ scope: RefreshScope) async throws -> DeviceState {
        // Battery is required: if it fails the connection is not usable.
        state.battery = try BoseQCCodec.battery(await client.get(BoseFunction.battery))

        if scope == .full {
            if let name = try await optional({ try BoseQCCodec.name(await self.client.get(BoseFunction.name)) }) {
                state.info.name = name
            }
            state.info.firmware = try await optional {
                BoseQCCodec.ascii(try await self.client.get(BoseFunction.firmware))
            }
            state.equalizer = try await optional {
                try BoseQCCodec.equalizer(await self.client.get(BoseFunction.equalizer))
            }
            try await readSettings()
            try await readModes()
        } else {
            try await readCurrentMode()
        }
        state.volume = try await optional { try BoseQCCodec.volume(await self.client.get(BoseFunction.volume)) }
        state.activeSource =
            try await optional { BoseQCCodec.audioSource(try await self.client.get(BoseFunction.audioSource)) } ?? nil
        return state
    }

    private func readSettings() async throws {
        let readers: [(BMAPFunction, @Sendable ([UInt8]) throws -> DeviceSetting)] = [
            (BoseFunction.shortcut, BoseQCCodec.shortcut),
            (BoseFunction.selfVoice, BoseQCCodec.selfVoice),
            (BoseFunction.autoOff, BoseQCCodec.autoOff),
            (BoseFunction.voicePrompts, BoseQCCodec.voicePrompts),
            (BoseFunction.rememberMode, BoseQCCodec.rememberMode),
            (BoseFunction.multipoint, BoseQCCodec.multipoint),
        ]
        var settings: [DeviceSetting] = []
        for (function, parse) in readers {
            if let setting = try await optional({ try parse(await self.client.get(function)) }) {
                settings.append(setting)
            }
        }
        state.settings = settings
    }

    private func readModes() async throws {
        guard
            let (count, mask) = try await optional({
                try BoseModeCodec.slotMask(await self.client.get(BoseFunction.modeSlots))
            })
        else {
            state.modes = nil
            return
        }
        slotCount = count
        slotMask = mask
        for slot in 0..<count {
            try await readRecord(slot: slot)
        }
        let current =
            try await optional { try await self.client.get(BoseFunction.currentMode).first.map(Int.init) } ?? nil
        updateModes(current: current)
    }

    private func readRecord(slot: Int) async throws {
        let payload = try await client.get(BoseFunction.modeRecord, [UInt8(slot)])
        records[slot] = try BoseModeRecord(payload: payload)
    }

    private func readCurrentMode() async throws {
        guard state.modes != nil else { return }
        let current =
            try await optional { try await self.client.get(BoseFunction.currentMode).first.map(Int.init) } ?? nil
        updateModes(current: current)
    }

    private func updateModes(current: Int?) {
        let ordered = (0..<slotCount).compactMap { records[$0] }
        state.modes = BoseModeCodec.modes(records: ordered, mask: slotMask, current: current)
    }

    // MARK: Writing

    public func perform(_ command: DeviceCommand) async throws -> DeviceState {
        switch command {
        case .setVolume(let value):
            state.volume = try BoseQCCodec.volume(await client.setGet(BoseFunction.volume, [UInt8(clamping: value)]))

        case .setEqualizer(let values):
            try await setEqualizer(values)

        case .setSetting(let id, let value):
            try await setSetting(id: id, value: value)

        case .selectMode(let slot):
            try await client.start(BoseFunction.currentMode, [UInt8(clamping: slot), 0x00])
            try await Task.sleep(for: settleDelay)
            try await readCurrentMode()

        case .saveMode(let slot, let mode):
            try await saveMode(mode, slot: slot)

        case .deleteMode(let slot):
            try await deleteMode(slot: slot)
        }
        return state
    }

    private func setEqualizer(_ values: [Int]) async throws {
        guard let equalizer = state.equalizer else { return }
        for band in equalizer.bands where values.indices.contains(band.id) {
            let value = band.range.clamp(values[band.id])
            guard value != band.value else { continue }
            let reply = try await client.setGet(
                BoseFunction.equalizer, BoseQCCodec.equalizerWrite(band: band.id, value: value))
            state.equalizer = try BoseQCCodec.equalizer(reply)
        }
    }

    private func setSetting(id: String, value: SettingValue) async throws {
        switch (id, value) {
        case (BoseSettingID.shortcut, .choice(let option, _)):
            guard let payload = BoseQCCodec.shortcutWrite(optionID: option) else { return }
            replace(try BoseQCCodec.shortcut(await client.setGet(BoseFunction.shortcut, payload)))

        case (BoseSettingID.selfVoice, .choice(let option, _)):
            guard let payload = BoseQCCodec.selfVoiceWrite(optionID: option) else { return }
            replace(try BoseQCCodec.selfVoice(await client.setGet(BoseFunction.selfVoice, payload)))

        case (BoseSettingID.autoOff, .choice(let option, _)):
            guard let payload = BoseQCCodec.autoOffWrite(optionID: option) else { return }
            replace(try BoseQCCodec.autoOff(await client.setGet(BoseFunction.autoOff, payload)))

        case (BoseSettingID.voicePrompts, .toggle(let isOn)):
            // The headphones don't reply to this write; read it back instead.
            let flags = try await client.get(BoseFunction.voicePrompts).first ?? 0x81
            let updated = BoseQCCodec.setting(flags, bit: BoseQCCodec.voicePromptsBit, on: isOn)
            try await client.send(BMAPPacket(BoseFunction.voicePrompts, .setGet, [updated]))
            try await Task.sleep(for: settleDelay)
            replace(try BoseQCCodec.voicePrompts(await client.get(BoseFunction.voicePrompts)))

        case (BoseSettingID.rememberMode, .toggle(let isOn)):
            replace(try BoseQCCodec.rememberMode(await client.setGet(BoseFunction.rememberMode, [isOn ? 1 : 0])))

        case (BoseSettingID.multipoint, .toggle(let isOn)):
            let flags = try await client.get(BoseFunction.multipoint).first ?? 0x07
            let updated = BoseQCCodec.setting(flags, bit: 0x01, on: isOn)
            replace(try BoseQCCodec.multipoint(await client.setGet(BoseFunction.multipoint, [updated])))

        default:
            Self.logger.error("Unsupported setting change: \(id, privacy: .public)")
        }
    }

    private func replace(_ setting: DeviceSetting) {
        if let index = state.settings.firstIndex(where: { $0.id == setting.id }) {
            state.settings[index] = setting
        } else {
            state.settings.append(setting)
        }
    }

    /// Writes a mode record, makes sure the slot is enabled, then switches to the mode.
    private func saveMode(_ mode: ListeningMode, slot: Int) async throws {
        guard let existing = records[slot], existing.isDeletable else {
            throw BoseDriverError.slotNotEditable(slot)
        }
        let record = BoseModeCodec.record(for: mode, slot: UInt8(slot), existing: existing)
        // The record write is acknowledged inconsistently, so don't wait for a reply.
        try await client.send(BMAPPacket(BoseFunction.modeRecord, .setGet, record.writePayload))
        try await Task.sleep(for: settleDelay)

        let mask = slotMask | (1 << UInt8(slot))
        let reply = try await client.setGet(BoseFunction.modeSlots, [UInt8(slotCount), mask])
        slotMask = try BoseModeCodec.slotMask(reply).mask
        try await readRecord(slot: slot)

        // Switching applies the new settings right away (and selects a newly added mode).
        try await client.start(BoseFunction.currentMode, [UInt8(slot), 0x00])
        try await Task.sleep(for: settleDelay)
        try await readCurrentMode()
    }

    private func deleteMode(slot: Int) async throws {
        guard let existing = records[slot], existing.isDeletable else {
            throw BoseDriverError.slotNotEditable(slot)
        }
        let mask = slotMask & ~(1 << UInt8(slot))
        let reply = try await client.setGet(BoseFunction.modeSlots, [UInt8(slotCount), mask])
        slotMask = try BoseModeCodec.slotMask(reply).mask
        try await Task.sleep(for: settleDelay)
        try await readRecord(slot: slot)
        try await readCurrentMode()
    }

    public func close() async {
        await client.close()
    }

    // MARK: Helpers

    /// Runs a read that some firmware may not support. Connection errors still propagate.
    private func optional<T: Sendable>(_ read: () async throws -> T) async throws -> T? {
        do {
            return try await read()
        } catch BMAPError.disconnected {
            throw BMAPError.disconnected
        } catch {
            Self.logger.notice("Optional read failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

public enum BoseDriverError: Error, Equatable {
    case slotNotEditable(Int)
}
