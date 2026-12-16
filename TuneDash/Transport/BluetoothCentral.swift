import CoreBluetooth
import Foundation
import Observation
import TuneProtocol

struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
}

/// Owns the CBCentralManager: scans for 123\TUNE+ units and hands out links.
///
/// The manager is created lazily, so the Bluetooth permission prompt only
/// appears once the user actually looks for a device.
@Observable
final class BluetoothCentral: NSObject {
    static var isSupported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }

    /// Units with a BlueRadios module advertise this, so a scan can match on it.
    /// The Nordic UART service is too common to count as a match on its own.
    static let brspServiceUUID = CBUUID(string: SerialProfile.brsp.serviceUUID)

    private(set) var state: CBManagerState = .unknown
    private(set) var devices: [DiscoveredDevice] = []
    private(set) var isScanning = false

    @ObservationIgnored private var manager: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var links: [UUID: BLELink] = [:]
    @ObservationIgnored private var wantsScan = false
    /// Devices seen in the current scan. True once logged as a 123\TUNE+.
    @ObservationIgnored private var seenInScan: [UUID: Bool] = [:]
    /// Devices whose whole GATT layout was logged in this app session.
    @ObservationIgnored private var surveyed: Set<UUID> = []

    func startScan() {
        wantsScan = true
        seenInScan.removeAll()
        if ensureManager().state == .poweredOn { beginScan() }
    }

    func stopScan() {
        wantsScan = false
        if isScanning {
            let matches = seenInScan.values.filter { $0 }.count
            log("Scan stopped. Saw \(seenInScan.count) devices, \(matches) look like a 123\\TUNE+")
        }
        manager?.stopScan()
        isScanning = false
    }

    func makeLink(id: UUID, name: String) -> BLELink {
        BLELink(central: self, id: id, name: name)
    }

    fileprivate func connect(_ link: BLELink) {
        links[link.id] = link
        // If Bluetooth isn't on yet, didUpdateState picks the link up.
        if ensureManager().state == .poweredOn {
            startConnection(link)
        } else {
            log("Waiting for Bluetooth to turn on before connecting to \(link.name)")
        }
    }

    fileprivate func cancel(_ link: BLELink) {
        guard links[link.id] === link else { return }
        links[link.id] = nil
        if let peripheral = link.peripheral {
            manager?.cancelPeripheralConnection(peripheral)
        }
    }

    private func ensureManager() -> CBCentralManager {
        if let manager { return manager }
        log("Creating CBCentralManager (authorization: \(CBManager.authorization.logName))")
        let manager = CBCentralManager(delegate: self, queue: .main)
        self.manager = manager
        return manager
    }

    private func beginScan() {
        // No service filter: some units only put the service UUID in the scan response.
        manager?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
        log("Scanning")
    }

    private func startConnection(_ link: BLELink) {
        guard let manager else { return }
        let source: String
        let peripheral: CBPeripheral
        if let known = peripherals[link.id] {
            source = "seen in scan"
            peripheral = known
        } else if let retrieved = manager.retrievePeripherals(withIdentifiers: [link.id]).first {
            source = "known to iOS"
            peripheral = retrieved
        } else {
            log("Can't connect to \(link.name) \(link.id): iOS doesn't know this device. Scan for it again.")
            links[link.id] = nil
            link.fail("Device not found. Is the ignition switched on and nearby?")
            return
        }
        peripherals[link.id] = peripheral
        link.attach(peripheral)
        // iOS keeps trying until the device shows up, so this can wait for a long time.
        log("Connecting to \(link.name) \(link.id) (\(source), state \(peripheral.state.logName))")
        manager.connect(peripheral)
    }

    /// True the first time it's asked about a device in this app session.
    fileprivate func shouldSurvey(_ id: UUID) -> Bool {
        surveyed.insert(id).inserted
    }

    fileprivate func log(_ message: String) {
        DebugLog.log(.bluetooth, message)
    }
}

