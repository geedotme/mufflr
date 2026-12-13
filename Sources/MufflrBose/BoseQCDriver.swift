public import MufflrCore
import os

/// Driver for the Bose QuietComfort Headphones (2023), product ID 0x4075.
///
/// Every public call runs as one transaction on a serial queue, so a multi-step change (write,
/// wait, verify) never interleaves with another call. Writes are validated against what was
/// just read from the headphones, never against cached state.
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
    private let queue = SerialQueue()
    /// How long to wait for the headphones to apply a change that has no direct reply.
    private let settleDelay: Duration
    private var state = DeviceState(info: DeviceInfo(name: "Bose QC Headphones", model: descriptor.displayName))
    private var records: [Int: BoseModeRecord] = [:]
    private var slotMask: UInt8 = 0
    /// Names of paired devices by address. Names rarely change, so they're read once per connection.
    private var deviceNames: [String: String] = [:]
    private var localAddress: String?
    /// How many times to re-read the paired list while waiting for a device to connect or disconnect.
    private let connectionChecks = 30

    public init(client: BMAPClient, settleDelay: Duration = .milliseconds(300)) {
        self.client = client
        self.settleDelay = settleDelay
    }

    // MARK: HeadphoneDriver

    public func refresh(_ scope: RefreshScope) async throws -> DeviceState {
        try await transaction { try await $0.refreshLocked(scope) }
    }

    public func perform(_ command: DeviceCommand) async throws -> DeviceState {
        try await transaction { try await $0.performLocked(command) }
    }

    public func close() async {
        await client.close()
    }

    /// Runs `body` alone on the queue and maps protocol errors to `DriverError`.
    private func transaction(_ body: @escaping @Sendable (BoseQCDriver) async throws -> Void) async throws
        -> DeviceState
    {
        do {
            try await queue.run { try await body(self) }
            return state
        } catch let error as DriverError {
            throw error
        } catch {
            Self.logger.error("\(String(describing: error), privacy: .public)")
            throw Self.driverError(for: error)
        }
    }

    static func driverError(for error: any Error) -> DriverError {
        switch error {
        case BMAPError.disconnected, BMAPError.timeout, TransportError.notConnected, TransportError.writeFailed:
            .connectionLost
        case BMAPError.device:
            .rejected
        case BMAPError.malformedReply:
            .unexpectedReply
        case is CancellationError:
            .connectionLost
        default:
            .unexpectedReply
        }
    }

    // MARK: Reading

    private func refreshLocked(_ scope: RefreshScope) async throws {
        // Battery is required: if it fails the connection is not usable.
        state.battery = try BoseQCCodec.battery(await client.get(BoseFunction.battery))

        if scope == .full {
            deviceNames = [:]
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
        } else if state.modes != nil {
            // The phone app can add or remove modes at any time, so the mask is part of live state.
            try await readModes(recordsToo: false)
        }
        state.volume = try await optional { try BoseQCCodec.volume(await self.client.get(BoseFunction.volume)) }
        try await readActiveSource()
        state.sourceDevices = try await optional { try await self.readSourceDevices() }
    }

    private func readActiveSource() async throws {
        state.activeSource =
            try await optional { BoseQCCodec.audioSource(try await self.client.get(BoseFunction.audioSource)) } ?? nil
    }

    /// Reads the paired list, plus the name of any device seen for the first time.
    private func readSourceDevices() async throws -> [SourceDevice] {
        if localAddress == nil {
            localAddress = try await optional {
                try BoseQCCodec.localAddress(await self.client.get(BoseFunction.localAddress))
            }
        }
        var devices: [SourceDevice] = []
        for entry in try BoseQCCodec.pairedDevices(await client.get(BoseFunction.pairedDevices)) {
            if deviceNames[entry.address] == nil, let bytes = BoseQCCodec.addressBytes(entry.address) {
                deviceNames[entry.address] = try await optional {
                    try BoseQCCodec.pairedDeviceName(
                        await self.client.get(BoseFunction.pairedDeviceInfo, bytes), address: entry.address)
                }
            }
            let name = deviceNames[entry.address].flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown Device"
            devices.append(
                SourceDevice(
                    address: entry.address, name: name, isConnected: entry.isConnected,
                    isThisDevice: entry.address == localAddress))
        }
        return devices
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

    /// Reads the slot mask, the current mode and (optionally) every record. If anything about the
    /// modes looks inconsistent, the capability is hidden instead of dropping the connection.
    private func readModes(recordsToo: Bool = true) async throws {
        do {
            let mask = try await readSlotMask()
            if recordsToo || mask != slotMask {
                for slot in 0..<BoseModeCatalog.slotCount {
                    try await readRecord(slot: slot)
                }
            }
            slotMask = mask
            let current = try await client.get(BoseFunction.currentMode).first.map(Int.init)
            state.modes = BoseModeCodec.modes(
                records: (0..<BoseModeCatalog.slotCount).compactMap { records[$0] }, mask: slotMask, current: current)
        } catch let error where Self.driverError(for: error) != .connectionLost {
            Self.logger.notice("Modes unavailable: \(String(describing: error), privacy: .public)")
            state.modes = nil
        }
    }

    private func readSlotMask() async throws -> UInt8 {
        let (count, mask) = try BoseModeCodec.slotMask(await client.get(BoseFunction.modeSlots))
        // This driver only knows the 4-slot layout of the QC Headphones.
        guard count == BoseModeCatalog.slotCount else { throw BMAPError.malformedReply(BoseFunction.modeSlots) }
        return mask
    }

    @discardableResult
    private func readRecord(slot: Int) async throws -> BoseModeRecord {
        let record = try BoseModeRecord(payload: await client.get(BoseFunction.modeRecord, [UInt8(slot)]))
        let isBuiltIn = BoseModeCatalog.builtInSlots.contains(slot)
        // A record for another slot, or a built-in slot that claims to be editable, means the reply
        // can't be trusted.
        guard Int(record.slot) == slot, record.isDeletable != isBuiltIn else {
            throw BMAPError.malformedReply(BoseFunction.modeRecord)
        }
        records[slot] = record
        return record
    }

    // MARK: Writing

    private func performLocked(_ command: DeviceCommand) async throws {
        switch command {
        case .setVolume(let value):
            guard let range = state.volume?.range, range.contains(value) else { throw DriverError.unsupported }
            state.volume = try BoseQCCodec.volume(await client.setGet(BoseFunction.volume, [UInt8(value)]))

        case .setEqualizer(let values):
            try await setEqualizer(values)

        case .setSetting(let id, let value):
            try await setSetting(id: id, value: value)

        case .selectMode(let slot):
            try await selectMode(slot: slot)

        case .saveMode(let slot, let mode):
            try await saveMode(mode, slot: slot)

        case .deleteMode(let slot):
            try await deleteMode(slot: slot)

        case .connectSource(let address):
            try await connectSource(address)

        case .disconnectSource(let address):
            try await disconnectSource(address)
        }
    }

    private func connectSource(_ address: String) async throws {
        let devices = try await readSourceDevices()
        state.sourceDevices = devices
        guard let device = devices.first(where: { $0.address == address }),
            let bytes = BoseQCCodec.addressBytes(address)
        else { throw DriverError.unsupported }
        guard !device.isConnected else { return }
        // The headphones answer PROCESSING right away and connect a few seconds later.
        _ = try await client.start(BoseFunction.connectSource, [0x00] + bytes)
        try await waitForSource(address, connected: true)
    }

    private func disconnectSource(_ address: String) async throws {
        let devices = try await readSourceDevices()
        state.sourceDevices = devices
        guard let device = devices.first(where: { $0.address == address }), !device.isThisDevice,
            let bytes = BoseQCCodec.addressBytes(address)
        else { throw DriverError.unsupported }
        guard device.isConnected else { return }
        // No reply comes back; the paired list shows when the device has gone.
        try await client.send(BMAPPacket(BoseFunction.disconnectSource, .start, bytes))
        try await waitForSource(address, connected: false)
    }

    private func waitForSource(_ address: String, connected: Bool) async throws {
        for _ in 0..<connectionChecks {
            try await Task.sleep(for: settleDelay)
            let devices = try await readSourceDevices()
            state.sourceDevices = devices
            if devices.first(where: { $0.address == address })?.isConnected == connected {
                try await readActiveSource()
                return
            }
        }
        throw DriverError.verificationFailed
    }

    private func setEqualizer(_ values: [Int]) async throws {
        // Start from the headphones' current values: the phone app may have changed them.
        var equalizer = try BoseQCCodec.equalizer(await client.get(BoseFunction.equalizer))
        guard values.count == equalizer.bands.count,
            zip(equalizer.bands, values).allSatisfy({ $0.range.contains($1) })
        else { throw DriverError.unsupported }

        for (index, value) in values.enumerated() {
            let band = equalizer.bands[index]
            guard value != band.value else { continue }
            let reply = try await client.setGet(
                BoseFunction.equalizer, BoseQCCodec.equalizerWrite(band: band.id, value: value))
            equalizer = try BoseQCCodec.equalizer(reply)
        }
        state.equalizer = equalizer
        guard equalizer.values == values else { throw DriverError.verificationFailed }
    }

    private func setSetting(id: String, value: SettingValue) async throws {
        switch (id, value) {
        case (BoseSettingID.shortcut, .choice(let option, _)):
            guard let payload = BoseQCCodec.shortcutWrite(optionID: option) else { throw DriverError.unsupported }
            replace(try BoseQCCodec.shortcut(await client.setGet(BoseFunction.shortcut, payload)))

        case (BoseSettingID.selfVoice, .choice(let option, _)):
            guard let payload = BoseQCCodec.selfVoiceWrite(optionID: option) else { throw DriverError.unsupported }
            replace(try BoseQCCodec.selfVoice(await client.setGet(BoseFunction.selfVoice, payload)))

        case (BoseSettingID.autoOff, .choice(let option, _)):
            guard let payload = BoseQCCodec.autoOffWrite(optionID: option) else { throw DriverError.unsupported }
            replace(try BoseQCCodec.autoOff(await client.setGet(BoseFunction.autoOff, payload)))

        case (BoseSettingID.voicePrompts, .toggle(let isOn)):
            let flags = try BoseQCCodec.flags(await client.get(BoseFunction.voicePrompts), BoseFunction.voicePrompts)
            let updated = BoseQCCodec.setting(flags, bit: BoseQCCodec.voicePromptsBit, on: isOn)
            // The headphones don't reply to this write; read it back instead.
            try await client.send(BMAPPacket(BoseFunction.voicePrompts, .setGet, [updated]))
            try await Task.sleep(for: settleDelay)
            let setting = try BoseQCCodec.voicePrompts(await client.get(BoseFunction.voicePrompts))
            replace(setting)
            guard setting.value == .toggle(isOn) else { throw DriverError.verificationFailed }

        case (BoseSettingID.rememberMode, .toggle(let isOn)):
            replace(try BoseQCCodec.rememberMode(await client.setGet(BoseFunction.rememberMode, [isOn ? 1 : 0])))

        case (BoseSettingID.multipoint, .toggle(let isOn)):
            let flags = try BoseQCCodec.flags(await client.get(BoseFunction.multipoint), BoseFunction.multipoint)
            let updated = BoseQCCodec.setting(flags, bit: 0x01, on: isOn)
            replace(try BoseQCCodec.multipoint(await client.setGet(BoseFunction.multipoint, [updated])))

        default:
            throw DriverError.unsupported
        }
    }

    private func replace(_ setting: DeviceSetting) {
        if let index = state.settings.firstIndex(where: { $0.id == setting.id }) {
            state.settings[index] = setting
        } else {
            state.settings.append(setting)
        }
    }

    private func selectMode(slot: Int) async throws {
        let mask = try await readSlotMask()
        guard (0..<BoseModeCatalog.slotCount).contains(slot), mask & Self.bit(slot) != 0 else {
            throw DriverError.unsupported
        }
        try await client.start(BoseFunction.currentMode, [UInt8(slot), 0x00])
        try await Task.sleep(for: settleDelay)
        try await readModes(recordsToo: false)
    }

    /// Writes a mode record, verifies it, enables the slot, then switches to the mode.
    private func saveMode(_ mode: ListeningMode, slot: Int) async throws {
        let existing = try await editableRecord(slot: slot)
        guard let record = BoseModeCodec.record(for: mode, slot: UInt8(slot), existing: existing) else {
            throw DriverError.unsupported
        }
        // Read the live mask: the phone may have added or removed a mode since the last refresh.
        let mask = try await readSlotMask()
        let otherPresets = (0..<BoseModeCatalog.slotCount)
            .filter { $0 != slot && mask & Self.bit($0) != 0 }
            .compactMap { records[$0]?.presetID }
        guard !otherPresets.contains(record.presetID) else { throw DriverError.unsupported }

        // The headphones don't reliably answer this write, so verify by reading the record back
        // before the slot is enabled.
        try await client.send(BMAPPacket(BoseFunction.modeRecord, .setGet, record.writePayload))
        try await Task.sleep(for: settleDelay)
        let stored = try await readRecord(slot: slot)
        guard stored.presetID == record.presetID, stored.noiseLevel == record.noiseLevel,
            stored.windBlock == record.windBlock
        else { throw DriverError.verificationFailed }

        let enabled = mask | Self.bit(slot)
        if enabled != mask {
            try await writeSlotMask(enabled)
        }
        // Switching applies the new settings right away (and selects a newly added mode).
        try await client.start(BoseFunction.currentMode, [UInt8(slot), 0x00])
        try await Task.sleep(for: settleDelay)
        try await readModes()
    }

    private func deleteMode(slot: Int) async throws {
        try await editableRecord(slot: slot)
        let mask = try await readSlotMask()
        guard mask & Self.bit(slot) != 0 else {
            try await readModes()
            return
        }
        try await writeSlotMask(mask & ~Self.bit(slot))
        try await Task.sleep(for: settleDelay)
        try await readModes()
    }

    /// Re-reads a custom slot's record and refuses built-in slots.
    @discardableResult
    private func editableRecord(slot: Int) async throws -> BoseModeRecord {
        guard (0..<BoseModeCatalog.slotCount).contains(slot), !BoseModeCatalog.builtInSlots.contains(slot) else {
            throw DriverError.unsupported
        }
        let record = try await readRecord(slot: slot)
        guard record.isDeletable else { throw DriverError.unsupported }
        return record
    }

    private func writeSlotMask(_ mask: UInt8) async throws {
        // Built-in modes must never be disabled.
        let builtIn = BoseModeCatalog.builtInSlots.reduce(UInt8(0)) { $0 | Self.bit($1) }
        guard mask & builtIn == builtIn else { throw DriverError.unsupported }
        let reply = try await client.setGet(BoseFunction.modeSlots, [UInt8(BoseModeCatalog.slotCount), mask])
        slotMask = try BoseModeCodec.slotMask(reply).mask
        guard slotMask == mask else { throw DriverError.verificationFailed }
    }

    private static func bit(_ slot: Int) -> UInt8 { 1 << UInt8(slot) }

    // MARK: Helpers

    /// Runs a read that some firmware may not support. Connection problems still propagate.
    private func optional<T: Sendable>(_ read: () async throws -> T) async throws -> T? {
        do {
            return try await read()
        } catch {
            if Self.driverError(for: error) == .connectionLost { throw error }
            Self.logger.notice("Optional read failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
