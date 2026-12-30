import CoreBluetooth
import Foundation
import Observation

/// The link to the board: find it over Bluetooth, stay connected, send writes one at a time.
/// The Placa simulada stands in for it when chosen, and the Mac por la red while no board is ready.
@Observable
final class VozKeyLink: NSObject {
    /// The Bluetooth link alone.
    private var bluetooth: BoardLinkState = .bluetoothOff
    var state: BoardLinkState { simulator != nil || bluetooth == .ready || onNetwork ? .ready : bluetooth }
    var hasBoard: Bool { state == .ready }
    /// The Mac por la red, paired or not; used only while neither the board nor the Placa simulada is.
    var networkMac: NetworkMac? { mac }
    @ObservationIgnored private let mac: NetworkMac
    /// Writes go to the Mac por la red and its notifications are published.
    private var onNetwork: Bool { simulator == nil && bluetooth != .ready && mac.connected }
    private(set) var lastError: BoardLinkError?
    private(set) var sending = false
    /// Last values the board notified. Never edited locally.
    private(set) var status: VozKeyProtocol.Status?
    private(set) var targets: [VozKeyProtocol.Target] = []
    /// Open apps and windows per target, from its desktop client.
    private(set) var clients: [UInt8: ClientState] = [:]
    private var assembler = DataAssembler()
    /// When each target's latest complete app list arrived, and its latest broken one.
    private(set) var appsReceived: [UInt8: Date] = [:]
    private(set) var appsBroken: [UInt8: Date] = [:]

