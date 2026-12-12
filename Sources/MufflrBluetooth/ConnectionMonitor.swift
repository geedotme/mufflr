public import IOBluetooth

/// Reports when any Bluetooth device connects or disconnects.
@MainActor
public final class ConnectionMonitor: NSObject {
    private let onChange: @MainActor () -> Void
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]

    public init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        super.init()
    }

    public func start() {
        guard connectNotification == nil else { return }
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
    }

    public func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
    }

    // IOBluetooth doesn't document the callback thread, so hop to the main actor explicitly and pass
    // only the (Sendable) address across.
    @objc private nonisolated func deviceConnected(
        _ notification: IOBluetoothUserNotification, device: IOBluetoothDevice
    ) {
        let address = device.addressString ?? ""
        Task { @MainActor in self.connected(address: address) }
    }

    @objc private nonisolated func deviceDisconnected(
        _ notification: IOBluetoothUserNotification, device: IOBluetoothDevice
    ) {
        let address = device.addressString ?? ""
        Task { @MainActor in self.disconnected(address: address) }
    }

    private func connected(address: String) {
        if disconnectNotifications[address] == nil, let device = IOBluetoothDevice(addressString: address) {
            disconnectNotifications[address] = device.register(
                forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        }
        onChange()
    }

    private func disconnected(address: String) {
        disconnectNotifications.removeValue(forKey: address)?.unregister()
        onChange()
    }
}
