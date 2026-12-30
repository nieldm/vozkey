import Carbon.HIToolbox
import CryptoKit
import Foundation
import Network
import Testing
@testable import VozKeyMac

struct NetworkBoardTests {
    private func text(_ seq: UInt8, _ s: String) -> Data { Data([0x01, seq]) + Data(s.utf8) }
    private func key(_ code: Int, _ flags: CGEventFlags = []) -> Keystroke { .key(CGKeyCode(code), flags) }

    @Test func textChunksAreTypedOnceWhole() {
        var board = NetworkBoard(name: "Mac")
        #expect(board.receive(text(0, "hola ")) == [])
        #expect(board.receive(text(0x81, "mundo\nadiós")) == [.keys([.text("hola mundo"), .enter, .text("adiós")])])
        // A gap drops the message, as on the board.
        #expect(board.receive(text(0, "per")) == [])
        #expect(board.receive(text(0x82, "dido")) == [])
        #expect(board.receive(text(0x80, "ok")) == [.keys([.text("ok")])])
    }

    @Test func chatModeWrapsEachMessageInEnter() {
        var board = NetworkBoard(name: "Mac")
        #expect(board.receive(Data([0x04, NetworkBoard.target, 1])) == [.changed])
        #expect(board.receive(text(0x80, "gg")) == [.keys([.enter, .text("gg"), .enter])])
        #expect(board.targets[1] == 0b111)
    }

    @Test func keyCombosBecomeMacKeysWithTheirModifiers() {
        var board = NetworkBoard(name: "Mac")
        // ⌘A, then ⌃⇧Tab with the right-hand modifiers, then Supr: to this Mac and to the active selection.
        let combo = Data([0x0D, NetworkBoard.target, 0x08, 0x04, 0x22 | 0x01, 0x2B, 0x00, 0x4C])
        #expect(board.receive(combo) == [.keys([key(kVK_ANSI_A, .maskCommand), key(kVK_Tab, [.maskShift, .maskControl]),
                                                key(kVK_ForwardDelete)])])
        #expect(board.receive(Data([0x0D, 0xFF, 0x04, 0x3A])) == [.keys([key(kVK_F1, .maskAlternate)])])
        #expect(board.receive(Data([0x07, 0x02])) == [.keys([key(kVK_Delete)])])
        // A board hueco is not this Mac.
        #expect(board.receive(Data([0x0D, 0x00, 0x08, 0x04])) == [])
    }

    @Test func hostActionsAndMediaKeysGoToTheMac() {
        var board = NetworkBoard(name: "Mac")
        let refresh = Data([0x0E, 0xFF, 14])
        #expect(board.receive(refresh) == [.host(HostAction(Data([14]))!)])
        #expect(board.receive(Data([0x0E, NetworkBoard.target, 1]) + Data("Safari".utf8))
                == [.host(HostAction(Data([1]) + Data("Safari".utf8))!)])
        #expect(board.receive(Data([0x10, 0xFF, 0xCD, 0x00])) == [.media(16)])
    }

    @Test func whatOnlyTheBoardDoesIsIgnored() {
        var board = NetworkBoard(name: "Mac")
        #expect(board.receive(Data([0x0F, NetworkBoard.target] + [UInt8](repeating: 0, count: 9))) == [])
        #expect(board.receive(Data([0x0B, 0])) == [])
        #expect(board.receive(Data([0x0C])) == [])
    }

    @Test func reportsItselfAsTheBoardsTarget() {
        var board = NetworkBoard(name: "MacBook Pro de Ana Ñ")
        #expect(board.receive(Data([0x02, 0xFF])) == [.changed])
        #expect(board.status(typing: true) == Data([3, 0xFF, 0, 0xFF, 0x01, 0, 0, 0]))
        let record = board.targets
        #expect(record.count == 28 && record[0] == NetworkBoard.target && record[1] == 0b011)
        #expect(String(decoding: record[11...].prefix { $0 != 0 }, as: UTF8.self) == "MacBook Pro de An")
    }
}

/// Keys in memory, so tests never touch the Keychain.
private final class MemoryKeys: LinkKeyStore {
    var saved: (key: SymmetricKey, phone: String)?
    func load() -> (key: SymmetricKey, phone: String)? { saved }
    func save(_ key: SymmetricKey, phone: String) { saved = (key, phone) }
    func clear() { saved = nil }
}

