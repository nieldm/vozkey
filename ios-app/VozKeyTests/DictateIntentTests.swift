import Foundation
import Testing
@testable import VozKey

@MainActor
struct DictateIntentTests {
    typealias Target = VozKeyProtocol.Target

    let list = [VoiceTarget(id: 0, name: "Mac"), VoiceTarget(id: 1, name: "Oficina"), VoiceTarget(id: 254, name: "USB")]

    /// Sets the request without posting: the host app's ContentView would take it.
    @Test func aRequestCarriesItsTargetAndIsTakenOnce() {
        DictateRequest.pending = .init(target: 1)
        #expect(DictateRequest.take() == .init(target: 1))
        #expect(DictateRequest.take() == nil)
        DictateRequest.pending = .init(target: nil)
        #expect(DictateRequest.take() == .init(target: nil))
    }

    @Test func theQueryFindsHuecosByIdInTheOrderAsked() {
        let found = TargetEntityQuery.entities(list, ids: [254, 7, 0])
        #expect(found.map(\.id) == [254, 0])
        #expect(found.map(\.name) == ["USB", "Mac"])
    }

    @Test func theQueryMatchesNamesWithoutCaseOrAccents() {
        let list = list + [VoiceTarget(id: 2, name: "Portátil")]
        #expect(TargetEntityQuery.entities(list, matching: "oficina").map(\.id) == [1])
        #expect(TargetEntityQuery.entities(list, matching: "portatil ").map(\.id) == [2])
        #expect(TargetEntityQuery.entities(list, matching: "Linux").isEmpty)
    }

    @Test func siriSeesPairedHuecosAndUSBWithTheirTitles() {
        var blank = Target(id: 1, connected: false, icon: "", name: "")
        blank.paired = true
        var unpaired = Target(id: 2, connected: false, icon: "", name: "Viejo")
        unpaired.paired = false
        let usb = Target(id: VozKeyProtocol.usbTarget, connected: false, icon: "", name: "")
        let list = VoiceTarget.list(from: [Target(id: 0, connected: true, icon: "🍎", name: "Mac"), blank, unpaired, usb])
        #expect(list == [VoiceTarget(id: 0, name: "Mac"), VoiceTarget(id: 1, name: "Hueco 2"), VoiceTarget(id: 254, name: "USB")])
    }

    @Test func theListIsSavedOnlyWhenItChanges() throws {
        let suite = "DictateIntentTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(VoiceTargets.save(list, to: defaults))
        #expect(!VoiceTargets.save(list, to: defaults))
        #expect(VoiceTargets.load(from: defaults) == list)
    }
}
