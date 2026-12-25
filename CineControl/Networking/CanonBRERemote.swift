import CoreBluetooth

protocol CanonBRERemoteDelegate: AnyObject {
    func breDidUpdateStatus(_ status: String, isConnected: Bool)
    func breDidFail(_ message: String)
}

/// Acts like Canon's BR-E1 Bluetooth remote (shutter, movie record, autofocus; no video stream).
/// Adapted from R8Control BluetoothCamera.swift with stability checks and clean disconnect handling.
final class CanonBRERemote: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {

    weak var delegate: CanonBRERemoteDelegate?

    private let serviceUUID = CBUUID(string: "00050000-0000-1000-0000-D8492FFFA821")
    private let pairingUUID = CBUUID(string: "00050002-0000-1000-0000-D8492FFFA821")
    private let controlUUID = CBUUID(string: "00050003-0000-1000-0000-D8492FFFA821")

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var controlChar: CBCharacteristic?
    private(set) var isConnected = false

    func start() {
        delegate?.breDidUpdateStatus("BR-E1 SCAN…", isConnected: false)
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        central?.stopScan()
        if let p = peripheral {
            central?.cancelPeripheralConnection(p)
        }
        peripheral = nil
        controlChar = nil
        isConnected = false
    }

    private func press(_ down: UInt8, _ up: UInt8) {
        guard let p = peripheral, let c = controlChar else {
            delegate?.breDidFail("Canon BR-E1 remote not paired yet")
            return
        }
        p.writeValue(Data([down]), for: c, type: .withoutResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak p] in
            p?.writeValue(Data([up]), for: c, type: .withoutResponse)
        }
    }

    func takePhoto() { press(0x8C, 0x0C) }
    func toggleRecord() { press(0x88, 0x08) }
    func autofocus() { press(0x4C, 0x0C) }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: [serviceUUID], options: nil)
        } else {
            delegate?.breDidUpdateStatus("ENABLE BLE", isConnected: false)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        self.peripheral = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        controlChar = nil
        isConnected = false
        delegate?.breDidUpdateStatus("BR-E1 LOST", isConnected: false)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else {
            delegate?.breDidFail(error?.localizedDescription ?? "BLE service error")
            return
        }
        for s in peripheral.services ?? [] {
            peripheral.discoverCharacteristics([pairingUUID, controlUUID], for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else {
            delegate?.breDidFail(error?.localizedDescription ?? "BLE characteristic error")
            return
        }
        for c in service.characteristics ?? [] {
            if c.uuid == pairingUUID {
                var payload = Data([0x03])
                payload.append(contentsOf: Array("CineControl".utf8))
                peripheral.writeValue(payload, for: c, type: .withResponse)
            }
            if c.uuid == controlUUID {
                controlChar = c
                isConnected = true
                delegate?.breDidUpdateStatus("BR-E1 READY", isConnected: true)
            }
        }
    }
}
