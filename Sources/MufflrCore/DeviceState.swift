/// Identifies a headphone model by its Bluetooth Device ID (SDP PnP Information) record.
public struct DeviceIdentity: Sendable, Hashable, CustomStringConvertible {
    public var vendorID: UInt16
    public var productID: UInt16

    public init(vendorID: UInt16, productID: UInt16) {
        self.vendorID = vendorID
        self.productID = productID
    }

    public var description: String {
        "vendor 0x\(String(vendorID, radix: 16, uppercase: true)) product 0x\(String(productID, radix: 16, uppercase: true))"
    }
}

/// Everything the app shows about a connected pair of headphones.
///
/// Every capability is optional: a driver fills in only what its headphones support,
/// and the app hides whatever is `nil` or empty.
public struct DeviceState: Sendable, Equatable {
    public var info: DeviceInfo
    public var battery: Battery?
    public var modes: ListeningModes?
    public var volume: Level?
    public var equalizer: Equalizer?
    public var settings: [DeviceSetting]
    public var activeSource: AudioSource?
    /// Phones, computers and other devices paired with the headphones, connected or not.
    public var sourceDevices: [SourceDevice]?

    public init(
        info: DeviceInfo,
        battery: Battery? = nil,
        modes: ListeningModes? = nil,
        volume: Level? = nil,
        equalizer: Equalizer? = nil,
        settings: [DeviceSetting] = [],
        activeSource: AudioSource? = nil,
        sourceDevices: [SourceDevice]? = nil
    ) {
        self.info = info
        self.battery = battery
        self.modes = modes
        self.volume = volume
        self.equalizer = equalizer
        self.settings = settings
        self.activeSource = activeSource
        self.sourceDevices = sourceDevices
    }

    public func setting(id: String) -> DeviceSetting? {
        settings.first { $0.id == id }
    }
}

public struct DeviceInfo: Sendable, Equatable {
    /// The name the user gave the headphones.
    public var name: String
    /// The marketing model name, e.g. "Bose QuietComfort Headphones".
    public var model: String
    public var firmware: String?

    public init(name: String, model: String, firmware: String? = nil) {
        self.name = name
        self.model = model
        self.firmware = firmware
    }
}

public struct Battery: Sendable, Equatable {
    /// 0–100.
    public var percent: Int
    public var isCharging: Bool?

    public init(percent: Int, isCharging: Bool? = nil) {
        self.percent = min(max(percent, 0), 100)
        self.isCharging = isCharging
    }
}

/// A bounded integer value, such as volume.
public struct Level: Sendable, Equatable {
    public var value: Int
    public var range: ClosedRange<Int>

    public init(value: Int, range: ClosedRange<Int>) {
        self.range = range
        self.value = range.clamp(value)
    }

    /// The value as a fraction of the range, 0…1.
    public var fraction: Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        return Double(value - range.lowerBound) / Double(range.upperBound - range.lowerBound)
    }
}

/// The device the headphones are currently playing audio from.
public struct AudioSource: Sendable, Equatable {
    /// Bluetooth address, formatted `AA-BB-CC-DD-EE-FF`.
    public var address: String

    public init(address: String) {
        self.address = address
    }
}

/// A device paired with the headphones, such as a phone or a computer.
public struct SourceDevice: Sendable, Equatable, Identifiable {
    /// Bluetooth address, formatted `AA-BB-CC-DD-EE-FF`.
    public var address: String
    public var name: String
    public var isConnected: Bool
    /// The Mac Mufflr runs on. It can't be disconnected from Mufflr: that would end the session.
    public var isThisDevice: Bool

    public var id: String { address }

    public init(address: String, name: String, isConnected: Bool, isThisDevice: Bool = false) {
        self.address = address
        self.name = name
        self.isConnected = isConnected
        self.isThisDevice = isThisDevice
    }
}

extension ClosedRange where Bound: Comparable {
    public func clamp(_ value: Bound) -> Bound {
        Swift.min(Swift.max(value, lowerBound), upperBound)
    }
}
