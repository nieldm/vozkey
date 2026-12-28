import Foundation
import Testing
@testable import VozKey

struct CredentialsTests {
    final class FakeAuthenticator: Authenticator {
        var allow: Bool
        var reasons: [String] = []
        /// Runs while Face ID is on screen: the person may switch Ordenador meanwhile.
        var during: () -> Void = {}
        init(allow: Bool = true) { self.allow = allow }
        func authenticate(reason: String) async -> Bool {
            reasons.append(reason)
            during()
            return allow
        }
    }

    /// A board whose text write fails, after recording the attempt.
    final class FailingTextBoard: BoardSender {
        var sent: [FakeBoard.Sent] = []
        func send(text: String) async throws {
            sent.append(.text(text))
            throw VozKeyLink.LinkError.typingTimeout
        }
        func send(key: VozKeyProtocol.SpecialKey) async throws { sent.append(.key(key)) }
        func send(command data: Data) async throws { sent.append(.command(data)) }
        func sendLatest(command data: Data) { sent.append(.command(data)) }
    }

    let netflix = Credential(name: "Netflix", username: "ana@mail.com", pressEnter: true)
    let history = HistoryStore(file: .temporaryDirectory.appending(path: "CredentialsTests-\(UUID()).jsonl"))

    func store() throws -> CredentialStore {
        let store = CredentialStore(secrets: InMemorySecretStore())
        try store.add(netflix, password: "s3cr3t")
        return store
    }

    func runner(_ board: any BoardSender, active: UInt8?, _ targets: [VozKeyProtocol.Target],
                store: CredentialStore, auth: FakeAuthenticator = FakeAuthenticator()) -> CredentialRunner {
        let commands = CommandRunner(link: board, board: { (active, targets) }, stopDictation: { "" }, history: history, polish: { $0 })
        return CredentialRunner(runner: commands, store: store, authenticator: auth)
    }

    @Test func theStoreKeepsCredencialesAcrossLaunchesAndDeleteForgetsThePassword() throws {
        let secrets = InMemorySecretStore()
        let first = CredentialStore(secrets: secrets)
        try first.add(netflix, password: "s3cr3t")
        var renamed = netflix
        renamed.name = "Netflix casa"
        try first.update(renamed, password: nil)

        let again = CredentialStore(secrets: secrets)
        #expect(again.items == [renamed])
        #expect(try again.password(of: netflix.id) == "s3cr3t")

        try again.update(renamed, password: "nueva")
        #expect(try CredentialStore(secrets: secrets).password(of: netflix.id) == "nueva")

        try again.delete(netflix.id)
        #expect(CredentialStore(secrets: secrets).items.isEmpty)
        #expect(try secrets.read(netflix.id.uuidString) == nil)
    }

    @Test(arguments: [
        (CredentialPart.login, true, "ana@mail.com\ts3cr3t\n"),
        (.login, false, "ana@mail.com\ts3cr3t"),
        (.username, true, "ana@mail.com"),
        (.password, true, "s3cr3t"),
    ])
    func eachPartTypesItsText(_ part: CredentialPart, _ enter: Bool, _ expected: String) async throws {
        let board = FakeBoard()
        let store = try store()
        var credential = netflix
        credential.pressEnter = enter
        try store.update(credential, password: nil)
        let auth = FakeAuthenticator()
        try await runner(board, active: 0, [try CommandRunnerTests.target(0, name: "Mac")], store: store, auth: auth)
            .send(credential, part)
        #expect(board.sent == [.text(expected)])
        #expect(auth.reasons == ["Mandar a Mac"])
    }

    @Test func chatModeIsOffWhileItTypesAndBackOnAfter() async throws {
        let board = FakeBoard()
        try await runner(board, active: 2, [try CommandRunnerTests.target(2, chat: true)], store: try store())
            .send(netflix, .password)
        #expect(board.sent == [.command(VozKeyProtocol.setChatMode(slot: 2, false)), .text("s3cr3t"),
                               .command(VozKeyProtocol.setChatMode(slot: 2, true))])
    }

    @Test func chatModeComesBackOnEvenWhenTheSendFails() async throws {
        let board = FailingTextBoard()
        await #expect(throws: VozKeyLink.LinkError.typingTimeout) {
            try await runner(board, active: 2, [try CommandRunnerTests.target(2, chat: true)], store: try store())
                .send(netflix, .username)
        }
        #expect(board.sent == [.command(VozKeyProtocol.setChatMode(slot: 2, false)), .text("ana@mail.com"),
                               .command(VozKeyProtocol.setChatMode(slot: 2, true))])
    }

    @Test func switchingOrdenadorDuringFaceIDSendsNothing() async throws {
        let board = FakeBoard()
        var active: UInt8? = 2
        let auth = FakeAuthenticator()
        auth.during = { active = 3 }
        let targets = [try CommandRunnerTests.target(2), try CommandRunnerTests.target(3)]
        let commands = CommandRunner(link: board, board: { (active, targets) }, stopDictation: { "" }, history: history, polish: { $0 })
        await #expect(throws: CredentialRunner.Failure.moved) {
            try await CredentialRunner(runner: commands, store: try store(), authenticator: auth).send(netflix, .login)
        }
        #expect(board.sent.isEmpty)
    }

    @Test func allOrdenadoresAtOnceIsRefusedBeforeFaceID() async throws {
        let board = FakeBoard()
        let auth = FakeAuthenticator()
        await #expect(throws: CredentialRunner.Failure.broadcast) {
            try await runner(board, active: VozKeyProtocol.broadcastTarget, [], store: try store(), auth: auth)
                .send(netflix, .login)
        }
        #expect(board.sent.isEmpty)
        #expect(auth.reasons.isEmpty)
    }

    @Test func withNoActiveOrdenadorNothingIsSent() async throws {
        let board = FakeBoard()
        await #expect(throws: CredentialRunner.Failure.notConnected) {
            try await runner(board, active: nil, [], store: try store()).send(netflix, .login)
        }
        #expect(board.sent.isEmpty)
    }

    @Test func deniedFaceIDSendsAndRevealsNothing() async throws {
        let board = FakeBoard()
        let r = runner(board, active: 0, [try CommandRunnerTests.target(0)], store: try store(), auth: FakeAuthenticator(allow: false))
        await #expect(throws: CredentialRunner.Failure.denied) { try await r.send(netflix, .login) }
        await #expect(throws: CredentialRunner.Failure.denied) { try await r.reveal(netflix) }
        #expect(board.sent.isEmpty)
    }

    @Test func revealGivesThePasswordAfterFaceID() async throws {
        let auth = FakeAuthenticator()
        let password = try await runner(FakeBoard(), active: nil, [], store: try store(), auth: auth).reveal(netflix)
        #expect(password == "s3cr3t")
        #expect(auth.reasons.count == 1)
    }

    @Test func sendingLeavesNothingInTheHistorial() async throws {
        let board = FakeBoard()
        try await runner(board, active: 0, [try CommandRunnerTests.target(0)], store: try store()).send(netflix, .login)
        #expect(board.sent.count == 1)
        #expect(history.items.isEmpty)
    }
}
