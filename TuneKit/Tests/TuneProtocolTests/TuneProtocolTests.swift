import Testing
@testable import TuneProtocol

/// Frames captured from a real 123\TUNE+ and the reading the official app
/// showed for them (see the comments in the upstream simulator).
struct CapturedFrameTests {
    @Test(arguments: [
        ([0x30, 0x31, 0x34, 0x45, 0x20], 1000.0),
        ([0x30, 0x32, 0x30, 0x42, 0x20], 1600.0),
        ([0x30, 0x39, 0x30, 0x49, 0x20], 7200.0),
        ([0x30, 0x30, 0x41, 0x51, 0x20], 500.0),
    ] as [([UInt8], Double)])
    func rpm(bytes: [UInt8], expected: Double) throws {
        let frame = try #require(LiveFrame(bytes: bytes))
        #expect(frame.channel == .rpm)
        #expect(TuneScale.rpm(frame.value) == expected)
        #expect(frame.bytes == bytes)
    }

    @Test func otherChannels() throws {
        var data = LiveData()
        for bytes: [UInt8] in [
            [0x31, 0x41, 0x30, 0x52, 0x20], // 32.0° advance
            [0x32, 0x36, 0x34, 0x4C, 0x20], // 100 kPa (0 bar)
            [0x33, 0x33, 0x30, 0x46, 0x20], // 18 °C
            [0x34, 0x31, 0x31, 0x46, 0x20], // tuning mode on
            [0x35, 0x31, 0x30, 0x46, 0x20], // 1.85 A
            [0x41, 0x34, 0x30, 0x55, 0x20], // 14.1 V
            [0x42, 0x34, 0x35, 0x5B, 0x0D], // status
        ] {
            data.apply(try #require(LiveFrame(bytes: bytes), "\(bytes)"))
        }
        #expect(data.advance == 32.0)
        #expect(data.manifoldPressure == 100)
        #expect(data.temperature == 18)
        #expect(data.tuningMode == true)
        #expect(abs(data.coilCurrent! - 1.85) < 0.001)
        #expect(abs(data.voltage! - 14.1) < 0.001)
    }

    /// 'E' counts as 21 in the checksum, not 14.
    @Test func checksumUsesASCIIDistance() {
        #expect(LiveFrame.checksum(0x32, 0x35, 0x45) == 0x5C)
        #expect(LiveFrame(channel: .manifoldPressure, value: 0x5E).bytes == [0x32, 0x35, 0x45, 0x5C, 0x20])
    }

    @Test func rejectsBadChecksum() {
        #expect(LiveFrame(bytes: [0x30, 0x31, 0x34, 0x46, 0x20]) == nil)
    }
}

struct ScaleTests {
    @Test func roundTrips() {
        #expect(TuneScale.rpm(TuneScale.encodeRPM(4650)) == 4650)
        #expect(TuneScale.rpm(TuneScale.encodeRPM(1234)) == 1200)
        #expect(TuneScale.advance(TuneScale.encodeAdvance(20.0)) == 20.0)
        #expect(TuneScale.temperature(TuneScale.encodeTemperature(-20)) == -20)
        #expect(TuneScale.encodeRPM(99_999) == 255)
        #expect(TuneScale.encodeAdvance(-4) == 0)
    }
}

struct StreamDecoderTests {
    @Test func splitAndJoinedNotifications() {
        let rpm = LiveFrame(channel: .rpm, value: 0x3A).bytes
        let adv = LiveFrame(channel: .advance, value: 0x60).bytes
        let stream = rpm + adv

        var decoder = TuneStreamDecoder()
        #expect(decoder.feed(stream.prefix(3)).isEmpty)
        let messages = decoder.feed(stream.dropFirst(3))
        #expect(messages == [.live(LiveFrame(channel: .rpm, value: 0x3A)), .live(LiveFrame(channel: .advance, value: 0x60))])
    }

