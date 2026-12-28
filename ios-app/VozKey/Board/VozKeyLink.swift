import CoreBluetooth
import Foundation
import Observation

/// The writes a runner makes to the board. `VozKeyLink` sends them over Bluetooth; tests pass
/// a fake that records them.
protocol BoardSender: AnyObject {
    /// A board, real or the Placa simulada, takes writes now. Without one, dictation is copied instead.
    var hasBoard: Bool { get }
    func send(text: String) async throws
    /// Like `send(text:)`, but returns only once the board has typed all of it: for a write that
    /// must not reach the board before the text is typed (chat mode back on after a Credencial).
    func sendTyped(text: String) async throws
    func send(key: VozKeyProtocol.SpecialKey) async throws
    func send(command data: Data) async throws
    /// A write that only matters as the latest of its kind (MANDO): sent without response,
    /// and a newer one replaces any still waiting. Dropped when not connected.
    func sendLatest(command data: Data)
}

extension BoardSender {
    var hasBoard: Bool { true }
    func sendTyped(text: String) async throws { try await send(text: text) }
}

/// The Bluetooth link to the board: find it, stay connected, send writes one at a time.
@Observable
final class VozKeyLink: NSObject {
    enum State: Equatable {
        case bluetoothOff
        case searching
        case connecting
        case ready
    }

    private(set) var state: State = .bluetoothOff
    var hasBoard: Bool { state == .ready }
    private(set) var lastError: LinkError?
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

    /// The app in front on a target: its client's focus, which stays current; the app list
    /// only comes when asked for, so it is the fallback.
    func appInFront(slot: UInt8) -> String? {
        focus[slot] ?? clients[slot]?.apps.first(where: \.active)?.name
    }
    /// The app in front on the active target (the first known one when it is every target).
    var activeFocus: String? {
        guard let active = status?.activeTarget else { return nil }
        if active == VozKeyProtocol.broadcastTarget {
            return targets.lazy.compactMap { self.appInFront(slot: $0.id) }.first
        }
        return appInFront(slot: active)
    }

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

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        slotCache = SlotCache(storage: storage)
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        if storage[Self.simulatedKey] { startSimulating() }
    }

    private func startSimulating() {
        central.stopScan()
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        command = nil
        finishSend(LinkError.notConnected)
        clearBoardState()
        clients = [:]
        simulator = SimulatedBoard()
        lastError = nil
        state = .ready
        publishSimulator()
    }

    private func stopSimulating() {
        simulator = nil
        clearBoardState()
        clients = [:]
        if central.state == .poweredOn { startSearching() } else { state = .bluetoothOff }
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
        guard let peripheral, let command, state == .ready else { throw LinkError.notConnected }
        // .withResponse reports 512 (a long write), which the board refuses with
        // "request not supported"; .withoutResponse is the real ATT MTU - 3.
        let maxWrite = peripheral.maximumWriteValueLength(for: .withoutResponse)
        let parts = VozKeyProtocol.textMessages(text, maxChars: chatBound ? VozKeyProtocol.chatMaxChars : nil)
        for (i, part) in parts.enumerated() {
            let chunks = try VozKeyProtocol.textChunks(part, maxWrite: maxWrite)
            let typed = typedCount
            try await write(chunks, to: command, on: peripheral)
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
            guard state == .ready else { throw LinkError.notConnected }
            return false
        }
        guard came else { throw LinkError.typingTimeout }
    }

    func send(key: VozKeyProtocol.SpecialKey) async throws {
        try await send(command: VozKeyProtocol.key(key))
    }

    /// Sends one prebuilt command write (SET_TARGET, SET_LAYOUT, ...).
    func send(command data: Data) async throws {
        if simulator != nil { return simulate(data) }
        guard let peripheral, let command, state == .ready else { throw LinkError.notConnected }
        try await write([data], to: command, on: peripheral)
    }

    func sendLatest(command data: Data) {
        if simulator != nil { return simulate(data) }
        latest = data
        flushLatest()
    }

    private func flushLatest() {
        guard let data = latest, let peripheral, let command, state == .ready else { return }
        guard peripheral.canSendWriteWithoutResponse else { return } // peripheralIsReady sends it
        latest = nil
        peripheral.writeValue(data, for: command, type: .withoutResponse)
    }

    private func write(_ chunks: [Data], to characteristic: CBCharacteristic, on peripheral: CBPeripheral) async throws {
        guard !sending else { throw LinkError.busy }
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
        guard let peripheral, let command else { return finishSend(LinkError.notConnected) }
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
        state = .searching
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
        state = .connecting
        central.connect(p)
    }

    /// App in focus per slot, as each target's desktop client reports it.
    private(set) var focus: [UInt8: String] = [:]

    /// Without a board, the huecos the last one reported, all disconnected.
    private func clearBoardState() {
        status = nil
        targets = storage[Self.savedPeripheralKey].map(slotCache.slots(of:)) ?? []
        focus = [:]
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

    /// What went wrong; the interface words it (Features).
    enum LinkError: Error, Equatable {
        case notConnected, busy, typingTimeout, noService, noCommand, invalidResponse
        /// An error from Core Bluetooth, already in the system's language.
        case system(String)
    }
}

extension VozKeyLink: BoardSender {}

extension VozKeyLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        if central.state == .poweredOn {
            startSearching()
        } else {
            state = .bluetoothOff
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
        targets = slotCache.slots(of: peripheral.identifier)
        peripheral.discoverServices([VozKeyProtocol.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        lastError = error.map { .system($0.localizedDescription) }
        startSearching()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard simulator == nil else { return } // the Placa simulada stands in for the board
        command = nil
        clearBoardState()
        finishSend(LinkError.notConnected)
        // Pending connect: iOS reconnects as soon as the board is back in range.
        state = .connecting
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
        state = command == nil ? .connecting : .ready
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
        do {
            switch characteristic.uuid {
            case VozKeyProtocol.status:
                let new = try VozKeyProtocol.Status(value)
                if status?.typing == true, !new.typing { typedCount += 1 }
                status = new
                onStatus?(value)
            case VozKeyProtocol.targets:
                targets = VozKeyProtocol.Target.merge(try VozKeyProtocol.Target.list(value), into: targets)
                cacheTargets(of: peripheral.identifier)
            case VozKeyProtocol.focus: receiveFocus(value)
            case VozKeyProtocol.data: receiveData(value)
            default: break
            }
        } catch {
            lastError = .invalidResponse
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
