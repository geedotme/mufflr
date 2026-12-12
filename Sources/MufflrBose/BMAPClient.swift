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
/// Requests are sent one at a time; a reply is matched by its function address. Packets the
/// headphones send on their own (for a function nobody asked for) are ignored.
public actor BMAPClient {
    private struct Pending {
        let token: Int
        let function: BMAPFunction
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

    /// Sends a request and returns the reply: STATUS, RESULT or PROCESSING.
    ///
    /// - Throws: `BMAPError.device` if the headphones reply with ERROR.
    public func request(_ packet: BMAPPacket) async throws -> BMAPPacket {
        await acquire()
        defer { release() }
        startReadingIfNeeded()
        guard !isClosed else { throw BMAPError.disconnected }

        nextToken += 1
        let token = nextToken
        let timeout = timeout
        return try await withCheckedThrowingContinuation { continuation in
            pending = Pending(token: token, function: packet.function, continuation: continuation)
            Task { [transport] in
                do {
                    try await transport.send(packet.encoded)
                } catch {
                    self.finish(token: token, with: .failure(error))
                }
            }
            Task {
                try? await Task.sleep(for: timeout)
                self.finish(token: token, with: .failure(BMAPError.timeout(packet.function)))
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
            switch packet.op {
            case .status, .result, .processing:
                finish(token: pending.token, with: .success(packet))
            case .error:
                let code = packet.payload.first ?? 0
                finish(token: pending.token, with: .failure(BMAPError.device(code: code, function: packet.function)))
            case .set, .get, .setGet, .start:
                continue
            }
        }
    }

    private func markClosed() {
        isClosed = true
        if let pending {
            finish(token: pending.token, with: .failure(BMAPError.disconnected))
        }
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
        try await request(BMAPPacket(function, .get, payload)).payload
    }

    /// Writes a function with SET_GET and returns the reply payload (the new value).
    @discardableResult
    public func setGet(_ function: BMAPFunction, _ payload: [UInt8]) async throws -> [UInt8] {
        try await request(BMAPPacket(function, .setGet, payload)).payload
    }

    /// Runs a function with START and returns the reply payload.
    @discardableResult
    public func start(_ function: BMAPFunction, _ payload: [UInt8]) async throws -> [UInt8] {
        try await request(BMAPPacket(function, .start, payload)).payload
    }
}
