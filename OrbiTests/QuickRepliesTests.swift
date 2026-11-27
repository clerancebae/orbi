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
}
