import CoreBluetooth
import Foundation
import TuneProtocol

/// Advertises the Mac as a 123\TUNE+ with the same GATT layout as a real
/// unit (BRSP or Nordic UART), so the iOS app on an iPhone can connect over
/// Bluetooth.
final class BLEPeripheral: NSObject {
    var onReceive: (([UInt8]) -> Void)?
    var onLog: ((String) -> Void)?

    private(set) var subscriberCount = 0
    var isStreaming: Bool { subscriberCount > 0 }

    let profile: SerialProfile
    private var manager: CBPeripheralManager!
    private var tx: CBMutableCharacteristic?
    private var mode: UInt8 = TuneBLE.dataMode
    private var backlog: [Data] = []
    private var splitter = CommandSplitter()
    private var servicesAdded = false
    private var isPoweredOn = true

    init(profile: SerialProfile) {
        self.profile = profile
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    /// Sends each frame as its own notification, as the real unit does.
    func send(_ frames: [[UInt8]]) {
        guard isStreaming else { return }
        backlog.append(contentsOf: frames.map { Data($0) })
        // Drop stale data if the link can't keep up; live values only matter now.
        if backlog.count > 64 { backlog.removeFirst(backlog.count - 64) }
        flush()
    }

    private func flush() {
        guard let tx else { return }
        while let next = backlog.first {
            guard manager.updateValue(next, for: tx, onSubscribedCentrals: nil) else { return }
            backlog.removeFirst()
        }
    }

    /// Stops advertising and removes the service, as a unit without power
    /// disappears. macOS can't drop a connected central, but its subscriptions
    /// end with the service.
    func powerOff() {
        isPoweredOn = false
        manager.stopAdvertising()
        manager.removeAllServices()
        servicesAdded = false
        tx = nil
        subscriberCount = 0
        backlog.removeAll()
        splitter = CommandSplitter()
    }

    /// Adds the service and advertises again.
    func powerOn() {
        isPoweredOn = true
        if manager.state == .poweredOn { buildServices() }
    }

    private func buildServices() {
        guard isPoweredOn, !servicesAdded else { return }
        servicesAdded = true

        var characteristics: [CBMutableCharacteristic] = []
        if let uuid = profile.infoCharacteristicUUID {
            characteristics.append(CBMutableCharacteristic(
                type: CBUUID(string: uuid),
                properties: [.read], value: Data(TuneBLE.infoValue), permissions: [.readable]
            ))
        }
        if let uuid = profile.modeCharacteristicUUID {
            characteristics.append(CBMutableCharacteristic(
                type: CBUUID(string: uuid),
                properties: [.read, .write], value: nil, permissions: [.readable, .writeable]
            ))
        }
        let rx = CBMutableCharacteristic(
            type: CBUUID(string: profile.rxCharacteristicUUID),
            properties: [.write, .writeWithoutResponse], value: nil, permissions: [.writeable]
        )
        let tx = CBMutableCharacteristic(
            type: CBUUID(string: profile.txCharacteristicUUID),
            properties: [.notify], value: nil, permissions: [.readable]
        )
        self.tx = tx
        characteristics += [rx, tx]

        let service = CBMutableService(type: CBUUID(string: profile.serviceUUID), primary: true)
        service.characteristics = characteristics
        // The real unit also has a Battery service (0x180F), but macOS reserves
        // that UUID for itself, so the simulator leaves it out.
        manager.add(service)
    }
}

extension BLEPeripheral: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            buildServices()
        case .unauthorized:
            onLog?("BLE: not allowed to use Bluetooth. Allow it in System Settings › Privacy & Security › Bluetooth for your terminal app.")
        case .poweredOff:
            onLog?("BLE: Bluetooth is off.")
        case .unsupported:
            onLog?("BLE: this Mac can't act as a Bluetooth LE peripheral.")
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            onLog?("BLE: couldn't add service \(service.uuid): \(error.localizedDescription)")
            return
        }
        guard service.uuid == CBUUID(string: profile.serviceUUID) else { return }
        // macOS can't advertise manufacturer data, so the app finds the
        // simulator by its name, not by module type.
        peripheral.startAdvertising([
            CBAdvertisementDataLocalNameKey: TuneBLE.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [service.uuid],
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            onLog?("BLE: advertising failed: \(error.localizedDescription)")
        } else {
            onLog?("BLE: advertising as \(TuneBLE.advertisedName) with the \(profile.name) service")
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        subscriberCount += 1
        peripheral.setDesiredConnectionLatency(.low, for: central)
        onLog?("BLE: client subscribed (\(subscriberCount) total)")
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscriberCount = max(0, subscriberCount - 1)
        if subscriberCount == 0 { backlog.removeAll() }
        onLog?("BLE: client unsubscribed (\(subscriberCount) total)")
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        flush()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard let modeUUID = profile.modeCharacteristicUUID, request.characteristic.uuid == CBUUID(string: modeUUID) else {
            peripheral.respond(to: request, withResult: .readNotPermitted)
            return
        }
        guard request.offset == 0 else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = Data([mode])
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            let bytes = [UInt8](request.value ?? Data())
            let uuid = request.characteristic.uuid
            if let modeUUID = profile.modeCharacteristicUUID, uuid == CBUUID(string: modeUUID) {
                if let first = bytes.first { mode = first }
                onLog?("BLE: mode set to \(mode)")
            } else if uuid == CBUUID(string: profile.rxCharacteristicUUID) {
                for command in splitter.feed(bytes) {
                    onReceive?(command)
                }
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: .success)
        }
    }
}
