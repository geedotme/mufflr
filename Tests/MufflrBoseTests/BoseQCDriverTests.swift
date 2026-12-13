import MufflrCore
import Testing

@testable import MufflrBose

@Suite("Bose QC driver")
struct BoseQCDriverTests {
    let headphones = FakeBoseHeadphones()
    let driver: BoseQCDriver

    init() {
        driver = BoseQCDriver(client: BMAPClient(transport: headphones), settleDelay: .zero)
    }

    @Test func readsFullState() async throws {
        let state = try await driver.refresh(.full)
        #expect(state.info.name == "Bose QC Headphones")
        #expect(state.info.firmware == "1.0.6-80+f5f219b")
        #expect(state.battery?.percent == 60)
        #expect(state.volume == Level(value: 14, range: 0...32))
        #expect(state.equalizer?.values == [0, 0, 0])
        #expect(state.equalizer?.bands.map(\.name) == ["Bass", "Mid", "Treble"])
        #expect(state.activeSource?.address == "11-22-33-44-55-66")

        #expect(state.settings.map(\.id) == BoseSettingID.order)
        #expect(state.setting(id: BoseSettingID.shortcut)?.value.selectedOption == "spotify")
        #expect(state.setting(id: BoseSettingID.selfVoice)?.value.selectedOption == "2")
        #expect(state.setting(id: BoseSettingID.autoOff)?.value.selectedOption == "0")
        #expect(state.setting(id: BoseSettingID.voicePrompts)?.value == .toggle(false))
        #expect(state.setting(id: BoseSettingID.rememberMode)?.value == .toggle(true))
        #expect(state.setting(id: BoseSettingID.multipoint)?.value == .toggle(true))

        let modes = try #require(state.modes)
        #expect(modes.slots.map { $0.mode?.name } == ["Quiet", "Aware", "Outdoor", nil])
        #expect(modes.slots.map(\.isEditable) == [false, false, true, true])
        #expect(modes.currentSlot == 0)
        #expect(modes.slots[2].mode?.noiseCancelling == 10)
        #expect(modes.slots[2].mode?.windBlock == true)
        #expect(modes.slots[0].mode?.noiseCancelling == nil)
        #expect(!modes.availablePresets.contains { $0.name == "Outdoor" })
        #expect(modes.availablePresets.count == 9)
    }

    @Test func changesVolumeAndEqualizer() async throws {
        _ = try await driver.refresh(.full)
        var state = try await driver.perform(.setVolume(20))
        #expect(state.volume?.value == 20)

        state = try await driver.perform(.setEqualizer([-8, -2, 0]))
        #expect(state.equalizer?.values == [-8, -2, 0])
        #expect(state.equalizer?.matchingPreset?.name == "Bass Reducer")
        #expect(headphones.value(BoseFunction.equalizer)?[2] == 0xF8)

        // Only changed bands are written.
        let writes = headphones.sentPackets.filter { $0.function == BoseFunction.equalizer && $0.op == .setGet }
        #expect(writes.count == 2)
    }

    @Test func changesSettings() async throws {
        _ = try await driver.refresh(.full)
        var state = try await driver.perform(
            .setSetting(id: BoseSettingID.shortcut, value: .choice(selected: "battery", options: [])))
        #expect(state.setting(id: BoseSettingID.shortcut)?.value.selectedOption == "battery")
        #expect(headphones.value(BoseFunction.shortcut)?[2] == 0x03)

        state = try await driver.perform(
            .setSetting(id: BoseSettingID.selfVoice, value: .choice(selected: "3", options: [])))
        #expect(state.setting(id: BoseSettingID.selfVoice)?.value.selectedOption == "3")

        state = try await driver.perform(
            .setSetting(id: BoseSettingID.autoOff, value: .choice(selected: "20", options: [])))
        #expect(state.setting(id: BoseSettingID.autoOff)?.value.selectedOption == "20")

        state = try await driver.perform(.setSetting(id: BoseSettingID.voicePrompts, value: .toggle(true)))
        #expect(state.setting(id: BoseSettingID.voicePrompts)?.value == .toggle(true))
        #expect(headphones.value(BoseFunction.voicePrompts)?.first == 0xA1, "other bits must be kept")

        state = try await driver.perform(.setSetting(id: BoseSettingID.rememberMode, value: .toggle(false)))
        #expect(state.setting(id: BoseSettingID.rememberMode)?.value == .toggle(false))

        state = try await driver.perform(.setSetting(id: BoseSettingID.multipoint, value: .toggle(false)))
        #expect(state.setting(id: BoseSettingID.multipoint)?.value == .toggle(false))
        #expect(headphones.value(BoseFunction.multipoint) == [0x06])
    }

