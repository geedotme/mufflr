import IOBluetooth
import MufflrBluetooth
import MufflrBose
import MufflrCore
import Observation
import os

/// Owns the connection to the headphones and the state the views show.
@MainActor
@Observable
final class HeadphonesController {
    enum Phase: Equatable {
        /// No supported headphones are paired with this Mac.
        case notPaired
        /// Paired but not connected over Bluetooth.
        case disconnected
        case connecting
        case connected
    }

    private(set) var phase: Phase = .disconnected
    private(set) var state: DeviceState?
    /// Name of the known headphones, shown even while disconnected.
    private(set) var deviceName: String?
    /// Last error, shown briefly at the bottom of the panel.
    private(set) var errorMessage: String?

    var isPanelVisible = false {
        didSet {
            guard isPanelVisible != oldValue else { return }
            if isPanelVisible { Task { await refresh(.live) } }
            schedulePolling()
        }
    }

    @ObservationIgnored private let registry: DriverRegistry
    @ObservationIgnored private let isDemo: Bool
    @ObservationIgnored private var driver: (any HeadphoneDriver)?
    @ObservationIgnored private var headphones: DiscoveredHeadphones?
    @ObservationIgnored private var monitor: ConnectionMonitor?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var errorTask: Task<Void, Never>?
    @ObservationIgnored private var latestCommand: [String: DeviceCommand] = [:]
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private static let logger = Logger(subsystem: "app.mufflr", category: "Controller")

    init(registry: DriverRegistry, isDemo: Bool = false) {
        self.registry = registry
        self.isDemo = isDemo
    }

    func start() {
        guard monitor == nil else { return }
        if isDemo {
            Task { await attach(DemoDriver(), name: DeviceState.demo.info.name) }
            return
        }
        let monitor = ConnectionMonitor { [weak self] in self?.bluetoothChanged() }
        monitor.start()
        self.monitor = monitor
        Task { await connectIfPossible() }
    }

    // MARK: Connection

    /// Connects to the first supported headphones that are connected to the Mac.
    func connectIfPossible() async {
        guard driver == nil, phase != .connecting else { return }
        let found = HeadphoneDiscovery.supportedHeadphones(in: registry)
        guard let first = found.first else {
            phase = .notPaired
            deviceName = nil
            return
        }
        headphones = first
        deviceName = first.name
        guard first.isConnected else {
            phase = .disconnected
            return
        }
        phase = .connecting
        do {
            let driver = try await HeadphoneDiscovery.connect(first)
            await attach(driver, name: first.name)
        } catch {
            Self.logger.error("Connecting failed: \(String(describing: error), privacy: .public)")
            phase = .disconnected
            show(error)
        }
    }

    /// Asks macOS to connect the headphones over Bluetooth, then opens the control channel.
    func connect() async {
        guard let headphones, phase == .disconnected else {
            await connectIfPossible()
            return
        }
        phase = .connecting
        let connected = await HeadphoneDiscovery.openBluetoothConnection(headphones)
        phase = .disconnected
        if connected {
            self.headphones?.isConnected = true
            await connectIfPossible()
        } else {
            showMessage("Couldn't connect. Make sure your headphones are on and nearby.")
        }
    }

    private func attach(_ driver: any HeadphoneDriver, name: String) async {
        self.driver = driver
        do {
            state = try await driver.refresh(.full)
            deviceName = state?.info.name ?? name
            phase = .connected
            schedulePolling()
        } catch {
            Self.logger.error("Initial read failed: \(String(describing: error), privacy: .public)")
            await detach()
            show(error)
        }
    }

    private func detach() async {
        pollTask?.cancel()
        pollTask = nil
        latestCommand.removeAll()
        await driver?.close()
        driver = nil
        state = nil
        phase = headphones == nil ? .notPaired : .disconnected
    }

    private func bluetoothChanged() {
        if driver != nil, let headphones, !HeadphoneDiscovery.isConnected(headphones) {
            Task { await detach() }
        } else if driver == nil {
            Task { await connectIfPossible() }
        }
    }

    // MARK: Reading