extension BluetoothCentral: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        log("Bluetooth is \(central.state.logName), authorization \(CBManager.authorization.logName)")
        guard central.state == .poweredOn else {
            isScanning = false
            return
        }
        if wantsScan { beginScan() }
        for link in links.values where link.peripheral == nil {
            startConnection(link)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let maker = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).flatMap { TuneManufacturerData($0) }
        let looksLikeTune = services.contains(Self.brspServiceUUID)
            || maker?.isTune == true
            || (name?.uppercased().contains("TUNE") ?? false)
        logAdvertisement(peripheral, advertisementData, rssi: rssi, name: name, services: services, maker: maker, matches: looksLikeTune)
        guard looksLikeTune else { return }

        peripherals[peripheral.identifier] = peripheral
        let device = DiscoveredDevice(id: peripheral.identifier, name: name ?? maker?.productName ?? TuneBLE.advertisedName, rssi: rssi.intValue)
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            // Ignore small RSSI jitter so the list doesn't redraw constantly.
            if abs(devices[index].rssi - device.rssi) >= 4 || devices[index].name != device.name {
                devices[index] = device
            }
        } else {
            devices.append(device)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Connected to \(peripheral.name ?? "?") \(peripheral.identifier)")
        links[peripheral.identifier]?.didConnect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("Connection to \(peripheral.identifier) failed: \(error.map(DebugLog.describe) ?? "no error given")")
        links.removeValue(forKey: peripheral.identifier)?.fail(error?.localizedDescription ?? "Couldn't connect")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let link = links.removeValue(forKey: peripheral.identifier)
        let uptime = link?.uptime.map { String(format: " after %.1f s", $0) } ?? ""
        let reason = error.map(DebugLog.describe) ?? (link == nil ? "closed by the app" : "no error given")
        log("Disconnected from \(peripheral.identifier)\(uptime): \(reason)")
        link?.fail(error?.localizedDescription ?? "Disconnected")
    }

    /// Logs each device once per scan, so the log shows what was nearby even
    /// when the ignition doesn't show up in the list. Unnamed devices without
    /// services (mostly Apple beacons) are only counted.
    ///
    /// Only the names of 123\TUNE+ candidates are logged. Other devices are
    /// often named after their owner ("Anna's AirPods"), and people share
    /// this log, so for those it only says whether there was a name.
    private func logAdvertisement(
        _ peripheral: CBPeripheral, _ advertisement: [String: Any], rssi: NSNumber,
        name: String?, services: [CBUUID], maker: TuneManufacturerData?, matches: Bool
    ) {
        let id = peripheral.identifier
        let logged = seenInScan[id]
        if logged == nil { seenInScan[id] = false }
        let interesting = matches || name != nil || !services.isEmpty
        guard interesting, logged == nil || (matches && logged == false) else { return }
        if matches { seenInScan[id] = true }

        let label = matches ? "\"\(name ?? "no name")\"" : (name == nil ? "no name" : "name hidden")
        var parts = [label, matches ? id.uuidString : String(id.uuidString.prefix(8)), "RSSI \(rssi)"]
        if matches, let gapName = peripheral.name, gapName != name { parts.append("GAP name \"\(gapName)\"") }
        if !services.isEmpty { parts.append("services \(services.map(\.uuidString).joined(separator: ","))") }
        if let overflow = advertisement[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID], !overflow.isEmpty {
            parts.append("overflow \(overflow.map(\.uuidString).joined(separator: ","))")
        }
        if let data = advertisement[CBAdvertisementDataManufacturerDataKey] as? Data {
            parts.append("manufacturer \(DebugLog.hex(data))")
        }
        if matches, let maker {
            parts.append("\(maker.productName) with a \(maker.module.name) module (\(maker.module.profile.name))")
        }
        if let connectable = advertisement[CBAdvertisementDataIsConnectable] as? NSNumber {
            parts.append(connectable.boolValue ? "connectable" : "not connectable")
        }
        if let power = advertisement[CBAdvertisementDataTxPowerLevelKey] as? NSNumber {
            parts.append("TX power \(power) dBm")
        }
        log("\(matches ? "Found 123\\TUNE+ candidate" : "Ignoring") \(parts.joined(separator: ", "))")
    }
}

/// A `SerialProfile` with CoreBluetooth UUIDs.
private struct SerialPort {
    let profile: SerialProfile
    let service: CBUUID
    let rx: CBUUID
    let tx: CBUUID
    let mode: CBUUID?
    let info: CBUUID?