    @Test func switchesModes() async throws {
        _ = try await driver.refresh(.full)
        let state = try await driver.perform(.selectMode(slot: 2))
        #expect(state.modes?.current?.name == "Outdoor")
    }

    @Test func addsEditsAndDeletesAMode() async throws {
        var state = try await driver.refresh(.full)
        let focus = ListeningMode(
            presetID: 13, name: "Focus", symbol: "lightbulb", noiseCancelling: 5, windBlock: false)

        state = try await driver.perform(.saveMode(slot: 3, focus))
        #expect(state.modes?.slots[3].mode?.name == "Focus")
        #expect(state.modes?.slots[3].mode?.noiseCancelling == 5)
        #expect(state.modes?.currentSlot == 3)
        #expect(headphones.value(BoseFunction.modeSlots) == [0x04, 0x0F])
        let record = try #require(headphones.record(3))
        #expect(record[2] == 13)
        #expect(record[42] == 5)
        #expect(BoseQCCodec.ascii(record[6..<38]) == "Focus")

        var windy = focus
        windy.noiseCancelling = 10
        windy.windBlock = true
        state = try await driver.perform(.saveMode(slot: 3, windy))
        #expect(state.modes?.slots[3].mode?.noiseCancelling == 10)
        #expect(state.modes?.slots[3].mode?.windBlock == true)
        #expect(headphones.record(3)?[42] == 0)

        state = try await driver.perform(.deleteMode(slot: 3))
        #expect(state.modes?.slots[3].mode == nil)
        #expect(state.modes?.currentSlot == 0)
        #expect(headphones.value(BoseFunction.modeSlots) == [0x04, 0x07])
    }

