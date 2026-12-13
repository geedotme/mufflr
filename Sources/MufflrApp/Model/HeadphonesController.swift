import MufflrBluetooth
import MufflrBose
import MufflrCore
import Observation
import os

/// Owns the connection to the headphones and the state the views show.
///
/// The state shown is the last state confirmed by the driver with every pending change applied on
/// top, so the UI reacts instantly and a poll result never undoes a change that is still being sent.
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
    /// Addresses of paired devices with a connect or disconnect in progress.
    private(set) var busySources: Set<String> = []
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
    /// Incremented whenever a driver is attached or detached. Async work started for one connection
    /// checks it after every suspension and drops its result if the connection changed.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var headphones: DiscoveredHeadphones?
    @ObservationIgnored private var monitor: ConnectionMonitor?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var errorTask: Task<Void, Never>?
    @ObservationIgnored private var confirmed: DeviceState?
    /// Commands waiting to be sent, newest per key.
    @ObservationIgnored private var queued: [String: DeviceCommand] = [:]
    /// Commands being sent, per key.
    @ObservationIgnored private var running: [String: DeviceCommand] = [:]
    @ObservationIgnored private static let logger = Logger(subsystem: "app.mufflr", category: "Controller")

    init(registry: DriverRegistry, isDemo: Bool = false) {
        self.registry = registry
        self.isDemo = isDemo
    }

    func start() {
        guard monitor == nil, driver == nil else { return }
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
        phase = .connecting
        let found = await HeadphoneDiscovery.supportedHeadphones(in: registry)
        guard driver == nil else { return }
        guard let first = found.first else {
            headphones = nil
            deviceName = nil
            phase = .notPaired
            return
        }
        headphones = first
        deviceName = first.name
        guard first.isConnected else {
            phase = .disconnected
            return
        }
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
            await connectIfPossible()
        } else {
            showMessage("Couldn't connect. Make sure your headphones are on and nearby.")
        }
    }

    /// Disconnects the headphones from this Mac; they stay connected to the phone. The panel then
    /// offers Connect again.
    func disconnectFromMac() {
        guard let headphones else { return }
        detach()
        if !HeadphoneDiscovery.closeBluetoothConnection(headphones) {
            showMessage("Couldn't disconnect the headphones.")
        }
    }

    private func attach(_ driver: any HeadphoneDriver, name: String) async {
        detach()
        generation += 1
        let session = generation
        self.driver = driver
        phase = .connecting
        do {
            let initial = try await driver.refresh(.full)
            guard session == generation else { return }
            confirmed = initial
            publish()
            deviceName = initial.info.name
            phase = .connected
            schedulePolling()
        } catch {
            guard session == generation else { return }
            Self.logger.error("Initial read failed: \(String(describing: error), privacy: .public)")
            detach()
            show(error)
        }
    }

    /// Drops the current driver right away; closing it happens in the background.
    private func detach() {
        generation += 1
        pollTask?.cancel()
        pollTask = nil
        queued.removeAll()
        running.removeAll()
        busySources = []
        confirmed = nil
        state = nil
        if let driver {
            self.driver = nil
            Task { await driver.close() }
        }
        phase = headphones == nil ? .notPaired : .disconnected
    }

    private func bluetoothChanged() {
        if driver != nil, let headphones, !HeadphoneDiscovery.isConnected(headphones) {
            detach()
        } else if driver == nil {
            Task { await connectIfPossible() }
        }
    }

    // MARK: Reading

    func refresh(_ scope: RefreshScope) async {
        guard let driver, phase == .connected else { return }
        let session = generation
        do {
            let snapshot = try await driver.refresh(scope)
            guard session == generation else { return }
            confirmed = snapshot
            publish()
        } catch {
            guard session == generation else { return }
            handle(error)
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
        submit(.selectMode(slot: slot), key: "selectMode")
    }

    func saveMode(_ mode: ListeningMode, slot: Int) {
        submit(.saveMode(slot: slot, mode), key: "saveMode-\(slot)")
    }

    func deleteMode(slot: Int) {
        submit(.deleteMode(slot: slot), key: "deleteMode-\(slot)")
    }

    func setVolume(_ value: Int) {
        submit(.setVolume(value), key: "volume")
    }

    func setEqualizer(_ values: [Int]) {
        submit(.setEqualizer(values), key: "equalizer")
    }

    func setSetting(_ id: String, to value: SettingValue) {
        submit(.setSetting(id: id, value: value), key: "setting-\(id)")
    }

    func connectSource(_ address: String) {
        submit(.connectSource(address: address), key: "source-\(address)")
    }

    func disconnectSource(_ address: String) {
        submit(.disconnectSource(address: address), key: "source-\(address)")
    }

    /// Queues a command. Only the newest command per key is sent: dragging a slider produces many
    /// values and the intermediate ones are skipped while a write is in flight. The driver runs
    /// commands one at a time in the order they arrive.
    private func submit(_ command: DeviceCommand, key: String) {
        guard let driver else { return }
        queued[key] = command
        publish()
        guard running[key] == nil else { return }
        let session = generation
        Task {
            while session == generation, let next = queued.removeValue(forKey: key) {
                running[key] = next
                do {
                    let snapshot = try await driver.perform(next)
                    guard session == generation else { return }
                    confirmed = snapshot
                } catch {
                    guard session == generation else { return }
                    running[key] = nil
                    queued[key] = nil
                    handle(error)
                    publish()
                    // Show what the headphones really have after a failed change.
                    await refresh(.full)
                    return
                }
                running[key] = nil
                publish()
            }
        }
    }

    /// Shows the confirmed state with pending changes applied.
    private func publish() {
        let pending = Array(running.values) + Array(queued.values)
        busySources = Set(
            pending.compactMap { command in
                switch command {
                case .connectSource(let address), .disconnectSource(let address): address
                default: nil
                }
            })
        guard var shown = confirmed else {
            state = nil
            return
        }
        for command in pending {
            Self.apply(command, to: &shown)
        }
        state = shown
    }

    /// The expected effect of a command, shown until the driver confirms the real one.
    private static func apply(_ command: DeviceCommand, to state: inout DeviceState) {
        switch command {
        case .selectMode(let slot):
            state.modes?.currentSlot = slot
        case .saveMode(let slot, let mode):
            state.modes?.setMode(mode, inSlot: slot)
        case .deleteMode(let slot):
            state.modes?.setMode(nil, inSlot: slot)
        case .setVolume(let value):
            state.volume?.value = value
        case .setEqualizer(let values):
            state.equalizer = state.equalizer?.with(values: values)
        case .setSetting(let id, let value):
            guard let index = state.settings.firstIndex(where: { $0.id == id }) else { return }
            switch (state.settings[index].value, value) {
            case (.choice(_, let options), .choice(let selected, _)):
                state.settings[index].value = .choice(selected: selected, options: options)
            case (.toggle, .toggle):
                state.settings[index].value = value
            default:
                break
            }
        case .connectSource, .disconnectSource:
            // Connecting takes seconds and can fail, so the list keeps showing the real state while
            // `busySources` marks the device as in progress.
            break
        }
    }

    // MARK: Errors

    private func handle(_ error: any Error) {
        Self.logger.error("\(String(describing: error), privacy: .public)")
        if error as? DriverError == .connectionLost {
            detach()
            Task { await connectIfPossible() }
        } else {
            show(error)
        }
    }

    private func show(_ error: any Error) {
        let message =
            switch error {
            case DriverError.rejected: "The headphones didn't accept that change."
            case DriverError.verificationFailed: "The headphones didn't apply that change."
            case DriverError.unsupported: "That isn't supported on these headphones."
            case DriverError.unexpectedReply: "The headphones sent an unexpected reply."
            case DriverError.connectionLost: "Lost the connection to the headphones."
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
