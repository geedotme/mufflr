/// Errors every driver reports, so the app can react without knowing the protocol.
///
/// Drivers map their protocol-specific failures to these cases at the `HeadphoneDriver` boundary.
public enum DriverError: Error, Equatable, Sendable {
    /// The link is gone or out of sync. The app closes the driver and reconnects.
    case connectionLost
    /// The headphones refused the change.
    case rejected
    /// The command or value is not supported by this driver or device.
    case unsupported
    /// The headphones answered with data the driver doesn't understand.
    case unexpectedReply
    /// The change was sent but reading it back showed a different value.
    case verificationFailed
}

/// Runs async operations one at a time, in the order they arrive.
///
/// Actors are reentrant at every `await`, so a multi-step change (write, wait, read back) can
/// interleave with another one. Drivers wrap such transactions in `run(_:)`.
public actor SerialQueue {
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        await acquire()
        defer { release() }
        return try await operation()
    }

    private func acquire() async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            isBusy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}
