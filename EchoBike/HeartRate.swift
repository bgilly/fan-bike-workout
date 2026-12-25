import Foundation
import CoreBluetooth
import EchoCore

struct HeartRateDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
}

enum HeartRateStatus: Equatable {
    case unavailable, off, notAllowed, searching
    case connecting(String), connected(String), lost(String)
}

struct HeartRateValue: Equatable {
    let bpm: Int
    let at: Date
}

/// Heart rate from any standard Bluetooth heart rate source (service 0x180D): a chest strap,
/// an armband, or a watch broadcasting heart rate. The chosen source is remembered, because several
/// can be in range. A watch the phone already holds a connection to may not appear in a scan, so
/// connected peripherals are asked for as well.
@MainActor
final class HeartRateHub: NSObject, ObservableObject {
    @Published private(set) var status: HeartRateStatus = .searching
    @Published private(set) var latest: HeartRateValue?
    @Published private(set) var found: [HeartRateDevice] = []

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var current: CBPeripheral?
    private var simulatedTimer: Timer?
    private let rememberedKey = "heartRateDevice"
    private let heartRateService = CBUUID(string: "180D")
    private let measurement = CBUUID(string: "2A37")

    init(simulatedBPM: Int?) {
        super.init()
        if let bpm = simulatedBPM {
            status = .connected("Chest strap")
            latest = HeartRateValue(bpm: bpm, at: Date())
            simulatedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.latest = HeartRateValue(bpm: bpm, at: Date()) }
            }
        }
    }

    /// Asks for Bluetooth the first time, so it runs from the monitor screen of setup, not at launch.
    func begin() {
        guard central == nil, simulatedTimer == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    /// The current reading, or nil when none arrived in the last 5 seconds.
    var currentBPM: Int? {
        guard let l = latest, Date().timeIntervalSince(l.at) < 5 else { return nil }
        return l.bpm
    }

    var connectedID: UUID? { current?.identifier }

    private var remembered: UUID? {
        UserDefaults.standard.string(forKey: rememberedKey).flatMap(UUID.init(uuidString:))
    }

    func use(_ device: HeartRateDevice) {
        UserDefaults.standard.set(device.id.uuidString, forKey: rememberedKey)
        if let c = current, c.identifier != device.id { central?.cancelPeripheralConnection(c); current = nil }
        if let p = peripherals[device.id] { connect(p) }
    }

    func lookAgain() {
        begin()
        guard let central, central.state == .poweredOn else { return }
        for p in central.retrieveConnectedPeripherals(withServices: [heartRateService]) { add(p) }
        central.scanForPeripherals(withServices: [heartRateService], options: nil)
    }

    func stopLooking() {
        if current != nil { central?.stopScan() }
    }

    private func startLooking() {
        guard let central else { return }
        if let id = remembered, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            add(p)
            connect(p)
        }
        for p in central.retrieveConnectedPeripherals(withServices: [heartRateService]) {
            add(p)
            if current == nil, remembered == nil || remembered == p.identifier { remember(p); connect(p) }
        }
        if current == nil { status = .searching }
        central.scanForPeripherals(withServices: [heartRateService], options: nil)
    }

    private func remember(_ p: CBPeripheral) {
        if remembered == nil { UserDefaults.standard.set(p.identifier.uuidString, forKey: rememberedKey) }
    }

    private func add(_ p: CBPeripheral) {
        peripherals[p.identifier] = p
        let d = HeartRateDevice(id: p.identifier, name: name(of: p))
        if let i = found.firstIndex(where: { $0.id == d.id }) { found[i] = d } else { found.append(d) }
    }

    private func connect(_ p: CBPeripheral) {
        current = p
        p.delegate = self
        status = .connecting(name(of: p))
        central?.connect(p)
    }

    private func name(of p: CBPeripheral) -> String { p.name ?? "Heart rate monitor" }
}

extension HeartRateHub: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn: startLooking()
            case .poweredOff: status = .off
            case .unauthorized: status = .notAllowed
            case .unsupported: status = .unavailable
            default: break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            add(peripheral)
            if current == nil, remembered == nil || remembered == peripheral.identifier {
                remember(peripheral)
                connect(peripheral)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard peripheral == current else { return }
            status = .connected(name(of: peripheral))
            peripheral.discoverServices([heartRateService])
            central.stopScan()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral == current else { return }
            status = .lost(name(of: peripheral))
            central.connect(peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral == current else { return }
            status = .lost(name(of: peripheral))
            central.connect(peripheral)  // waits until the source is back in range
        }
    }
}

extension HeartRateHub: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] where s.uuid == heartRateService {
                peripheral.discoverCharacteristics([measurement], for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] where c.uuid == measurement {
                peripheral.setNotifyValue(true, for: c)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            guard let data = characteristic.value, let bpm = HeartRateMeasurement.bpm(from: data), bpm > 0 else { return }
            latest = HeartRateValue(bpm: bpm, at: Date())
            status = .connected(name(of: peripheral))
        }
    }
}
