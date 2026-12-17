import CoreBluetooth
import Observation

/// The Mac's side of the board's `host` characteristic (docs/protocol.md), over the
/// Bluetooth keyboard link the Mac already has with the board.
@Observable
final class HostLink: NSObject {
    enum State: Equatable { case bluetoothOff, searching, connecting, ready }

    static let service = CBUUID(string: "59955853-3d47-4faa-be9a-2a65ec739a65")
    static let host = CBUUID(string: "3f6b2c1e-8d4a-4b7e-9c21-5e0d7a4f91b3")
    /// Panel actions from the phone, forwarded by the board: [kind, argument].
    static let action = CBUUID(string: "c4e8a0b2-5d31-4a7f-8e19-6b2f0d93a7c5")

    private(set) var state: State = .bluetoothOff
    private(set) var lastError: String?
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var hostChar: CBCharacteristic?
    /// Sent again once the link is (re)established.
    private var focus = ""
    /// Called for each panel action the board forwards.
    var onAction: ((HostAction) -> Void)?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func setPTT(_ on: Bool) { write(HostFrame.ptt(on)) }

    /// Sends a message for the phone in DATA chunks, in order (writes with response queue up).
    func send(message: Data) {
        for frame in DataFrames.frames(message) { write(frame) }
    }

    /// Called once the link is ready, so the model can send its state.
    var onReady: (() -> Void)?

    func setFocus(_ app: String) {
        focus = app
        write(HostFrame.focus(app))
    }

    private func write(_ data: Data) {
        guard let peripheral, let hostChar, state == .ready else { return }
        peripheral.writeValue(data, for: hostChar, type: .withResponse)
    }

    /// Only the board's keyboard link to this Mac. Never scan: a scan finds the board's
    /// control advertiser (the phone's), and connecting there makes the Mac the control link.
    private func find() {
        guard central.state == .poweredOn, peripheral == nil else { return }
        if let p = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
            use(p)
        } else {
            state = .searching
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.find() }
        }
    }

    private func use(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        state = .connecting
        central.connect(p)
    }
}

/// Frames of the `host` characteristic.
enum HostFrame {
    static let focusMax = 32

    static func ptt(_ on: Bool) -> Data { Data([0x01, on ? 1 : 0]) }

    /// App name cut to 32 bytes on a character boundary.
    static func focus(_ app: String) -> Data {
        var name = Substring(app)
        while name.utf8.count > focusMax { name = name.dropLast() }
        return Data([0x02]) + Data(name.utf8)
    }
}

extension HostLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn { find() } else { state = .bluetoothOff }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([Self.service])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        lastError = error?.localizedDescription
        peripheral = nil
        find()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        hostChar = nil
        peripheral = nil
        find() // waits for macOS to bring the keyboard link back
    }
}

extension HostLink: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.service }) else { return }
        p.discoverCharacteristics([Self.host, Self.action], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        hostChar = s.characteristics?.first { $0.uuid == Self.host }
        guard hostChar != nil else {
            lastError = "La placa no tiene `host`: actualiza el firmware"
            return
        }
        lastError = nil
        state = .ready
        if let action = s.characteristics?.first(where: { $0.uuid == Self.action }) {
            p.setNotifyValue(true, for: action)
        }
        onReady?()
        if !focus.isEmpty { write(HostFrame.focus(focus)) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.action, let data = c.value, let action = HostAction(data) else { return }
        onAction?(action)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        lastError = error?.localizedDescription
    }
}
