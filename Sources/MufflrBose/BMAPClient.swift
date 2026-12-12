public import MufflrCore

public enum BMAPError: Error, Equatable, Sendable {
    /// The headphones answered with an ERROR packet. Seen codes: 1 bad length, 5 operator not
    /// supported, 6 invalid data.
    case device(code: UInt8, function: BMAPFunction)
    case timeout(BMAPFunction)
    case disconnected
    /// The reply did not have the expected shape.
    case malformedReply(BMAPFunction)
}

/// Sends BMAP requests over a transport and matches replies to them.
///
/// Requests are sent one at a time; a reply is matched by its function address and operator.
/// Packets the headphones send on their own (for a function nobody asked for) are ignored.
///
/// A timeout means a late reply could still arrive and be mistaken for the answer to a later
/// request, so after a timeout the client closes itself and the driver has to reconnect.
public actor BMAPClient {
    private struct Pending {
        let token: Int
        let function: BMAPFunction
        let accepted: Set<BMAPOperator>
        let continuation: CheckedContinuation<BMAPPacket, any Error>
    }

    private let transport: any ByteTransport
    private let timeout: Duration
    private var decoder = BMAPFrameDecoder()
    private var readTask: Task<Void, Never>?
    private var pending: Pending?
    private var nextToken = 0
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isClosed = false

    public init(transport: any ByteTransport, timeout: Duration = .milliseconds(1500)) {
        self.transport = transport
        self.timeout = timeout
    }

    /// Sends a request and returns the first reply with one of the `accepted` operators.
    ///
    /// - Throws: `BMAPError.device` if the headphones reply with ERROR, `BMAPError.timeout` if
    ///   nothing arrives in time (the client is closed afterwards).
    public func request(_ packet: BMAPPacket, accepting accepted: Set<BMAPOperator>) async throws -> BMAPPacket {
        await acquire()
        defer { release() }
        startReadingIfNeeded()
        guard !isClosed else { throw BMAPError.disconnected }

        nextToken += 1
        let token = nextToken
        let timeout = timeout
        return try await withCheckedThrowingContinuation { continuation in
            pending = Pending(
                token: token, function: packet.function, accepted: accepted, continuation: continuation)
            Task { [transport] in
                do {
                    try await transport.send(packet.encoded)
                } catch {
                    self.finish(token: token, with: .failure(error))
                }
            }
            Task {
                try? await Task.sleep(for: timeout)
                await self.timeOut(token: token, function: packet.function)
            }
        }
    }

    /// Sends a packet that gets no reply, e.g. writing voice prompts.
    public func send(_ packet: BMAPPacket) async throws {
        await acquire()
        defer { release() }
        startReadingIfNeeded()
        guard !isClosed else { throw BMAPError.disconnected }
        try await transport.send(packet.encoded)
    }

    public func close() async {
        readTask?.cancel()
        markClosed()
        await transport.close()
    }

    // MARK: Receiving

    private func startReadingIfNeeded() {
        guard readTask == nil else { return }
        let stream = transport.incoming
        readTask = Task { [weak self] in
            for await chunk in stream {
                await self?.receive(chunk)
            }
            await self?.markClosed()
        }
    }

    private func receive(_ bytes: [UInt8]) {
        for packet in decoder.append(bytes) {
            guard let pending, pending.function == packet.function else { continue }
            if packet.op == .error {
                let code = packet.payload.first ?? 0
                finish(token: pending.token, with: .failure(BMAPError.device(code: code, function: packet.function)))
            } else if pending.accepted.contains(packet.op) {
                finish(token: pending.token, with: .success(packet))
            }
        }
    }

    private func markClosed() {
        isClosed = true
        if let pending {
            finish(token: pending.token, with: .failure(BMAPError.disconnected))
        }
    }

    private func timeOut(token: Int, function: BMAPFunction) async {
        guard let pending, pending.token == token else { return }
        finish(token: token, with: .failure(BMAPError.timeout(function)))
        // A late reply would be matched to the next request for the same function.
        readTask?.cancel()
        markClosed()
        await transport.close()
    }

    private func finish(token: Int, with result: Result<BMAPPacket, any Error>) {
        guard let pending, pending.token == token else { return }
        self.pending = nil
        pending.continuation.resume(with: result)
    }

    // MARK: One request at a time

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

extension BMAPClient {
    /// Reads a function with GET and returns the reply payload.
    public func get(_ function: BMAPFunction, _ payload: [UInt8] = []) async throws -> [UInt8] {
        try await request(BMAPPacket(function, .get, payload), accepting: [.status]).payload
    }

    /// Writes a function with SET_GET and returns the reply payload (the new value).
    @discardableResult
    public func setGet(_ function: BMAPFunction, _ payload: [UInt8]) async throws -> [UInt8] {
        try await request(BMAPPacket(function, .setGet, payload), accepting: [.status]).payload
    }

    /// Runs a function with START and returns the reply payload.
    @discardableResult
    public func start(_ function: BMAPFunction, _ payload: [UInt8]) async throws -> [UInt8] {
        try await request(BMAPPacket(function, .start, payload), accepting: [.processing, .result, .status]).payload
    }
}
