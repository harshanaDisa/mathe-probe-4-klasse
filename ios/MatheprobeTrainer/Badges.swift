import Foundation

/// A collectible achievement sticker shown on the badges shelf.
struct KidBadge: Identifiable, Equatable {
    let id: String
    let title: String
    let emoji: String
    let desc: String
}

enum BadgeCatalog {
    static let all: [KidBadge] = [
        KidBadge(id: "first_session", title: "Erster Start", emoji: "🚀",
                 desc: "1 Trainingseinheit geschafft"),
        KidBadge(id: "streak_5", title: "Fünfer-Serie", emoji: "⚡",
                 desc: "5 richtige Antworten hintereinander"),
        KidBadge(id: "streak_10", title: "Zehner-Serie", emoji: "🌟",
                 desc: "10 richtige Antworten hintereinander"),
        KidBadge(id: "perfect_round", title: "Perfekte Runde", emoji: "🏆",
                 desc: "Alle Aufgaben einer Runde richtig"),
        KidBadge(id: "all_topics", title: "Alleskönner", emoji: "🎖️",
                 desc: "Alle 7 Themen mindestens einmal geübt"),
        KidBadge(id: "days_3", title: "Dranbleiber", emoji: "🔥",
                 desc: "3 Tage hintereinander geübt"),
        KidBadge(id: "days_7", title: "Wochen-Held", emoji: "👑",
                 desc: "7 Tage hintereinander geübt"),
        KidBadge(id: "mistake_master", title: "Fehler-Bezwinger", emoji: "🎯",
                 desc: "Fehler-Wiederholung komplett richtig gelöst")
    ]

    static func badge(_ id: String) -> KidBadge? {
        all.first { $0.id == id }
    }
}

enum BadgeEngine {
    /// Badge IDs that apply now but are not yet unlocked for this profile.
    /// Pure function — easy to unit-test.
    static func newlyUnlocked(stats: [String: TopicStats],
                              profile: UserProfile,
                              justFinishedRetryCleanly: Bool = false) -> [String] {
        var candidates: [String] = []

        let totalSessions = stats.values.reduce(0) { $0 + $1.sessions }
        if totalSessions >= 1 { candidates.append("first_session") }
        if stats.values.contains(where: { $0.bestStreak >= 5 }) { candidates.append("streak_5") }
        if stats.values.contains(where: { $0.bestStreak >= 10 }) { candidates.append("streak_10") }
        if stats.values.contains(where: { $0.perfectSessions >= 1 }) { candidates.append("perfect_round") }

        let allTopicsPracticed = Topic.allCases.allSatisfy { topic in
            let s = stats[topic.id] ?? TopicStats()
            return s.correct + s.wrong >= 1
        }
        if allTopicsPracticed { candidates.append("all_topics") }

        if profile.dailyStreak >= 3 { candidates.append("days_3") }
        if profile.dailyStreak >= 7 { candidates.append("days_7") }

        if justFinishedRetryCleanly { candidates.append("mistake_master") }

        return candidates.filter { !profile.unlockedBadges.contains($0) }
    }
}