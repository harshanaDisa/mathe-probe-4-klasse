import Foundation

/// One scheduled "twin task": the same error type with new numbers, inserted
/// 2–3 questions later (plan: gemini chat 2026-12-06, adaptive engine).
struct PendingTwin: Codable {
    let tag: ErrorTag
    let subskill: AdaptiveSubskill
    /// Questions remaining until the twin becomes due.
    var delay: Int
}

/// Per-subskill adaptive state: difficulty tier, streak, error counts, cooldown.
struct AdaptiveSubskillState: Codable {
    var tier: Int = 1
    var consecutiveCorrect: Int = 0
    var errorTagCounts: [ErrorTag: Int] = [:]
    /// True once the child answered 3 in a row at tier 2/3 — weight gets halved.
    var masteryCooldown: Bool = false
}

/// Whole adaptive layer state for one profile (UserDefaults `v2_adaptive_<uuid>`).
struct AdaptiveState: Codable {
    var subskills: [AdaptiveSubskill: AdaptiveSubskillState] = [:]
    /// Transient +25 weight boosts triggered by wrong answers.
    var weightBoosts: [AdaptiveSubskill: Int] = [:]
    var pendingTwins: [PendingTwin] = []
}

/// Persists the adaptive layer per child profile. Additive: never touches the
/// legacy stats keys (`v2_stats_*`, `v2_tasktimes_*`).
final class AdaptiveSkillStore {

    private let profileId: UUID
    private let store: UserDefaults

    init(profileId: UUID, store: UserDefaults = .standard) {
        self.profileId = profileId
        self.store = store
    }

    private var key: String { "v2_adaptive_\(profileId.uuidString)" }

    func state() -> AdaptiveState {
        guard let data = store.data(forKey: key),
              let obj = try? JSONDecoder().decode(AdaptiveState.self, from: data) else {
            return AdaptiveState()
        }
        return obj
    }

    func save(_ s: AdaptiveState) {
        if let data = try? JSONEncoder().encode(s) {
            store.set(data, forKey: key)
        }
    }

    private func state(_ sub: AdaptiveSubskill) -> AdaptiveSubskillState {
        state().subskills[sub] ?? AdaptiveSubskillState()
    }

    /// Records one answered adaptive question.
    /// - correct: streak +1; promote (+1 tier) after 2 in a row; mastery cooldown
    ///   after 3 in a row at tier 2/3.
    /// - wrong: demote (−1 tier), reset streak, +25 weight boost for the
    ///   subskill, schedule a twin task 2–3 questions later.
    /// - twinDelay: override for deterministic tests (nil → random 2...3).
    @discardableResult
    func record(subskill: AdaptiveSubskill, correct: Bool, tag: ErrorTag?, twinDelay: Int? = nil) -> AdaptiveState {
        var s = state()
        var st = s.subskills[subskill] ?? AdaptiveSubskillState()
        if correct {
            st.consecutiveCorrect += 1
            if st.tier < 3, st.consecutiveCorrect >= 2 {
                st.tier += 1
            }
            if st.tier >= 2, st.consecutiveCorrect >= 3 {
                st.masteryCooldown = true
            }
        } else {
            st.tier = max(1, st.tier - 1)
            st.consecutiveCorrect = 0
            st.masteryCooldown = false
            s.weightBoosts[subskill, default: 0] += 25
            if let tag {
                st.errorTagCounts[tag, default: 0] += 1
                // Dedupe by ErrorTag and cap the queue at 2 pending twins so a
                // rough patch cannot flood a whole MatheCraft session.
                s.pendingTwins.removeAll { $0.tag == tag }
                s.pendingTwins.append(PendingTwin(tag: tag, subskill: subskill, delay: twinDelay ?? Int.random(in: 2...3)))
                if s.pendingTwins.count > 2 { s.pendingTwins = Array(s.pendingTwins.suffix(2)) }
            }
        }
        s.subskills[subskill] = st
        save(s)
        return s
    }

    /// Called once per question shown: decrements twin delays and returns the
    /// first twin that became due (removing it from the queue).
    func consumeQuestion() -> PendingTwin? {
        var s = state()
        guard !s.pendingTwins.isEmpty else { return nil }
        var due: PendingTwin? = nil
        s.pendingTwins = s.pendingTwins.compactMap { twin in
            var t = twin
            t.delay -= 1
            if t.delay <= 0 {
                // Serve one twin per question; the rest stay due (delay 0)
                // for the next question instead of being dropped.
                if due == nil { due = t; return nil }
                t.delay = 0
                return t
            }
            return t
        }
        save(s)
        return due
    }

    func reset() {
        store.removeObject(forKey: key)
    }
}

/// Bridges a game answer (JS bridge or native runner) into the adaptive layer.
/// Additive: called after the legacy progress recording, never replaces it.
enum AdaptiveAnswerLogger {

    /// Records one answered `RunnerQuestion` when it carries an adaptive subskill.
    static func record(profileId: UUID?, question: RunnerQuestion, chosen: String?, correct: Bool) {
        guard let profileId, let subId = question.subskillId,
              let sub = AdaptiveSubskill(rawValue: subId) else { return }
        let expected = Int(question.options[question.correctLane].replacingOccurrences(of: " ", with: "")) ?? -1
        let user = Int((chosen ?? "").replacingOccurrences(of: " ", with: "")) ?? -1
        var ctx = ErrorContext(subskill: sub, expected: expected, user: max(user, 0))
        if let meta = question.meta {
            ctx.step = Int(meta["step"] ?? "") ?? ctx.step
            ctx.base = Int(meta["base"] ?? "")
            ctx.column = Int(meta["column"] ?? "")
        }
        let tag = ErrorTagClassifier.classify(ctx)
        AdaptiveSkillStore(profileId: profileId).record(subskill: sub, correct: correct, tag: tag)
    }
}