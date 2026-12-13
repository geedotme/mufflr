/// A change the app asks a driver to make.
public enum DeviceCommand: Sendable, Equatable {
    /// `slot` is a `ModeSlot.id`.
    case selectMode(slot: Int)
    /// Stores a mode in a slot. Fills the slot if it was empty.
    case saveMode(slot: Int, ListeningMode)
    case deleteMode(slot: Int)
    case setVolume(Int)
    /// New values for every equalizer band, in the order of `Equalizer.bands`.
    case setEqualizer([Int])
    /// Sets a setting. For a choice only `selected` is read; `options` may be empty.
    case setSetting(id: String, value: SettingValue)
    /// Asks the headphones to connect to a paired device. `address` is a `SourceDevice.address`.
    case connectSource(address: String)
    /// Asks the headphones to drop a connected device. Never the Mac Mufflr runs on.
    case disconnectSource(address: String)
}

/// How much state to read.
public enum RefreshScope: Sendable {
    /// Everything, used after connecting.
    case full
    /// Values that change on their own: battery, current mode, volume, audio source, connected devices.
    case live
}

/// Talks to one connected pair of headphones.
///
/// A driver turns the app's capability model into the headphones' own protocol. Drivers are
/// created by a `DriverDescriptor` once a matching device has been found and its transport opened.
///
/// Methods throw `DriverError`. A driver must validate commands itself (ranges, slots, options)
/// and never send a write it can't justify from what it read.
public protocol HeadphoneDriver: Sendable {
    /// Reads state from the headphones and returns the whole, updated state.
    func refresh(_ scope: RefreshScope) async throws -> DeviceState

    /// Applies a change and returns the whole, updated state.
    func perform(_ command: DeviceCommand) async throws -> DeviceState

    /// Closes the connection.
    func close() async
}

/// How well a driver has been tested.
public enum SupportLevel: String, Sendable, CaseIterable {
    /// Tested end to end by a maintainer on real hardware.
    case supported
    /// Added and tested by a contributor who owns the device.
    case community
    /// Reads work; some writes are untested.
    case experimental
}

/// Describes a driver and the headphones it handles.
public struct DriverDescriptor: Sendable, Identifiable {
    /// Reverse-DNS style identifier, e.g. `"bose.qc-headphones"`.
    public var id: String
    public var displayName: String
    public var supportLevel: SupportLevel
    public var devices: Set<DeviceIdentity>
    /// UUID of the service the driver talks to, used to find the RFCOMM channel over SDP.
    public var serviceUUID: UInt16
    public var makeDriver: @Sendable (any ByteTransport) -> any HeadphoneDriver

    public init(
        id: String,
        displayName: String,
        supportLevel: SupportLevel,
        devices: Set<DeviceIdentity>,
        serviceUUID: UInt16,
        makeDriver: @escaping @Sendable (any ByteTransport) -> any HeadphoneDriver
    ) {
        self.id = id
        self.displayName = displayName
        self.supportLevel = supportLevel
        self.devices = devices
        self.serviceUUID = serviceUUID
        self.makeDriver = makeDriver
    }
}

/// The drivers the app knows about.
public struct DriverRegistry: Sendable {
    public var drivers: [DriverDescriptor]

    public init(_ drivers: [DriverDescriptor]) {
        self.drivers = drivers
    }

    public func driver(for identity: DeviceIdentity) -> DriverDescriptor? {
        drivers.first { $0.devices.contains(identity) }
    }
}
