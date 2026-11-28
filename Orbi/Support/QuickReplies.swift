import Foundation

/// Language of the built-in quick replies (Yes / No and the default presets).
enum ReplyLanguage: String, CaseIterable {
    case auto, english, turkish
}

/// One-tap replies for the "finished" bubble, for when there's no time to type. The step the agent
/// itself suggests first ("say “push it”" / "“Push et” dersen"), then answers to its closing
/// question (Yes / No, or 1 / 2 / 3 when it lists numbered options), then your presets. In the
/// language the agent wrote in, unless one is picked in Settings.
enum QuickReplies {
    static let maxCount = 5

    static let defaultsEnglish = ["Continue.", "Commit it.", "Run the tests.", "Shorter, please."]
    static let defaultsTurkish = ["Devam et.", "Commitle.", "Testleri çalıştır.", "Daha kısa anlat."]

    /// - Parameter presets: your own (Settings, one per line); empty = the defaults for the language.
    static func suggest(lastMessage: String?, presets: [String], language: ReplyLanguage = .auto) -> [String] {
        let text = lastMessage ?? ""
        let turkish: Bool
        switch language {
        case .auto: turkish = isTurkish(text)
        case .english: turkish = false
        case .turkish: turkish = true
        }
        var result = suggestedReplies(text)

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
        where !result.contains(where: { same($0, preset) }) {
            result.append(preset)
        }
        return Array(result.prefix(maxCount))
    }

    /// Replies the agent spells out for you: “Push et” dersen / "Push et" de / say "push it" /
    /// tell me “ship it”. At most two, in order, each a short quoted phrase.
    static func suggestedReplies(_ text: String) -> [String] {
        let plain = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        let before = ["say", "say:", "tell me", "reply", "reply with", "type", "write"]
        let after = ["dersen", "derseniz", "de", "de.", "de,", "deyin", "yaz", "yazarsan", "diye yaz"]
        var found: [String] = []
        for match in plain.matches(of: /["“”]([^"“”\n]{2,40})["“”]/) {
            let phrase = String(match.1).trimmingCharacters(in: .whitespaces)
            let head = plain[..<match.range.lowerBound].lowercased()
                .trimmingCharacters(in: .whitespaces)
            let tailWord = plain[match.range.upperBound...].lowercased()
                .trimmingCharacters(in: .whitespaces)
                .split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
            let spelled = before.contains { head.hasSuffix(" " + $0) || head == $0 } || after.contains(tailWord)
            guard spelled, !phrase.isEmpty, !found.contains(where: { same($0, phrase) }) else { continue }
            found.append(phrase)
            if found.count == 2 { break }
        }
        return found
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        let trim = { (s: String) in s.trimmingCharacters(in: CharacterSet(charactersIn: " .!")) }
        return trim(a).caseInsensitiveCompare(trim(b)) == .orderedSame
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
        if text.unicodeScalars.contains(where: { "ğĞışŞİçÇöÖüÜ".unicodeScalars.contains($0) }) { return true }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["ve", "bir", "bu", "için", "mi", "mı", "değil", "şu", "ama"])
    }
}
