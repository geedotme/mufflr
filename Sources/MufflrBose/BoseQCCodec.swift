import MufflrCore

/// BMAP function addresses used by the QuietComfort Headphones driver.
///
/// See docs/devices/bose-qc-headphones.md for how each one was found.
enum BoseFunction {
    static let firmware = BMAPFunction(0x00, 0x05)
    static let name = BMAPFunction(0x01, 0x02)
    static let voicePrompts = BMAPFunction(0x01, 0x03)
    static let autoOff = BMAPFunction(0x01, 0x04)
    static let equalizer = BMAPFunction(0x01, 0x07)
    static let shortcut = BMAPFunction(0x01, 0x09)
    static let multipoint = BMAPFunction(0x01, 0x0A)
    static let selfVoice = BMAPFunction(0x01, 0x0B)
    static let battery = BMAPFunction(0x02, 0x02)
    static let connectSource = BMAPFunction(0x04, 0x01)
    static let disconnectSource = BMAPFunction(0x04, 0x02)
    static let pairedDevices = BMAPFunction(0x04, 0x04)
    static let pairedDeviceInfo = BMAPFunction(0x04, 0x05)
    static let localAddress = BMAPFunction(0x04, 0x09)
    static let audioSource = BMAPFunction(0x05, 0x01)
    static let volume = BMAPFunction(0x05, 0x05)
    static let currentMode = BMAPFunction(0x1F, 0x03)
    static let rememberMode = BMAPFunction(0x1F, 0x05)
    static let modeRecord = BMAPFunction(0x1F, 0x06)
    static let modeSlots = BMAPFunction(0x1F, 0x08)
}

/// Pure functions that turn BMAP payloads into model values and back. Kept free of I/O so they
/// can be tested against recorded replies.
enum BoseQCCodec {
    // MARK: Device info

