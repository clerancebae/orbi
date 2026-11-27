import Foundation

/// One-tap replies for the "finished" bubble, for when there's no time to type. Answers to the
/// agent's closing question first (Yes / No, or 1 / 2 / 3 when it lists numbered options), then
/// your presets. In the language the agent wrote in (Turkish or English).
enum QuickReplies {
    static let maxCount = 5

    static let defaultsEnglish = ["Continue.", "Commit it.", "Run the tests.", "Shorter, please."]
    static let defaultsTurkish = ["Devam et.", "Commitle.", "Testleri çalıştır.", "Daha kısa anlat."]

    /// - Parameter presets: your own (Settings, one per line); empty = the defaults for the language.
    static func suggest(lastMessage: String?, presets: [String]) -> [String] {
        let text = lastMessage ?? ""
        let turkish = isTurkish(text)
        var result: [String] = []

        if let question = closingQuestion(text) {
            let options = numberedOptions(text)
            if options.count >= 2 && options.count <= 4 && asksToChoose(question) {
                result += options.map(String.init)
            } else {
                result += turkish ? ["Evet.", "Hayır."] : ["Yes.", "No."]
            }
        }
        let own = presets.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for preset in own.isEmpty ? (turkish ? defaultsTurkish : defaultsEnglish) : own
        where !result.contains(where: { $0.caseInsensitiveCompare(preset) == .orderedSame }) {
            result.append(preset)
        }
        return Array(result.prefix(maxCount))
    }

    /// The last line, if it asks something ("…, commit'leyeyim mi?", "Want me to push?").
    static func closingQuestion(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = lines.last(where: { !$0.isEmpty }) else { return nil }
        let plain = last.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "`", with: "")
        return plain.contains("?") ? plain : nil
    }

    /// Numbers of a "1. … 2. … 3. …" list (also "1)"), in order, counting from 1 without gaps.
    static func numberedOptions(_ text: String) -> [Int] {
        var found: [Int] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            guard let match = t.prefixMatch(of: /(\d{1,2})[.)]\s/), let n = Int(match.1) else { continue }
            if n == found.count + 1 { found.append(n) } else if n == 1 { found = [1] }
        }
        return found
    }

    /// "Which one?" / "Hangisi?" / "Hangisiyle başlayalım?", rather than a yes/no question.
    static func asksToChoose(_ question: String) -> Bool {
        let q = question.lowercased()
        return ["which", "hangi", "hangisi", "seçenek", "option", "pick", "choose"].contains { q.contains($0) }
    }

    static func isTurkish(_ text: String) -> Bool {
        if text.unicodeScalars.contains(where: { "ğĞışŞİ".unicodeScalars.contains($0) }) { return true }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["ve", "bir", "bu", "için", "mi", "mı", "değil", "şu", "ama"])
    }
}
