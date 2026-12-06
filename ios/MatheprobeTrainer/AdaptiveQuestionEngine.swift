import Foundation

/// Adaptive mock-test question engine (plan phase 1, 2026-12-06).
///
/// Routes through the shared `MathRunnerQuestionGenerator` seam: legacy topic
/// batches stay untouched, while `topicFilter == nil` (or the Schulprobe-Fokus
/// option) serves weighted adaptive drills from the five mock-test subskills.
/// Every multiple-choice question carries the exact error trap AND a structural
/// near-miss so the child must verify digits instead of pattern-matching.
final class AdaptiveQuestionEngine {

    private let generator = MathRunnerQuestionGenerator()
    private var nextId = 0

    private struct Draft {
        let prompt: String
        let correct: Int
        let wrongSeeds: [Int]
        let hint: String
        let subskill: AdaptiveSubskill
        let meta: [String: String]?
        let topic: Topic
    }

    // MARK: Batch assembly

    /// `topicFilter != nil && !adaptiveFocus` → legacy generator (untouched).
    /// Otherwise weighted adaptive mix; `adaptiveFocus` restricts to the
    /// Schulprobe-Fokus subskills. Due twin tasks override the weighted mix.
    func batch(topicFilter: Topic?, adaptiveFocus: Bool = false, count: Int = 12,
               stats: [String: TopicStats] = [:], times: [TaskTimeRecord] = [],
               adaptiveStore: AdaptiveSkillStore?) -> [RunnerQuestion] {
        if let filter = topicFilter, !adaptiveFocus {
            return generator.batch(topicFilter: filter, count: count)
        }
        let selector = AdaptiveTopicSelector()
        let state = adaptiveStore?.state() ?? AdaptiveState()
        var weights = selector.weights(stats: stats, times: times, adaptive: state)
        if adaptiveFocus {
            for key in Array(weights.keys) where !AdaptiveSubskill.focusCases.contains(key) {
                weights[key] = nil
            }
        }
        var dueTwin = adaptiveStore?.consumeQuestion()
        var out: [RunnerQuestion] = []
        for _ in 0..<count {
            let sub = selector.nextSubskill(weights: weights, dueTwin: dueTwin,
                                            random: Double.random(in: 0..<1))
            dueTwin = nil
            out.append(assemble(makeQuestion(subskill: sub, tier: adaptiveStore?.tier(of: sub) ?? 1)))
        }
        return out
    }

