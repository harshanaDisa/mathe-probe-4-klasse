import Foundation

/// One answered task with the seconds the child spent on it.
struct TaskTimeRecord: Codable {
    let topicId: String
    let answeredAt: Date
    let seconds: Int
}

/// Persists per-topic training stats as JSON, scoped to one child profile
/// (UserDefaults key `v2_stats_<uuid>`). Delegates storage to ProfileStore.
final class ProgressStore {

    private let profileId: UUID
    private let store: ProfileStore

    init(profileId: UUID, store: ProfileStore = .shared) {
        self.profileId = profileId
        self.store = store
    }

    private func load() -> [String: TopicStats] {
        store.stats(for: profileId)
    }

    private func save(_ obj: [String: TopicStats]) {
        store.saveStats(obj, for: profileId)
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

    /// Records how long one task took (from display until submit).
    func recordTaskTime(topic: Topic, seconds: Int) {
        var list = store.taskTimes(for: profileId)
        list.append(TaskTimeRecord(topicId: topic.id, answeredAt: Date(), seconds: seconds))
        store.saveTaskTimes(list, for: profileId)
    }

    /// All recorded task times for this child (oldest first).
    func taskTimes() -> [TaskTimeRecord] {
        store.taskTimes(for: profileId)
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
        store.resetStats(for: profileId)
        store.resetTaskTimes(for: profileId)
    }
}