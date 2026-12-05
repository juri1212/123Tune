import Foundation
import TuneEngine
import TuneProtocol

// tune-sim: a 123\TUNE+ simulator for macOS.
//
// Streams the same live-data frames as the real ignition (and as the
// upstream bluez/ESP32 simulator) over Bluetooth LE and TCP.

struct Options {
    var port: UInt16 = 12300
    var rate = 10.0
    var profile = EngineModel.Profile.drive
    var ble = true
    var tcp = true
    var serialPort = SerialProfile.brsp
    var engineRunning = true

    static let usage = """
    usage: tune-sim [--profile drive|sweep|idle|<rpm>] [--hz <rate>] [--port <tcp port>] [--raytac] [--engine-off] [--no-ble] [--no-tcp]

      --profile   engine behavior (default: drive)
      --hz        live-data bursts per second (default: 10; the upstream simulator uses 1)
      --port      TCP port for the iOS Simulator (default: 12300)
      --raytac    offer the Nordic UART service of units with a Raytac module,
                  instead of BRSP (BlueRadios module)
      --engine-off
                  start with the engine stopped: like the real unit, no live
                  data then, only replies to commands (v@ gives battery and temp)
      --no-ble    don't advertise over Bluetooth
      --no-tcp    don't listen on TCP

    While running, type a command and press return:
      drive | sweep | idle | <rpm>   change the engine profile
      engine off | engine on         stop or start the engine
      t | + | -                      tuning mode toggle / advance +1° / -1°
      q                              quit
    """

    static func parse(_ arguments: [String]) -> Options {
        var options = Options()
        var args = arguments.makeIterator()
        func value(_ flag: String) -> String {
            guard let next = args.next() else { fail("\(flag) needs a value") }
            return next
        }
        while let arg = args.next() {
            switch arg {
            case "--port":
                guard let port = UInt16(value(arg)) else { fail("bad port") }
                options.port = port
            case "--hz":
                guard let rate = Double(value(arg)), rate > 0, rate <= 50 else { fail("--hz must be between 0 and 50") }
                options.rate = rate
            case "--profile":
                guard let profile = EngineModel.Profile(argument: value(arg)) else { fail("unknown profile") }
                options.profile = profile
            case "--raytac": options.serialPort = .nordicUART
            case "--engine-off": options.engineRunning = false
            case "--no-ble": options.ble = false
            case "--no-tcp": options.tcp = false
            case "-h", "--help":
                print(usage)
                exit(0)
            default:
                fail("unknown option \(arg)")
            }
        }
        return options
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("tune-sim: \(message)\n\n\(usage)\n".utf8))
        exit(64)
    }
}

final class Console {
    private let interactive = isatty(STDOUT_FILENO) != 0
    private var lastPlainStatus = Date.distantPast

    func log(_ message: String) {
        if interactive {
            print("\r\u{1B}[2K\(message)")
        } else {
            print(message)
        }
        fflush(stdout)
    }

    func status(_ line: String) {
        if interactive {
            print("\r\u{1B}[2K\(line)", terminator: "")
            fflush(stdout)
        } else if Date().timeIntervalSince(lastPlainStatus) >= 2 {
            lastPlainStatus = Date()
            log(line)
        }
    }
}

final class Simulator {
    private let options: Options
    private let console = Console()
    private var ignition: SimulatedIgnition
    private var ble: BLEPeripheral?
    private var tcp: TCPServer?
    private var timer: DispatchSourceTimer?
    private var stdinSource: DispatchSourceRead?
    private var ticks = 0
    /// The 123\TUNE+ streams live data only while the engine turns. The
    /// official app reads battery and temperature with `v@` otherwise.
    private var engineRunning: Bool
    /// The profile to go back to when the engine starts again.
    private var runningProfile: EngineModel.Profile

    init(options: Options) {
        self.options = options
        engineRunning = options.engineRunning
        runningProfile = options.profile
        ignition = SimulatedIgnition(profile: options.engineRunning ? options.profile : .hold(0))
    }