    private func assemble(_ draft: Draft) -> RunnerQuestion {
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
            topicId: draft.topic.id,
            topicTitle: draft.topic.title,
            topicEmoji: draft.topic.emoji,
            prompt: draft.prompt,
            options: options.map { MathRunnerQuestionGenerator.fmt($0) },
            correctLane: lane,
            hint: draft.hint,
            subskillId: draft.subskill.rawValue,
            meta: draft.meta
        )
    }

    private func makeQuestion(subskill: AdaptiveSubskill, tier: Int) -> Draft {
        switch subskill {
        case .nachbarzahlen: return nachbarzahlen(tier: tier)
        case .ziffernSortieren: return ziffernSortieren(tier: tier)
        case .nullStreichen: return nullStreichen(tier: tier)
        case .plaettchenStellentafel: return plaettchen(tier: tier)
        case .diagramme: return diagramme(tier: tier)
        case .textaufgaben:
            return delegateDraft(topic: .sachaufgaben, subskill: .textaufgaben)
        case .auffrischer:
            let refreshers: [Topic] = [.zahlDiktat, .zerlegen, .stellentafel, .zahlenstrahl, .rechenstrich]
            return delegateDraft(topic: refreshers.randomElement()!, subskill: .auffrischer)
        }
    }

    /// Delegates one legacy question into the adaptive mix (subskill stays tagged
    /// for telemetry, but the legacy generator keeps full ownership).
    private func delegateDraft(topic: Topic, subskill: AdaptiveSubskill) -> Draft {
        let q = generator.batch(topicFilter: topic, count: 1)[0]
        let correct = Int(q.options[q.correctLane].replacingOccurrences(of: " ", with: "")) ?? 1
        let wrongs = q.options.enumerated()
            .filter { $0.offset != q.correctLane }
            .compactMap { Int($0.element.replacingOccurrences(of: " ", with: "")) }
        return Draft(prompt: q.prompt, correct: correct, wrongSeeds: wrongs, hint: q.hint,
                     subskill: subskill, meta: nil, topic: topic)
    }

    // MARK: Nachbarzahlen (↔️, 25%)

    /// tier 1: 6-digit without zeros in the first three places, one neighbour kind.
    /// tier 2: zero at ZT or T, left neighbour asked (605 712 / 535 825 style).
    /// tier 3: 9 at the T place (299 410 style) — carry trap.
    private func nachbarzahlen(tier: Int) -> Draft {
        var base = Int.random(in: 100_000...999_999)
        if tier == 1 {
            for _ in 0..<20 {
                let cand = Int.random(in: 100_000...999_999)
                if cand / 100_000 % 10 > 0, cand / 10_000 % 10 > 0, cand / 1_000 % 10 > 0 {
                    base = cand
                    break
                }
            }
        } else if tier >= 2 {
            var chars = Array(String(base))
            let idx = Int.random(in: 2...3)   // ZT or T place
            chars[idx] = "0"
            if let rebuilt = Int(String(chars)), rebuilt >= 100_000 { base = rebuilt }
        }
        if tier >= 3 {
            var chars = Array(String(base))
            chars[3] = "9"
            if let rebuilt = Int(String(chars)), rebuilt >= 100_000 { base = rebuilt }
        }
        let column = tier >= 3 ? 1_000 : (Bool.random() ? 10_000 : 1_000)
        let leftSide = Bool.random()
        let left = (base / column) * column
        let correct = leftSide ? left : left + column
        // Exact traps: dropped leading thousands + neighbour of another column.
        let dropHTandZT = correct % 10_000
        let dropHT = correct % 100_000
        var seeds: [Int] = [dropHTandZT > 0 ? dropHTandZT : dropHT]
        for n in ErrorTagClassifier.neighborValues(base: base) where n.col != column {
            seeds.append(n.left)
            seeds.append(n.right)
        }
        // Structural near-misses: one chip more/less at the asked column.
        seeds.append(correct - column)
        seeds.append(leftSide ? correct + column : correct - column)
        let colName = column == 10_000 ? "Zehntausender" : "Tausender"
        let side = leftSide ? "links" : "rechts"
        return Draft(
            prompt: "Wer ist der Nachbar-\(colName) \(side) von \(MathRunnerQuestionGenerator.fmt(base))?",
            correct: correct,
            wrongSeeds: seeds,
            hint: "Ziehe den Trennstrich hinter die \(colName)-stelle und lies die Spalte \(side) ab.",
            subskill: .nachbarzahlen,
            meta: ["base": String(base), "column": String(column)],
            topic: .zahlenstrahl
        )
    }

    // MARK: Ziffern sortieren (🔢, 20%)

    /// tier 1: 4–5 digits, no zero. tier 2: 6 digits with exactly one zero
    /// (smallest puts 0 in slot 2, largest puts 0 in the last slot).
    /// tier 3: 6 digits + Zusatzbedingung „gerade".
    private func ziffernSortieren(tier: Int) -> Draft {
        var digits: [Int]
        if tier >= 2 {
            digits = Array(1...9).shuffled().prefix(5).map { $0 } + [0]
            digits.shuffle()
        } else {
            digits = Array(1...9).shuffled().prefix(Int.random(in: 4...5)).map { $0 }
        }
        let wantSmallest = tier == 1 ? true : Bool.random()
        let even = tier >= 3
        let asc = { (a: Int, b: Int) in a < b }
        let desc = { (a: Int, b: Int) in a > b }
        let correct = constrainedSort(digits, wantSmallest: wantSmallest, even: even)
            ?? Int(digits.sorted(by: wantSmallest ? asc : desc).map { String($0) }.joined())!
        // Exact trap: zero misplaced (mock-test 123 059 / 953 021 style).
        var zeroTrap = correct
        let sortedNoZero = digits.filter { $0 != 0 }.sorted(by: wantSmallest ? asc : desc)
        if !sortedNoZero.isEmpty {
            let zeroSlot = wantSmallest ? min(3, sortedNoZero.count) : min(4, sortedNoZero.count)
            var withZero = sortedNoZero
            withZero.insert(0, at: zeroSlot)
            if let v = Int(withZero.map { String($0) }.joined()), v > 0, v != correct { zeroTrap = v }
        }
        // Structural near-miss: swap two adjacent digits (same digit set).
        var swapped = digits
        if swapped.count >= 2 {
            let i = Int.random(in: 0..<(swapped.count - 1))
            swapped.swapAt(i, i + 1)
        }
        let swappedValue = Int(swapped.map { String($0) }.joined()) ?? correct
        let sizeWord = digits.count == 6 ? "6-stellige" : digits.count == 5 ? "5-stellige" : "4-stellige"
        let suffix = even ? " und gerade (Endziffer gerade)" : ""
        let grouped = digits.map { String($0) }.joined(separator: " · ")
        return Draft(
            prompt: "Ziffern \(grouped) — welche \(wantSmallest ? "kleinste" : "größte") \(sizeWord) Zahl\(suffix)?",
            correct: correct,
            wrongSeeds: [zeroTrap, swappedValue, correct + 1],
            hint: "Sortiere die Ziffern und achte: die Null sitzt ganz vorne (kleinste) oder ganz hinten (größte).",
            subskill: .ziffernSortieren,
            meta: nil,
            topic: .stellentafel
        )
    }

    /// Smallest/largest arrangement of `digits`; optionally with an even end digit.
    private func constrainedSort(_ digits: [Int], wantSmallest: Bool, even: Bool) -> Int? {
        let asc = { (a: Int, b: Int) in a < b }
        let desc = { (a: Int, b: Int) in a > b }
        let lasts = even ? digits.filter { $0 % 2 == 0 } : digits
        guard !lasts.isEmpty else { return nil }
        var candidates: [Int] = []
        for last in Set(lasts) {
            var rest = digits
            if let idx = rest.firstIndex(of: last) { rest.remove(at: idx) }
            var sortedRest = rest.sorted(by: wantSmallest ? asc : desc)
            if wantSmallest, sortedRest.first == 0, sortedRest.count > 1,
               let nz = sortedRest.firstIndex(where: { $0 > 0 }) {
                sortedRest.swapAt(0, nz)
            }
            if let v = Int((sortedRest + [last]).map { String($0) }.joined()), v > 0 { candidates.append(v) }
        }
        return wantSmallest ? candidates.min() : candidates.max()
    }

    // MARK: Kopfrechnen mit Nullen (0️⃣, 15%)

    /// tier 1: equal zeros, clean quotient (240:60). tier 2: mixed zero counts
    /// (360:60, 3600:60, 27000:30 style). tier 3: placeholder (___ : 60 = 6).
    private func nullStreichen(tier: Int) -> Draft {
        let q = Int.random(in: 2...9)
        let d = Int.random(in: 2...9)
        if tier == 3 {
            let z = Int.random(in: 1...2)
            let n1 = q * d * Int(pow(10.0, Double(z)))
            let n2 = d * Int(pow(10.0, Double(z)))
            if Bool.random() {
                return Draft(
                    prompt: "Welche Zahl fehlt: ___ : \(MathRunnerQuestionGenerator.fmt(n2)) = \(q)?",
                    correct: n1,
                    wrongSeeds: [n1 * 10, n1 / 10 > 0 ? n1 / 10 : n1 * 100, n1 + 10],
                    hint: "Streiche auf beiden Seiten gleich viele Nullen weg — das Ergebnis bleibt gleich.",
                    subskill: .nullStreichen, meta: nil, topic: .rechenstrich
                )
            }
            return Draft(
                prompt: "Welche Zahl fehlt: \(MathRunnerQuestionGenerator.fmt(n1)) : ___ = \(q)?",
                correct: n2,
                wrongSeeds: [n2 * 10, n2 / 10 > 0 ? n2 / 10 : n2 * 100, n2 + 10],
                hint: "Streiche auf beiden Seiten gleich viele Nullen weg — das Ergebnis bleibt gleich.",
                subskill: .nullStreichen, meta: nil, topic: .rechenstrich
            )
        }
        let za = tier == 1 ? 1 : Int.random(in: 1...3)
        let zb = tier == 1 ? 1 : Int.random(in: 1...min(za, 2))
        let n1 = q * d * Int(pow(10.0, Double(za)))
        let n2 = d * Int(pow(10.0, Double(zb)))
        let correct = q * Int(pow(10.0, Double(za - zb)))
        // Exact trap: asymmetric zero-striking (360:60 → 60). Near-miss: ×100.
        return Draft(
            prompt: "\(MathRunnerQuestionGenerator.fmt(n1)) : \(MathRunnerQuestionGenerator.fmt(n2)) = ?",
            correct: correct,
            wrongSeeds: [correct * 10, correct * 100, correct + d],
            hint: "Streiche auf beiden Seiten gleich viele Nullen weg.",
            subskill: .nullStreichen, meta: nil, topic: .rechenstrich
        )
    }

    // MARK: Plättchen & Stellenwerttafel (🟦, 15%)

    /// tier 1: single column add/sub without carry. tier 2: zero column in the
    /// base number. tier 3: zero column + both operations possible.
    private func plaettchen(tier: Int) -> Draft {
        var n = Int.random(in: 100_000...999_999)
        if tier >= 2 {
            var chars = Array(String(n))
            chars[Int.random(in: 1..<chars.count)] = "0"
            if let rebuilt = Int(String(chars)), rebuilt >= 100_000 { n = rebuilt }
        }
        let places: [(place: Int, name: String)] = [
            (10_000, "Zehntausender"), (1_000, "Tausender"), (100, "Hunderter"), (10, "Zehner")
        ]
        for _ in 0..<20 {
            guard let choice = places.randomElement() else { break }
            let digit = (n / choice.place) % 10
            let add = Bool.random()
            let maxK = add ? (9 - digit) : digit
            guard maxK >= 1 else { continue }
            let k = Int.random(in: 1...maxK)
            let delta = k * choice.place
            let correct = add ? n + delta : n - delta
            // Fixed opposite-sign trap (legacy generator bug) + one-chip trap +
            // one-column off-by-one near-miss.
            let opposite = n + (add ? -delta : delta)
            let oneChip = n + (add ? choice.place : -choice.place)
            let offByOne = correct + choice.place
            return Draft(
                prompt: add
                    ? "Auf der Tafel liegt \(MathRunnerQuestionGenerator.fmt(n)). Lege \(k) \(choice.name)plättchen DAZU. Welche Zahl liegt jetzt auf der Tafel?"
                    : "Auf der Tafel liegt \(MathRunnerQuestionGenerator.fmt(n)). Nimm \(k) \(choice.name)plättchen WEG. Welche Zahl liegt jetzt auf der Tafel?",
                correct: correct,
                wrongSeeds: [opposite, oneChip, offByOne, correct - 100],
                hint: "Jedes Plättchen steht für seinen Stellenwert — rechne die Spalte um.",
                subskill: .plaettchenStellentafel, meta: nil, topic: .plaettchen
            )
        }
        return Draft(
            prompt: "Auf der Tafel liegt \(MathRunnerQuestionGenerator.fmt(n)). Lege 1 Tausenderplättchen DAZU. Welche Zahl liegt jetzt auf der Tafel?",
            correct: n + 1_000,
            wrongSeeds: [n - 1_000, n + 100],
            hint: "Jedes Plättchen steht für seinen Stellenwert — rechne die Spalte um.",
            subskill: .plaettchenStellentafel, meta: nil, topic: .plaettchen
        )
    }

    // MARK: Balkendiagramme (📊, 10%)

    /// tier 1: bars on exact tick lines (one line = 10). tier 2: half-step bars
    /// (75, 95, 105). tier 3: difference between two half-step bars.
    private func diagramme(tier: Int) -> Draft {
        let countries = ["Türkei", "Deutschland", "Frankreich", "Italien", "Spanien"]
        if tier >= 3 {
            let midA = Int.random(in: 3...9) * 10 + 5
            let midB = Int.random(in: 2...max(2, midA - 1)) * 10 + 5
            let correct = midA - midB
            return Draft(
                prompt: "Balkendiagramm: Der Balken „\(countries[0])“ endet in der Mitte zwischen \(midA - 5) und \(midA + 5). Der Balken „\(countries[1])“ endet in der Mitte zwischen \(midB - 5) und \(midB + 5). Wie viele Tage liegen zwischen den beiden Balken?",
                correct: correct,
                wrongSeeds: [correct + 5, correct - 5, correct + 10],
                hint: "Jede Mitte ist eine halbe Skalenstufe — ziehe die Werte voneinander ab.",
                subskill: .diagramme, meta: ["step": "10"], topic: .sachaufgaben
            )
        }
        if tier == 2 {
            let mid = Int.random(in: 3...9) * 10 + 5
            return Draft(
                prompt: "Balkendiagramm (1 Strich = 10 Tage): Der Balken „\(countries.randomElement()!)“ endet genau in der Mitte zwischen \(mid - 5) und \(mid + 5). Wie viele Tage zeigt der Balken?",
                correct: mid,
                wrongSeeds: [mid + 5, mid - 5, mid + 10],
                hint: "Mitte zwischen zwei Strichen = eine halbe Stufe (5).",
                subskill: .diagramme, meta: ["step": "10"], topic: .sachaufgaben
            )
        }
        let ticks = Int.random(in: 2...9) * 10
        return Draft(
            prompt: "Balkendiagramm (1 Strich = 10 Tage): Der Balken „\(countries.randomElement()!)“ endet genau auf der \(ticks / 10). Strich-Linie. Wie viele Tage zeigt der Balken?",
            correct: ticks,
            wrongSeeds: [ticks + 10, ticks - 10, ticks + 5],
            hint: "Zähle die Strich-Linien: jede Linie steht für 10.",
            subskill: .diagramme, meta: ["step": "10"], topic: .sachaufgaben
        )
    }
}

extension AdaptiveSkillStore {
    /// Current tier of one subskill (1...3), for the engine.
    func tier(of sub: AdaptiveSubskill) -> Int {
        state().subskills[sub]?.tier ?? 1
    }
}