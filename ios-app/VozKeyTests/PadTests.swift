import Foundation
import GameController
import Testing
@testable import VozKey

struct PadTests {
    @Test func appButtonShowsFirstInItsAppAndStaysElsewhere() {
        let global = PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: 0x28)]))
        var wow = PadButton(title: "Montura", symbol: "star", action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("1"))]))
        wow.app = "World of Warcraft"
        #expect(PadStore.visible([global, wow], focus: "World of Warcraft: Forever").map(\.title) == ["Montura", "Enter"])
        #expect(PadStore.visible([global, wow], focus: "Ghostty").map(\.title) == ["Enter", "Montura"])
    }

    @Test func appButtonSwitchesOnlyWhenAnotherAppIsInFront() {
        var herdr = PadButton(title: "Siguiente", symbol: "star", action: .keys([KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("]"))]))
        herdr.app = "Herdr"
        #expect(PadRunner.appToSwitch(herdr, focus: "Herdr") == nil)
        #expect(PadRunner.appToSwitch(herdr, focus: "Google Chrome") == "Herdr")
        herdr.app = nil
        #expect(PadRunner.appToSwitch(herdr, focus: "Google Chrome") == nil)
    }

    @Test func bringForwardWaitsForTheFocus() async throws {
        let board = FakeBoard()
        let focus = Box("Google Chrome"), checks = Checks()
        let came = Task {
            try await PadRunner.bringForward("Herdr", target: 1, link: board, focus: { checks.count += 1; return focus.value },
                                             timeout: .seconds(30))
        }
        await checks.started()
        focus.value = "Herdr"
        #expect(try await came.value)
        #expect(board.sent == [.command(VozKeyProtocol.hostAction(target: 1, HostAction(kind: .activateApp, argument: "Herdr")))])
        let never = try await PadRunner.bringForward("Herdr", target: 1, link: FakeBoard(), focus: { "Safari" },
                                                     timeout: .milliseconds(100))
        #expect(!never)
    }

    @Test func hostActionWireFormat() {
        let data = VozKeyProtocol.hostAction(target: 0xFF, HostAction(kind: .openApp, argument: "Safari"))
        #expect([UInt8](data) == [0x0E, 0xFF, 0x01] + Array("Safari".utf8))
        let long = VozKeyProtocol.hostAction(target: 1, HostAction(kind: .runShortcut, argument: String(repeating: "á", count: 50)))
        #expect(long.count == 3 + 64)
    }

    @Test func pagesSurviveSaveAndLoad() {
        let storage = InMemoryStorage()
        let store = PadStore(storage: storage)
        store.pages.append(PadPage(name: "Juegos", buttons: [PadButton(title: "Salida", symbol: "headphones",
                                                                     action: .host(HostAction(kind: .audioOutput, argument: "AirPods")))]))
        #expect(PadStore(storage: storage).pages == store.pages)
    }

    @Test func editLandsOnItsButtonAfterTheListChanges() {
        let store = PadStore(storage: InMemoryStorage())
        let page = store.pages[0].id
        let edited = store.pages[0].buttons[1]
        store.pages[0].buttons.remove(at: 0)
        var changed = edited
        changed.symbol = "star"
        store.set(changed, page: page, id: edited.id)
        #expect(store.button(page: page, id: edited.id)?.symbol == "star")
        #expect(store.pages[0].buttons.filter { $0.symbol == "star" }.count == 1)
        store.set(nil, page: page, id: edited.id)
        #expect(store.button(page: page, id: edited.id) == nil)
    }

    @Test func oneListBecomesTheFirstPage() throws {
        let defaults = UserDefaults(suiteName: "PadTestsLegacy-\(UUID())")!
        let old = [PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: 0x28)]))]
        defaults.set(try JSONEncoder().encode(old), forKey: "VozKeyPad.v1")
        let store = PadStore(storage: UserDefaultsStorage(defaults))
        #expect(store.pages.count == 1)
        #expect(store.pages[0].buttons == old)
    }

    @Test func savedAppSwitchesToIt() {
        let b = PadStore.appButton(ClientState.App(id: "com.mitchellh.ghostty", name: "Ghostty", active: true, windows: []))
        #expect(b.title == "Ghostty")
        #expect(b.action == .host(HostAction(kind: .activateApp, argument: "com.mitchellh.ghostty")))
    }

    @Test func savedWindowSwitchesToItByTitle() {
        let app = ClientState.App(id: "com.apple.ScreenSharing", name: "Compartir pantalla", active: false,
                                  windows: ["Todas las conexiones", "SC-HPV4FFPWNJ (Locked)"])
        let b = PadStore.windowButton(app, title: "SC-HPV4FFPWNJ (Locked)")
        #expect(b.title == "SC-HPV4FFPWNJ (Locked)")
        guard case .host(let action) = b.action else { Issue.record("not a host action"); return }
        #expect(action.kind == .focusWindow)
        // The client reads "id \t index \t title"; -1 matches no index, so only the title counts.
        let parts = action.argument.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        #expect(parts == ["com.apple.ScreenSharing", "-1", "SC-HPV4FFPWNJ (Locked)"])
    }

    @Test func untitledWindowIsNamedAfterItsApp() {
        let app = ClientState.App(id: "com.apple.finder", name: "Finder", active: true, windows: [""])
        #expect(PadStore.windowButton(app, title: "").title == "Finder")
    }
}

