import Foundation

/// Error patterns observed in the Schulprobe 1.1 mock test (2026-12-06).
///
/// Each tag maps one concrete child mistake to a deterministic detection rule so
/// the adaptive layer can target drills at the real weak spots instead of
/// guessing. Pure and side-effect free — unit tested in `ErrorTagClassifierTests`.
enum ErrorTag: String, Codable, CaseIterable, Identifiable {
    /// Dropped leading thousands, e.g. 605 000 answered as 5 000.
    case nbDropPrefix = "ERR_NB_DROP_PREFIX"
    /// Answered the neighbour of another column, e.g. 530 000 instead of 535 000 (Nachbar-T).
    case nbWrongColumn = "ERR_NB_WRONG_COLUMN"
    /// Correct digit set but the zero was misplaced, e.g. 123 059 instead of 102 359.
    case digitZeroMisplaced = "ERR_DIGIT_ZERO_MISPLACED"
    /// Exactly one (or two, after a swap) place-value column off by ±1, e.g. 244 174 instead of 245 164.
    case pvCountOffByOne = "ERR_PV_COUNT_OFF_BY_ONE"
    /// Zero-striking asymmetry in mental division, e.g. 360:60 answered as 60.
    case mentalZeroAsymmetric = "ERR_MENTAL_ZERO_ASYMMETRIC"
    /// Bar read on a half step between two tick marks, e.g. 110 instead of 105.
    case chartHalfStep = "ERR_CHART_HALF_STEP"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nbDropPrefix: return "Anfangszahlen verloren"
        case .nbWrongColumn: return "Falsche Spalte beim Nachbarn"
        case .digitZeroMisplaced: return "Null an falscher Stelle"
        case .pvCountOffByOne: return "Eine Spalte um 1 zu viel/wenig"
        case .mentalZeroAsymmetric: return "Nullen beim Kopfrechnen falsch"
        case .chartHalfStep: return "Balken auf halber Skala gelesen"
        }
    }
}

/// Adaptive mock-test subskills. Independent from the legacy `Topic` enum so the
/// adaptive layer stays additive (Models.swift stays untouched).
enum AdaptiveSubskill: String, Codable, CaseIterable, Identifiable {
    case nachbarzahlen
    case ziffernSortieren
    case nullStreichen
    case plaettchenStellentafel
    case diagramme
    case textaufgaben
    case auffrischer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nachbarzahlen: return "Nachbarzahlen"
        case .ziffernSortieren: return "Ziffern sortieren"
        case .nullStreichen: return "Kopfrechnen mit Nullen"
        case .plaettchenStellentafel: return "Plättchen & Stellenwerttafel"
        case .diagramme: return "Balkendiagramme"
        case .textaufgaben: return "Sachaufgaben"
        case .auffrischer: return "Auffrischer"
        }
    }

    var emoji: String {
        switch self {
        case .nachbarzahlen: return "↔️"
        case .ziffernSortieren: return "🔢"
        case .nullStreichen: return "0️⃣"
        case .plaettchenStellentafel: return "🟦"
        case .diagramme: return "📊"
        case .textaufgaben: return "📚"
        case .auffrischer: return "🔁"
        }
    }

    /// Schulprobe-Fokus mix excludes delegation-only subskills.
    static var focusCases: [AdaptiveSubskill] {
        [.nachbarzahlen, .ziffernSortieren, .nullStreichen, .plaettchenStellentafel, .diagramme]
    }
}

/// Everything the classifier needs for one answered task.
struct ErrorContext {
    let subskill: AdaptiveSubskill
    let expected: Int
    let user: Int
    /// Bar-chart tick step (default 10 for the Lernzettel diagrams).
    var step: Int = 10
    /// Neighbour-question helpers: base number and the asked column's place value.
    var base: Int? = nil
    var column: Int? = nil
}

/// Deterministic mistake detection for the mock-test error patterns.
/// Returns nil when the answer does not match a known pattern.
enum ErrorTagClassifier {

    /// Digit multiset of a non-negative number, e.g. 102359 → ["0","1","2","3","5","9"].
    static func digits(_ n: Int) -> [String] {
        guard n >= 0 else { return [] }
        return String(n).map(String.init)
    }

