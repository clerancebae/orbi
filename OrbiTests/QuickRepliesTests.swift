import Foundation
import Testing
@testable import Orbi

struct QuickRepliesTests {
    @Test func yesNoInTheAgentsLanguage() {
        #expect(QuickReplies.suggest(lastMessage: "Bitti, testler geçti.\nCommit'leyeyim mi?", presets: [], turkish: true)
                == ["Evet.", "Hayır.", "Devam et.", "Commitle.", "Testleri çalıştır."])
        #expect(QuickReplies.suggest(lastMessage: "All tests pass.\n\nWant me to **push**?", presets: [], turkish: false)
                == ["Yes.", "No.", "Continue.", "Commit it.", "Run the tests."])
    }

    @Test func riskyClosingStep() {
        #expect(QuickReplies.asksRiskyStep("Commit hazır. Terminalden `\"Commitle ve push et\"` dersen yaparım."))
        #expect(QuickReplies.asksRiskyStep("Tests pass.\nShould I deploy to production?"))
        #expect(QuickReplies.asksRiskyStep("Eski dosyaları sileyim mi? Hangi klasörü sil, söyle?"))
        // Only mentions a push in the report, the closing step is harmless.
        #expect(!QuickReplies.asksRiskyStep("I pushed the fix to main.\nWant a changelog too?"))
        #expect(!QuickReplies.asksRiskyStep("Testler geçti. Devam edeyim mi?"))
        #expect(!QuickReplies.asksRiskyStep(nil))
    }

    @Test func numberedChoice() {
        let msg = "Options:\n1. Waiting time\n2. **Limit plan**\n3. Report\n\nHangisiyle başlayalım?"
        #expect(QuickReplies.suggest(lastMessage: msg, presets: ["Hepsi"], turkish: true) == ["1", "2", "3", "Hepsi"])
        // A numbered list but a yes/no question → yes/no.
        #expect(QuickReplies.suggest(lastMessage: "1. a\n2. b\nShould I commit?", presets: ["Go"], turkish: false) == ["Yes.", "No.", "Go"])
    }

    @Test func noQuestionOnlyPresets() {
        #expect(QuickReplies.suggest(lastMessage: "Done. Everything is committed.", presets: ["  ", "Ship it", "ship it"], turkish: false)
                == ["Ship it"])
        #expect(QuickReplies.suggest(lastMessage: nil, presets: [], turkish: false) == QuickReplies.defaultsEnglish)
    }

    @Test func agentsSuggestedStepComesFirst() {
        let tr = "Commit yerel duruyor. **\"Push et\"** dersen gönderirim."
        #expect(QuickReplies.suggest(lastMessage: tr, presets: [], turkish: true)
                == ["Push et", "Devam et.", "Commitle.", "Testleri çalıştır.", "Daha kısa anlat."])
        let en = "Built and installed. Say “ship it” and I'll push.\nWant a changelog too?"
        #expect(QuickReplies.suggest(lastMessage: en, presets: ["Go"], turkish: false) == ["ship it", "Yes.", "No.", "Go"])
        // "Say" at the start of a line, as agents usually write it.
        #expect(QuickReplies.suggestedReplies("All tests pass.\n\nSay “ship it” to push, or open a PR?") == ["ship it"])
        // A plain quote is not a suggestion.
        #expect(QuickReplies.suggestedReplies("The error said \"file not found\" twice.").isEmpty)
    }

    @Test func repliesFollowOrbisLanguageNotTheAgents() {
        // A Turkish message in an English Orbi: English buttons, so the bubble isn't mixed.
        #expect(QuickReplies.suggest(lastMessage: "Bitti. Commit'leyeyim mi?", presets: [], turkish: false)
                == ["Yes.", "No.", "Continue.", "Commit it.", "Run the tests."])
        #expect(QuickReplies.suggest(lastMessage: "Done. Push?", presets: [], turkish: true)
                == ["Evet.", "Hayır.", "Devam et.", "Commitle.", "Testleri çalıştır."])
    }
}