struct DataAssemblerTests {
    @Test func joinsChunksPerSlot() {
        var a = DataAssembler()
        #expect(a.feed(Data([1, 0x00]) + Data("{\"ap".utf8)) == nil)
        #expect(a.feed(Data([0, 0x80]) + Data("x".utf8))! == (0, Data("x".utf8)))
        let done = a.feed(Data([1, 0x81]) + Data("ps\":[]}".utf8))
        #expect(done?.slot == 1)
        #expect(try! JSONDecoder().decode(ClientState.self, from: done!.message) == ClientState(apps: []))
    }

    @Test func gapDropsTheMessage() {
        var a = DataAssembler()
        _ = a.feed(Data([0, 0x00, 1]))
        #expect(a.feed(Data([0, 0x82, 3])) == nil)
        #expect(a.feed(Data([0, 0x81, 2])) == nil)
    }
}

struct QuickControlsTests {
    @Test func defaultsAreArrowsEnterAndEsc() {
        let q = QuickControls(storage: InMemoryStorage())
        #expect(q.button(.a, pages: []).action == .keys([KeyCombo(modifiers: 0, key: 0x28)]))
        #expect(q.button(.b, pages: []).action == .keys([KeyCombo(modifiers: 0, key: 0x29)]))
        #expect(q.button(.up, pages: []).action == .keys([KeyCombo(modifiers: 0, key: 0x52)]))
    }

    @Test func assignedButtonPersistsAndResets() {
        let storage = InMemoryStorage()
        let mute = PadButton(title: "Silenciar", symbol: "speaker.slash", action: .host(HostAction(kind: .mute)))
        QuickControls(storage: storage).assign(mute, to: .b)
        let reloaded = QuickControls(storage: storage)
        #expect(reloaded.button(.b, pages: []) == mute)
        reloaded.assign(nil, to: .b)
        #expect(reloaded.isDefault(.b))
    }

    private static let mute = PadButton(title: "Silenciar", symbol: "speaker.slash", action: .host(HostAction(kind: .mute)))

    @Test func oneSetOfAssignmentsBecomesTheMainLayout() throws {
        let defaults = UserDefaults(suiteName: "QuickLegacy-\(UUID())")!
        defaults.set(try JSONEncoder().encode([QuickSlot.b: Self.mute]), forKey: "VozKeyQuick.v1")
        let q = QuickControls(storage: UserDefaultsStorage(defaults))
        #expect(q.layouts.map(\.name) == ["Principal"])
        #expect(q.button(.b, pages: []) == Self.mute)
    }

    @Test func eachLayoutKeepsItsOwnAssignments() {
        let q = QuickControls(storage: InMemoryStorage())
        let main = q.active.id
        q.assign(Self.mute, to: .b)
        q.add(name: "Juegos")
        #expect(q.active.name == "Juegos")
        #expect(q.isDefault(.b))
        q.select(main)
        #expect(q.button(.b, pages: []) == Self.mute)
        q.cycle()
        #expect(q.active.name == "Juegos")
        q.cycle()
        #expect(q.active.id == main)
    }

    @Test func lastLayoutCannotBeDeleted() {
        let q = QuickControls(storage: InMemoryStorage())
        q.delete(q.active.id)
        #expect(q.layouts.count == 1)
        q.duplicateActive()
        q.delete(q.active.id)
        #expect(q.layouts.map(\.name) == ["Principal"])
    }

    @Test func aLayoutStartsWithTheCross() {
        let q = QuickControls(storage: InMemoryStorage())
        #expect(q.active.distribution == .cross)
        q.add(name: "Juegos")
        #expect(q.active.distribution == .cross)
    }

