import Foundation

/// One multiple-choice question for the 3-lane Math Runner (three answer panels).
struct RunnerQuestion: Codable {
    let id: Int
    let topicId: String
    let topicTitle: String
    let topicEmoji: String
    let prompt: String
    /// Exactly three options, already shuffled.
    let options: [String]
    /// 0 = left panel, 1 = center panel, 2 = right panel.
    let correctLane: Int
    let hint: String
    /// Adaptive-layer tag (nil for legacy questions); see `AdaptiveSubskill`.
    var subskillId: String? = nil
    /// Numeric context for the error classifier (e.g. neighbour base/column).
    var meta: [String: String]? = nil
}

/// Generates questions for the 3D Math Runner game.
///
/// Deliberately isolated from `TaskGenerator` (zero-risk guardrail: the classic
/// training engine stays untouched). Covers all 7 Matheprobe topics with
/// smart 4th-grade distractors (dropped zeros, place shifts, sum-vs-difference
/// traps, ±1 000 / ±10 000 neighbors).
final class MathRunnerQuestionGenerator {

    private var nextId = 0

    /// Formats a number with thousands grouping: 305020 → "305 020".
    static func fmt(_ n: Int) -> String {
        guard n >= 0 else { return "-\(fmt(-n))" }
        let s = String(n)
        var out: [String] = []
        var i = s.count
        while i > 0 {
            let start = max(0, i - 3)
            out.append(String(s[s.index(s.startIndex, offsetBy: start)..<s.index(s.startIndex, offsetBy: i)]))
            i = start
        }
        return out.reversed().joined(separator: " ")
    }

    /// Builds one batch of questions. `topicFilter == nil` mixes all topics.
    func batch(topicFilter: Topic?, count: Int = 12) -> [RunnerQuestion] {
        (0..<count).map { _ in makeQuestion(filter: topicFilter) }
    }

    // MARK: Question assembly

    private struct Draft {
        let prompt: String
        let correct: Int
        let wrongSeeds: [Int]
        let hint: String
    }

    private func makeQuestion(filter: Topic?) -> RunnerQuestion {
        let topic = filter ?? Topic.allCases.randomElement()!
        let draft: Draft
        switch topic {
        case .zahlDiktat:   draft = zahlendiktatFrage()
        case .zerlegen:     draft = zerlegenFrage()
        case .stellentafel: draft = stellentafelFrage()
        case .zahlenstrahl: draft = zahlenstrahlFrage()
        case .rechenstrich: draft = rechenstrichFrage()
        case .plaettchen:   draft = plaettchenFrage()
        case .sachaufgaben: draft = sachaufgabeFrage()
        }

        // Collect two distinct, valid wrong options.
        var wrongs: [Int] = []
        for seed in draft.wrongSeeds {
            if seed > 0, seed != draft.correct, !wrongs.contains(seed) { wrongs.append(seed) }
            if wrongs.count == 2 { break }
        }
        var pad = 1
        while wrongs.count < 2 {
            let candidate = draft.correct + (Bool.random() ? pad : -pad)
            if candidate > 0, candidate != draft.correct, !wrongs.contains(candidate) { wrongs.append(candidate) }
            pad *= 10
            if pad > 1_000_000 { break }
        }
        // Fallback safety (should never trigger): simple perturbations.
        while wrongs.count < 2 {
            let candidate = max(1, draft.correct + Int.random(in: -50...50))
            if candidate != draft.correct, !wrongs.contains(candidate) { wrongs.append(candidate) }
        }

        var options = [draft.correct] + wrongs
        options.shuffle()
        let lane = options.firstIndex(of: draft.correct) ?? 1
        nextId += 1
        return RunnerQuestion(
            id: nextId,
            topicId: topic.id,
            topicTitle: topic.title,
            topicEmoji: topic.emoji,
            prompt: draft.prompt,
            options: options.map { Self.fmt($0) },
            correctLane: lane,
            hint: draft.hint
        )
    }

