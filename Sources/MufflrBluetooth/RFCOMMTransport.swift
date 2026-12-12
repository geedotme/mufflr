public import IOBluetooth
public import MufflrCore
import os

/// A `ByteTransport` over a classic Bluetooth RFCOMM channel.
///
/// IOBluetooth delivers callbacks on the main run loop, so the transport lives on the main actor.
@MainActor
public final class RFCOMMTransport: NSObject, ByteTransport {
    private static let logger = Logger(subsystem: "app.mufflr", category: "RFCOMM")

    public nonisolated let incoming: AsyncStream<[UInt8]>
    private nonisolated let continuation: AsyncStream<[UInt8]>.Continuation
    private var channel: IOBluetoothRFCOMMChannel?

    private override init() {
        (incoming, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(256))
        super.init()
    }

    /// Opens the channel and waits until it is ready.
    ///
    /// Uses the synchronous IOBluetooth call: in a menu bar app the asynchronous variant's
    /// completion callback was never delivered. Opening takes well under a second when the
    /// headphones are connected.
    public static func open(device: IOBluetoothDevice, channelID: BluetoothRFCOMMChannelID) throws -> RFCOMMTransport {
        let transport = RFCOMMTransport()
        var channel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelSync(&channel, withChannelID: channelID, delegate: transport)
        guard status == kIOReturnSuccess, let channel else {
            logger.error("Opening RFCOMM channel \(channelID) failed: \(status)")
            throw BluetoothError.channelOpenFailed(code: status)
        }
        transport.channel = channel
        return transport
    }

    public func send(_ bytes: [UInt8]) async throws {
        guard let channel, channel.isOpen() else { throw TransportError.notConnected }
        var buffer = bytes
        let status = buffer.withUnsafeMutableBytes { raw in
            channel.writeSync(raw.baseAddress, length: UInt16(raw.count))
        }
        guard status == kIOReturnSuccess else { throw TransportError.writeFailed(code: status) }
    }

    public func close() async {
        if let channel {
            channel.setDelegate(nil)
            channel.close()
        }
        channel = nil
        continuation.finish()
    }
}

extension RFCOMMTransport: IOBluetoothRFCOMMChannelDelegate {
    public nonisolated func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int
    ) {
        guard let dataPointer, dataLength > 0 else { return }
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        continuation.yield(bytes)
    }

    public nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        continuation.finish()
    }
}

public enum BluetoothError: Error, Equatable, Sendable {
    case channelOpenFailed(code: Int32)
    case serviceNotFound
    case deviceNotFound
}
