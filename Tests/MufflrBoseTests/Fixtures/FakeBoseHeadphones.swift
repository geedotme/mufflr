import MufflrCore
import Synchronization

@testable import MufflrBose

/// Replies recorded from a real pair of QC Headphones (personal addresses and serial removed).
enum RecordedReplies {
    static let firmware = Array("1.0.6-80+f5f219b".utf8)
    static let name = [0x00] + Array("Bose QC Headphones".utf8)
    static let battery: [UInt8] = [0x3C, 0xFF, 0xFF, 0x00]
    static let volume: [UInt8] = [0x20, 0x0E]
    static let equalizer: [UInt8] = [0xF6, 0x0A, 0x00, 0x00, 0xF6, 0x0A, 0x00, 0x01, 0xF6, 0x0A, 0x00, 0x02]
    static let autoOff: [UInt8] = [0x00]
    static let voicePrompts: [UInt8] = [0x81, 0x00, 0x01, 0x81, 0x5E, 0x00, 0x00]
    static let shortcut: [UInt8] = [0x80, 0x09, 0x10, 0x00, 0x01, 0x40, 0x08, 0x00, 0x00, 0x00, 0x80]
    static let multipoint: [UInt8] = [0x07]
    static let selfVoice: [UInt8] = [0x01, 0x02, 0x0F]
    static let rememberMode: [UInt8] = [0x01]
    static let slotMask: [UInt8] = [0x04, 0x07]
    static let currentMode: [UInt8] = [0x00]
    static let audioSource: [UInt8] = [0x00, 0x02, 0x01, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66]
    /// This Mac, then a phone. Real replies list paired devices in this shape.
    static let mac: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66]
    static let phone: [UInt8] = [0x11, 0x22, 0x33, 0x44, 0x55, 0x77]
    static let pairedDevices: [(address: [UInt8], name: String)] = [(mac, "Test Mac"), (phone, "Test Phone")]

    static func record(
        slot: UInt8, preset: UInt8, deletable: Bool, inUse: Bool, name: String, noise: UInt8, wind: Bool
    ) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: BoseModeRecord.readLength)
        bytes[0] = slot
        bytes[2] = preset
        bytes[3] = deletable ? 1 : 0
        bytes[4] = deletable ? 1 : 0
        bytes[5] = inUse ? 1 : 0
        for (offset, byte) in name.utf8.enumerated() { bytes[6 + offset] = byte }
        if inUse { bytes[41] = 0x09 }
        bytes[42] = noise
        bytes[46] = wind ? 1 : 0
        return bytes
    }

    static let records: [UInt8: [UInt8]] = [
        0: record(slot: 0, preset: 1, deletable: false, inUse: true, name: "Quiet", noise: 0, wind: false),
        1: record(slot: 1, preset: 2, deletable: false, inUse: true, name: "Aware", noise: 10, wind: false),
        2: record(slot: 2, preset: 8, deletable: true, inUse: true, name: "Outdoor", noise: 0, wind: true),
        3: record(slot: 3, preset: 0, deletable: true, inUse: false, name: "", noise: 0, wind: false),
    ]
}

/// Simulates the BMAP behaviour observed on real QC Headphones, including the quirks the driver
/// has to handle (no reply to voice-prompt and mode-record writes, PROCESSING for mode changes).
final class FakeBoseHeadphones: ByteTransport {
    struct State {
        var values: [BMAPFunction: [UInt8]] = [
            BoseFunction.firmware: RecordedReplies.firmware,
            BoseFunction.name: RecordedReplies.name,
            BoseFunction.battery: RecordedReplies.battery,
            BoseFunction.volume: RecordedReplies.volume,
            BoseFunction.equalizer: RecordedReplies.equalizer,
            BoseFunction.autoOff: RecordedReplies.autoOff,
            BoseFunction.voicePrompts: RecordedReplies.voicePrompts,
            BoseFunction.shortcut: RecordedReplies.shortcut,
            BoseFunction.multipoint: RecordedReplies.multipoint,
            BoseFunction.selfVoice: RecordedReplies.selfVoice,
            BoseFunction.rememberMode: RecordedReplies.rememberMode,
            BoseFunction.modeSlots: RecordedReplies.slotMask,
            BoseFunction.currentMode: RecordedReplies.currentMode,
            BoseFunction.audioSource: RecordedReplies.audioSource,
        ]
        var records = RecordedReplies.records
        var sent: [BMAPPacket] = []
        /// Replies for this function arrive late, after the client's timeout.
        var delayedFunction: BMAPFunction?
        /// Answer mode-record writes with ERROR 06 and don't store them.
        var rejectRecordWrites = false
        /// Answer a GET for slot `key` with the record of slot `value`.
        var swappedRecords: [UInt8: UInt8] = [:]
        var pairedDevices = RecordedReplies.pairedDevices
        /// Bit n is set while paired device n is connected.
        var connectedMask: UInt8 = 0x03
        /// Accept connect requests but never actually connect (device out of range).
        var connectNeverCompletes = false
    }

    let state = Mutex(State())
    let incoming: AsyncStream<[UInt8]>
    private let continuation: AsyncStream<[UInt8]>.Continuation

    init() {
        (incoming, continuation) = AsyncStream.makeStream()
    }

    func value(_ function: BMAPFunction) -> [UInt8]? {
        state.withLock { $0.values[function] }
    }

