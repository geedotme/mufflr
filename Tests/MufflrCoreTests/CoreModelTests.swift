import Testing

@testable import MufflrCore

@Suite("Core model")
struct CoreModelTests {
    @Test func levelClampsAndReportsFraction() {
        let level = Level(value: 40, range: 0...32)
        #expect(level.value == 32)
        #expect(level.fraction == 1)
        #expect(Level(value: 8, range: 0...32).fraction == 0.25)
    }

    @Test func batteryIsClamped() {
        #expect(Battery(percent: 120).percent == 100)
        #expect(Battery(percent: -1).percent == 0)
    }

    @Test func equalizerMatchesPresetAndClamps() {
        let eq = DeviceState.demo.equalizer!
        #expect(eq.isFlat)
        #expect(eq.matchingPreset == nil)

        let boosted = eq.with(values: [6, 0, 0])
        #expect(boosted.matchingPreset?.name == "Bass Boost")
        #expect(eq.with(values: [99, -99, 0]).values == [10, -10, 0])
    }

    @Test func availablePresetsExcludeModesInUse() {
        let modes = DeviceState.demo.modes!
        #expect(modes.availablePresets.map(\.name) == ["Focus", "Music"])
        #expect(modes.filledSlots.count == 3)
        #expect(modes.current?.name == "Quiet")
    }

    @Test func registryFindsDriverByIdentity() {
        let identity = DeviceIdentity(vendorID: 0x1234, productID: 0x0001)
        let descriptor = DriverDescriptor(
            id: "test", displayName: "Test", supportLevel: .experimental, devices: [identity], serviceUUID: 0x1101
        ) { _ in DemoDriver() }
        let registry = DriverRegistry([descriptor])
        #expect(registry.driver(for: identity)?.id == "test")
        #expect(registry.driver(for: DeviceIdentity(vendorID: 0x1234, productID: 0x0002)) == nil)
    }

    @Test func demoDriverAppliesCommands() async throws {
        let driver = DemoDriver()
        var state = try await driver.perform(.selectMode(slot: 2))
        #expect(state.modes?.current?.name == "Outdoor")

        state = try await driver.perform(.setSetting(id: "voicePrompts", value: .toggle(true)))
        #expect(state.setting(id: "voicePrompts")?.value == .toggle(true))

        state = try await driver.perform(.setSetting(id: "autoOff", value: .choice(selected: "20", options: [])))
        #expect(state.setting(id: "autoOff")?.value.selectedOption == "20")
        if case .choice(_, let options) = state.setting(id: "autoOff")?.value {
            #expect(options.count == 2, "options must be kept when only the selection changes")
        }

        state = try await driver.perform(.deleteMode(slot: 2))
        #expect(state.modes?.current?.name == "Quiet")
    }
}
