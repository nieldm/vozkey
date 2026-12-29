import CryptoKit
import Foundation
import Network
import Observation
import Testing
@testable import VozKey

struct NetworkFrameTests {
    @Test func frameRoundTripsAcrossAnySplit() throws {
        let frames = [NetworkFrame(kind: .command, payload: Data([0x01, 0x80]) + Data("hola".utf8)),
                      NetworkFrame(kind: .status, payload: Data(repeating: 7, count: 8)),
                      NetworkFrame(kind: .data, payload: Data())]
        let bytes = frames.map(\.encoded).reduce(Data(), +)
        #expect(bytes.prefix(5) == Data([0x01, 6, 0, 0, 0]))
        for split in 1..<bytes.count {
            var reader = FrameReader()
            let got = try reader.feed(bytes.prefix(split)) + reader.feed(bytes.dropFirst(split))
            #expect(got == frames)
        }
    }

    @Test func readerSkipsUnknownKindsAndRefusesHugeFrames() throws {
        var reader = FrameReader()
        let unknown = Data([0x7F, 1, 0, 0, 0, 9])
        let known = NetworkFrame(kind: .focus, payload: Data([0xFD]) + Data("Safari".utf8))
        #expect(try reader.feed(unknown + known.encoded) == [known])
        var hostile = FrameReader()
        #expect(throws: FrameReader.Failure.tooLong(0x0100_0000)) { try hostile.feed(Data([0x01, 0, 0, 0, 1])) }
    }

    @Test func bothSidesOfAPairingDeriveTheSameKey() throws {
        let phone = Curve25519.KeyAgreement.PrivateKey(), mac = Curve25519.KeyAgreement.PrivateKey()
        let payload = NetworkTrust.pairPayload(mac.publicKey, name: "MacBook de Ana")
        let parsed = try #require(NetworkTrust.parsePair(payload))
        #expect(parsed.name == "MacBook de Ana")
        let onPhone = try NetworkTrust.linkKey(mine: phone, theirs: parsed.key, code: "123456",
                                               phone: phone.publicKey, mac: parsed.key)
        let onMac = try NetworkTrust.linkKey(mine: mac, theirs: phone.publicKey, code: "123456",
                                             phone: phone.publicKey, mac: mac.publicKey)
        let otherCode = try NetworkTrust.linkKey(mine: mac, theirs: phone.publicKey, code: "654321",
                                                 phone: phone.publicKey, mac: mac.publicKey)
        #expect(onPhone == onMac)
        #expect(onPhone != otherCode)
        #expect(NetworkTrust.parsePair(Data(repeating: 1, count: 31)) == nil)
    }
}

/// The Mac app's side of the link, as far as the iPhone sees it: a TLS listener with the link key
/// that sends the Mac's status and target on connection and keeps every frame it receives.
@Observable
private final class FakeMac {
    private(set) var port: NWEndpoint.Port?
    private(set) var received: [NetworkFrame] = []
    @ObservationIgnored private let listener: NWListener
    @ObservationIgnored private var channels: [FrameChannel] = []

    static let status = Data([3, 0xFD, 0, 0xFF, 0, 0, 0, 0])
    static let target = Data([0xFD, 0b011, 0xFF]) + Data("💻".utf8) + Data(repeating: 0, count: 4)
        + Data("MacBook".utf8) + Data(repeating: 0, count: 10)

    init(key: SymmetricKey) throws {
        listener = try NWListener(using: NetworkTrust.linkParameters(key: key), on: .any)
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { if case .ready = state { self?.port = self?.listener.port } }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
    }

    deinit { listener.cancel() }

    var endpoint: NWEndpoint { .hostPort(host: "127.0.0.1", port: port!) }

    private func accept(_ connection: NWConnection) {
        let channel = FrameChannel(connection)
        channels.append(channel)
        channel.onEvent = { [weak self, weak channel] event in
            switch event {
            case .ready:
                channel?.send(NetworkFrame(kind: .status, payload: Self.status))
                channel?.send(NetworkFrame(kind: .targets, payload: Self.target))
            case .frame(let frame): self?.received.append(frame)
            case .closed: break
            }
        }
        channel.start()
    }
}

@MainActor
struct NetworkMacLinkTests {
    private func wait(_ condition: () -> Bool) async throws {
        #expect(try await waitUntil(deadline: .now + .seconds(5), condition))
    }

    private func mac(key: SymmetricKey) throws -> NetworkMac {
        let secrets = InMemorySecretStore()
        try secrets.write(key.withUnsafeBytes { Data($0) }, for: "linkKey")
        return NetworkMac(storage: InMemoryStorage(), secrets: secrets)
    }

    @Test func linkPublishesTheMacAndSendsItCommands() async throws {
        let key = SymmetricKey(size: .bits256)
        let fake = try FakeMac(key: key)
        try await wait { fake.port != nil }
        let network = try mac(key: key)
        let link = VozKeyLink(storage: InMemoryStorage(), networkMac: network)
        #expect(!link.hasBoard)

        network.connect(to: fake.endpoint)
        try await wait { link.targets.count == 1 }
        #expect(link.state == .ready && link.hasBoard && link.onNetworkMac)
        #expect(link.status?.activeTarget == VozKeyProtocol.networkMacTarget)
        #expect(link.targets.first?.label == "💻 MacBook")

        try await link.send(command: VozKeyProtocol.setChatMode(slot: VozKeyProtocol.networkMacTarget, true))
        try await link.send(text: "hola")
        try await wait { fake.received.count == 2 }
        #expect(fake.received.map(\.kind) == [.command, .command])
        #expect(fake.received[0].payload == Data([0x04, 0xFD, 1]))
        #expect(fake.received[1].payload == Data([0x01, 0x80]) + Data("hola".utf8))
    }

    @Test func aMacWithAnotherKeyRejectsTheIPhone() async throws {
        let fake = try FakeMac(key: SymmetricKey(size: .bits256))
        try await wait { fake.port != nil }
        let network = try mac(key: SymmetricKey(size: .bits256))
        let link = VozKeyLink(storage: InMemoryStorage(), networkMac: network)

        network.connect(to: fake.endpoint)
        try await wait { network.rejected }
        #expect(!network.connected && !link.hasBoard && link.targets.isEmpty)
        #expect(fake.received.isEmpty)
    }
}