    // MARK: Topic generators

    /// Word number → digits, with placeholder-zero traps.
    private func zahlendiktatFrage() -> Draft {
        var n = Int.random(in: 10_000...999_999)
        // Force at least one zero digit (placeholder practice).
        var chars = Array(String(n))
        if !chars.contains("0") {
            let idx = Int.random(in: 1..<chars.count)
            chars[idx] = "0"
            if let rebuilt = Int(String(chars)), rebuilt > 0 { n = rebuilt }
        }
        let word = NumberToWords.words(n)

        // Dropped zero: remove one "0" digit.
        var dropped = n
        if let zeroIdx = chars.firstIndex(of: "0") {
            var noZero = chars
            noZero.remove(at: zeroIdx)
            if let v = Int(String(noZero)), v > 0, v != n { dropped = v }
        }
        // Shifted zero: swap a zero with its right neighbour.
        var shifted = n
        if let zIdx = chars.firstIndex(of: "0"), zIdx < chars.count - 1 {
            var copy = chars
            copy.swapAt(zIdx, zIdx + 1)
            if let v = Int(String(copy)), v > 0, v != n { shifted = v }
        }
        return Draft(
            prompt: "„\(word)“ — wie heißt die Zahl in Ziffern?",
            correct: n,
            wrongSeeds: [dropped, shifted, n + 1_000, n - 1_000],
            hint: "Achte auf die Nullen als Platzhalter!"
        )
    }

    /// Place-value sums and digit values.
    private func zerlegenFrage() -> Draft {
        if Bool.random() {
            // Sum of place values → number.
            let n = Int.random(in: 10_000...999_999)
            let places = [100_000, 10_000, 1_000, 100, 10, 1]
            var parts: [String] = []
            var total = 0
            for p in places {
                let d = (n / p) % 10
                if d > 0 { parts.append(Self.fmt(d * p)); total += d * p }
            }
            if parts.isEmpty { return zerlegenFrage() }
            return Draft(
                prompt: "\(parts.joined(separator: " + ")) = ?",
                correct: total,
                wrongSeeds: [total + 10_000, total - 1_000, total + 100],
                hint: "Addiere die Stellenwerte Schritt für Schritt."
            )
        } else {
            // Value of one digit inside a number.
            let n = Int.random(in: 100_000...999_999)
            let places = [100_000, 10_000, 1_000, 100, 10, 1]
            let usable = places.filter { (n / $0) % 10 > 0 }
            guard let place = usable.randomElement() else { return zerlegenFrage() }
            let d = (n / place) % 10
            let value = d * place
            var seeds: [Int] = []
            if value / 10 > 0 { seeds.append(value / 10) }
            if value * 10 <= 999_999 { seeds.append(value * 10) }
            seeds.append(value + place)
            return Draft(
                prompt: "Wie viel ist die Ziffer \(d) in \(Self.fmt(n)) wert?",
                correct: value,
                wrongSeeds: seeds,
                hint: "Zähle: auf welcher Stelle sitzt die Ziffer?"
            )
        }
    }

    /// Read a place-value table (HT ZT T H Z E) with at least one zero column.
    private func stellentafelFrage() -> Draft {
        let labels = ["HT", "ZT", "T", "H", "Z", "E"]
        let places = [100_000, 10_000, 1_000, 100, 10, 1]
        var digits = [Int.random(in: 1...9)] + Array(0...9).shuffled().prefix(5)
        // Guarantee at least one zero among ZT..E.
        if !digits.dropFirst().contains(0) {
            digits[Int.random(in: 1...5)] = 0
        }
        var n = 0
        for (i, p) in places.enumerated() { n += digits[i] * p }

        // Swapped neighbours: exchange two adjacent different digits.
        var swapped = n
        for i in 0..<5 {
            if digits[i] != digits[i + 1] {
                var copy = digits
                copy.swapAt(i, i + 1)
                var v = 0
                for (j, p) in places.enumerated() { v += copy[j] * p }
                if v != n, v > 0 { swapped = v }
                break
            }
        }
        // Dropped zero column: remove one zero digit from the number string.
        var dropped = n
        let s = String(n)
        if let zeroIdx = s.firstIndex(of: "0") {
            var noZero = s
            noZero.remove(at: zeroIdx)
            if let v = Int(noZero), v != n, v > 0 { dropped = v }
        }
        let table = zip(labels, digits).map { "\($0.1) \($0.0)" }.joined(separator: " · ")
        return Draft(
            prompt: "\(table) → welche Zahl?",
            correct: n,
            wrongSeeds: [swapped, dropped, n + 100, n - 10],
            hint: "Lies die Spalten von links (HT) nach rechts (E)."
        )
    }