    func record(_ slot: UInt8) -> [UInt8]? {
        state.withLock { $0.records[slot] }
    }

    var sentPackets: [BMAPPacket] {
        state.withLock { $0.sent }
    }

    func send(_ bytes: [UInt8]) async throws {
        var decoder = BMAPFrameDecoder()
        for packet in decoder.append(bytes) {
            let reply = state.withLock { state in
                state.sent.append(packet)
                return Self.reply(to: packet, state: &state)
            }
            guard let reply else { continue }
            if state.withLock({ $0.delayedFunction }) == packet.function {
                let continuation = continuation
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    continuation.yield(reply.encoded)
                }
                continue
            }
            // Deliver in two chunks to exercise the frame decoder.
            let encoded = reply.encoded
            let split = encoded.count / 2
            continuation.yield(Array(encoded[..<split]))
            continuation.yield(Array(encoded[split...]))
        }
    }

    func close() async {
        continuation.finish()
    }

    /// Simulates the headphones turning off.
    func disconnect() {
        continuation.finish()
    }

    private static func reply(to packet: BMAPPacket, state: inout State) -> BMAPPacket? {
        let function = packet.function
        let payload = packet.payload
        func status(_ value: [UInt8]) -> BMAPPacket { BMAPPacket(function, .status, value) }
        func error(_ code: UInt8) -> BMAPPacket { BMAPPacket(function, .error, [code]) }

        switch (function, packet.op) {
        case (BoseFunction.modeRecord, .get):
            guard let slot = payload.first, let record = state.records[state.swappedRecords[slot] ?? slot] else {
                return error(0x06)
            }
            return status(record)

        case (BoseFunction.modeRecord, .setGet):
            guard payload.count == BoseModeRecord.writeLength, var record = state.records[payload[0]] else {
                return error(0x01)
            }
            if state.rejectRecordWrites { return error(0x06) }
            record[2] = payload[2]
            record.replaceSubrange(6..<38, with: payload[3..<35])
            record[41] = 0x09
            record[42] = payload[35]
            record[43] = payload[36]
            record[44] = payload[37]
            record[46] = payload[38]
            state.records[payload[0]] = record
            return nil  // no reply

        case (BoseFunction.modeSlots, .setGet):
            guard payload.count == 2 else { return error(0x01) }
            let mask = payload[1]
            for slot in state.records.keys {
                let filled = mask & (1 << slot) != 0
                if filled {
                    state.records[slot]![5] = 1
                } else if state.records[slot]![3] == 1 {
                    state.records[slot] = RecordedReplies.record(
                        slot: slot, preset: 0, deletable: true, inUse: false, name: "", noise: 0, wind: false)
                    if state.values[BoseFunction.currentMode] == [slot] {
                        state.values[BoseFunction.currentMode] = [0]
                    }
                }
            }
            state.values[function] = payload
            return status(payload)

        case (BoseFunction.currentMode, .start):
            guard let slot = payload.first, state.records[slot]?[5] == 1 else { return error(0x06) }
            state.values[function] = [slot]
            return BMAPPacket(function, .processing)

        case (BoseFunction.currentMode, .setGet):
            return error(0x05)

        case (BoseFunction.pairedDevices, .get):
            return status([state.connectedMask] + state.pairedDevices.flatMap(\.address))

        case (BoseFunction.pairedDeviceInfo, .get):
            guard let index = state.pairedDevices.firstIndex(where: { $0.address == payload }) else {
                return error(0x06)
            }
            let connected: UInt8 = state.connectedMask & (1 << UInt8(index)) != 0 ? 0x01 : 0x00
            return status(payload + [connected, 0x02, 0x03] + Array(state.pairedDevices[index].name.utf8))

        case (BoseFunction.localAddress, .get):
            return status(RecordedReplies.mac)

        case (BoseFunction.connectSource, .start):
            guard payload.count == 7, payload[0] == 0x00,
                let index = state.pairedDevices.firstIndex(where: { $0.address == Array(payload[1...]) })
            else { return error(0x01) }
            if !state.connectNeverCompletes { state.connectedMask |= 1 << UInt8(index) }
            return BMAPPacket(function, .processing, Array(payload[1...]))

        case (BoseFunction.disconnectSource, .start):
            guard let index = state.pairedDevices.firstIndex(where: { $0.address == payload }) else {
                return error(0x01)
            }
            state.connectedMask &= ~(1 << UInt8(index))
            return nil  // no reply

        case (_, .get):
            guard let value = state.values[function] else { return error(0x05) }
            return status(value)

        case (BoseFunction.volume, .setGet):
            state.values[function] = [0x20, min(payload[0], 0x20)]
        case (BoseFunction.equalizer, .setGet):
            guard payload.count == 2, payload[1] < 3 else { return error(0x06) }
            state.values[function]![Int(payload[1]) * 4 + 2] = payload[0]
        case (BoseFunction.shortcut, .setGet):
            state.values[function]![2] = payload[2]
        case (BoseFunction.selfVoice, .setGet):
            state.values[function] = [0x01, payload[1], 0x0F]
        case (BoseFunction.voicePrompts, .setGet):
            state.values[function]![0] = payload[0]
            return nil  // no reply
        case (BoseFunction.autoOff, .setGet), (BoseFunction.rememberMode, .setGet),
            (BoseFunction.multipoint, .setGet):
            state.values[function] = payload
        default:
            return error(0x05)
        }
        return status(state.values[function] ?? [])
    }
}