    static func ascii(_ bytes: some Collection<UInt8>) -> String {
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// `01.02`: `00` followed by the name.
    static func name(_ payload: [UInt8]) throws -> String {
        guard !payload.isEmpty else { throw BMAPError.malformedReply(BoseFunction.name) }
        return ascii(payload.dropFirst())
    }

    /// `02.02`: first byte is the charge in percent.
    static func battery(_ payload: [UInt8]) throws -> Battery {
        guard let percent = payload.first else { throw BMAPError.malformedReply(BoseFunction.battery) }
        return Battery(percent: Int(percent))
    }

    /// `05.05`: `max current`.
    static func volume(_ payload: [UInt8]) throws -> Level {
        guard payload.count >= 2 else { throw BMAPError.malformedReply(BoseFunction.volume) }
        return Level(value: Int(payload[1]), range: 0...Int(payload[0]))
    }

    /// `05.01`: `00 02 01 <address>` while a source is playing.
    static func audioSource(_ payload: [UInt8]) -> AudioSource? {
        guard payload.count >= 9, payload[2] == 0x01 else { return nil }
        return AudioSource(address: address(payload[3..<9]))
    }

    // MARK: Source devices

    /// Formats six address bytes as `AA-BB-CC-DD-EE-FF`.
    static func address(_ bytes: some Collection<UInt8>) -> String {
        bytes.map(\.hex).joined(separator: "-")
    }

    /// Parses `AA-BB-CC-DD-EE-FF` back into six bytes.
    static func addressBytes(_ address: String) -> [UInt8]? {
        let parts = address.split(separator: "-")
        guard parts.count == 6 else { return nil }
        let bytes = parts.compactMap { $0.count == 2 ? UInt8($0, radix: 16) : nil }
        return bytes.count == 6 ? bytes : nil
    }

    /// `04.04`: a mask of which listed devices are connected (bit n for device n), then one
    /// 6-byte address per paired device.
    static func pairedDevices(_ payload: [UInt8]) throws -> [(address: String, isConnected: Bool)] {
        guard let mask = payload.first, (payload.count - 1).isMultiple(of: 6), (payload.count - 1) / 6 <= 8 else {
            throw BMAPError.malformedReply(BoseFunction.pairedDevices)
        }
        return (0..<(payload.count - 1) / 6).map { index in
            let start = 1 + index * 6
            return (address(payload[start..<start + 6]), mask & (1 << UInt8(index)) != 0)
        }
    }

    /// `04.05`: `<address> <status> <two unknown bytes> <name>`.
    static func pairedDeviceName(_ payload: [UInt8], address expected: String) throws -> String {
        guard payload.count >= 9, address(payload[0..<6]) == expected else {
            throw BMAPError.malformedReply(BoseFunction.pairedDeviceInfo)
        }
        return ascii(payload.dropFirst(9))
    }

    /// `04.09`: the address of the device asking, i.e. this Mac.
    static func localAddress(_ payload: [UInt8]) throws -> String {
        guard payload.count == 6 else { throw BMAPError.malformedReply(BoseFunction.localAddress) }
        return address(payload)
    }

    // MARK: Equalizer

    static let bandNames = ["Bass", "Mid", "Treble"]

    static let equalizerPresets = [
        EqualizerPreset(name: "Bass Boost", values: [6, 0, 0]),
        EqualizerPreset(name: "Bass Reducer", values: [-8, -2, 0]),
        EqualizerPreset(name: "Treble Boost", values: [0, 0, 6]),
        EqualizerPreset(name: "Treble Reducer", values: [0, -2, -6]),
    ]

    /// `01.07`: per band `min max value band`, each a signed byte.
    static func equalizer(_ payload: [UInt8]) throws -> Equalizer {
        guard !payload.isEmpty, payload.count.isMultiple(of: 4) else {
            throw BMAPError.malformedReply(BoseFunction.equalizer)
        }
        var bands: [EqualizerBand] = []
        for offset in stride(from: 0, to: payload.count, by: 4) {
            let minimum = Int(Int8(bitPattern: payload[offset]))
            let maximum = Int(Int8(bitPattern: payload[offset + 1]))
            let value = Int(Int8(bitPattern: payload[offset + 2]))
            let id = Int(payload[offset + 3])
            // Never build a range from unchecked device data: `10...-10` would trap.
            guard minimum < maximum, (minimum...maximum).contains(value), !bands.contains(where: { $0.id == id })
            else { throw BMAPError.malformedReply(BoseFunction.equalizer) }
            bands.append(
                EqualizerBand(
                    id: id,
                    name: bandNames.indices.contains(id) ? bandNames[id] : "Band \(id + 1)",
                    value: value,
                    range: minimum...maximum))
        }
        return Equalizer(bands: bands.sorted { $0.id < $1.id }, presets: equalizerPresets)
    }

    static func equalizerWrite(band: Int, value: Int) -> [UInt8] {
        [UInt8(bitPattern: Int8(clamping: value)), UInt8(clamping: band)]
    }

    // MARK: Settings

    /// Only actions confirmed on hardware can be written. `0x0E` probably means "off" but is
    /// unconfirmed, so it is shown when present and not offered otherwise.
    static let shortcutOptions: [(action: UInt8, option: SettingOption)] = [
        (0x10, SettingOption(id: "spotify", title: "Spotify")),
        (0x03, SettingOption(id: "battery", title: "Hear Battery Level")),
    ]

    static let selfVoiceOptions = ["Off", "Low", "Medium", "High"]

    /// Values confirmed on hardware. 5 minutes and 1 hour exist in the Bose app but their values are
    /// unconfirmed, so they are only shown when the headphones already use them.
    static let autoOffOptions: [(minutes: UInt8, title: String)] = [
        (0, "Never"), (20, "20 minutes"), (40, "40 minutes"), (180, "3 hours"),
    ]

    /// `01.09`: `80 09 <action> …`.
    static func shortcut(_ payload: [UInt8]) throws -> DeviceSetting {
        guard payload.count >= 3 else { throw BMAPError.malformedReply(BoseFunction.shortcut) }
        let action = payload[2]
        var options = shortcutOptions.map(\.option)
        let selected: String
        if let known = shortcutOptions.first(where: { $0.action == action }) {
            selected = known.option.id
        } else {
            selected = "raw-\(action)"
            options.append(SettingOption(id: selected, title: action == 0x0E ? "Off" : "Other"))
        }
        return DeviceSetting(
            id: BoseSettingID.shortcut, title: "Shortcut Button",
            hint: "Action when you hold the left earcup button.",
            value: .choice(selected: selected, options: options))
    }

    static func shortcutWrite(optionID: String) -> [UInt8]? {
        guard let action = shortcutOptions.first(where: { $0.option.id == optionID })?.action else { return nil }
        return [0x80, 0x09, action]
    }

    /// `01.0B`: `01 <level> 0F`, level 0 Off … 3 High.
    static func selfVoice(_ payload: [UInt8]) throws -> DeviceSetting {
        guard payload.count >= 2 else { throw BMAPError.malformedReply(BoseFunction.selfVoice) }
        let options = selfVoiceOptions.enumerated().map { SettingOption(id: String($0.offset), title: $0.element) }
        return DeviceSetting(
            id: BoseSettingID.selfVoice, title: "Self Voice", hint: "Hear your own voice on calls.",
            value: .choice(selected: String(payload[1]), options: options))
    }

    static func selfVoiceWrite(optionID: String) -> [UInt8]? {
        guard let level = UInt8(optionID), Int(level) < selfVoiceOptions.count else { return nil }
        return [0x01, level]
    }

    /// `01.04`: minutes, 0 = never.
    static func autoOff(_ payload: [UInt8]) throws -> DeviceSetting {
        guard let minutes = payload.first else { throw BMAPError.malformedReply(BoseFunction.autoOff) }
        var options = autoOffOptions.map { SettingOption(id: String($0.minutes), title: $0.title) }
        if !autoOffOptions.contains(where: { $0.minutes == minutes }) {
            options.append(SettingOption(id: String(minutes), title: "\(minutes) minutes"))
        }
        return DeviceSetting(
            id: BoseSettingID.autoOff, title: "Auto-Off", hint: "Power off after this long with no audio.",
            value: .choice(selected: String(minutes), options: options))
    }

    static func autoOffWrite(optionID: String) -> [UInt8]? {
        guard let minutes = UInt8(optionID), autoOffOptions.contains(where: { $0.minutes == minutes }) else {
            return nil
        }
        return [minutes]
    }

    /// The first byte of a flags reply; read-modify-write must never guess it.
    static func flags(_ payload: [UInt8], _ function: BMAPFunction) throws -> UInt8 {
        guard let flags = payload.first else { throw BMAPError.malformedReply(function) }
        return flags
    }

    static let voicePromptsBit: UInt8 = 0x20

    /// `01.03`: bit 0x20 of the first byte.
    static func voicePrompts(_ payload: [UInt8]) throws -> DeviceSetting {
        guard let flags = payload.first else { throw BMAPError.malformedReply(BoseFunction.voicePrompts) }
        return DeviceSetting(
            id: BoseSettingID.voicePrompts, title: "Voice Prompts", hint: "Spoken battery and connection alerts.",
            value: .toggle(flags & voicePromptsBit != 0))
    }

    /// `1F.05`: `00` or `01`.
    static func rememberMode(_ payload: [UInt8]) throws -> DeviceSetting {
        guard let flag = payload.first else { throw BMAPError.malformedReply(BoseFunction.rememberMode) }
        return DeviceSetting(
            id: BoseSettingID.rememberMode, title: "Remember My Mode", hint: "Start in the last mode you used.",
            value: .toggle(flag != 0))
    }

    /// `01.0A`: bit 0 of the first byte.
    static func multipoint(_ payload: [UInt8]) throws -> DeviceSetting {
        guard let flags = payload.first else { throw BMAPError.malformedReply(BoseFunction.multipoint) }
        return DeviceSetting(
            id: BoseSettingID.multipoint, title: "Multipoint", hint: "Connect to two devices at once.",
            value: .toggle(flags & 0x01 != 0))
    }

    static func setting(_ flags: UInt8, bit: UInt8, on: Bool) -> UInt8 {
        on ? flags | bit : flags & ~bit
    }
}

/// Setting identifiers used by the Bose driver.
public enum BoseSettingID {
    public static let shortcut = "shortcut"
    public static let selfVoice = "selfVoice"
    public static let autoOff = "autoOff"
    public static let voicePrompts = "voicePrompts"
    public static let rememberMode = "rememberMode"
    public static let multipoint = "multipoint"

    /// The order settings are shown in.
    static let order = [shortcut, selfVoice, autoOff, voicePrompts, rememberMode, multipoint]
}
