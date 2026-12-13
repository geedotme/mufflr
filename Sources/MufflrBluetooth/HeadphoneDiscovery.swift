public import IOBluetooth
public import MufflrCore
import Synchronization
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
    private static let serviceClassListAttribute: BluetoothSDPServiceAttributeID = 0x0001
    private static let vendorIDAttribute: BluetoothSDPServiceAttributeID = 0x0201
    private static let productIDAttribute: BluetoothSDPServiceAttributeID = 0x0202
    private static let vendorIDSourceAttribute: BluetoothSDPServiceAttributeID = 0x0205
    /// Service class of the Device ID profile's PnP Information record.
    private static let pnpInformationUUID: UInt16 = 0x1200
    /// Vendor IDs assigned by the Bluetooth SIG (the alternative, 2, is a USB vendor ID).
    private static let bluetoothSIGVendorSource = 1
    private static let callbackTimeout: Duration = .seconds(10)

    /// Paired headphones with a matching driver; connected ones first.
    ///
    /// Connected devices without cached SDP records are queried once before being skipped.
    public static func supportedHeadphones(in registry: DriverRegistry) async -> [DiscoveredHeadphones] {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        var found: [DiscoveredHeadphones] = []
        for device in paired {
            var identity = identity(of: device)
            if identity == nil, device.isConnected() {
                await refreshServices(of: device)
                identity = self.identity(of: device)
            }
            guard let identity, let driver = registry.driver(for: identity) else { continue }
            found.append(
                DiscoveredHeadphones(
                    address: device.addressString ?? "",
                    name: device.name ?? driver.displayName,
                    identity: identity,
                    isConnected: device.isConnected(),
                    driver: driver))
        }
        return found.sorted { $0.isConnected && !$1.isConnected }
    }

    /// Opens the driver's channel on the headphones and creates the driver.
    public static func connect(_ headphones: DiscoveredHeadphones) async throws -> any HeadphoneDriver {
        guard let device = IOBluetoothDevice(addressString: headphones.address) else {
            throw BluetoothError.deviceNotFound
        }
        // Headphones can move their RFCOMM channels between connections (the QC Headphones have used
        // 8 and 9), and right after connecting they need a moment before the channel accepts. So a
        // failed open waits, refreshes the cached SDP records and tries again.
        var lastError: any Error = BluetoothError.serviceNotFound
        for attempt in 0..<connectAttempts {
            if attempt > 0 {
                try? await Task.sleep(for: .seconds(1))
                await refreshServices(of: device)
            }
            guard let channelID = rfcommChannel(of: device, serviceUUID: headphones.driver.serviceUUID) else {
                lastError = BluetoothError.serviceNotFound
                continue
            }
            logger.info("Opening \(headphones.driver.id, privacy: .public) on RFCOMM channel \(channelID)")
            do {
                let transport = try RFCOMMTransport.open(device: device, channelID: channelID)
                return headphones.driver.makeDriver(transport)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static let connectAttempts = 4

    public static func isConnected(_ headphones: DiscoveredHeadphones) -> Bool {
        IOBluetoothDevice(addressString: headphones.address)?.isConnected() ?? false
    }

    /// Asks macOS to connect to paired headphones. Returns `false` if they are off or out of range.
    /// Asks macOS to drop its Bluetooth connection to the headphones. Other devices stay connected.
    public static func closeBluetoothConnection(_ headphones: DiscoveredHeadphones) -> Bool {
        guard let device = IOBluetoothDevice(addressString: headphones.address) else { return false }
        return !device.isConnected() || device.closeConnection() == kIOReturnSuccess
    }

    public static func openBluetoothConnection(_ headphones: DiscoveredHeadphones) async -> Bool {
        guard let device = IOBluetoothDevice(addressString: headphones.address) else { return false }
        if device.isConnected() { return true }
        let request = Completion(timeout: callbackTimeout)
        return await request.wait { delegate in
            if device.openConnection(delegate) != kIOReturnSuccess { delegate.complete(false) }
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

    /// Reads vendor and product ID from the PnP Information record. Attribute IDs 0x0201 and up
    /// are profile-specific, so other records are ignored.
    private static func identity(of device: IOBluetoothDevice) -> DeviceIdentity? {
        let pnp = IOBluetoothSDPUUID(uuid16: pnpInformationUUID)
        for case let record as IOBluetoothSDPServiceRecord in device.services ?? [] {
            guard let classes = record.getAttributeDataElement(serviceClassListAttribute), containsUUID(classes, pnp),
                let vendor = record.getAttributeDataElement(vendorIDAttribute)?.getNumberValue(),
                let product = record.getAttributeDataElement(productIDAttribute)?.getNumberValue()
            else { continue }
            if let source = record.getAttributeDataElement(vendorIDSourceAttribute)?.getNumberValue(),
                source.intValue != bluetoothSIGVendorSource
            {
                continue
            }
            return DeviceIdentity(vendorID: vendor.uint16Value, productID: product.uint16Value)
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
        let query = Completion(timeout: callbackTimeout)
        await query.wait { delegate in
            if device.performSDPQuery(delegate) != kIOReturnSuccess { delegate.complete(false) }
        }
    }

    private static func normalize(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: ":", with: "-")
    }
}

/// Bridges an IOBluetooth target/selector callback to async code.
///
/// IOBluetooth doesn't document which thread delivers these callbacks, so they are nonisolated and
/// resume a continuation exactly once: with the callback's result, or `false` after a timeout.
private final class Completion: NSObject, Sendable {
    typealias Value = Bool
    private let continuation = Mutex<CheckedContinuation<Value, Never>?>(nil)
    private let timeout: Duration
    private let fallback = false

    init(timeout: Duration) {
        self.timeout = timeout
    }

    /// Calls `start` with self as the IOBluetooth target and waits for the callback.
    @MainActor @discardableResult
    func wait(_ start: (Completion) -> Void) async -> Value {
        await withCheckedContinuation { continuation in
            self.continuation.withLock { $0 = continuation }
            Task { [timeout, fallback] in
                try? await Task.sleep(for: timeout)
                self.complete(fallback)
            }
            start(self)
        }
    }

    func complete(_ value: Value) {
        continuation.withLock { $0.take() }?.resume(returning: value)
    }

    /// `-[IOBluetoothDevice performSDPQuery:]` callback.
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        complete(status == kIOReturnSuccess)
    }

    /// `-[IOBluetoothDevice openConnection:]` callback.
    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        complete(status == kIOReturnSuccess)
    }
}
