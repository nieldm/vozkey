import Foundation
import SwiftUI
import Testing
@testable import VozKey

struct DirectedMessageTests {
    typealias P = VozKeyProtocol
    let board = FakeBoard()
    let cmdQ = KeyCombo(modifiers: KeyCombo.gui, key: 0x14)

    var targets: [P.Target] {
        [try! CommandRunnerTests.target(0, name: "Mac"),
         try! CommandRunnerTests.target(1, name: "PC Juegos"),
         try! CommandRunnerTests.target(P.usbTarget)]
    }

    func runner(active: UInt8 = 0, answer: String? = nil) -> CommandRunner {
        CommandRunner(link: board, board: { [targets] in (active, targets) }, stopDictation: { "" },
                      history: HistoryStore(file: .temporaryDirectory.appending(path: "DirectedMessageTests-\(UUID()).jsonl")),
                      polish: { $0 }, answer: { _ in answer })
    }

    // MARK: Parsing

    @Test func parsesNameSlotNumberAndUSB() {
        let mac = VoiceCommand.directed("Dile a Mac, hola, podemos continuar", targets: targets)
        #expect(mac?.target == 0)
        #expect(mac?.spoken == "Mac")
        #expect(mac?.message == "hola, podemos continuar")
        #expect(VoiceCommand.directed("dile al hueco dos que ya voy", targets: targets)?.target == 1)
        #expect(VoiceCommand.directed("dile al hueco dos que ya voy", targets: targets)?.message == "que ya voy")
        #expect(VoiceCommand.directed("Díle a USB: listo", targets: targets)?.target == P.usbTarget)
        #expect(VoiceCommand.directed("dile a pc juegos ¿vienes?", targets: targets)?.message == "¿vienes?")
    }

    @Test func recognizerJoinsDileAIntoDilia() {
        let d = VoiceCommand.directed("Dilia PC Juegos Hola", targets: targets)
        #expect(d?.target == 1)
        #expect(d?.message == "Hola")
        #expect(VoiceCommand.directed("dilial usb listo", targets: targets)?.target == P.usbTarget)
        #expect(VoiceCommand.directed("Dalia vino", targets: targets) == nil)
    }

    @Test func onlyAtTheStart() {
        #expect(VoiceCommand.directed("hola, dile a Mac que sí", targets: targets) == nil)
        #expect(VoiceCommand.directed("dile", targets: targets) == nil)
    }

    @Test func unknownTargetOrBroadcastResolvesToNothing() {
        let tele = VoiceCommand.directed("dile a tele, hola", targets: targets)
        #expect(tele?.target == nil)
        #expect(tele?.spoken == "tele")
        #expect(VoiceCommand.directed("dile a todos hola", targets: targets)?.target == nil)
    }

    @Test func emptyMessage() {
        #expect(VoiceCommand.directed("Dile a Mac.", targets: targets)?.message == "")
    }

    @Test func spanCoversPrefixAndTarget() throws {
        let text = "Dile a Mac, hola"
        let d = try #require(VoiceCommand.directed(text, targets: targets))
        #expect(d.span == 0..<10)
        #expect(String(text.dropFirst(d.messageStart)) == "hola")
    }

    @Test func highlightsPrefixAndTrailingCommand() {
        let out = VoiceCommand.highlighted("Dile a Mac, hola publicar", abbreviations: [], targets: targets)
        let accented = out.runs.filter { $0.foregroundColor == .accentColor }
            .map { String(out[$0.range].characters) }
        #expect(accented == ["Dile a Mac", "publicar"])
    }

    // MARK: Routing

    @Test func sendsToTheTargetAndPutsTheActiveOneBack() async throws {
        try await runner().perform([], text: "hola", to: 1)
        #expect(board.sent == [.command(P.setTarget(1)), .text("hola"), .command(P.setTarget(0))])
    }

    @Test func noSwitchWhenTheTargetIsAlreadyActive() async throws {
        try await runner().perform([], text: "hola", to: 0)
        #expect(board.sent == [.text("hola")])
    }

    @Test func procesaSendsTheAnswerThere() async throws {
        try await runner(answer: "4").perform([.send], text: "procesa 2+2", to: P.usbTarget)
        #expect(board.sent == [.command(P.setTarget(P.usbTarget)), .text("4"), .command(P.setTarget(0))])
    }

    @Test func trailingKeysAndShortcutsGoToTheTarget() async throws {
        let quit = Shortcut(phrase: "cerrar app", steps: [.keys([cmdQ])])
        try await runner().perform([.key(.enter), .shortcut(quit)], text: "hola", to: 1)
        #expect(board.sent == [.command(P.setTarget(1)), .text("hola"), .key(.enter),
                               .command(P.keyCombo(target: P.broadcastTarget, [cmdQ])), .command(P.setTarget(0))])
    }

    @Test func finalSwitchRunsAfterTheActiveOneIsBack() async throws {
        var reported: [VoiceCommand] = []
        try await runner().perform([.switchTo("usb")], text: "hola", to: 1) { command, _ in reported.append(command) }
        #expect(board.sent == [.command(P.setTarget(1)), .text("hola"), .command(P.setTarget(0)),
                               .command(P.setTarget(P.usbTarget))])
        #expect(reported == [.switchTo("usb")])
    }
}
