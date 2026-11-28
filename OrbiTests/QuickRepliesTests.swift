import Foundation
import Testing
@testable import Orbi

struct QuickRepliesTests {
    @Test func yesNoInTheAgentsLanguage() {
        #expect(QuickReplies.suggest(lastMessage: "Bitti, testler geçti.\nCommit'leyeyim mi?", presets: [])
                == ["Evet.", "Hayır.", "Devam et.", "Commitle.", "Testleri çalıştır."])
        #expect(QuickReplies.suggest(lastMessage: "All tests pass.\n\nWant me to **push**?", presets: [])
                == ["Yes.", "No.", "Continue.", "Commit it.", "Run the tests."])
    }

    @Test func numberedChoice() {
        let msg = "Options:\n1. Waiting time\n2. **Limit plan**\n3. Report\n\nHangisiyle başlayalım?"
        #expect(QuickReplies.suggest(lastMessage: msg, presets: ["Hepsi"]) == ["1", "2", "3", "Hepsi"])
        // A numbered list but a yes/no question → yes/no.
        #expect(QuickReplies.suggest(lastMessage: "1. a\n2. b\nShould I commit?", presets: ["Go"]) == ["Yes.", "No.", "Go"])
    }

    @Test func noQuestionOnlyPresets() {
        #expect(QuickReplies.suggest(lastMessage: "Done. Everything is committed.", presets: ["  ", "Ship it", "ship it"])
                == ["Ship it"])
        #expect(QuickReplies.suggest(lastMessage: nil, presets: []) == QuickReplies.defaultsEnglish)
    }

    @Test func agentsSuggestedStepComesFirst() {
        let tr = "Commit yerel duruyor. **\"Push et\"** dersen gönderirim."
        #expect(QuickReplies.suggest(lastMessage: tr, presets: [])
                == ["Push et", "Devam et.", "Commitle.", "Testleri çalıştır.", "Daha kısa anlat."])
        let en = "Built and installed. Say “ship it” and I'll push.\nWant a changelog too?"
        #expect(QuickReplies.suggest(lastMessage: en, presets: ["Go"]) == ["ship it", "Yes.", "No.", "Go"])
        // A plain quote is not a suggestion.
        #expect(QuickReplies.suggestedReplies("The error said \"file not found\" twice.").isEmpty)
    }

    @Test func pickedLanguageWins() {
        #expect(QuickReplies.suggest(lastMessage: "Bitti. Commit'leyeyim mi?", presets: [], language: .english)
                == ["Yes.", "No.", "Continue.", "Commit it.", "Run the tests."])
        #expect(QuickReplies.suggest(lastMessage: "Done. Push?", presets: [], language: .turkish)
                == ["Evet.", "Hayır.", "Devam et.", "Commitle.", "Testleri çalıştır."])
    }
}