    @Test func refusesToChangeBuiltInModes() async throws {
        _ = try await driver.refresh(.full)
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(.deleteMode(slot: 0))
        }
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(.saveMode(slot: 1, Self.focus))
        }
        #expect(headphones.value(BoseFunction.modeSlots) == RecordedReplies.slotMask)
    }

    static let focus = ListeningMode(
        presetID: 13, name: "Focus", symbol: "lightbulb", noiseCancelling: 5, windBlock: false)

    @Test func keepsModesAddedOnThePhone() async throws {
        _ = try await driver.refresh(.full)
        // The phone adds Focus to slot 3 after Mufflr's last refresh.
        headphones.state.withLock {
            $0.records[3] = RecordedReplies.record(
                slot: 3, preset: 13, deletable: true, inUse: true, name: "Focus", noise: 5, wind: false)
            $0.values[BoseFunction.modeSlots] = [0x04, 0x0F]
        }
        var outdoor = try #require(try await driver.refresh(.live).modes?.slot(id: 2)?.mode)
        outdoor.windBlock = false
        let state = try await driver.perform(.saveMode(slot: 2, outdoor))
        #expect(headphones.value(BoseFunction.modeSlots) == [0x04, 0x0F])
        #expect(state.modes?.slot(id: 3)?.mode?.name == "Focus")
    }

    @Test func concurrentSaveAndDeleteStayConsistent() async throws {
        _ = try await driver.refresh(.full)
        var outdoor = try #require(try await driver.refresh(.live).modes?.slot(id: 2)?.mode)
        outdoor.noiseCancelling = 3
        async let save = driver.perform(.saveMode(slot: 2, outdoor))
        async let delete = driver.perform(.deleteMode(slot: 2))
        _ = try await (save, delete)
        // Whatever the order, an enabled slot must hold a real preset.
        let mask = try #require(headphones.value(BoseFunction.modeSlots))[1]
        if mask & 0x04 != 0 {
            #expect(headphones.record(2)?[2] == 8)
        }
        let writes = headphones.sentPackets.filter { $0.function == BoseFunction.modeSlots && $0.op == .setGet }
        #expect(writes.count <= 1)
    }

    @Test func rejectedRecordWriteDoesNotEnableTheSlot() async throws {
        _ = try await driver.refresh(.full)
        headphones.state.withLock { $0.rejectRecordWrites = true }
        await #expect(throws: DriverError.verificationFailed) {
            try await driver.perform(.saveMode(slot: 3, Self.focus))
        }
        #expect(headphones.value(BoseFunction.modeSlots) == RecordedReplies.slotMask)
        #expect(headphones.value(BoseFunction.currentMode) == [0x00])
    }

    @Test func refusesPresetsOutsideTheCatalogAndDuplicates() async throws {
        _ = try await driver.refresh(.full)
        var unknown = Self.focus
        unknown.presetID = 0
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.saveMode(slot: 3, unknown)) }
        var duplicate = Self.focus
        duplicate.presetID = 8  // Outdoor is already in slot 2.
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.saveMode(slot: 3, duplicate)) }
        #expect(!headphones.sentPackets.contains { $0.function == BoseFunction.modeRecord && $0.op == .setGet })
    }

    @Test func untrustworthyModeRecordsHideModes() async throws {
        headphones.state.withLock { $0.swappedRecords = [0: 2] }
        let state = try await driver.refresh(.full)
        #expect(state.modes == nil)
        #expect(state.battery?.percent == 60, "the rest of the device keeps working")
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.deleteMode(slot: 0)) }
        #expect(headphones.value(BoseFunction.modeSlots) == RecordedReplies.slotMask)
    }

    @Test func equalizerPresetUsesLiveValues() async throws {
        _ = try await driver.refresh(.full)
        // The phone sets Mid to +4 after Mufflr's last refresh.
        headphones.state.withLock { $0.values[BoseFunction.equalizer]![6] = 0x04 }
        let state = try await driver.perform(.setEqualizer([6, 0, 0]))
        #expect(state.equalizer?.values == [6, 0, 0])
    }

    @Test func neverGuessesFlagsForReadModifyWrite() async throws {
        _ = try await driver.refresh(.full)
        headphones.state.withLock { $0.values[BoseFunction.multipoint] = [] }
        await #expect(throws: DriverError.unexpectedReply) {
            try await driver.perform(.setSetting(id: BoseSettingID.multipoint, value: .toggle(false)))
        }
        #expect(!headphones.sentPackets.contains { $0.function == BoseFunction.multipoint && $0.op == .setGet })
    }

    @Test func rejectsInvalidValuesWithoutWriting() async throws {
        _ = try await driver.refresh(.full)
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.setVolume(80)) }
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.setEqualizer([11, 0, 0])) }
        await #expect(throws: DriverError.unsupported) { try await driver.perform(.selectMode(slot: 3)) }
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(.setSetting(id: BoseSettingID.autoOff, value: .choice(selected: "7", options: [])))
        }
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(
                .setSetting(id: BoseSettingID.shortcut, value: .choice(selected: "off", options: [])))
        }
        #expect(!headphones.sentPackets.contains { $0.op == .setGet || $0.op == .start })
    }

    @Test func connectionLossIsReported() async throws {
        _ = try await driver.refresh(.full)
        headphones.disconnect()
        try await Task.sleep(for: .milliseconds(20))
        await #expect(throws: DriverError.connectionLost) { try await driver.refresh(.live) }
    }

    @Test func liveRefreshReadsChangingValues() async throws {
        _ = try await driver.refresh(.full)
        headphones.state.withLock {
            $0.values[BoseFunction.battery] = [0x32, 0xFF, 0xFF, 0x00]
            $0.values[BoseFunction.currentMode] = [0x01]
        }
        let state = try await driver.refresh(.live)
        #expect(state.battery?.percent == 50)
        #expect(state.modes?.current?.name == "Aware")
    }

    @Test func readsPairedDevices() async throws {
        let state = try await driver.refresh(.full)
        let devices = try #require(state.sourceDevices)
        #expect(devices.map(\.name) == ["Test Mac", "Test Phone"])
        #expect(devices.map(\.address) == ["11-22-33-44-55-66", "11-22-33-44-55-77"])
        #expect(devices.map(\.isConnected) == [true, true])
        #expect(devices.map(\.isThisDevice) == [true, false])

        // Names are read once; live refreshes only re-read the list.
        headphones.state.withLock { $0.connectedMask = 0x01 }
        let live = try await driver.refresh(.live)
        #expect(live.sourceDevices?.map(\.isConnected) == [true, false])
        let infoReads = headphones.sentPackets.filter { $0.function == BoseFunction.pairedDeviceInfo }
        #expect(infoReads.count == 2)
    }

    @Test func disconnectsAndReconnectsAPhone() async throws {
        _ = try await driver.refresh(.full)
        let phone = "11-22-33-44-55-77"
        var state = try await driver.perform(.disconnectSource(address: phone))
        #expect(state.sourceDevices?.last?.isConnected == false)
        #expect(
            headphones.sentPackets.contains {
                $0.function == BoseFunction.disconnectSource && $0.op == .start && $0.payload == RecordedReplies.phone
            })

        state = try await driver.perform(.connectSource(address: phone))
        #expect(state.sourceDevices?.last?.isConnected == true)
        #expect(
            headphones.sentPackets.contains {
                $0.function == BoseFunction.connectSource && $0.op == .start
                    && $0.payload == [0x00] + RecordedReplies.phone
            })
    }

    @Test func refusesToDisconnectThisMacOrUnknownDevices() async throws {
        _ = try await driver.refresh(.full)
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(.disconnectSource(address: "11-22-33-44-55-66"))
        }
        await #expect(throws: DriverError.unsupported) {
            try await driver.perform(.connectSource(address: "AA-BB-CC-DD-EE-FF"))
        }
        #expect(!headphones.sentPackets.contains { $0.op == .start })
    }

    @Test func connectThatNeverHappensIsReported() async throws {
        headphones.state.withLock {
            $0.connectedMask = 0x01
            $0.connectNeverCompletes = true
        }
        _ = try await driver.refresh(.full)
        await #expect(throws: DriverError.verificationFailed) {
            try await driver.perform(.connectSource(address: "11-22-33-44-55-77"))
        }
    }
}