    /// Number line: boundary neighbours, rounding to thousands, biggest number.
    private func zahlenstrahlFrage() -> Draft {
        switch Int.random(in: 0..<3) {
        case 0:
            // Vorgänger/Nachfolger across a thousand boundary.
            if Bool.random() {
                let x = Int.random(in: 1...999) * 1_000 - 1     // e.g. 123 999
                return Draft(
                    prompt: "Wer ist der Nachfolger von \(Self.fmt(x))?",
                    correct: x + 1,
                    wrongSeeds: [x + 10, x + 100, x - 1],
                    hint: "Der Nachfolger ist plus eins — jetzt wird der nächste Tausender!"
                )
            } else {
                let y = Int.random(in: 2...999) * 1_000          // e.g. 400 000
                return Draft(
                    prompt: "Wer ist der Vorgänger von \(Self.fmt(y))?",
                    correct: y - 1,
                    wrongSeeds: [y - 10, y - 100, y + 1],
                    hint: "Der Vorgänger ist minus eins — jetzt wird der vorherige Tausender!"
                )
            }
        case 1:
            // Rounding to the next thousand (answer must differ from the input).
            var n = Int.random(in: 10_500...998_999)
            var rounded = ((n + 500) / 1_000) * 1_000
            var tries = 0
            while rounded == n, tries < 10 {
                n = Int.random(in: 10_500...998_999)
                rounded = ((n + 500) / 1_000) * 1_000
                tries += 1
            }
            let other = (n / 1_000) * 1_000
            return Draft(
                prompt: "\(Self.fmt(n)) auf den nächsten Tausender gerundet?",
                correct: rounded,
                wrongSeeds: [other, rounded + 1_000, rounded - 1_000],
                hint: "Hunderter-Ziffer: 5 oder mehr aufrunden, 4 oder weniger abrunden."
            )
        default:
            // Which number is the biggest?
            var nums: [Int] = []
            while nums.count < 3 {
                let v = Int.random(in: 100_000...999_999)
                if !nums.contains(v) { nums.append(v) }
            }
            let biggest = nums.max()!
            return Draft(
                prompt: "Welche Zahl ist am größten?",
                correct: biggest,
                wrongSeeds: nums.filter { $0 != biggest },
                hint: "Vergleiche links nach rechts, Stelle für Stelle."
            )
        }
    }

    /// Large-number stepwise addition and subtraction.
    private func rechenstrichFrage() -> Draft {
        if Bool.random() {
            let a = Int.random(in: 100...800) * 1_000
            let b = Int.random(in: 10...90) * 1_000
            return Draft(
                prompt: "\(Self.fmt(a)) + \(Self.fmt(b)) = ?",
                correct: a + b,
                wrongSeeds: [a + b + 10_000, a + b - 1_000, a + b + 1_000],
                hint: "Erst Tausender, dann Hunderter — Schritt für Schritt addieren."
            )
        } else {
            let a = Int.random(in: 300...899) * 1_000
            let b = Int.random(in: 10...min(89, (a / 1_000) - 1)) * 1_000
            return Draft(
                prompt: "\(Self.fmt(a)) − \(Self.fmt(b)) = ?",
                correct: a - b,
                wrongSeeds: [a - b + 10_000, a - b - 1_000, a - b + 1_000],
                hint: "Erst Zehntausender, dann Tausender — Schritt für Schritt subtrahieren."
            )
        }
    }