@MainActor
struct NetworkServerTests {
    private func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }

    private func server(_ keys: MemoryKeys) -> NetworkServer {
        NetworkServer(keys: keys, defaults: UserDefaults(suiteName: UUID().uuidString)!, name: "Mac de prueba", advertise: false)
    }

    private func endpoint(_ server: NetworkServer) -> NWEndpoint { .hostPort(host: "127.0.0.1", port: server.port!) }

    /// The iPhone's side of pairing: the link key, or nil when the Mac refused the code.
    private func pair(_ server: NetworkServer, code: String) async -> SymmetricKey? {
        let mine = Curve25519.KeyAgreement.PrivateKey()
        let channel = FrameChannel(NWConnection(to: endpoint(server), using: NetworkTrust.pairingParameters(code: code)))
        let key: SymmetricKey? = await withCheckedContinuation { cont in
            var done = false
            channel.onEvent = { event in
                guard !done else { return }
                switch event {
                case .ready: channel.send(NetworkFrame(kind: .pair, payload: NetworkTrust.pairPayload(mine.publicKey, name: "iPhone de Ana")))
                case .frame(let frame):
                    done = true
                    let (theirs, _) = NetworkTrust.parsePair(frame.payload)!
                    cont.resume(returning: try? NetworkTrust.linkKey(mine: mine, theirs: theirs, code: code,
                                                                     phone: mine.publicKey, mac: theirs))
                case .closed:
                    done = true
                    cont.resume(returning: nil)
                }
            }
            channel.start()
        }
        channel.onEvent = nil
        channel.close()
        return key
    }

    /// The iPhone's link: the frames the Mac sends, and whether TLS let it in.
    private final class Phone {
        let channel: FrameChannel
        var ready = false, rejected = false
        var frames: [NetworkFrame] = []

        init(_ endpoint: NWEndpoint, key: SymmetricKey) {
            channel = FrameChannel(NWConnection(to: endpoint, using: NetworkTrust.linkParameters(key: key)))
            channel.onEvent = { [unowned self] event in
                switch event {
                case .ready: ready = true
                case .frame(let frame): frames.append(frame)
                case .closed(let refused): rejected = refused
                }
            }
            channel.start()
        }
    }

    @Test func wrongCodesNeverPairAndEndThePairing() async throws {
        let keys = MemoryKeys()
        let server = server(keys)
        server.startPairing()
        try await eventually { server.port != nil }
        guard case .pairing(let code) = server.phase else { Issue.record("not pairing"); return }
        let wrong = code == "000000" ? "111111" : "000000"
        for _ in 0..<NetworkServer.maxWrongCodes {
            #expect(await pair(server, code: wrong) == nil)
            try await eventually { server.port != nil || server.phase == .unpaired }
        }
        #expect(keys.saved == nil)
        try await eventually { server.phase == .unpaired }
        #expect(server.lastError != nil)
    }

    @Test func thePairedIPhoneReachesCommandsAndNoOtherDoes() async throws {
        let keys = MemoryKeys()
        let server = server(keys)
        var commands: [Data] = []
        server.onCommand = { commands.append($0) }
        server.onConnected = { server.send(.status, Data([3, 0xFD, 0, 0xFF, 0, 0, 0, 0])) }
        server.startPairing()
        try await eventually { server.port != nil }
        guard case .pairing(let code) = server.phase else { Issue.record("not pairing"); return }

        let key = try #require(await pair(server, code: code))
        #expect(keys.saved?.key == key && keys.saved?.phone == "iPhone de Ana" && server.phone == "iPhone de Ana")
        try await eventually { server.phase == .waiting && server.port != nil }

        let stranger = Phone(endpoint(server), key: SymmetricKey(size: .bits256))
        try await eventually { stranger.rejected }
        stranger.channel.send(NetworkFrame(kind: .command, payload: Data([0x01, 0x80]) + Data("rm -rf".utf8)))
        #expect(!stranger.ready && server.phase == .waiting)

        let phone = Phone(endpoint(server), key: key)
        try await eventually { phone.frames.first?.kind == .status }
        #expect(server.phase == .connected)
        phone.channel.send(NetworkFrame(kind: .command, payload: Data([0x01, 0x80]) + Data("hola".utf8)))
        try await eventually { !commands.isEmpty }
        #expect(commands == [Data([0x01, 0x80]) + Data("hola".utf8)])

        server.forget()
        #expect(keys.saved == nil && server.phase == .unpaired && server.port == nil)
    }
}
