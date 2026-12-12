import MufflrCore
import Testing

@testable import MufflrBose

@Suite("BMAP packets")
struct BMAPPacketTests {
    @Test func encodesHeaderAndPayload() {
        let packet = BMAPPacket(BMAPFunction(0x01, 0x07), .setGet, [0xFE, 0x01])
        #expect(packet.encoded == [0x01, 0x07, 0x02, 0x02, 0xFE, 0x01])
        #expect(packet.description == "01.07 SET_GET [FE 01]")
    }

    @Test func decoderJoinsSplitPackets() {
        var decoder = BMAPFrameDecoder()
        #expect(decoder.append([0x02, 0x02, 0x03]).isEmpty)
        #expect(decoder.append([0x04, 0x3C, 0xFF]).isEmpty)
        let packets = decoder.append([0xFF, 0x00])
        #expect(packets == [BMAPPacket(BMAPFunction(0x02, 0x02), .status, [0x3C, 0xFF, 0xFF, 0x00])])
    }

    @Test func decoderSplitsJoinedPackets() {
        var decoder = BMAPFrameDecoder()
        let packets = decoder.append([0x1F, 0x03, 0x07, 0x00, 0x05, 0x05, 0x03, 0x02, 0x20, 0x0E])
        #expect(packets.count == 2)
        #expect(packets[0].op == .processing)
        #expect(packets[1].payload == [0x20, 0x0E])
    }

    @Test func decoderDropsUnknownOperators() {
        var decoder = BMAPFrameDecoder()
        let packets = decoder.append([0x00, 0x01, 0x09, 0x01, 0xAA, 0x02, 0x02, 0x03, 0x01, 0x50])
        #expect(packets == [BMAPPacket(BMAPFunction(0x02, 0x02), .status, [0x50])])
    }
}

@Suite("BMAP client")
struct BMAPClientTests {
    @Test func matchesRepliesToRequests() async throws {
        let headphones = FakeBoseHeadphones()
        let client = BMAPClient(transport: headphones)
        #expect(try await client.get(BoseFunction.battery) == RecordedReplies.battery)
        #expect(try await client.get(BoseFunction.volume) == RecordedReplies.volume)
    }

    @Test func surfacesDeviceErrors() async throws {
        let client = BMAPClient(transport: FakeBoseHeadphones())
        await #expect(throws: BMAPError.device(code: 0x05, function: BoseFunction.currentMode)) {
            try await client.setGet(BoseFunction.currentMode, [0x01])
        }
    }

    @Test func timesOutWithoutReply() async throws {
        let client = BMAPClient(transport: FakeBoseHeadphones(), timeout: .milliseconds(50))
        await #expect(throws: BMAPError.timeout(BoseFunction.voicePrompts)) {
            try await client.setGet(BoseFunction.voicePrompts, [0xA1])
        }
        // A late reply could be mistaken for the next answer, so the client closes itself.
        await #expect(throws: BMAPError.disconnected) {
            try await client.get(BoseFunction.battery)
        }
    }

    @Test func lateReplyIsNeverMatchedToALaterRequest() async throws {
        let headphones = FakeBoseHeadphones()
        headphones.state.withLock { $0.delayedFunction = BoseFunction.volume }
        let client = BMAPClient(transport: headphones, timeout: .milliseconds(50))
        await #expect(throws: BMAPError.timeout(BoseFunction.volume)) {
            try await client.setGet(BoseFunction.volume, [0x04])
        }
        headphones.state.withLock { $0.delayedFunction = nil }
        await #expect(throws: BMAPError.disconnected) {
            try await client.setGet(BoseFunction.volume, [0x19])
        }
    }

    @Test func ignoresRepliesWithUnexpectedOperator() async throws {
        let headphones = FakeBoseHeadphones()
        let client = BMAPClient(transport: headphones, timeout: .milliseconds(50))
        // A GET is answered with STATUS; a PROCESSING reply must not satisfy it.
        await #expect(throws: BMAPError.timeout(BoseFunction.currentMode)) {
            try await client.request(BMAPPacket(BoseFunction.currentMode, .start, [0x01, 0x00]), accepting: [.status])
        }
    }

    @Test func serializesConcurrentRequests() async throws {
        let client = BMAPClient(transport: FakeBoseHeadphones())
        async let battery = client.get(BoseFunction.battery)
        async let volume = client.get(BoseFunction.volume)
        async let firmware = client.get(BoseFunction.firmware)
        let results = try await (battery, volume, firmware)
        #expect(results.0 == RecordedReplies.battery)
        #expect(results.1 == RecordedReplies.volume)
        #expect(results.2 == RecordedReplies.firmware)
    }

    @Test func failsWhenTransportCloses() async throws {
        let headphones = FakeBoseHeadphones()
        let client = BMAPClient(transport: headphones)
        _ = try await client.get(BoseFunction.battery)
        headphones.disconnect()
        try await Task.sleep(for: .milliseconds(20))
        await #expect(throws: BMAPError.disconnected) {
            try await client.get(BoseFunction.battery)
        }
    }
}
