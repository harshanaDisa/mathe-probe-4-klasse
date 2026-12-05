import Foundation

/// Checks a submitted answer against a task.
enum AnswerChecker {

    struct Result {
        let correct: Bool
        let slotResults: [Bool]
        let solution: [String]
    }

    /// Removes all whitespace incl. non-breaking and narrow spaces.
    static func normalize(_ raw: String) -> String {
        String(raw.filter { !$0.isWhitespace && $0 != "\u{00A0}" && $0 != "\u{202F}" })
    }

    static func check(task: Task, answers: [String]) -> Result {
        let norm = answers.map { normalize($0) }
        let slotResults: [Bool]
        switch task.kind {
        case .number:
            slotResults = [matches(task.expected[0], norm.count > 0 ? norm[0] : "")]
        case .summe:
            slotResults = [matchesSumme(task.expected[0], norm.count > 0 ? norm[0] : "")]
        case .slots:
            slotResults = task.expected.enumerated().map { (i, exp) in
                matches(exp, i < norm.count ? norm[i] : "")
            }
        }
        return Result(
            correct: slotResults.allSatisfy { $0 },
            slotResults: slotResults,
            solution: task.expected.map { pretty($0) }
        )
    }

    private static func matches(_ expected: String, _ given: String) -> Bool {
        !given.isEmpty && given == expected
    }

    /// Sum task: all addends must be present exactly, order is irrelevant.
    private static func matchesSumme(_ expected: String, _ given: String) -> Bool {
        if given.isEmpty { return false }
        let exp = expected.split(separator: "+")
            .filter { !$0.isEmpty }
            .map { Int($0) ?? 0 }
            .sorted()
        let got = given.split(separator: "+")
            .filter { !$0.isEmpty }
            .compactMap { Int($0) }
            .sorted()
        if got.count != exp.count { return false }
        return got.map(String.init) == exp.map(String.init)
    }

    private static func pretty(_ digits: String) -> String {
        if digits.contains("+") {
            return digits.split(separator: "+").map { pretty(String($0)) }.joined(separator: " + ")
        }
        let chars = Array(digits)
        var out: [String] = []
        var i = chars.count
        while i > 0 {
            let start = max(0, i - 3)
            out.append(String(chars[start..<i]))
            i = start
        }
        return out.reversed().joined(separator: " ")
    }
}