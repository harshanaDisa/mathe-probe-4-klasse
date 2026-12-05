import Foundation

/// Persists per-topic training stats as JSON in UserDefaults.
final class ProgressStore {

    private let key = "stats"

    private func load() -> [String: TopicStats] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let obj = try? JSONDecoder().decode([String: TopicStats].self, from: data)
        else { return [:] }
        return obj
    }

    private func save(_ obj: [String: TopicStats]) {
        if let data = try? JSONEncoder().encode(obj) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func stats(_ topic: Topic) -> TopicStats {
        load()[topic.id] ?? TopicStats()
    }

    func allStats() -> [String: TopicStats] {
        let obj = load()
        var result: [String: TopicStats] = [:]
        for topic in Topic.allCases { result[topic.id] = obj[topic.id] ?? TopicStats() }
        return result
    }

    /// Records one answered task; updates best streak.
    func record(topic: Topic, correct: Bool, streak: Int) {
        var obj = load()
        var t = obj[topic.id] ?? TopicStats()
        if correct { t.correct += 1 } else { t.wrong += 1 }
        if streak > t.bestStreak { t.bestStreak = streak }
        obj[topic.id] = t
        save(obj)
    }

    /// Records one finished training session for a topic.
    func recordSession(topic: Topic, perfect: Bool) {
        var obj = load()
        var t = obj[topic.id] ?? TopicStats()
        t.sessions += 1
        if perfect { t.perfectSessions += 1 }
        obj[topic.id] = t
        save(obj)
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}