    @Test func aLayoutSavedBeforeDistributionsUsesTheCross() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Edición","assigned":[]}"#
        let layout = try JSONDecoder().decode(QuickLayout.self, from: Data(old.utf8))
        #expect(layout.name == "Edición" && layout.distribution == .cross)
    }

    @Test func changingTheDistributionKeepsTheAssignments() {
        let storage = InMemoryStorage()
        let q = QuickControls(storage: storage)
        q.assign(Self.mute, to: .a)
        q.setDistribution(.squares)
        let reloaded = QuickControls(storage: storage)
        #expect(reloaded.active.distribution == .squares)
        #expect(reloaded.button(.a, pages: []) == Self.mute)
        reloaded.duplicateActive()
        #expect(reloaded.active.distribution == .squares)
    }

    @Test func squaresShowTheCrossAndFourFaceButtons() {
        #expect(QuickDistribution.squares.left == [.up, .left, .right, .down])
        #expect(QuickDistribution.squares.right == [.a, .b, .c, .d])
        let q = QuickControls(storage: InMemoryStorage())
        #expect(q.button(.c, pages: []).action == .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Tab"))]))
        #expect(q.button(.d, pages: []).action == .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Space"))]))
    }

    @Test func anAssignedButtonFollowsItsEditsOnThePanel() {
        let q = QuickControls(storage: InMemoryStorage())
        var herdr = PadButton(title: "Herdr", symbol: "terminal", action: .host(HostAction(kind: .openApp)))
        q.assign(herdr, to: .c)
        herdr.symbol = "🦀"
        herdr.title = "Herdr.app"
        #expect(q.button(.c, pages: [PadPage(name: "Apps", buttons: [herdr])]) == herdr)
    }

    @Test func anAssignedButtonDeletedFromThePanelKeepsItsLastCopy() {
        let q = QuickControls(storage: InMemoryStorage())
        q.assign(Self.mute, to: .a)
        #expect(q.button(.a, pages: []) == Self.mute)
    }

    @Test func activeLayoutSurvivesReload() {
        let storage = InMemoryStorage()
        let q = QuickControls(storage: storage)
        q.add(name: "Edición")
        q.assign(Self.mute, to: .a)
        let reloaded = QuickControls(storage: storage)
        #expect(reloaded.active.name == "Edición")
        #expect(reloaded.button(.a, pages: []) == Self.mute)
        #expect(reloaded.layouts.count == 2)
    }
}

struct PadIconTests {
    @Test func aSymbolNameIsAnIcon() { #expect(PadIcon.Content("terminal") == .symbol("terminal")) }
    @Test func anythingElseIsText() {
        #expect(PadIcon.Content("🦀") == .text("🦀"))
        #expect(PadIcon.Content("Hd") == .text("Hd"))
    }
    @Test func blankIsNothing() { #expect(PadIcon.Content("  ") == .none) }
}

/// Expulsar when the dictation ends: only when the keyboard is hidden and the board is this iPhone's.
struct OnScreenKeyboardTests {
    private let usb = VozKeyProtocol.usbTarget
    private let eject = VozKeyProtocol.media(target: VozKeyProtocol.usbTarget, .eject)

    @Test func showsItOnceAndNeverHidesIt() async {
        let keyboard = OnScreenKeyboard(plugged: { true }, center: NotificationCenter())
        let board = FakeBoard()
        await keyboard.show(target: usb, link: board)
        await keyboard.show(target: usb, link: board)
        #expect(board.sent == [.command(eject)])
        keyboard.ejected(target: usb) // the user hid it
        await keyboard.show(target: usb, link: board)
        #expect(board.sent == [.command(eject), .command(eject)])
    }

    @Test func leavesAKeyboardTheUserShowed() async {
        let keyboard = OnScreenKeyboard(plugged: { true }, center: NotificationCenter())
        let board = FakeBoard()
        keyboard.ejected(target: usb)
        await keyboard.show(target: usb, link: board)
        #expect(board.sent.isEmpty)
    }

    @Test func otherComputersGetNothing() async {
        let board = FakeBoard()
        await OnScreenKeyboard(plugged: { true }, center: NotificationCenter()).show(target: 0, link: board)
        await OnScreenKeyboard(plugged: { false }, center: NotificationCenter()).show(target: usb, link: board)
        #expect(board.sent.isEmpty)
    }

    @Test func unpluggingStartsOver() async {
        let center = NotificationCenter()
        let keyboard = OnScreenKeyboard(plugged: { true }, center: center)
        keyboard.ejected(target: usb)
        #expect(keyboard.shown)
        center.post(name: .GCKeyboardDidDisconnect, object: nil)
        #expect(!keyboard.shown)
    }
}
