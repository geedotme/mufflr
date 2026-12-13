/// A driver that simulates headphones in memory.
///
/// Used for SwiftUI previews, UI development without hardware (`Mufflr --demo`) and tests.
public actor DemoDriver: HeadphoneDriver {
    private var state: DeviceState

    public init(state: DeviceState = .demo) {
        self.state = state
    }

    public func refresh(_ scope: RefreshScope) async throws -> DeviceState {
        state
    }

    public func perform(_ command: DeviceCommand) async throws -> DeviceState {
        switch command {
        case .selectMode(let slot):
            guard state.modes?.slot(id: slot)?.mode != nil else { throw DriverError.unsupported }
            state.modes?.currentSlot = slot
        case .saveMode(let slot, let mode):
            guard state.modes?.slot(id: slot)?.isEditable == true else { throw DriverError.unsupported }
            state.modes?.setMode(mode, inSlot: slot)
        case .deleteMode(let slot):
            guard state.modes?.slot(id: slot)?.isEditable == true else { throw DriverError.unsupported }
            state.modes?.setMode(nil, inSlot: slot)
            if state.modes?.currentSlot == slot {
                let fallback = state.modes?.filledSlots.first?.id
                state.modes?.currentSlot = fallback
            }
        case .setVolume(let value):
            guard let range = state.volume?.range, range.contains(value) else { throw DriverError.unsupported }
            state.volume?.value = value
        case .setEqualizer(let values):
            state.equalizer = state.equalizer?.with(values: values)
        case .setSetting(let id, let value):
            guard let index = state.settings.firstIndex(where: { $0.id == id }) else { break }
            switch (state.settings[index].value, value) {
            case (.toggle, .toggle):
                state.settings[index].value = value
            case (.choice(_, let options), .choice(let selected, _)):
                state.settings[index].value = .choice(selected: selected, options: options)
            default:
                break
            }
        case .connectSource(let address):
            guard let index = state.sourceDevices?.firstIndex(where: { $0.address == address }) else {
                throw DriverError.unsupported
            }
            state.sourceDevices?[index].isConnected = true
        case .disconnectSource(let address):
            guard let index = state.sourceDevices?.firstIndex(where: { $0.address == address }),
                state.sourceDevices?[index].isThisDevice == false
            else { throw DriverError.unsupported }
            state.sourceDevices?[index].isConnected = false
        }
        return state
    }

    public func close() async {}
}

extension DeviceState {
    /// Sample state used by the demo driver and previews.
    public static let demo = DeviceState(
        info: DeviceInfo(name: "Demo Headphones", model: "Demo Headphones", firmware: "1.0.0"),
        battery: Battery(percent: 60),
        modes: ListeningModes(
            slots: [
                ModeSlot(
                    id: 0,
                    mode: ListeningMode(
                        presetID: 1, name: "Quiet", symbol: "person", summary: "Full noise cancelling"),
                    isEditable: false),
                ModeSlot(
                    id: 1,
                    mode: ListeningMode(
                        presetID: 2, name: "Aware", symbol: "sun.max", summary: "Hear your surroundings"),
                    isEditable: false),
                ModeSlot(
                    id: 2,
                    mode: ListeningMode(
                        presetID: 8, name: "Outdoor", symbol: "mountain.2", noiseCancelling: 10, windBlock: true),
                    isEditable: true),
                ModeSlot(id: 3, mode: nil, isEditable: true),
            ],
            currentSlot: 0,
            catalog: [
                ModePreset(id: 8, name: "Outdoor", symbol: "mountain.2"),
                ModePreset(id: 13, name: "Focus", symbol: "lightbulb"),
                ModePreset(id: 12, name: "Music", symbol: "music.note"),
            ]
        ),
        volume: Level(value: 14, range: 0...32),
        equalizer: Equalizer(
            bands: [
                EqualizerBand(id: 0, name: "Bass", value: 0, range: -10...10),
                EqualizerBand(id: 1, name: "Mid", value: 0, range: -10...10),
                EqualizerBand(id: 2, name: "Treble", value: 0, range: -10...10),
            ],
            presets: [EqualizerPreset(name: "Bass Boost", values: [6, 0, 0])]
        ),
        settings: [
            DeviceSetting(
                id: "voicePrompts", title: "Voice Prompts", hint: "Spoken battery and connection alerts.",
                value: .toggle(false)),
            DeviceSetting(
                id: "autoOff", title: "Auto-Off", hint: "Power off after this long with no audio.",
                value: .choice(
                    selected: "0",
                    options: [SettingOption(id: "0", title: "Never"), SettingOption(id: "20", title: "20 minutes")])),
        ],
        activeSource: AudioSource(address: "11-22-33-44-55-66"),
        sourceDevices: [
            SourceDevice(address: "11-22-33-44-55-66", name: "This Mac", isConnected: true, isThisDevice: true),
            SourceDevice(address: "11-22-33-44-55-77", name: "Phone", isConnected: true),
            SourceDevice(address: "11-22-33-44-55-88", name: "Tablet", isConnected: false),
        ]
    )
}
