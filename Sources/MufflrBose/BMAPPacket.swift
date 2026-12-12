/// Operators of the Bose BMAP protocol.
public enum BMAPOperator: UInt8, Sendable, CustomStringConvertible {
    // Sent by the host.
    case set = 0x00
    case get = 0x01
    case setGet = 0x02
    case start = 0x05
    // Sent by the headphones.
    case status = 0x03
    case error = 0x04
    case result = 0x06
    case processing = 0x07

    public var description: String {
        switch self {
        case .set: "SET"
        case .get: "GET"
        case .setGet: "SET_GET"
        case .start: "START"
        case .status: "STATUS"
        case .error: "ERROR"
        case .result: "RESULT"
        case .processing: "PROCESSING"
        }
    }
}

/// A BMAP function address: function block and function.
public struct BMAPFunction: Sendable, Hashable, CustomStringConvertible {
    public var block: UInt8
    public var function: UInt8

    public init(_ block: UInt8, _ function: UInt8) {
        self.block = block
        self.function = function
    }

    public var description: String { "\(block.hex).\(function.hex)" }
}

/// One BMAP packet: `[block] [function] [operator] [payload length] [payload…]`.
public struct BMAPPacket: Sendable, Equatable, CustomStringConvertible {
    public static let headerSize = 4
    public static let maxPayloadSize = Int(UInt8.max)

    public var function: BMAPFunction
    public var op: BMAPOperator
    public var payload: [UInt8]

    public init(_ function: BMAPFunction, _ op: BMAPOperator, _ payload: [UInt8] = []) {
        precondition(payload.count <= Self.maxPayloadSize, "BMAP payloads are at most 255 bytes")
        self.function = function
        self.op = op
        self.payload = payload
    }

    public var encoded: [UInt8] {
        [function.block, function.function, op.rawValue, UInt8(payload.count)] + payload
    }

    public var description: String {
        "\(function) \(op) [\(payload.map(\.hex).joined(separator: " "))]"
    }
}

/// Splits a byte stream into BMAP packets. Transports may deliver partial or joined packets.
public struct BMAPFrameDecoder: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    /// Appends received bytes and returns every complete packet.
    ///
    /// Packets with an unknown operator are dropped.
    public mutating func append(_ bytes: [UInt8]) -> [BMAPPacket] {
        buffer += bytes
        var packets: [BMAPPacket] = []
        while buffer.count >= BMAPPacket.headerSize {
            let length = Int(buffer[3])
            let total = BMAPPacket.headerSize + length
            guard buffer.count >= total else { break }
            if let op = BMAPOperator(rawValue: buffer[2]) {
                let payload = Array(buffer[BMAPPacket.headerSize..<total])
                packets.append(BMAPPacket(BMAPFunction(buffer[0], buffer[1]), op, payload))
            }
            buffer.removeFirst(total)
        }
        return packets
    }
}

extension UInt8 {
    var hex: String {
        let digits = String(self, radix: 16, uppercase: true)
        return digits.count == 1 ? "0" + digits : digits
    }
}
