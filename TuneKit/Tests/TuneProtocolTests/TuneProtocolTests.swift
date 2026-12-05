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