    @Test func skipsEchoesAndGarbage() {
        var decoder = TuneStreamDecoder()
        let rpm = LiveFrame(channel: .rpm, value: 0x14).bytes
        let messages = decoder.feed([0x0D, 0x24, 0xFF] + rpm)
        #expect(messages == [.live(LiveFrame(channel: .rpm, value: 0x14))])
        #expect(decoder.skippedBytes == 3)
    }

    @Test func versionResponse() throws {
        // Captured: v@\r + "43" "49" "74" + "41-10-45 "
        let captured: [UInt8] = [0x76, 0x40, 0x0D, 0x34, 0x33, 0x34, 0x39, 0x37, 0x34,
                                 0x34, 0x31, 0x2D, 0x31, 0x30, 0x2D, 0x34, 0x35, 0x20]
        var decoder = TuneStreamDecoder()
        #expect(decoder.feed(captured.prefix(1)).isEmpty)
        let messages = decoder.feed(captured.dropFirst() + LiveFrame(channel: .rpm, value: 1).bytes)
        #expect(messages.count == 2)
        guard case .version(let report) = messages.first else {
            Issue.record("expected version report")
            return
        }
        #expect(report.firmware == "41-10-45")
        #expect(report.temperature == 43)
        #expect(report.manifoldPressure == 116)

        let encoded = VersionReport.encode(voltage: report.voltage, temperature: 43, manifoldPressure: 116, firmware: "41-10-45")
        #expect(encoded == captured)
    }

    /// The official app reads the first 11 characters and ignores the rest,
    /// so a longer reply from newer firmware still counts.
    @Test func longerVersionResponse() throws {
        var decoder = TuneStreamDecoder()
        let reply = Array("v@\r3A494A41-20-45-07 ".utf8)
        let messages = decoder.feed(reply.prefix(7))
        #expect(messages.isEmpty)
        guard case .version(let report) = decoder.feed(reply.dropFirst(7)).first else {
            Issue.record("expected version report")
            return
        }
        #expect(report.firmware == "41-20-45-07")
        #expect(abs(report.voltage - 12.78) < 0.01)
        #expect(report.temperature == 43)
        #expect(decoder.skippedBytes == 0)
    }

    /// An echo without a report ("not authorized" here) mustn't swallow the
    /// live data that follows.
    @Test func echoWithoutReport() {
        var decoder = TuneStreamDecoder()
        let rpm = LiveFrame(channel: .rpm, value: 0x14)
        let messages = decoder.feed(Array("v@\rNA\r".utf8) + rpm.bytes)
        #expect(messages == [.live(rpm)])
        #expect(decoder.skippedBytes == 6)
    }

    @Test func echoFollowedByLiveData() {
        var decoder = TuneStreamDecoder()
        let temperature = LiveFrame(channel: .temperature, value: 0x49)
        let voltage = LiveFrame(channel: .voltage, value: 0x39)
        let messages = decoder.feed(VersionReport.prefix + temperature.bytes + voltage.bytes)
        #expect(messages == [.live(temperature), .live(voltage)])
        #expect(decoder.skippedBytes == 3)
    }

    /// `B` 0x8F carries checksum '0' by the official app's formula and 'p' by
    /// ours. The frame is skipped, but reported with both.
    @Test func reportsChecksumMismatch() throws {
        var decoder = TuneStreamDecoder()
        let rpm = LiveFrame(channel: .rpm, value: 0x14)
        #expect(decoder.feed(Array("B8F0\r".utf8) + rpm.bytes) == [.live(rpm)])
        #expect(decoder.rejectedFrames.count == 1)
        let rejected = try #require(decoder.rejectedFrames.first)
        #expect(rejected.isKnownChannel)
        #expect(rejected.channel == "B")
        #expect(rejected.value == 0x8F)
        #expect(rejected.expectedChecksum == 0x70)
        #expect(rejected.officialChecksum == rejected.checksum)
        #expect(decoder.skippedBytes == 5)

        #expect(decoder.feed(rpm.bytes) == [.live(rpm)])
        #expect(decoder.rejectedFrames.isEmpty)
    }

