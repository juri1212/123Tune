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

    static let serviceUUID = CBUUID(string: TuneBLE.serviceUUID)
    static let modeUUID = CBUUID(string: TuneBLE.modeCharacteristicUUID)
    static let rxUUID = CBUUID(string: TuneBLE.rxCharacteristicUUID)
    static let txUUID = CBUUID(string: TuneBLE.txCharacteristicUUID)

    private(set) var state: CBManagerState = .unknown
    private(set) var devices: [DiscoveredDevice] = []
    private(set) var isScanning = false

    @ObservationIgnored private var manager: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var links: [UUID: BLELink] = [:]
    @ObservationIgnored private var wantsScan = false

    func startScan() {
        wantsScan = true
        if ensureManager().state == .poweredOn { beginScan() }
    }

    func stopScan() {
        wantsScan = false
        manager?.stopScan()
        isScanning = false
    }

    func makeLink(id: UUID, name: String) -> BLELink {
        BLELink(central: self, id: id, name: name)
    }

    fileprivate func connect(_ link: BLELink) {
        links[link.id] = link
        // If Bluetooth isn't on yet, didUpdateState picks the link up.
        if ensureManager().state == .poweredOn { startConnection(link) }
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
        let manager = CBCentralManager(delegate: self, queue: .main)
        self.manager = manager
        return manager
    }

    private func beginScan() {
        // No service filter: some units only put the service UUID in the scan response.
        manager?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
    }

    private func startConnection(_ link: BLELink) {
        guard let manager else { return }
        guard let peripheral = peripherals[link.id] ?? manager.retrievePeripherals(withIdentifiers: [link.id]).first else {
            links[link.id] = nil
            link.fail("Device not found. Is the ignition switched on and nearby?")
            return
        }
        peripherals[link.id] = peripheral
        link.attach(peripheral)
        manager.connect(peripheral)
    }
}

extension BluetoothCentral: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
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
        let looksLikeTune = services.contains(Self.serviceUUID) || (name?.uppercased().contains("TUNE") ?? false)
        guard looksLikeTune else { return }

        peripherals[peripheral.identifier] = peripheral
        let device = DiscoveredDevice(id: peripheral.identifier, name: name ?? TuneBLE.advertisedName, rssi: rssi.intValue)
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
        links[peripheral.identifier]?.didConnect()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        links.removeValue(forKey: peripheral.identifier)?.fail(error?.localizedDescription ?? "Couldn't connect")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        links.removeValue(forKey: peripheral.identifier)?.fail(error?.localizedDescription ?? "Disconnected")
    }
}

/// One connection to a 123\TUNE+ over the BRSP serial profile.
final class BLELink: NSObject, TuneLink {
    var onEvent: ((LinkEvent) -> Void)?

    let id: UUID
    let name: String
    private(set) var peripheral: CBPeripheral?

    private unowned let central: BluetoothCentral
    private var rx: CBCharacteristic?
    private var finished = false

    fileprivate init(central: BluetoothCentral, id: UUID, name: String) {
        self.central = central
        self.id = id
        self.name = name
    }

    func open() {
        central.connect(self)
    }

    func send(_ bytes: [UInt8]) {
        guard let peripheral, let rx else { return }
        let type: CBCharacteristicWriteType = rx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(bytes), for: rx, type: type)
    }

    func close() {
        finished = true
        onEvent = nil
        central.cancel(self)
    }

    fileprivate func attach(_ peripheral: CBPeripheral) {
        self.peripheral = peripheral
        peripheral.delegate = self
    }

    fileprivate func didConnect() {
        peripheral?.discoverServices([BluetoothCentral.serviceUUID])
    }

    fileprivate func fail(_ reason: String) {
        guard !finished else { return }
        finished = true
        central.cancel(self)
        onEvent?(.closed(reason))
    }
}

extension BLELink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == BluetoothCentral.serviceUUID }) else {
            fail(error?.localizedDescription ?? "This device doesn't offer the 123\\TUNE+ service")
            return
        }
        peripheral.discoverCharacteristics(
            [BluetoothCentral.modeUUID, BluetoothCentral.rxUUID, BluetoothCentral.txUUID],
            for: service
        )
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let characteristics = service.characteristics ?? []
        rx = characteristics.first { $0.uuid == BluetoothCentral.rxUUID }
        guard let tx = characteristics.first(where: { $0.uuid == BluetoothCentral.txUUID }) else {
            fail(error?.localizedDescription ?? "Data characteristic not found")
            return
        }
        // Put BRSP into data mode, then listen for the stream.
        if let mode = characteristics.first(where: { $0.uuid == BluetoothCentral.modeUUID }) {
            peripheral.writeValue(Data([TuneBLE.dataMode]), for: mode, type: .withResponse)
        }
        peripheral.setNotifyValue(true, for: tx)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BluetoothCentral.txUUID else { return }
        if let error {
            fail(error.localizedDescription)
        } else if characteristic.isNotifying {
            onEvent?(.connected(peripheral.name ?? name))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BluetoothCentral.txUUID, let value = characteristic.value else { return }
        onEvent?(.bytes([UInt8](value)))
    }
}