    /// Raw `status` value on every notification (push-to-talk prototype).
    var onStatus: ((Data) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var command: CBCharacteristic?
    private var pending: [Data] = []
    private var sendCompletion: ((Error?) -> Void)?
    private var latest: Data?

    /// The board's control identity (firmware v3).
    private static let savedPeripheralKey = StorageKey<UUID?>("VozKeyControlPeripheral", default: nil)
    private static let simulatedKey = StorageKey("simulatedBoard", default: false)
    private let storage: any SettingsStorage
    @ObservationIgnored private let slotCache: SlotCache

    /// The Placa simulada while it stands in for the board; nil when the real board is used.
    private(set) var simulator: SimulatedBoard?

    /// Switches between the real board and the Placa simulada, and remembers the choice.
    var simulated: Bool {
        get { simulator != nil }
        set {
            guard newValue != simulated else { return }
            storage[Self.simulatedKey] = newValue
            if newValue { startSimulating() } else { stopSimulating() }
        }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app, networkMac: NetworkMac? = nil) {
        self.storage = storage
        slotCache = SlotCache(storage: storage)
        mac = networkMac ?? NetworkMac(storage: storage)
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        mac.onFrame = { [weak self] frame in self?.receive(frame) }
        mac.onConnection = { [weak self] _ in self?.networkChanged() }
        if storage[Self.simulatedKey] { startSimulating() }
    }

    /// The Mac por la red came or went: its state replaces the board's, or goes, unless a board is in use.
    private func networkChanged() {
        guard simulator == nil, bluetooth != .ready else { return }
        clearBoardState()
        clients = [:]
    }

    /// A notification from the Mac por la red, read as the board's.
    private func receive(_ frame: NetworkFrame) {
        guard onNetwork else { return } // a ready board wins
        let kinds: [NetworkFrame.Kind: Notified] = [.status: .status, .targets: .targets, .focus: .focus, .data: .data]
        guard let kind = kinds[frame.kind] else { return }
        do {
            try receive(frame.payload, as: kind)
        } catch {
            lastError = .invalidResponse
        }
    }

    private func startSimulating() {
        central.stopScan()
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        command = nil
        finishSend(BoardLinkError.notConnected)
        simulator = SimulatedBoard()
        clearBoardState()
        clients = [:]
        lastError = nil
        publishSimulator()
    }

    private func stopSimulating() {
        simulator = nil
        clearBoardState()
        clients = [:]
        if central.state == .poweredOn { startSearching() } else { bluetooth = .bluetoothOff }
    }

    /// Copies what the Placa simulada would notify into the published state.
    private func publishSimulator() {
        guard let simulator else { return }
        status = simulator.status
        targets = simulator.targets
    }

    /// A write to the Placa simulada; app lists it answers arrive as a client's would.
    private func simulate(_ data: Data) {
        guard let replies = simulator?.receive(data) else { return }
        for (slot, state) in replies {
            clients[slot] = state
            appsReceived[slot] = Date()
        }
        publishSimulator()
    }

    func clearSimulatorLog() { simulator?.clear() }

    /// Times the board finished typing a message, from `status` notifications.
    private var typedCount = 0

    /// Sends text as TEXT chunks; completes after the last write is acknowledged.
    /// Text longer than the board's buffer goes as several messages, each sent
    /// once the board has typed the previous one (its queue holds only two).
    func send(text: String) async throws { try await send(text: text, waitLast: false) }

    func sendTyped(text: String) async throws {
        if simulator == nil { try await waitIdle() }
        try await send(text: text, waitLast: true)
    }

    private func send(text: String, waitLast: Bool) async throws {
        if simulator != nil {
            try simulator?.receive(text: text, chatMaxChars: chatBound ? VozKeyProtocol.chatMaxChars : nil)
            return
        }
        let maxWrite: Int
        if onNetwork {
            maxWrite = Self.networkMaxWrite
        } else {
            guard let peripheral, command != nil, bluetooth == .ready else { throw BoardLinkError.notConnected }
            // .withResponse reports 512 (a long write), which the board refuses with
            // "request not supported"; .withoutResponse is the real ATT MTU - 3.
            maxWrite = peripheral.maximumWriteValueLength(for: .withoutResponse)
        }
        let parts = VozKeyProtocol.textMessages(text, maxChars: chatBound ? VozKeyProtocol.chatMaxChars : nil)
        for (i, part) in parts.enumerated() {
            let chunks = try VozKeyProtocol.textChunks(part, maxWrite: maxWrite)
            let typed = typedCount
            try await write(chunks)
            if i < parts.count - 1 || waitLast { try await waitTyped(after: typed) }
        }
    }

    /// A chat-mode target sends each message as one chat line, so long text is cut
    /// to the game's line length. Broadcast counts if any connected target is in chat mode.
    private var chatBound: Bool {
        guard let active = status?.activeTarget else { return false }
        if active == VozKeyProtocol.broadcastTarget { return targets.contains { $0.connected && $0.chat } }
        return targets.first { $0.id == active }?.chat ?? false
    }

    /// Until the board types nothing, so a message typed before this one cannot count as this one's.
    private func waitIdle() async throws {
        try await waitBoard { status?.typing != true }
    }

    private func waitTyped(after count: Int) async throws {
        try await waitBoard { typedCount > count }
    }

    /// Wakes with each `status` notification; ends with the board's disconnection or after 120 s.
    private func waitBoard(until done: () -> Bool) async throws {
        let came = try await waitUntil(deadline: .now + .seconds(120)) {
            if done() { return true }
            guard state == .ready else { throw BoardLinkError.notConnected }
            return false
        }
        guard came else { throw BoardLinkError.typingTimeout }
    }

    func send(key: VozKeyProtocol.SpecialKey) async throws {
        try await send(command: VozKeyProtocol.key(key))
    }

    /// Sends one prebuilt command write (SET_TARGET, SET_LAYOUT, ...).
    func send(command data: Data) async throws {
        if simulator != nil { return simulate(data) }
        try await write([data])
    }

    func sendLatest(command data: Data) {
        if simulator != nil { return simulate(data) }
        if onNetwork { return mac.send(command: data) }
        latest = data
        flushLatest()
    }

    private func flushLatest() {
        guard let data = latest, let peripheral, let command, bluetooth == .ready else { return }
        guard peripheral.canSendWriteWithoutResponse else { return } // peripheralIsReady sends it
        latest = nil
        peripheral.writeValue(data, for: command, type: .withoutResponse)
    }

    /// One TEXT message fits one network chunk: TCP has no MTU to split it for.
    private static let networkMaxWrite = VozKeyProtocol.maxMessageBytes + 2

    /// Writes to the board, or to the Mac por la red while no board is ready.
    private func write(_ chunks: [Data]) async throws {
        if onNetwork { return chunks.forEach(mac.send(command:)) }
        guard let peripheral, let command, bluetooth == .ready else { throw BoardLinkError.notConnected }
        try await write(chunks, to: command, on: peripheral)
    }

    private func write(_ chunks: [Data], to characteristic: CBCharacteristic, on peripheral: CBPeripheral) async throws {
        guard !sending else { throw BoardLinkError.busy }
        sending = true
        defer { sending = false }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pending = chunks
            sendCompletion = { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            }
            writeNext()
        }
    }

    private func writeNext() {
        guard let peripheral, let command else { return finishSend(BoardLinkError.notConnected) }
        guard !pending.isEmpty else { return finishSend(nil) }
        peripheral.writeValue(pending.removeFirst(), for: command, type: .withResponse)
    }

    private func finishSend(_ error: Error?) {
        pending = []
        let completion = sendCompletion
        sendCompletion = nil
        completion?(error)
    }

    private func startSearching() {
        bluetooth = .searching
        if let saved = storage[Self.savedPeripheralKey],
           let known = central.retrievePeripherals(withIdentifiers: [saved]).first {
            connect(known)
            return
        }
        if let already = central.retrieveConnectedPeripherals(withServices: [VozKeyProtocol.service]).first {
            connect(already)
            return
        }
        central.scanForPeripherals(withServices: [VozKeyProtocol.service])
    }

