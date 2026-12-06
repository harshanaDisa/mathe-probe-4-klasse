import XCTest
@testable import MatheprobeTrainer

/// Weighted subskill selection: base mix, telemetry boost, error booster,
/// mastery cooldown and the 2–3 question twin-task override.
final class AdaptiveTopicSelectorTests: XCTestCase {

    private func stats(_ pairs: [(String, Int, Int)]) -> [String: TopicStats] {
        var obj: [String: TopicStats] = [:]
        for (id, c, w) in pairs {
            var t = TopicStats()
            t.correct = c
            t.wrong = w
            obj[id] = t
        }
        return obj
    }

    func testBaseWeights() {
        let w = AdaptiveTopicSelector.baseWeights
        XCTAssertEqual(w[.nachbarzahlen], 25)
        XCTAssertEqual(w[.ziffernSortieren], 20)
        XCTAssertEqual(w[.nullStreichen], 15)
        XCTAssertEqual(w[.plaettchenStellentafel], 15)
        XCTAssertEqual(w[.diagramme], 10)
        XCTAssertEqual(w[.textaufgaben], 10)
        XCTAssertEqual(w[.auffrischer], 5)
    }

    func testTelemetryBoostForWeakTopic() {
        let selector = AdaptiveTopicSelector()
        // zahlenstrahl 24/36 = 67% < 75% → nachbarzahlen +10.
        let w = selector.weights(stats: stats([("zahlenstrahl", 24, 12)]), times: [],
                                 adaptive: AdaptiveState())
        XCTAssertEqual(w[.nachbarzahlen], 35)
        // plaettchen 35/51 = 69% < 75% → plaettchen subskill +10.
        let w2 = selector.weights(stats: stats([("plaettchen", 35, 16)]), times: [],
                                  adaptive: AdaptiveState())
        XCTAssertEqual(w2[.plaettchenStellentafel], 25)
    }

    func testSlowTopicBoost() {
        let selector = AdaptiveTopicSelector()
        let times = [TaskTimeRecord(topicId: "zahlenstrahl", answeredAt: Date(), seconds: 42),
                     TaskTimeRecord(topicId: "zahlenstrahl", answeredAt: Date(), seconds: 45)]
        let w = selector.weights(stats: stats([("zahlenstrahl", 30, 6)]), times: times,
                                 adaptive: AdaptiveState())
        // Accuracy fine (83%), median 43.5 s > 40 s → +10 only.
        XCTAssertEqual(w[.nachbarzahlen], 35)
    }

    func testErrorBoosterAndCooldown() {
        let selector = AdaptiveTopicSelector()
        var adaptive = AdaptiveState()
        adaptive.weightBoosts[.nachbarzahlen] = 25
        var st = AdaptiveSubskillState()
        st.masteryCooldown = true
        adaptive.subskills[.nachbarzahlen] = st
        let w = selector.weights(stats: [:], times: [], adaptive: adaptive)
        // 25 base + 25 boost = 50, cooldown halves → 25.
        XCTAssertEqual(w[.nachbarzahlen], 25)
    }

    func testDeterministicPick() {
        let selector = AdaptiveTopicSelector()
        let w: [AdaptiveSubskill: Int] = [.nachbarzahlen: 100]
        XCTAssertEqual(selector.pick(weights: w, random: 0.0), .nachbarzahlen)
        XCTAssertEqual(selector.pick(weights: w, random: 0.99), .nachbarzahlen)
        let split: [AdaptiveSubskill: Int] = [.nachbarzahlen: 50, .auffrischer: 50]
        XCTAssertEqual(selector.pick(weights: split, random: 0.25), .nachbarzahlen)
        XCTAssertEqual(selector.pick(weights: split, random: 0.75), .auffrischer)
    }

    func testTwinOverridesWeightedMix() {
        let selector = AdaptiveTopicSelector()
        let w: [AdaptiveSubskill: Int] = [.nachbarzahlen: 100]
        let twin = PendingTwin(tag: .chartHalfStep, subskill: .diagramme, delay: 0)
        XCTAssertEqual(selector.nextSubskill(weights: w, dueTwin: twin, random: 0.0),
                       .diagramme)
    }

    func testTwinQueueCapAndDedupe() {
        let suite = UserDefaults(suiteName: "AdaptiveTopicSelectorTests")!
        suite.removePersistentDomain(forName: "AdaptiveTopicSelectorTests")
        let store = AdaptiveSkillStore(profileId: UUID(), store: suite)
        store.record(subskill: .nachbarzahlen, correct: false, tag: .nbDropPrefix, twinDelay: 2)
        store.record(subskill: .nachbarzahlen, correct: false, tag: .nbDropPrefix, twinDelay: 2)
        store.record(subskill: .ziffernSortieren, correct: false, tag: .digitZeroMisplaced, twinDelay: 2)
        store.record(subskill: .nullStreichen, correct: false, tag: .mentalZeroAsymmetric, twinDelay: 2)
        // Dedupe by tag + cap at 2 pending twins.
        XCTAssertEqual(store.state().pendingTwins.count, 2)
        // Delay 2 → due on the second consume.
        XCTAssertNil(store.consumeQuestion())
        XCTAssertNotNil(store.consumeQuestion())
        XCTAssertEqual(store.state().pendingTwins.count, 1)
    }

    func testTierPromotionDemotionAndCooldown() {
        let suite = UserDefaults(suiteName: "AdaptiveTierTests")!
        suite.removePersistentDomain(forName: "AdaptiveTierTests")
        let store = AdaptiveSkillStore(profileId: UUID(), store: suite)
        XCTAssertEqual(store.tier(of: .nachbarzahlen), 1)
        store.record(subskill: .nachbarzahlen, correct: true, tag: nil)
        XCTAssertEqual(store.tier(of: .nachbarzahlen), 1)
        store.record(subskill: .nachbarzahlen, correct: true, tag: nil)
        XCTAssertEqual(store.tier(of: .nachbarzahlen), 2)   // promote after 2 in a row
        store.record(subskill: .nachbarzahlen, correct: true, tag: nil)
        XCTAssertTrue(store.state().subskills[.nachbarzahlen]?.masteryCooldown ?? false)
        store.record(subskill: .nachbarzahlen, correct: false, tag: nil)
        XCTAssertEqual(store.tier(of: .nachbarzahlen), 2)   // demote one tier on wrong
        XCTAssertFalse(store.state().subskills[.nachbarzahlen]?.masteryCooldown ?? true)
    }
}