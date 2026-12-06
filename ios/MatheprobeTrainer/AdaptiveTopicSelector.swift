import Foundation

/// Weighted subskill selection for the adaptive layer.
///
/// Base weights follow the Gemini mock-test analysis (chat 2026-12-06):
/// Nachbarzahlen 25, Ziffern sortieren 20, Kopfrechnen Null-Streichen 15,
/// Stellenwerttafel & Plättchen 15, Diagramme 10, Sachaufgaben 10,
/// Auffrischer 5. Telemetry (export accuracy < 75% or median task time > 40 s)
/// adds +10 per matching signal; wrong answers add +25 via `AdaptiveState`.
/// Mastery cooldown halves a weight once the module is stable.
struct AdaptiveTopicSelector {

    static let baseWeights: [AdaptiveSubskill: Int] = [
        .nachbarzahlen: 25,
        .ziffernSortieren: 20,
        .nullStreichen: 15,
        .plaettchenStellentafel: 15,
        .diagramme: 10,
        .textaufgaben: 10,
        .auffrischer: 5,
    ]

    /// Legacy topics whose telemetry reflects each adaptive subskill.
    static let telemetryTopics: [AdaptiveSubskill: [Topic]] = [
        .nachbarzahlen: [.zahlenstrahl],
        .ziffernSortieren: [.stellentafel, .zerlegen],
        .nullStreichen: [.rechenstrich],
        .plaettchenStellentafel: [.plaettchen],
        .diagramme: [.sachaufgaben],
        .textaufgaben: [.sachaufgaben],
        .auffrischer: [.zahlDiktat, .zerlegen, .stellentafel, .zahlenstrahl],
    ]

    struct Weights {
        let weights: [AdaptiveSubskill: Int]
    }

    /// Computes effective weights from telemetry + adaptive state.
    func weights(stats: [String: TopicStats], times: [TaskTimeRecord], adaptive: AdaptiveState) -> [AdaptiveSubskill: Int] {
        var w = Self.baseWeights
        // Telemetry boost from the iPad export / progress store.
        for (sub, topics) in Self.telemetryTopics {
            var correct = 0
            var wrong = 0
            for t in topics {
                correct += stats[t.id]?.correct ?? 0
                wrong += stats[t.id]?.wrong ?? 0
            }
            let total = correct + wrong
            if total > 0 {
                let acc = Double(correct) / Double(total)
                if acc < 0.75 { w[sub, default: 0] += 10 }
            }
            let timesForTopics = times.filter { r in topics.contains { $0.id == r.topicId } }.map(\.seconds)
            if let med = ErrorTagClassifier.median(timesForTopics), med > 40 {
                w[sub, default: 0] += 10
            }
        }
        // Error booster (+25 per wrong answer, persistent until reset).
        for (sub, boost) in adaptive.weightBoosts {
            w[sub, default: 0] += boost
        }
        // Mastery cooldown: halve the weight once the module is stable.
        for (sub, st) in adaptive.subskills where st.masteryCooldown {
            if let cur = w[sub] { w[sub] = max(1, cur / 2) }
        }
        return w
    }

    /// Weighted random pick. `random` in 0..<1 keeps tests deterministic.
    func pick(weights: [AdaptiveSubskill: Int], random: Double) -> AdaptiveSubskill {
        let total = weights.values.reduce(0, +)
        guard total > 0 else { return .auffrischer }
        var threshold = random * Double(total)
        // Stable order: enum case order.
        for sub in AdaptiveSubskill.allCases {
            guard let w = weights[sub], w > 0 else { continue }
            threshold -= Double(w)
            if threshold < 0 { return sub }
        }
        return .auffrischer
    }

    /// Next subskill for one question: a due twin task overrides the weighted mix.
    func nextSubskill(weights: [AdaptiveSubskill: Int], dueTwin: PendingTwin?, random: Double) -> AdaptiveSubskill {
        if let twin = dueTwin { return twin.subskill }
        return pick(weights: weights, random: random)
    }

    /// Convenience for the views: full pipeline in one call.
    func nextSubskill(stats: [String: TopicStats], times: [TaskTimeRecord], adaptive: AdaptiveState, dueTwin: PendingTwin?, random: Double = Double.random(in: 0..<1)) -> AdaptiveSubskill {
        let w = weights(stats: stats, times: times, adaptive: adaptive)
        return nextSubskill(weights: w, dueTwin: dueTwin, random: random)
    }
}