    private func connect(_ p: CBPeripheral) {
        central.stopScan()
        peripheral = p
        p.delegate = self
        bluetooth = .connecting
        central.connect(p)
    }

    /// App in focus per slot, as each target's desktop client reports it.
    private(set) var focus: [UInt8: String] = [:]

    /// Without a board, the huecos the last one reported, all disconnected; or the Mac por la red's.
    private func clearBoardState() {
        status = nil
        focus = [:]
        if onNetwork {
            targets = []
            mac.replay()
        } else {
            targets = storage[Self.savedPeripheralKey].map(slotCache.slots(of:)) ?? []
        }
    }

    /// Once the whole list is known, keeps it and restores the huecos a new board is missing.
    private func cacheTargets(of board: UUID) {
        guard targets.count == VozKeyProtocol.Target.count else { return }
        let writes = slotCache.save(targets, of: board)
        guard !writes.isEmpty else { return }
        Task {
            for write in writes { try? await send(command: write) }
        }
    }
}

extension VozKeyLink: BoardLink {}

/// The board's notifications, whichever transport carries them.
private enum Notified { case status, targets, focus, data }

extension VozKeyLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        if central.state == .poweredOn {
            startSearching()
        } else {
            bluetooth = .bluetoothOff
            command = nil
            clearBoardState()
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        storage[Self.savedPeripheralKey] = peripheral.identifier
        if !onNetwork { targets = slotCache.slots(of: peripheral.identifier) }
        peripheral.discoverServices([VozKeyProtocol.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        lastError = error.map { .system($0.localizedDescription) }
        startSearching()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        command = nil
        // Pending connect: iOS reconnects as soon as the board is back in range.
        bluetooth = .connecting
        clearBoardState()
        finishSend(BoardLinkError.notConnected)
        central.connect(peripheral)
    }
}

extension VozKeyLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == VozKeyProtocol.service }) else {
            lastError = .noService
            return
        }
        peripheral.discoverCharacteristics(
            [VozKeyProtocol.command, VozKeyProtocol.status, VozKeyProtocol.targets, VozKeyProtocol.focus,
             VozKeyProtocol.data], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        command = service.characteristics?.first(where: { $0.uuid == VozKeyProtocol.command })
        if command != nil, onNetwork { // the board takes over from the Mac por la red
            status = nil
            focus = [:]
            clients = [:]
            targets = slotCache.slots(of: peripheral.identifier)
        }
        bluetooth = command == nil ? .connecting : .ready
        lastError = command == nil ? .noCommand : nil
        for c in service.characteristics ?? [] where c.uuid == VozKeyProtocol.status || c.uuid == VozKeyProtocol.targets {
            peripheral.setNotifyValue(true, for: c)
            peripheral.readValue(for: c)
        }
        for c in service.characteristics ?? [] where c.uuid == VozKeyProtocol.focus || c.uuid == VozKeyProtocol.data {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        guard error == nil, let value = characteristic.value else { return }
        let kinds: [CBUUID: Notified] = [VozKeyProtocol.status: .status, VozKeyProtocol.targets: .targets,
                                          VozKeyProtocol.focus: .focus, VozKeyProtocol.data: .data]
        guard let kind = kinds[characteristic.uuid] else { return }
        do {
            try receive(value, as: kind)
            if kind == .targets { cacheTargets(of: peripheral.identifier) }
        } catch {
            lastError = .invalidResponse
        }
    }

    private func receive(_ value: Data, as kind: Notified) throws {
        switch kind {
        case .status:
            let new = try VozKeyProtocol.Status(value)
            if status?.typing == true, !new.typing { typedCount += 1 }
            status = new
            onStatus?(value)
        case .targets:
            targets = VozKeyProtocol.Target.merge(try VozKeyProtocol.Target.list(value), into: targets)
        case .focus: receiveFocus(value)
        case .data: receiveData(value)
        }
    }

    private func receiveFocus(_ value: Data) {
        guard let (slot, app) = VozKeyProtocol.parseFocus(value) else { return }
        focus[slot] = app.isEmpty ? nil : app
        if app.isEmpty { clients[slot] = nil } // the target disconnected
    }

    private func receiveData(_ value: Data) {
        let message = assembler.feed(value)
        if let slot = assembler.dropped { appsBroken[slot] = Date() }
        guard let (slot, json) = message else { return }
        guard let state = try? JSONDecoder().decode(ClientState.self, from: json) else {
            appsBroken[slot] = Date()
            return
        }
        clients[slot] = state
        appsReceived[slot] = Date()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        flushLatest()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            lastError = .system(error.localizedDescription)
            finishSend(error)
        } else {
            writeNext()
        }
    }
}