    /// The official app also knows channels 6 to 9 and C to E.
    @Test func reportsUnknownChannel() throws {
        var decoder = TuneStreamDecoder()
        let tuningAdvance = Array("C0Fi ".utf8)
        #expect(decoder.feed(tuningAdvance.prefix(2)).isEmpty)
        #expect(decoder.rejectedFrames.isEmpty)
        #expect(decoder.feed(tuningAdvance.dropFirst(2)).isEmpty)
        let rejected = try #require(decoder.rejectedFrames.first)
        #expect(!rejected.isKnownChannel)
        #expect(rejected.value == 0x0F)
        #expect(rejected.officialChecksum == rejected.checksum)
        #expect(rejected.expectedChecksum == rejected.checksum)
    }

    /// Text that isn't frame-shaped is skipped without a report.
    @Test func echoesAreNotRejectedFrames() {
        var decoder = TuneStreamDecoder()
        _ = decoder.feed(Array("v@\rNA\r\r$".utf8) + LiveFrame(channel: .rpm, value: 0).bytes)
        #expect(decoder.rejectedFrames.isEmpty)
    }

    /// Both formulas agree wherever `id + hi + lo` stays within 0x80...0xBF,
    /// which holds for every value of channels 0 to 3.
    @Test(arguments: [LiveChannel.rpm, .advance, .manifoldPressure, .temperature])
    func checksumsAgree(channel: LiveChannel) {
        let disagreeing = (UInt8.min...UInt8.max).filter { value in
            let b = LiveFrame(channel: channel, value: value).bytes
            return LiveFrame.officialChecksum(b[0], b[1], b[2]) != b[3]
        }
        #expect(disagreeing.isEmpty)
    }

    @Test func checksumsDisagreeForImplausibleValues() {
        func disagreeing(_ channel: LiveChannel) -> [UInt8] {
            (UInt8.min...UInt8.max).filter { value in
                let b = LiveFrame(channel: channel, value: value).bytes
                return LiveFrame.officialChecksum(b[0], b[1], b[2]) != b[3]
            }
        }
        #expect(disagreeing(.tuningMode) == [0xFF])
        #expect(disagreeing(.coilCurrent) == [0xEF, 0xFE, 0xFF])
        #expect(disagreeing(.voltage).count == 38)
        #expect(disagreeing(.voltage).allSatisfy { TuneScale.voltage($0) > 35 })
        #expect(disagreeing(.status).count == 42)
    }
}

/// Captured 2026-12-05 from a 123\TUNE+ with a Raytac module, ignition on and
/// engine off, while the official app shared the connection.
struct RealUnitTests {
    @Test func versionReply() throws {
        var decoder = TuneStreamDecoder()
        guard case .version(let report) = decoder.feed(Array("v@\r3A266441-14-60 ".utf8)).first else {
            Issue.record("expected version report")
            return
        }
        #expect(report.firmware == "41-14-60")
        #expect(abs(report.voltage - 12.78) < 0.01)
        #expect(report.temperature == 8)
        #expect(report.manifoldPressure == 100)
        #expect(decoder.skippedBytes == 0)
    }

    /// Curve reads by the official app: no live frame may hide in them.
    @Test func curveRepliesAreNotLiveData() {
        var decoder = TuneStreamDecoder()
        let replies = [
            "10@\rFF FF 0A 32 14 32 1E 4B 28 6E 3C 82 50 93 64 A5 10629\r",
            "12@\rFF FF 00 32 41 32 57 00 64 00 C8 00 64 00 C8 00 12552\r",
            "13@\rFF FF FF FF FF FF FF FF FF FF FF FF FF FF FF FF 13FF0\r",
        ]
        for reply in replies {
            #expect(decoder.feed(Array(reply.utf8)).isEmpty)
        }
    }
}

struct ForeignReplyFilterTests {
    @Test func hidesPINRead() {
        var filter = ForeignReplyFilter()
        // Made-up digits; the real reply carries the PIN as ASCII hex pairs.
        #expect(filter.command(in: Array("11@\rA0 A5 A0 96 FF FF 39 38 37 36 AA 1E 78 11980\r".utf8)) == "11@")
        #expect(filter.command(in: Array("v@\r3A266441-14-60 ".utf8)) == nil)
    }