    func start() {
        console.log("tune-sim: simulated 123\\TUNE+ · profile \(options.profile.label) · \(options.rate.formatted()) Hz · firmware \(SimulatedIgnition.firmware)\(engineRunning ? "" : " · engine off")")

        if options.tcp {
            let server = TCPServer()
            server.onLog = { [console] in console.log($0) }
            server.onReceive = { [weak self] bytes, reply in
                self?.received(bytes, via: "TCP", reply: reply)
            }
            do {
                try server.start(port: options.port)
                tcp = server
            } catch {
                console.log("TCP: couldn't listen on port \(options.port): \(error.localizedDescription)")
            }
        }

        if options.ble {
            let peripheral = BLEPeripheral(profile: options.serialPort)
            peripheral.onLog = { [console] in console.log($0) }
            peripheral.onReceive = { [weak self, weak peripheral] bytes in
                self?.received(bytes, via: "BLE") { reply in peripheral?.send([reply]) }
            }
            ble = peripheral
        }

        let interval = 1 / options.rate
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick(interval) }
        }
        timer.resume()
        self.timer = timer

        readCommands()
    }

    private func tick(_ dt: Double) {
        ignition.engine.step(dt)
        ticks += 1

        if engineRunning {
            let frames = ignition.liveFrames().map(\.bytes)
            if tcp?.isStreaming == true {
                tcp?.send(frames.flatMap { $0 })
            }
            if ble?.isStreaming == true {
                ble?.send(frames)
            }
        }

        if ticks % max(1, Int(options.rate / 4)) == 0 {
            let engine = ignition.engine
            var line = String(
                format: "%5.0f rpm  %4.1f°  %3.0f kPa  %3.0f °C  %4.1f V  %3.1f A",
                engine.rpm, ignition.advance, engine.manifoldPressure,
                engine.temperature, engine.voltage, engine.coilCurrent
            )
            if engine.limiterActive { line += "  LIMIT" }
            if ignition.map.tuningMode { line += "  TUNING \(Int(ignition.map.tuningOffset))°" }
            if !engineRunning { line += "  ENGINE OFF, not streaming" }
            line += "  │ \(ignition.engine.profile.label) │ tcp \(tcp?.clientCount ?? 0) · ble \(ble?.subscriberCount ?? 0)"
            console.status(line)
        }
    }

    private func received(_ bytes: [UInt8], via transport: String, reply: @escaping ([UInt8]) -> Void) {
        switch ignition.handle(bytes) {
        case .respond(let response, let what):
            console.log("\(transport): ← \(what)")
            reply(response)
        case .acknowledged(let what):
            console.log("\(transport): ← \(what)")
        case .unsupported(let text):
            console.log("\(transport): ← \"\(text)\" (not implemented in this simulator)")
        case .ignored:
            break
        }
    }

    private func readCommands() {
        let source = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                var buffer = [UInt8](repeating: 0, count: 256)
                let count = read(STDIN_FILENO, &buffer, buffer.count)
                guard count > 0 else {
                    // EOF (e.g. started in the background): stop reading, keep running.
                    self.stdinSource?.cancel()
                    return
                }
                let text = String(decoding: buffer.prefix(count), as: UTF8.self)
                for line in text.split(whereSeparator: \.isNewline) {
                    self.command(line.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        source.resume()
        stdinSource = source
    }

    private func command(_ input: String) {
        switch input.lowercased() {
        case "":
            return
        case "q", "quit", "exit":
            console.log("bye")
            exit(0)
        case "t":
            received([TuneCommand.tuningToggle], via: "console") { _ in }
        case "+":
            received([TuneCommand.tuningAdvanceUp], via: "console") { _ in }
        case "-":
            received([TuneCommand.tuningAdvanceDown], via: "console") { _ in }
        case "help", "?":
            console.log(Options.usage)
        case "engine off":
            engineRunning = false
            ignition.engine.profile = .hold(0)
            console.log("engine off: no live data, only replies to commands")
        case "engine on":
            engineRunning = true
            ignition.engine.profile = runningProfile
            console.log("engine on: profile \(runningProfile.label)")
        default:
            if let profile = EngineModel.Profile(argument: input) {
                runningProfile = profile
                if engineRunning { ignition.engine.profile = profile }
                console.log("profile: \(profile.label)\(engineRunning ? "" : " (once the engine runs)")")
            } else {
                console.log("unknown command \"\(input)\" (type help)")
            }
        }
    }
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler {
    print("\nbye")
    exit(0)
}
sigint.resume()

let simulator = Simulator(options: Options.parse(Array(CommandLine.arguments.dropFirst())))
simulator.start()
// Keep the main thread servicing the main queue (dispatchMain() would move it
// to a worker thread, which breaks MainActor isolation).
RunLoop.main.run()