    init(_ profile: SerialProfile) {
        self.profile = profile
        service = CBUUID(string: profile.serviceUUID)
        rx = CBUUID(string: profile.rxCharacteristicUUID)
        tx = CBUUID(string: profile.txCharacteristicUUID)
        mode = profile.modeCharacteristicUUID.map { CBUUID(string: $0) }
        info = profile.infoCharacteristicUUID.map { CBUUID(string: $0) }
    }

    static let all = SerialProfile.all.map { SerialPort($0) }

    /// "rx", "tx", "mode" or "info", or nil for other characteristics.
    func role(of uuid: CBUUID) -> String? {
        if uuid == rx { return "rx" }
        if uuid == tx { return "tx" }
        if uuid == mode { return "mode" }
        if uuid == info { return "info" }
        return nil
    }
}

/// One connection to a 123\TUNE+ over its serial port: BRSP on units with a
/// BlueRadios module, Nordic UART on units with a Raytac module.
final class BLELink: NSObject, TuneLink {
    var onEvent: ((LinkEvent) -> Void)?

    let id: UUID
    let name: String
    private(set) var peripheral: CBPeripheral?

    private unowned let central: BluetoothCentral
    /// The serial port found on the device.
    private var port: SerialPort?
    private var rx: CBCharacteristic?
    private var finished = false
    private var connectedAt: Date?
    /// Writes the device confirmed. Keep-alives go out every second or so,
    /// so only the first few confirmations are logged; failures always are.
    private var acknowledgedWrites = 0
    private static let loggedAcknowledgements = 3
    /// Set while the link lists a device that has no known serial port, before it gives up.
    private var survey: Survey?

    private struct Survey {
        /// What the user sees once the survey is done.
        let reason: String
        /// Services whose characteristics haven't come back yet.
        var pending: [CBService]
        /// Bumped on every answer; the survey ends after a quiet spell.
        var activity = 0
    }

    /// Seconds since the BLE connection came up.
    var uptime: TimeInterval? {
        connectedAt.map { Date.now.timeIntervalSince($0) }
    }

    fileprivate init(central: BluetoothCentral, id: UUID, name: String) {
        self.central = central
        self.id = id
        self.name = name
    }

    func open() {
        central.connect(self)
    }

