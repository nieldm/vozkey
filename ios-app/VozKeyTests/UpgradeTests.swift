import Foundation
import Testing
@testable import VozKey

/// A phone updated from a build before SettingsStorage keeps every setting: the defaults below
/// are written the way that build wrote them, key by key.
struct UpgradeTests {
    private struct OldQuick: Codable {
        var layouts: [QuickLayout]
        var activeID: UUID
    }

    @Test func everySettingFromTheBuildBeforeSettingsStorageLoads() throws {
        let defaults = UserDefaults(suiteName: "UpgradeTests-\(UUID())")!
        let json = JSONEncoder()
        let enter = PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: 0x28)]))
        let pages = [PadPage(name: "Juegos", buttons: [enter])]
        let layout = QuickLayout(name: "Edición", assigned: [.b: enter])
        var shortcut = Shortcut(phrase: "guardar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("S")))
        shortcut.id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let shortcuts = [shortcut]
        let v2Shortcuts = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","phrase":"guardar","steps":[{"modifiers":8,"key":22}],"variants":[]}]"#
        let abbreviations = [Abbreviation(phrases: ["mi email"], text: "yo@example.com")]

        defaults.set(try json.encode(pages), forKey: "VozKeyPad.v2")
        defaults.set(try json.encode(OldQuick(layouts: [layout], activeID: layout.id)), forKey: "VozKeyQuick.v2")
        defaults.set(Data(v2Shortcuts.utf8), forKey: "VozKeyShortcuts.v2")
        defaults.set(try json.encode([BuiltinCommand.send: ["mándalo"]]), forKey: "voiceCommands")
        defaults.set(try json.encode([BuiltinCommand.send: ["ship it"]]), forKey: "voiceCommands.en")
        defaults.set("parakeet", forKey: "dictationSettings.model")
        defaults.set(false, forKey: "dictationSettings.showLatency")
        defaults.set(0.8, forKey: "dictationSettings.sensitivity")
        defaults.set("en", forKey: "dictationSettings.language")
        defaults.set(true, forKey: "VozKeyPostprocess")
        defaults.set(["Ragnaros"], forKey: "VozKeyVocabulary")
        defaults.set("gemma3-1b", forKey: "VozKeyPolishModel")
        defaults.set("Corrige.", forKey: "VozKeyPolishPrompt")
        defaults.set(false, forKey: "VozKeyPolishFilter")
        defaults.set("Responde.", forKey: "VozKeyAnswerPrompt")
        defaults.set(try json.encode(abbreviations), forKey: "VozKeyAbbreviations")
        defaults.set(false, forKey: "focusAutoChat")
        defaults.set(["Slack"], forKey: "focusChatApps")
        defaults.set(false, forKey: "pttEnabled")
        defaults.set("retro", forKey: "theme")
        let storage = UserDefaultsStorage(defaults)

        #expect(PadStore(storage: storage).pages == pages)
        let quick = QuickControls(storage: storage)
        #expect(quick.layouts == [layout] && quick.active.id == layout.id)
        #expect(ShortcutStore(storage: storage).items == shortcuts + [Shortcut.keyboard])
        let commands = VoiceCommandStore(storage: storage)
        #expect(commands.phrases[.send] == ["mándalo"] && commands.englishPhrases[.send] == ["ship it"])
        #expect(commands.phrases[.clear] == BuiltinCommand.clear.defaultPhrases)
        let dictation = DictationSettings(storage: storage)
        #expect(dictation.model == .parakeet && !dictation.showLatency)
        #expect(dictation.sensitivity == 0.8 && dictation.language == .english)
        let post = PostProcessor(storage: storage)
        #expect(post.enabled && post.vocabulary == ["Ragnaros"] && post.model == .gemma3 && !post.filter)
        #expect(post.prompt == "Corrige." && post.answerPrompt == "Responde.")
        #expect(AbbreviationStore(storage: storage).items == abbreviations)
        let focus = FocusProfiles(storage: storage)
        #expect(!focus.autoChat && focus.chatApps == ["Slack"])
        #expect(!PushToTalk(storage: storage).enabled)
        #expect(ThemeChoice(storage: storage).id == .retro)
    }

    @Test func nothingSavedGivesTheSameDefaultsAsBefore() {
        let storage = InMemoryStorage()
        #expect(PadStore(storage: storage).pages.flatMap(\.buttons) == PadButton.defaults)
        #expect(QuickControls(storage: storage).layouts.map(\.name) == ["Principal"])
        #expect(ShortcutStore(storage: storage).items == Shortcut.defaults)
        let dictation = DictationSettings(storage: storage)
        #expect(dictation.model == .apple && dictation.showLatency && dictation.sensitivity == 0.5 && dictation.language == .spanish)
        let post = PostProcessor(storage: storage)
        #expect(!post.enabled && post.vocabulary.isEmpty && post.model == .apple && post.filter && post.isDefaultPrompt)
        #expect(AbbreviationStore(storage: storage).items.isEmpty)
        let focus = FocusProfiles(storage: storage)
        #expect(focus.autoChat && focus.chatApps == ["World of Warcraft"])
        #expect(PushToTalk(storage: storage).enabled)
        #expect(ThemeChoice(storage: storage).id == .system)
    }
}
