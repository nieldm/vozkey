// VozKey desktop client prototype for the Mac. Uses the Mac's existing keyboard link to the
// board and writes the `host` characteristic (docs/protocol.md):
//   - Enter toggles push-to-talk (the iPhone starts or stops dictating; app in foreground).
//   - The app in focus is sent whenever it changes.
// Build: swiftc -O desktop/mac/ptt.swift -o /tmp/vozkey-ptt
import AppKit
import CoreBluetooth

let serviceUUID = CBUUID(string: "59955853-3d47-4faa-be9a-2a65ec739a65")
let hostUUID = CBUUID(string: "3f6b2c1e-8d4a-4b7e-9c21-5e0d7a4f91b3")

func log(_ s: String) { print(s); fflush(stdout) }

final class Client: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var central: CBCentralManager!
    var peripheral: CBPeripheral?
    var host: CBCharacteristic?
    var ptt = false
    var lastFocus = ""

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn else { return log("Bluetooth: \(c.state.rawValue)") }
        // The board is already connected as this Mac's keyboard: reuse that link.
        if let p = c.retrieveConnectedPeripherals(withServices: [serviceUUID]).first {
            use(p)
        } else {
            log("VozKey no está conectado como teclado; buscando…")
            c.scanForPeripherals(withServices: [serviceUUID])
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        c.stopScan()
        use(p)
    }

    func use(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        log("Conectando a \(p.name ?? "VozKey")…")
        central.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([serviceUUID])
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        host = nil
        log("Desconectado; reintentando…")
        c.connect(p)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == serviceUUID }) else { return log("Sin servicio VozKey") }
        p.discoverCharacteristics([hostUUID], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        host = s.characteristics?.first { $0.uuid == hostUUID }
        guard host != nil else { return log("La placa no tiene `host`: graba el firmware nuevo") }
        sendFocus(force: true)
        if let oneShot {
            ptt = !oneShot
            togglePTT()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
            return
        }
        log("Listo. Enter = push to talk. Ctrl+C para salir.")
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error { log("Error al escribir: \(error.localizedDescription)") }
    }

    func write(_ data: Data) {
        guard let peripheral, let host else { return log("Aún no conectado") }
        peripheral.writeValue(data, for: host, type: .withResponse)
    }

    func togglePTT() {
        ptt.toggle()
        write(Data([0x01, ptt ? 1 : 0]))
        log(ptt ? "PTT on: habla" : "PTT off")
    }

    func sendFocus(force: Bool = false) {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? app?.bundleIdentifier ?? ""
        guard force || name != lastFocus else { return }
        lastFocus = name
        var bytes = Data(name.utf8)
        while bytes.count > 32 { bytes = Data(String(decoding: bytes.dropLast(), as: UTF8.self).utf8) }
        write(Data([0x02]) + bytes)
        log("Foco: \(name)")
    }
}

// `ptt on` / `ptt off`: send one push-to-talk change and exit (for scripts and Claude's `!`).
let oneShot: Bool? = switch CommandLine.arguments.dropFirst().first {
case "on": true
case "off": false
default: nil
}

let client = Client()
NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
) { _ in client.sendFocus() }

if oneShot == nil { Thread.detachNewThread {
    while readLine() != nil {
        DispatchQueue.main.async { client.togglePTT() }
    }
    DispatchQueue.main.async {
        if client.ptt { client.togglePTT() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
    }
} }
RunLoop.main.run()