    /// Median of a sample; nil when empty.
    static func median(_ xs: [Int]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let sorted = xs.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return Double(sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return Double(sorted[mid])
    }

    static func classify(_ ctx: ErrorContext) -> ErrorTag? {
        switch ctx.subskill {
        case .nachbarzahlen:
            return classifyNeighbor(expected: ctx.expected, user: ctx.user,
                                    base: ctx.base, column: ctx.column)
        case .ziffernSortieren:
            return classifyDigits(expected: ctx.expected, user: ctx.user)
        case .nullStreichen:
            return classifyZero(expected: ctx.expected, user: ctx.user)
        case .plaettchenStellentafel:
            return classifyCount(expected: ctx.expected, user: ctx.user)
        case .diagramme:
            return classifyChart(expected: ctx.expected, user: ctx.user, step: ctx.step)
        case .textaufgaben, .auffrischer:
            return nil
        }
    }

    // MARK: Rules

    /// Left/right neighbour values of HT, ZT and T for a base number.
    static func neighborValues(base: Int) -> [(col: Int, left: Int, right: Int)] {
        [100_000, 10_000, 1_000].map { c in (c, (base / c) * c, (base / c) * c + c) }
    }

    /// 605 000 → 5 000 (leading thousands dropped) or the neighbour of another column.
    static func classifyNeighbor(expected: Int, user: Int, base: Int?, column: Int?) -> ErrorTag? {
        guard user != expected, user > 0, expected > 0 else { return nil }
        // Leading thousands dropped. Both remainders are guarded with user > 0
        // so a remainder of 0 (expected ending in four zeros, e.g. 610 000 for
        // Nachbar-ZT) can never match a positive user answer.
        let dropHTandZT = expected % 10_000
        let dropHT = expected % 100_000
        if dropHTandZT > 0, user == dropHTandZT { return .nbDropPrefix }
        if dropHT > 0, user == dropHT { return .nbDropPrefix }
        // Neighbour of another column: match against the precomputed neighbour
        // values of HT, ZT and T for the same base number.
        if let base, let column {
            for n in neighborValues(base: base) where n.col != column {
                if user == n.left || user == n.right { return .nbWrongColumn }
            }
        }
        return nil
    }

    /// Correct digit set but a misplaced zero (102 359 → 123 059).
    static func classifyDigits(expected: Int, user: Int) -> ErrorTag? {
        guard user != expected, user > 0, expected > 0 else { return nil }
        let a = digits(expected)
        let b = digits(user)
        // Same digit multiset (order-free): 102 359 vs 123 059.
        guard a.count == b.count, a.sorted() == b.sorted() else { return nil }
        // The zero must actually move: a plain digit swap (102 539 for 102 359)
        // keeps the zero in place and is a near-miss distractor, not this pattern.
        guard let za = a.firstIndex(of: "0"), let zb = b.firstIndex(of: "0"), za != zb else { return nil }
        return .digitZeroMisplaced
    }

    /// One (or, after a column swap, two) place-value column off by exactly ±1.
    static func classifyCount(expected: Int, user: Int) -> ErrorTag? {
        guard user != expected, user > 0, expected > 0 else { return nil }
        let a = digits(expected)
        let b = digits(user)
        guard a.count == b.count else { return nil }
        var diffs: [Int] = []
        for i in 0..<a.count where a[i] != b[i] {
            guard let da = Int(a[i]), let db = Int(b[i]) else { return nil }
            diffs.append(abs(da - db))
        }
        guard !diffs.isEmpty, diffs.count <= 2, diffs.allSatisfy({ $0 == 1 }) else { return nil }
        return .pvCountOffByOne
    }

    /// Zero-striking asymmetry: 360:60 → 60 (×10) or 60:6 → 600 style over-striking (÷10).
    static func classifyZero(expected: Int, user: Int) -> ErrorTag? {
        guard user != expected, user > 0, expected > 0 else { return nil }
        if user == expected * 10 { return .mentalZeroAsymmetric }
        if expected % 10 == 0, user * 10 == expected { return .mentalZeroAsymmetric }
        return nil
    }

    /// Bar read exactly between two tick marks (105 read as 110 or 100).
    static func classifyChart(expected: Int, user: Int, step: Int) -> ErrorTag? {
        guard user != expected, step > 0 else { return nil }
        guard abs(user - expected) == step / 2 else { return nil }
        return .chartHalfStep
    }
}