    /// BRSP notifications carry 20 bytes, so a reply arrives in pieces.
    @Test func hidesTheRestOfASplitReply() {
        var filter = ForeignReplyFilter()
        #expect(filter.command(in: Array("11@\rA0 A5 A0 96 FF F".utf8)) == "11@")
        #expect(filter.command(in: Array("F 39 38 37 36 AA FF ".utf8)) == "11@")
        #expect(filter.command(in: Array("1E 78 11980\r".utf8)) == "11@")
        #expect(filter.command(in: LiveFrame(channel: .rpm, value: 0x14).bytes) == nil)
    }

    @Test func hidesAuthorizationAndWrites() {
        var filter = ForeignReplyFilter()
        #expect(filter.command(in: Array("PW9876!\r".utf8)) == "PW")
        #expect(filter.command(in: Array("39-0A1\r".utf8)) == "write")
    }

    @Test func letsOwnTrafficThrough() {
        var filter = ForeignReplyFilter()
        #expect(filter.command(in: [0x0D]) == nil)
        #expect(filter.command(in: VersionReport.prefix) == nil)
        let burst = SimulatedFramesSample.burst
        #expect(filter.command(in: burst) == nil)
        // rpm 0 has `@` as its checksum; ended by `\r` it looks like an echo.
        #expect(filter.command(in: Array("000@\r".utf8)) == nil)
    }
}

/// One live-data burst in the real unit's order, ending in the `\r` status frame.
private enum SimulatedFramesSample {
    static let burst: [UInt8] = [
        LiveFrame(channel: .rpm, value: 0x11), LiveFrame(channel: .advance, value: 0x3C),
        LiveFrame(channel: .manifoldPressure, value: 0x23), LiveFrame(channel: .temperature, value: 0x49),
        LiveFrame(channel: .tuningMode, value: 0x10), LiveFrame(channel: .coilCurrent, value: 0x1B),
        LiveFrame(channel: .voltage, value: 0x3F), LiveFrame(channel: .status, value: 0x45),
    ].flatMap(\.bytes)
}

struct KeepAliveTests {
    @Test func commandsEndInKeepAlive() {
        #expect(TuneCommand.withKeepAlive(TuneCommand.versionRequest) == Array("v@\r$".utf8))
    }
}

/// Layout from the official app's parser: company ID (little-endian), a byte
/// it skips, the device type, then the serial number. Values are made up.
struct ManufacturerDataTests {
    @Test(arguments: [
        ([0x85, 0x00, 0x00, 0x01, 0x12, 0x34], TuneManufacturerData.Module.blueRadios),
        ([0x8A, 0x06, 0x00, 0x05, 0x12, 0x34], .raytac),
        ([0x1A, 0x09, 0x00, 0x05, 0x12, 0x34], .raytac), // Albertronic's own company ID
    ] as [([UInt8], TuneManufacturerData.Module)])
    func tunePlus(bytes: [UInt8], module: TuneManufacturerData.Module) throws {
        let data = try #require(TuneManufacturerData(bytes))
        #expect(data.module == module)
        #expect(data.isTune)
        #expect(data.productName == TuneBLE.advertisedName)
    }

    @Test func moduleChoosesSerialPort() {
        #expect(TuneManufacturerData.Module.blueRadios.profile == .brsp)
        #expect(TuneManufacturerData.Module.raytac.profile == .nordicUART)
        #expect(SerialProfile.all == [.brsp, .nordicUART])
    }

    @Test func otherProductsAreNotTunes() throws {
        let smartBMS = try #require(TuneManufacturerData([0x8A, 0x06, 0x00, 0x06, 0x12, 0x34]))
        #expect(!smartBMS.isTune)
        #expect(smartBMS.productName == "123\\SmartBMS")
    }

    @Test func rejectsOtherCompaniesAndShortData() {
        #expect(TuneManufacturerData([0x4C, 0x00, 0x00, 0x01, 0x12, 0x34]) == nil) // Apple
        #expect(TuneManufacturerData([0x85, 0x00, 0x00, 0x01, 0x12]) == nil)
    }
}
