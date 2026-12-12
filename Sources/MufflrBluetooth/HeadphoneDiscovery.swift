public import IOBluetooth
public import MufflrCore
import os

/// Paired headphones that a registered driver can handle.
public struct DiscoveredHeadphones: Sendable, Identifiable {
    /// Bluetooth address, `aa-bb-cc-dd-ee-ff`.
    public var id: String { address }
    public var address: String
    public var name: String
    public var identity: DeviceIdentity
    public var isConnected: Bool
    public var driver: DriverDescriptor
}

/// Finds supported headphones among the Mac's paired Bluetooth devices and opens transports to them.
///
/// Headphones are matched by their Device ID (SDP PnP Information) record, never by address, and
/// the driver's RFCOMM channel is looked up over SDP, so nothing device-specific is hard-coded.
@MainActor
public enum HeadphoneDiscovery {
    private static let logger = Logger(subsystem: "app.mufflr", category: "Discovery")

    // SDP attribute IDs of the Device ID profile.
    private static let vendorIDAttribute: BluetoothSDPServiceAttributeID = 0x0201
    private static let productIDAttribute: BluetoothSDPServiceAttributeID = 0x0202
    private static let serviceClassListAttribute: BluetoothSDPServiceAttributeID = 0x0001

    /// Paired headphones with a matching driver; connected ones first.
    public static func supportedHeadphones(in registry: DriverRegistry) -> [DiscoveredHeadphones] {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let found = paired.compactMap { device -> DiscoveredHeadphones? in
            guard let identity = identity(of: device), let driver = registry.driver(for: identity) else { return nil }
            return DiscoveredHeadphones(
                address: device.addressString ?? "",
                name: device.name ?? driver.displayName,
                identity: identity,
                isConnected: device.isConnected(),
                driver: driver
            )
        }
        return found.sorted { $0.isConnected && !$1.isConnected }
    }

    /// Opens the driver's channel on the headphones and creates the driver.
    public static func connect(_ headphones: DiscoveredHeadphones) async throws -> any HeadphoneDriver {
        guard let device = IOBluetoothDevice(addressString: headphones.address) else {
            throw BluetoothError.deviceNotFound
        }
        var channelID = rfcommChannel(of: device, serviceUUID: headphones.driver.serviceUUID)
        if channelID == nil {
            // Cached SDP records can be missing or stale; ask the headphones.
            await refreshServices(of: device)
            channelID = rfcommChannel(of: device, serviceUUID: headphones.driver.serviceUUID)
        }
        guard let channelID else { throw BluetoothError.serviceNotFound }
        logger.info("Opening \(headphones.driver.id, privacy: .public) on RFCOMM channel \(channelID)")
        let transport = try RFCOMMTransport.open(device: device, channelID: channelID)
        return headphones.driver.makeDriver(transport)
    }

    public static func isConnected(_ headphones: DiscoveredHeadphones) -> Bool {
        IOBluetoothDevice(addressString: headphones.address)?.isConnected() ?? false
    }

    /// Asks macOS to connect to paired headphones. Returns `false` if they are off or out of range.
    public static func openBluetoothConnection(_ headphones: DiscoveredHeadphones) async -> Bool {
        guard let device = IOBluetoothDevice(addressString: headphones.address) else { return false }
        if device.isConnected() { return true }
        let request = ConnectionRequest()
        return await withCheckedContinuation { continuation in
            request.continuation = continuation
            if device.openConnection(request) != kIOReturnSuccess {
                request.finish(success: false)
            }
        }
    }

    /// A display name for an audio source address: "this Mac", a paired device's name, or nil.
    public static func sourceName(forAddress address: String) -> String? {
        let normalized = normalize(address)
        if let host = IOBluetoothHostController.default()?.addressAsString(), normalize(host) == normalized {
            return "this Mac"
        }
        return IOBluetoothDevice(addressString: normalized)?.name
    }

    // MARK: SDP

    private static func identity(of device: IOBluetoothDevice) -> DeviceIdentity? {
        for case let record as IOBluetoothSDPServiceRecord in device.services ?? [] {
            if let vendor = record.getAttributeDataElement(vendorIDAttribute)?.getNumberValue(),
                let product = record.getAttributeDataElement(productIDAttribute)?.getNumberValue()
            {
                return DeviceIdentity(vendorID: vendor.uint16Value, productID: product.uint16Value)
            }
        }
        return nil
    }

    private static func rfcommChannel(of device: IOBluetoothDevice, serviceUUID: UInt16) -> BluetoothRFCOMMChannelID? {
        let uuid = IOBluetoothSDPUUID(uuid16: serviceUUID)
        for case let record as IOBluetoothSDPServiceRecord in device.services ?? [] {
            guard let classes = record.getAttributeDataElement(serviceClassListAttribute),
                containsUUID(classes, uuid)
            else { continue }
            var channelID: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess {
                return channelID
            }
        }
        return nil
    }

    /// The service class list is usually a sequence of UUIDs, but some devices store a single UUID.
    private static func containsUUID(_ element: IOBluetoothSDPDataElement, _ uuid: IOBluetoothSDPUUID?) -> Bool {
        guard let uuid else { return false }
        if let value = element.getUUIDValue() {
            return value.isEqual(to: uuid)
        }
        let children = element.getArrayValue() as? [IOBluetoothSDPDataElement] ?? []
        return children.contains { containsUUID($0, uuid) }
    }

    private static func refreshServices(of device: IOBluetoothDevice) async {
        let query = SDPQuery()
        await withCheckedContinuation { continuation in
            query.continuation = continuation
            if device.performSDPQuery(query) != kIOReturnSuccess {
                query.finish()
            }
        }
    }

    private static func normalize(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: ":", with: "-")
    }
}

/// Receives the SDP query completion callback.
@MainActor
private final class SDPQuery: NSObject {
    var continuation: CheckedContinuation<Void, Never>?

    func finish() {
        continuation?.resume()
        continuation = nil
    }

    @objc nonisolated func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        MainActor.assumeIsolated { finish() }
    }
}

/// Receives the baseband connection callback.
@MainActor
private final class ConnectionRequest: NSObject {
    var continuation: CheckedContinuation<Bool, Never>?

    func finish(success: Bool) {
        continuation?.resume(returning: success)
        continuation = nil
    }

    @objc nonisolated func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        MainActor.assumeIsolated { finish(success: status == kIOReturnSuccess) }
    }
}