    func send(_ bytes: [UInt8]) {
        guard let peripheral, let rx else {
            central.log("Can't send \(bytes.count) bytes: rx characteristic not ready")
            return
        }
        let type: CBCharacteristicWriteType = rx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(bytes), for: rx, type: type)
    }

    func close() {
        if !finished { central.log("Closing the link to \(name)") }
        finished = true
        onEvent = nil
        central.cancel(self)
    }

    fileprivate func attach(_ peripheral: CBPeripheral) {
        self.peripheral = peripheral
        peripheral.delegate = self
    }

    fileprivate func didConnect() {
        connectedAt = .now
        // Discover every service, not just the serial port, so the log shows the real layout.
        peripheral?.discoverServices(nil)
    }

    fileprivate func fail(_ reason: String) {
        guard !finished else { return }
        finished = true
        central.cancel(self)
        onEvent?(.closed(reason))
    }

    private func fail(_ reason: String, logging detail: String) {
        central.log(detail)
        fail(reason)
    }

    /// Logs every characteristic of `services`, their user descriptions and
    /// the Device Information strings, then fails with `reason`. Everything
    /// here only reads. Runs once per device and app session, so the retries
    /// that follow don't flood the log.
    private func startSurvey(of services: [CBService], on peripheral: CBPeripheral, failingWith reason: String) {
        guard !services.isEmpty, central.shouldSurvey(id) else {
            fail(reason)
            return
        }
        central.log("Listing every service to record this device's layout")
        survey = Survey(reason: reason, pending: services)
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
        // Don't hang if a callback never comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.finishSurvey()
        }
    }

    private func surveyed(_ service: CBService, on peripheral: CBPeripheral, error: Error?) {
        let name = Self.describe(service.uuid)
        if let error {
            central.log("Service \(name): characteristic discovery failed: \(DebugLog.describe(error))")
        }
        let characteristics = service.characteristics ?? []
        central.log("Service \(name): \(characteristics.count) characteristic\(characteristics.count == 1 ? "" : "s")")
        for characteristic in characteristics {
            central.log("  \(Self.describe(characteristic.uuid)) [\(characteristic.properties.logNames)]")
            peripheral.discoverDescriptors(for: characteristic)
            if Self.deviceInformationReads.contains(characteristic.uuid), characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
        }
        survey?.pending.removeAll { $0 === service }
        surveyProgressed()
    }

    private func surveyed(descriptorsOf characteristic: CBCharacteristic, on peripheral: CBPeripheral, error: Error?) {
        let owner = Self.describe(characteristic.uuid)
        if let error {
            central.log("  \(owner): descriptor discovery failed: \(DebugLog.describe(error))")
        }
        let descriptors = characteristic.descriptors ?? []
        if !descriptors.isEmpty {
            central.log("  \(owner) descriptors: \(descriptors.map { Self.describe($0.uuid) }.joined(separator: ", "))")
        }
        for descriptor in descriptors where descriptor.uuid == Self.userDescriptionUUID {
            peripheral.readValue(for: descriptor)
        }
        surveyProgressed()
    }

    /// Ends the survey once every service is listed and nothing came back for 1.5 s.
    private func surveyProgressed() {
        guard var survey else { return }
        survey.activity += 1
        self.survey = survey
        let mark = survey.activity
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let survey = self?.survey, survey.activity == mark, survey.pending.isEmpty else { return }
            self?.finishSurvey()
        }
    }

    private func finishSurvey() {
        guard let survey else { return }
        self.survey = nil
        central.log("Done listing services")
        fail(survey.reason)
    }

    /// Device Information strings that name the Bluetooth module and its
    /// firmware. Serial number and system ID are left out of the shared log.
    private static let deviceInformationReads: Set<CBUUID> = [
        CBUUID(string: "2A29"), // Manufacturer Name String
        CBUUID(string: "2A24"), // Model Number String
        CBUUID(string: "2A27"), // Hardware Revision String
        CBUUID(string: "2A26"), // Firmware Revision String
        CBUUID(string: "2A28"), // Software Revision String
        CBUUID(string: "2A50"), // PnP ID (vendor and product IDs)
    ]

    private static let userDescriptionUUID = CBUUID(string: CBUUIDCharacteristicUserDescriptionString)

    /// `180A (Device Information)`, or just the UUID when iOS has no name for it.
    private static func describe(_ uuid: CBUUID) -> String {
        let name = uuid.description
        return name == uuid.uuidString ? name : "\(uuid.uuidString) (\(name))"
    }
}

