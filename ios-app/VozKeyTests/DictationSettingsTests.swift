import Foundation
import Testing
@testable import VozKey

struct DictationSettingsTests {
    @Test func defaultsToAppleWithLatencyShown() {
        let settings = DictationSettings(defaults: UserDefaults(suiteName: "DictationSettingsTests-\(UUID())")!)
        #expect(settings.model == .apple)
        #expect(settings.showLatency)
    }

    @Test func choiceSurvivesRelaunch() {
        let defaults = UserDefaults(suiteName: "DictationSettingsTests-\(UUID())")!
        let settings = DictationSettings(defaults: defaults)
        settings.model = .parakeet
        settings.showLatency = false
        let reopened = DictationSettings(defaults: defaults)
        #expect(reopened.model == .parakeet)
        #expect(!reopened.showLatency)
    }

    @Test func higherSensitivityNeedsLessOverTheNoise() {
        let settings = DictationSettings(defaults: UserDefaults(suiteName: "DictationSettingsTests-\(UUID())")!)
        #expect(settings.overNoise == 3)
        settings.sensitivity = 1
        #expect(settings.overNoise == 1.5)
        settings.sensitivity = 0
        #expect(settings.overNoise == 6)
    }

    @Test func promptsNameTheMainLanguageAndKeepEnglishWords() {
        let spanish = SpeechLanguage.spanish.instructions(from: "Corriges texto en {idioma}.")
        #expect(spanish.hasPrefix("Corriges texto en español."))
        #expect(spanish.contains("palabras en inglés"))
        #expect(SpeechLanguage.auto.instructions(from: "en {idioma}").hasPrefix("en el mismo idioma del texto"))
        #expect(SpeechLanguage.auto.code == nil && SpeechLanguage.english.code == "en")
    }

    @Test func defaultPromptsFollowTheDictationLanguageNotTheAppLanguage() {
        #expect(SpeechLanguage.english.promptsInEnglish)
        #expect(!SpeechLanguage.spanish.promptsInEnglish && !SpeechLanguage.french.promptsInEnglish)
        #expect(DefaultPrompts.polish(english: true).hasPrefix("Correct voice-dictated text"))
        #expect(DefaultPrompts.answer(english: false).hasPrefix("Respondes en {idioma}"))
        #expect(SpeechLanguage.english.instructions(from: "in {idioma}").hasPrefix("in English"))
    }

    @Test func aSavedDefaultInEitherLanguageCountsAsOriginal() {
        #expect(PostProcessor.isDefaultPrompt(DefaultPrompts.polishSpanish))
        #expect(PostProcessor.isDefaultPrompt(DefaultPrompts.polishEnglish))
        #expect(PostProcessor.isDefaultAnswerPrompt(DefaultPrompts.answerEnglish))
        #expect(!PostProcessor.isDefaultPrompt(DefaultPrompts.polishSpanish + " Sé breve."))
    }
}