    func refresh(_ scope: RefreshScope) async {
        guard let driver, phase == .connected else { return }
        do {
            let updated = try await driver.refresh(scope)
            if latestCommand.isEmpty { state = updated }
        } catch {
            // A failed read means the link is gone even if Bluetooth hasn't noticed yet.
            await handle(error, connectionLikelyLost: true)
        }
    }

    private func schedulePolling() {
        pollTask?.cancel()
        guard driver != nil else { return }
        // Poll gently: the phone app shares the connection and suffers from heavy polling.
        let interval: Duration = isPanelVisible ? .seconds(5) : .seconds(120)
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                await self?.refresh(.live)
            }
        }
    }

    // MARK: Writing

    func selectMode(slot: Int) {
        state?.modes?.currentSlot = slot
        submit(.selectMode(slot: slot), key: "mode")
    }

    func saveMode(_ mode: ListeningMode, slot: Int) {
        state?.modes?.slots[slot].mode = mode
        submit(.saveMode(slot: slot, mode), key: "saveMode-\(slot)")
    }

    func deleteMode(slot: Int) {
        state?.modes?.slots[slot].mode = nil
        submit(.deleteMode(slot: slot), key: "deleteMode-\(slot)")
    }

    func setVolume(_ value: Int) {
        state?.volume?.value = value
        submit(.setVolume(value), key: "volume")
    }

    func setEqualizer(_ values: [Int]) {
        state?.equalizer = state?.equalizer?.with(values: values)
        submit(.setEqualizer(values), key: "equalizer")
    }

    func setSetting(_ id: String, to value: SettingValue) {
        if let index = state?.settings.firstIndex(where: { $0.id == id }) {
            switch (state?.settings[index].value, value) {
            case (.choice(_, let options), .choice(let selected, _)):
                state?.settings[index].value = .choice(selected: selected, options: options)
            default:
                state?.settings[index].value = value
            }
        }
        submit(.setSetting(id: id, value: value), key: "setting-\(id)")
    }

    /// Sends commands so that only the newest value per key is written. Dragging a slider
    /// produces many values; intermediate ones are skipped while a write is in flight.
    private func submit(_ command: DeviceCommand, key: String) {
        latestCommand[key] = command
        guard !sending.contains(key) else { return }
        sending.insert(key)
        Task {
            defer { sending.remove(key) }
            while let next = latestCommand.removeValue(forKey: key) {
                guard let driver else { return }
                do {
                    let updated = try await driver.perform(next)
                    if latestCommand.isEmpty { state = updated }
                } catch {
                    await handle(error, connectionLikelyLost: false)
                    await refresh(.full)
                }
            }
        }
    }

    // MARK: Errors

    private func handle(_ error: any Error, connectionLikelyLost: Bool) async {
        Self.logger.error("\(String(describing: error), privacy: .public)")
        if Self.isConnectionLost(error) || (connectionLikelyLost && error is BMAPError) {
            await detach()
            Task { await connectIfPossible() }
        } else {
            show(error)
        }
    }

    private static func isConnectionLost(_ error: any Error) -> Bool {
        switch error {
        case BMAPError.disconnected, TransportError.notConnected:
            true
        default:
            false
        }
    }

    private func show(_ error: any Error) {
        let message =
            switch error {
            case BMAPError.device: "The headphones didn't accept that change."
            case BMAPError.timeout: "The headphones didn't respond."
            case BluetoothError.channelOpenFailed: "Couldn't open a connection to the headphones."
            case BluetoothError.serviceNotFound: "These headphones don't offer the expected service."
            default: "Something went wrong."
            }
        showMessage(message)
    }

    private func showMessage(_ message: String) {
        errorMessage = message
        errorTask?.cancel()
        errorTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            errorMessage = nil
        }
    }

    // MARK: Derived values

    var sourceName: String? {
        guard let address = state?.activeSource?.address else { return nil }
        if isDemo { return "this Mac" }
        return HeadphoneDiscovery.sourceName(forAddress: address)
    }
}

extension DriverRegistry {
    /// Every driver Mufflr ships with.
    static let mufflr = DriverRegistry([BoseQCDriver.descriptor])
}