extension BLELink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { central.log("Service discovery error: \(DebugLog.describe(error))") }
        let services = peripheral.services ?? []
        let list = services.map { Self.describe($0.uuid) }.joined(separator: ", ")
        central.log("Services: \(list.isEmpty ? "none" : list)")
        let match = SerialPort.all.lazy.compactMap { port in
            services.first { $0.uuid == port.service }.map { (port, $0) }
        }.first
        guard let (port, service) = match else {
            let names = SerialPort.all.map { "\($0.profile.name) \($0.profile.serviceUUID)" }
            central.log("No serial port service. Looked for \(names.joined(separator: " and "))")
            startSurvey(
                of: services, on: peripheral,
                failingWith: error?.localizedDescription ?? "This device doesn't offer the 123\\TUNE+ service"
            )
            return
        }
        self.port = port
        central.log("Using the \(port.profile.name) service")
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if survey != nil {
            surveyed(service, on: peripheral, error: error)
            return
        }
        if let error { central.log("Characteristic discovery error: \(DebugLog.describe(error))") }
        guard let port, service.uuid == port.service else { return }
        let characteristics = service.characteristics ?? []
        for characteristic in characteristics {
            central.log("Characteristic \(characteristic.uuid.uuidString) \(role(of: characteristic)) [\(characteristic.properties.logNames)]")
        }
        let maxWrite = peripheral.maximumWriteValueLength(for: .withoutResponse)
        central.log("Max write without response: \(maxWrite) bytes")

        rx = characteristics.first { $0.uuid == port.rx }
        if rx == nil { central.log("rx characteristic missing: the app can't send requests") }
        guard let tx = characteristics.first(where: { $0.uuid == port.tx }) else {
            fail(error?.localizedDescription ?? "Data characteristic not found", logging: "tx characteristic missing")
            return
        }
        if let info = characteristics.first(where: { $0.uuid == port.info }), info.properties.contains(.read) {
            peripheral.readValue(for: info)
        }
        // BRSP needs data mode before the stream flows. Nordic UART has no mode.
        if let modeUUID = port.mode {
            if let mode = characteristics.first(where: { $0.uuid == modeUUID }) {
                central.log("Writing data mode 0x01 to the mode characteristic")
                peripheral.writeValue(Data([TuneBLE.dataMode]), for: mode, type: .withResponse)
            } else {
                central.log("Mode characteristic missing, not switching to data mode")
            }
        }
        central.log("Subscribing to tx notifications")
        peripheral.setNotifyValue(true, for: tx)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let role = self.role(of: characteristic)
        if let error {
            central.log("Write to \(role) failed: \(DebugLog.describe(error))")
            return
        }
        acknowledgedWrites += 1
        if acknowledgedWrites <= Self.loggedAcknowledgements {
            let more = acknowledgedWrites == Self.loggedAcknowledgements ? " (later ones aren't logged)" : ""
            central.log("Write to \(role) acknowledged\(more)")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == port?.tx else { return }
        if let error {
            fail(error.localizedDescription, logging: "Subscribing to tx failed: \(DebugLog.describe(error))")
        } else if characteristic.isNotifying {
            central.log("tx notifications on")
            onEvent?(.connected(peripheral.name ?? name))
        } else {
            central.log("tx notifications off")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        defer { surveyProgressed() }
        let isTx = characteristic.uuid == port?.tx
        if let error {
            central.log("Value update error on \(role(of: characteristic)): \(DebugLog.describe(error))")
            return
        }
        guard let value = characteristic.value else { return }
        if isTx {
            // DashboardModel logs the stream itself.
            onEvent?(.bytes([UInt8](value)))
        } else {
            central.log("Read \(role(of: characteristic)): \(DebugLog.dump([UInt8](value)))")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) {
        surveyed(descriptorsOf: characteristic, on: peripheral, error: error)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor descriptor: CBDescriptor, error: Error?) {
        defer { surveyProgressed() }
        let owner = descriptor.characteristic.map { Self.describe($0.uuid) } ?? "?"
        if let error {
            central.log("  \(owner): reading \(Self.describe(descriptor.uuid)) failed: \(DebugLog.describe(error))")
        } else if let text = descriptor.value as? String {
            central.log("  \(owner) user description: \"\(text)\"")
        }
    }

    private func role(of characteristic: CBCharacteristic) -> String {
        port?.role(of: characteristic.uuid) ?? Self.describe(characteristic.uuid)
    }
}

// MARK: - Log names

extension CBManagerState {
    var logName: String {
        switch self {
        case .unknown: "unknown"
        case .resetting: "resetting"
        case .unsupported: "unsupported"
        case .unauthorized: "unauthorized"
        case .poweredOff: "off"
        case .poweredOn: "on"
        @unknown default: "state \(rawValue)"
        }
    }
}

extension CBManagerAuthorization {
    var logName: String {
        switch self {
        case .notDetermined: "not asked yet"
        case .restricted: "restricted"
        case .denied: "denied"
        case .allowedAlways: "allowed"
        @unknown default: "authorization \(rawValue)"
        }
    }
}

extension CBPeripheralState {
    var logName: String {
        switch self {
        case .disconnected: "disconnected"
        case .connecting: "connecting"
        case .connected: "connected"
        case .disconnecting: "disconnecting"
        @unknown default: "state \(rawValue)"
        }
    }
}

extension CBCharacteristicProperties {
    var logNames: String {
        let names: [(CBCharacteristicProperties, String)] = [
            (.broadcast, "broadcast"), (.read, "read"), (.writeWithoutResponse, "writeWithoutResponse"),
            (.write, "write"), (.notify, "notify"), (.indicate, "indicate"),
            (.authenticatedSignedWrites, "signedWrite"), (.extendedProperties, "extended"),
            (.notifyEncryptionRequired, "notifyEncrypted"), (.indicateEncryptionRequired, "indicateEncrypted"),
        ]
        return names.filter { contains($0.0) }.map(\.1).joined(separator: " ")
    }
}
