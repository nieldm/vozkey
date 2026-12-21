import Foundation
import Testing
@testable import VozKey

struct DictationSettingsTests {
    @Test func defaultsToAppleWithLatencyShown() {
        let settings = DictationSettings(storage: InMemoryStorage())
        #expect(settings.model == .apple)
        #expect(settings.showLatency)
    }

    @Test func choiceSurvivesRelaunch() {
        let storage = InMemoryStorage()
        let settings = DictationSettings(storage: storage)
        settings.model = .parakeet
        settings.showLatency = false
        let reopened = DictationSettings(storage: storage)
        #expect(reopened.model == .parakeet)
        #expect(!reopened.showLatency)
    }

    @Test func higherSensitivityNeedsLessOverTheNoise() {
        let settings = DictationSettings(storage: InMemoryStorage())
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

    @Test func aSavedDefaultInEitherLanguageBecomesOriginal() {
        let defaults = UserDefaults(suiteName: "PromptTests.\(UUID())")!
        defaults.set(DefaultPrompts.polishEnglish, forKey: "VozKeyPolishPrompt")
        defaults.set(DefaultPrompts.answerSpanish, forKey: "VozKeyAnswerPrompt")
        let processor = PostProcessor(storage: UserDefaultsStorage(defaults))
        #expect(processor.isDefaultPrompt && processor.isDefaultAnswerPrompt)
        #expect(processor.prompt == PostProcessor.defaultPrompt)
    }

    @Test func anEditedPromptIsSavedAndTheDefaultTextGoesBackToNil() {
        let defaults = UserDefaults(suiteName: "PromptTests.\(UUID())")!
        let storage = UserDefaultsStorage(defaults)
        let processor = PostProcessor(storage: storage)
        processor.prompt = DefaultPrompts.polishSpanish + " Sé breve."
        #expect(!PostProcessor(storage: storage).isDefaultPrompt)
        #expect(PostProcessor(storage: storage).prompt.hasSuffix("Sé breve."))
        processor.prompt = PostProcessor.defaultPrompt
        #expect(processor.isDefaultPrompt && defaults.string(forKey: "VozKeyPolishPrompt") == nil)
    }

    @Test func theVocabularyLineFollowsTheDictationLanguage() {
        #expect(DefaultPrompts.vocabulary(["Ragnaros"], english: true) == "If a word sounds like one of these, write it this way: Ragnaros.")
        #expect(DefaultPrompts.vocabulary(["Ragnaros"], english: false).hasPrefix("Si aparece una palabra parecida"))
    }
}