    /// Adding or removing chips on the place-value table (no column carry).
    private func plaettchenFrage() -> Draft {
        let n = Int.random(in: 100_000...999_999)
        let options: [(place: Int, name: String)] = [
            (10_000, "Zehntausender"), (1_000, "Tausender"), (100, "Hunderter"), (10, "Zehner")
        ]
        for _ in 0..<20 {
            guard let choice = options.randomElement() else { break }
            let digit = (n / choice.place) % 10
            let add = Bool.random()
            let maxK = add ? (9 - digit) : digit
            guard maxK >= 1 else { continue }
            let k = Int.random(in: 1...maxK)
            let delta = k * choice.place
            let correct = add ? n + delta : n - delta
            return Draft(
                prompt: add
                    ? "Auf der Tafel liegt \(Self.fmt(n)). Lege \(k) \(choice.name)plättchen DAZU. Welche Zahl liegt jetzt auf der Tafel?"
                    : "Auf der Tafel liegt \(Self.fmt(n)). Nimm \(k) \(choice.name)plättchen WEG. Welche Zahl liegt jetzt auf der Tafel?",
                correct: correct,
                wrongSeeds: [
                    n + (add ? -delta : delta),                // opposite sign trap (bug fix 2026-12-06)
                    n + (add ? choice.place : -choice.place), // only one chip
                    correct + 1_000,
                    correct - 100
                ],
                hint: "Jedes Plättchen steht für seinen Stellenwert — rechne die Spalte um."
            )
        }
        // Fallback: never happened in practice, but keeps the game safe.
        return Draft(
            prompt: "Auf der Tafel liegt \(Self.fmt(n)). Lege 1 Tausenderplättchen DAZU. Welche Zahl liegt jetzt auf der Tafel?",
            correct: n + 1_000,
            wrongSeeds: [n - 1_000, n + 100],
            hint: "Jedes Plättchen steht für seinen Stellenwert — rechne die Spalte um."
        )
    }

    /// Fast-read one-line word problems (Stadion, Bücherei, Zug, Schritte).
    private func sachaufgabeFrage() -> Draft {
        switch Int.random(in: 0..<3) {
        case 0:
            // Stadium: total attendance.
            let a = Int.random(in: 120...650) * 1_000
            let b = Int.random(in: 20...180) * 1_000
            return Draft(
                prompt: "Im Stadion sind \(Self.fmt(a)) Fans. Es kommen noch \(Self.fmt(b)) Fans. Wie viele sind insgesamt da?",
                correct: a + b,
                wrongSeeds: [a - b, a + b + 1_000, a + b - 1_000],
                hint: "„Insgesamt“ heißt: addieren."
            )
        case 1:
            // Library: books remaining.
            let a = Int.random(in: 150...900) * 1_000
            let b = Int.random(in: 25...min(140, a / 1_000 - 1)) * 1_000
            return Draft(
                prompt: "In der Bücherei stehen \(Self.fmt(a)) Kinderbücher. \(Self.fmt(b)) werden entliehen. Wie viele sind noch da?",
                correct: a - b,
                wrongSeeds: [a + b, a - b + 1_000, a - b - 1_000],
                hint: "„Noch da“ heißt: subtrahieren."
            )
        default:
            // Steps over several days.
            let perDay = Int.random(in: 12...65) * 1_000
            let days = Int.random(in: 2...5)
            return Draft(
                prompt: "Lena läuft pro Tag \(Self.fmt(perDay)) Schritte. Wie viele Schritte sind es in \(days) Tagen?",
                correct: perDay * days,
                wrongSeeds: [perDay + days, perDay * (days + 1), perDay * days + 1_000],
                hint: "Tage male Schritte multiplizieren — nicht zusammenkleben!"
            )
        }
    }
}