@Suite("Bose codec")
struct BoseQCCodecTests {
    @Test func modeRecordRoundTrips() throws {
        let payload = RecordedReplies.records[2]!
        let record = try BoseModeRecord(payload: payload)
        #expect(record.presetID == 8)
        #expect(record.name == "Outdoor")
        #expect(record.windBlock)
        #expect(record.writePayload.count == BoseModeRecord.writeLength)
        #expect(record.writePayload[35] == 0)
        #expect(record.writePayload[38] == 1)
    }

    @Test func rejectsShortRecords() {
        #expect(throws: BMAPError.self) { try BoseModeRecord(payload: [0x00, 0x00, 0x01]) }
    }

    @Test func unknownShortcutActionIsShownAsOther() throws {
        let setting = try BoseQCCodec.shortcut([0x80, 0x09, 0x42])
        guard case .choice(let selected, let options) = setting.value else {
            Issue.record("expected a choice")
            return
        }
        #expect(selected == "raw-66")
        #expect(options.last?.title == "Other")
    }

    @Test func rejectsInvalidEqualizerRanges() {
        #expect(throws: BMAPError.self) { try BoseQCCodec.equalizer([0x0A, 0xF6, 0x00, 0x00]) }
        #expect(throws: BMAPError.self) { try BoseQCCodec.equalizer([0xF6, 0x0A, 0x0B, 0x00]) }
        #expect(throws: BMAPError.self) {
            try BoseQCCodec.equalizer([0xF6, 0x0A, 0x00, 0x00, 0xF6, 0x0A, 0x00, 0x00])
        }
    }

    @Test func parsesAndRejectsPairedDeviceLists() throws {
        let list = try BoseQCCodec.pairedDevices([0x02] + RecordedReplies.mac + RecordedReplies.phone)
        #expect(list.map(\.isConnected) == [false, true])
        #expect(throws: BMAPError.self) { try BoseQCCodec.pairedDevices([0x01, 0x11, 0x22]) }
        #expect(throws: BMAPError.self) { try BoseQCCodec.pairedDevices([]) }
        #expect(throws: BMAPError.self) {
            try BoseQCCodec.pairedDeviceName(RecordedReplies.mac + [0x01, 0x02, 0x03], address: "11-22-33-44-55-77")
        }
        #expect(BoseQCCodec.addressBytes("11-22-33-44-55-77") == RecordedReplies.phone)
        #expect(BoseQCCodec.addressBytes("11-22-33") == nil)
    }

    @Test func noAudioSourceWhenIdle() {
        #expect(BoseQCCodec.audioSource([0x00, 0x02, 0x00]) == nil)
    }

    @Test func catalogMatchesBoseApp() {
        #expect(
            BoseModeCatalog.addable.map(\.name) == [
                "Commute", "Focus", "Home", "Music", "Outdoor", "Relax", "Run", "Walk", "Work", "Workout",
            ])
    }
}
