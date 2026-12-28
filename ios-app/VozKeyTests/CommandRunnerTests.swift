import Foundation
import Testing
@testable import VozKey

/// Records what a runner sends, in order.
final class FakeBoard: BoardSender {
    enum Sent: Equatable {
        case text(String), key(VozKeyProtocol.SpecialKey), command(Data)
    }

    var sent: [Sent] = []
    /// False: no board, as when it is off or out of range.
    var hasBoard = true

    func send(text: String) async throws { sent.append(.text(text)) }
    func send(key: VozKeyProtocol.SpecialKey) async throws { sent.append(.key(key)) }
    func send(command data: Data) async throws { sent.append(.command(data)) }
    func sendLatest(command data: Data) { sent.append(.command(data)) }
}

struct CommandRunnerTests {
    let board = FakeBoard()
    let enter = KeyCombo(modifiers: 0, key: 0x28)
    let cmdQ = KeyCombo(modifiers: KeyCombo.gui, key: 0x14)
    let altF4 = KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)

    static func target(_ id: UInt8, connected: Bool = true, chat: Bool = false, name: String = "") throws -> VozKeyProtocol.Target {
        var b = [UInt8](repeating: 0, count: 28)
        b[0] = id
        b[1] = 0x01 | (connected ? 0x02 : 0) | (chat ? 0x04 : 0)
        b.replaceSubrange(11..<(11 + name.utf8.count), with: Array(name.utf8))
        return try VozKeyProtocol.Target(Data(b))
    }

    func runner(active: UInt8?, _ targets: [VozKeyProtocol.Target]) -> CommandRunner {
        CommandRunner(link: board, board: { (active, targets) }, stopDictation: { "" },
                      history: HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl")),
                      polish: { $0 })
    }

    @Test func queuedTextsArriveInTheOrderSaidEvenWhenTheFirstPolishesSlower() async throws {
        let r = CommandRunner(link: board, board: { (0, [try! Self.target(0)]) }, stopDictation: { "" },
                              history: HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl")),
                              polish: { text in
                                  if text == "lento" { try? await Task.sleep(for: .milliseconds(200)) }
                                  return text
                              })
        async let first: Void = r.inOrder { try await r.sendDictated("lento") }
        try await Task.sleep(for: .milliseconds(20))
        async let second: Void = r.inOrder { try await r.sendDictated("rápido") }
        _ = try await (first, second)
        #expect(board.sent == [.text("lento"), .text(" rápido")])
    }

    @Test func procesaSendsTheAnswerOrTheBareQuestion() async throws {
        func runner(_ reply: String?) -> CommandRunner {
            CommandRunner(link: board, board: { (0, []) }, stopDictation: { "" },
                          history: HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl")),
                          polish: { $0 }, answer: { _ in reply })
        }
        try await runner("4").sendDictated("procesa suma dos más dos")
        try await runner(nil).sendDictated("procesa suma dos más dos")
        try await runner("4").sendDictated("procesa")
        #expect(board.sent == [.text("4"), .text("suma dos más dos")])
    }

    @Test func pararSendsNothingHeardAfterIt() async throws {
        let r = CommandRunner(link: board, board: { (0, []) }, stopDictation: { "Uh" },
                              history: HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl")),
                              polish: { $0 })
        _ = try await r.run(.stop)
        #expect(board.sent.isEmpty)
    }

    @Test func dictatedTextGetsASpaceUntilACommandBreaksTheRun() async throws {
        let r = runner(active: 0, [try Self.target(0)])
        try await r.sendDictated("hola")
        try await r.sendDictated("qué tal")
        #expect(try await r.run(.key(.enter)) == nil)
        try await r.sendDictated("adiós")
        #expect(board.sent == [.text("hola"), .text(" qué tal"), .key(.enter), .text("adiós")])
        #expect(r.lastSent == "adiós")
    }

    @Test func chatModeTargetGetsNoSpace() async throws {
        let r = runner(active: 0, [try Self.target(0, chat: true)])
        try await r.sendDictated("hola")
        try await r.sendDictated("otra")
        #expect(board.sent == [.text("hola"), .text("otra")])
    }

    @Test func shortcutTypesTheTextAtItsDictatedStep() async throws {
        let r = runner(active: 0, [try Self.target(0)])
        try await r.press(Shortcut(phrase: "decir", steps: [.keys([enter]), .dictated, .keys([enter])]), text: "hola")
        let key = VozKeyProtocol.keyCombo(target: VozKeyProtocol.broadcastTarget, [enter])
        #expect(board.sent == [.command(key), .text("hola"), .command(key)])
    }

    @Test func broadcastSendsEachConnectedSlotItsOwnVariant() async throws {
        let targets = [try Self.target(0), try Self.target(1), try Self.target(2, connected: false)]
        let r = runner(active: VozKeyProtocol.broadcastTarget, targets)
        try await r.press(Shortcut(phrase: "cerrar app", steps: [.keys([cmdQ])], variants: [1: [.keys([altF4])]]), text: "")
        #expect(board.sent == [.command(VozKeyProtocol.keyCombo(target: 0, [cmdQ])),
                               .command(VozKeyProtocol.keyCombo(target: 1, [altF4]))])
    }

    @Test func switchToUnknownTargetSendsNothing() async throws {
        let r = runner(active: 0, [try Self.target(0, name: "Mac")])
        #expect(try await r.run(.switchTo("tele")) == "Sin destino")
        #expect(board.sent.isEmpty)
        #expect(try await r.run(.switchTo("mac")) == nil)
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(0))])
    }

    @Test func broadcastGivesUSBItsOwnVariant() async throws {
        let usb = try Self.target(VozKeyProtocol.usbTarget)
        let r = runner(active: VozKeyProtocol.broadcastTarget, [try Self.target(0), usb])
        let quit = Shortcut(phrase: "cerrar app", steps: [.keys([cmdQ])], variants: [VozKeyProtocol.usbTarget: [.keys([altF4])]])
        try await r.press(quit, text: "")
        #expect(board.sent == [.command(VozKeyProtocol.keyCombo(target: 0, [cmdQ])),
                               .command(VozKeyProtocol.keyCombo(target: VozKeyProtocol.usbTarget, [altF4]))])
    }

    @Test func historyListsCommandsAfterTheTextTheyFollowedNewestFirst() async throws {
        let history = HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl"))
        let r = CommandRunner(link: board, board: { (0, [try! Self.target(0)]) }, stopDictation: { "" },
                              history: history, polish: { $0 })
        let close = Shortcut(phrase: "cerrar app", steps: [.keys([cmdQ])])
        try await r.perform([.key(.enter)], text: "hola")
        try await r.perform([.shortcut(close)], text: "adiós")
        #expect(history.items.map(\.text) == ["cerrar app", "adiós", "intro", "hola"])
        #expect(history.items.map { $0.command } == [.shortcut(close), nil, .key(.enter), nil])
        #expect(history.items.allSatisfy { $0.state == .sent })
    }

    @Test func aSwitchToNoTargetIsAFailedCommandInTheHistory() async throws {
        let history = HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl"))
        let r = CommandRunner(link: board, board: { (0, [try! Self.target(0, name: "mac")]) }, stopDictation: { "" },
                              history: history, polish: { $0 })
        try await r.perform([.switchTo("nadie")], text: "")
        #expect(history.items.first?.text == "cambiar a nadie")
        #expect(history.items.first?.state == .failed)
        #expect(history.items.first?.error == "Sin destino")
    }

    // MARK: Without a board

    /// What the clipboard got, so the tests never touch the real one.
    final class Clipboard { var texts: [String] = [] }

    func boardless(_ history: HistoryStore, _ clipboard: Clipboard) throws -> CommandRunner {
        board.hasBoard = false
        return CommandRunner(link: board, board: { (0, [try! Self.target(0, connected: false, name: "mac")]) }, stopDictation: { "" },
                             history: history, polish: { $0.capitalized }, copy: { clipboard.texts.append($0) })
    }

    func freshHistory() -> HistoryStore {
        HistoryStore(file: .temporaryDirectory.appending(path: "CommandRunnerTests-\(UUID()).jsonl"))
    }

    @Test func withoutABoardTheDictationIsCopiedPolishedAndMarkedCopied() async throws {
        let history = freshHistory()
        let clipboard = Clipboard()
        let r = try boardless(history, clipboard)
        try await r.perform([], text: "hola")
        try await r.perform([.send], text: "qué tal")
        #expect(clipboard.texts == ["Hola", "Qué Tal"])
        #expect(board.sent.isEmpty)
        #expect(r.lastSent == "Qué Tal")
        #expect(r.copies == 2)
        #expect(history.items.filter { $0.command == nil }.map(\.state) == [.copied, .copied])
    }

    @Test func withABoardNothingIsCopied() async throws {
        let clipboard = Clipboard()
        let r = CommandRunner(link: board, board: { (0, [try! Self.target(0)]) }, stopDictation: { "" },
                              history: freshHistory(), polish: { $0 }, copy: { clipboard.texts.append($0) })
        try await r.perform([], text: "hola")
        #expect(board.sent == [.text("hola")])
        #expect(clipboard.texts.isEmpty)
    }

    @Test func withoutABoardCommandsOnTheOrdenadorDoNotRunAndSayWhy() async throws {
        let history = freshHistory()
        let clipboard = Clipboard()
        let r = try boardless(history, clipboard)
        let close = Shortcut(phrase: "cerrar app", steps: [.keys([cmdQ])])
        var reported: [Bool] = []
        try await r.perform([.key(.enter), .switchTo("mac"), .shortcut(close)], text: "hola") { reported.append($1) }
        #expect(board.sent.isEmpty)
        #expect(clipboard.texts == ["Hola"])
        #expect(reported == [false, false, false])
        let commands = history.items.filter { $0.command != nil }
        #expect(commands.map(\.state) == [.failed, .failed, .failed])
        #expect(commands.last?.error == CommandRunner.boardMissing(.key(.enter)))
        #expect(CommandRunner.boardMissing(.key(.enter)).contains("intro"))
    }

    @Test func withoutABoardTheTextBeforeAShortcutIsStillCopied() async throws {
        let clipboard = Clipboard()
        let r = try boardless(freshHistory(), clipboard)
        let say = Shortcut(phrase: "decir", steps: [.dictated, .keys([enter])])
        try await r.perform([.shortcut(say)], text: "hola")
        #expect(clipboard.texts == ["Hola"])
        #expect(board.sent.isEmpty)
    }

    @Test func withoutABoardADileAIsCopiedWithoutChoosingATarget() async throws {
        let clipboard = Clipboard()
        let r = try boardless(freshHistory(), clipboard)
        try await r.perform([], text: "hola", to: 0)
        #expect(clipboard.texts == ["Hola"])
        #expect(board.sent.isEmpty)
    }
}
