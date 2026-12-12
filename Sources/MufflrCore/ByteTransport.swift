/// A bidirectional byte stream to a pair of headphones, such as an RFCOMM channel.
///
/// Drivers only depend on this protocol, so they can be tested with recorded traffic
/// and reused over other transports (for example BLE) later.
public protocol ByteTransport: AnyObject, Sendable {
    /// Bytes received from the headphones. Chunks may split or join protocol packets.
    /// The stream finishes when the connection closes.
    var incoming: AsyncStream<[UInt8]> { get }

    func send(_ bytes: [UInt8]) async throws

    func close() async
}

public enum TransportError: Error, Equatable, Sendable {
    case notConnected
    case writeFailed(code: Int32)
}
