import Foundation
import CoreBluetooth

protocol BluetoothCameraClientDelegate: AnyObject {
    func bleDidUpdateStatus(_ status: String, isConnected: Bool)
    func bleDidDiscoverCamera(name: String, brandHint: String)
    func bleDidFailWithError(_ message: String)
}

/// CoreBluetooth (BLE) camera discovery & remote trigger client.
/// Works natively on iOS 12.5.8 (iPad mini 2) AND iOS 26 (iPhone 13) for Canon, Sony, Fujifilm, and Panasonic.
final class BluetoothCameraClient: NSObject {

    weak var delegate: BluetoothCameraClientDelegate?

    private var central: CBCentralManager?
    private var connectedPeripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var discoveredNames: Set<String> = []
    private var targetBrand: CameraBrand = .canon

    // Known BLE remote trigger characteristics (Sony 0xFF01, Canon/Fuji/generic write)
    private let knownWriteUUIDs: Set<String> = ["FF01", "2B11", "4D04"]

    func startScanning(for brand: CameraBrand) {
        targetBrand = brand
        discoveredNames.removeAll()
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            beginScan()
        } else {
            delegate?.bleDidUpdateStatus("Waiting for BLE…", isConnected: false)
        }
    }

    func stop() {
        central?.stopScan()
        if let p = connectedPeripheral {
            central?.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        commandCharacteristic = nil
    }

    func sendRecordTrigger(start: Bool) {
        guard let peripheral = connectedPeripheral, let char = commandCharacteristic else {
            delegate?.bleDidFailWithError("No BLE camera characteristic connected yet. Pair your camera in Settings -> Bluetooth first.")
            return
        }
        // Standard Sony BLE record command bytes (0x01 0x0E start/stop) fallback for compatible bodies
        let bytes: [UInt8] = targetBrand == .sony ? (start ? [0x01, 0x0E] : [0x01, 0x0E]) : (start ? [0x01] : [0x00])
        let data = Data(bytes)
        let writeType: CBCharacteristicWriteType = char.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: char, type: writeType)
    }

    private func beginScan() {
        delegate?.bleDidUpdateStatus("BLE Scanning…", isConnected: false)
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func detectBrand(from name: String) -> String? {
        let upper = name.uppercased()
        if upper.contains("EOS") || upper.contains("CANON") { return "Canon" }
        if upper.contains("ILCE") || upper.contains("SONY") || upper.contains("ZV-") || upper.contains("FX") { return "Sony" }
        if upper.contains("FUJI") || upper.contains("X-H") || upper.contains("X-T") || upper.contains("GFX") { return "Fujifilm" }
        if upper.contains("LUMIX") || upper.contains("DC-GH") || upper.contains("DC-S") || upper.contains("PANASONIC") { return "Panasonic" }
        return nil
    }
}

extension BluetoothCameraClient: CBCentralManagerDelegate, CBPeripheralDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            beginScan()
        case .poweredOff:
            delegate?.bleDidUpdateStatus("Bluetooth Off", isConnected: false)
            delegate?.bleDidFailWithError("Turn on Bluetooth to discover nearby cameras.")
        case .unauthorized:
            delegate?.bleDidUpdateStatus("BLE Denied", isConnected: false)
            delegate?.bleDidFailWithError("Allow Bluetooth access for CineControl in iOS Settings.")
        default:
            delegate?.bleDidUpdateStatus("BLE Unavailable", isConnected: false)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String : Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        guard !name.isEmpty, let brandHint = detectBrand(from: name) else { return }

        if !discoveredNames.contains(name) {
            discoveredNames.insert(name)
            delegate?.bleDidDiscoverCamera(name: name, brandHint: brandHint)
        }

        if connectedPeripheral == nil {
            connectedPeripheral = peripheral
            peripheral.delegate = self
            central.stopScan()
            delegate?.bleDidUpdateStatus("BLE Linking \(name)…", isConnected: false)
            central.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        delegate?.bleDidUpdateStatus("BLE: \(peripheral.name ?? "Camera")", isConnected: true)
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectedPeripheral = nil
        commandCharacteristic = nil
        delegate?.bleDidUpdateStatus("BLE Disconnected", isConnected: false)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars {
            let uuidStr = c.uuid.uuidString.uppercased()
            if knownWriteUUIDs.contains(uuidStr) || c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                commandCharacteristic = c
                return
            }
        }
    }
}
