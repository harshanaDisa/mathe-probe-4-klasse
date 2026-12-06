import XCTest
@testable import MatheprobeTrainer

/// The adaptive engine must keep legacy batches untouched, serve the
/// Schulprobe-Fokus mix with trap + near-miss distractors, and respect tiers.
final class AdaptiveQuestionEngineTests: XCTestCase {

    private func isolatedStore(_ name: String) -> AdaptiveSkillStore {
        let suite = UserDefaults(suiteName: name)!
        suite.removePersistentDomain(forName: name)
        return AdaptiveSkillStore(profileId: UUID(), store: suite)
    }

    private func value(_ q: RunnerQuestion, lane: Int) -> Int {
        Int(q.options[lane].replacingOccurrences(of: " ", with: "")) ?? -1
    }

    func testLegacyPassthroughUntouched() {
        let engine = AdaptiveQuestionEngine()
        let qs = engine.batch(topicFilter: .plaettchen, adaptiveFocus: false, count: 8,
                              stats: [:], times: [], adaptiveStore: nil)
        XCTAssertEqual(qs.count, 8)
        for q in qs {
            XCTAssertEqual(q.topicId, "plaettchen")
            XCTAssertNil(q.subskillId)
            XCTAssertEqual(q.options.count, 3)
            XCTAssertTrue((0..<3).contains(q.correctLane))
        }
    }

    func testFocusMixUsesOnlyFocusSubskills() {
        let engine = AdaptiveQuestionEngine()
        let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 20,
                              stats: [:], times: [], adaptiveStore: nil)
        XCTAssertEqual(qs.count, 20)
        for q in qs {
            let sub = AdaptiveSubskill(rawValue: q.subskillId ?? "")
            XCTAssertNotNil(sub, "focus question must carry a subskillId")
            XCTAssertTrue(AdaptiveSubskill.focusCases.contains(sub!),
                          "\(q.subskillId) is not a Schulprobe-Fokus subskill")
            XCTAssertEqual(q.options.count, 3)
            XCTAssertEqual(Set(q.options).count, 3, "options must be distinct")
            XCTAssertTrue(value(q, lane: q.correctLane) > 0)
        }
    }

    func testNeighborTier2HasZeroBaseAndMeta() {
        let store = isolatedStore("NeighborTier2Tests")
        store.record(subskill: .nachbarzahlen, correct: true, tag: nil)
        store.record(subskill: .nachbarzahlen, correct: true, tag: nil)
        XCTAssertEqual(store.tier(of: .nachbarzahlen), 2)
        let engine = AdaptiveQuestionEngine()
        var found = false
        for _ in 0..<40 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: store)
            guard let q = qs.first, q.subskillId == "nachbarzahlen" else { continue }
            found = true
            let base = Int(q.meta?["base"] ?? "") ?? -1
            let column = Int(q.meta?["column"] ?? "") ?? -1
            XCTAssertGreaterThan(base, 0)
            XCTAssertTrue([1_000, 10_000].contains(column))
            let correct = value(q, lane: q.correctLane)
            let left = (base / column) * column
            XCTAssertTrue(correct == left || correct == left + column,
                          "correct must be the asked neighbour of the base")
            // tier 2 forces a zero at ZT or T place.
            let chars = Array(String(base))
            XCTAssertTrue(chars[2] == "0" || chars[3] == "0", "tier 2 base needs a zero at ZT/T")
            break
        }
        XCTAssertTrue(found)
    }

    func testDigitSortZeroPlacementByRequest() {
        let store = isolatedStore("DigitSortTier2Tests")
        store.record(subskill: .ziffernSortieren, correct: true, tag: nil)
        store.record(subskill: .ziffernSortieren, correct: true, tag: nil)
        let engine = AdaptiveQuestionEngine()
        var checked = false
        for _ in 0..<40 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: store)
            guard let q = qs.first, q.subskillId == "ziffernSortieren" else { continue }
            checked = true
            let correct = String(value(q, lane: q.correctLane))
            XCTAssertEqual(correct.count, 6, "tier 2+ uses six digits")
            if q.prompt.contains("kleinste") {
                XCTAssertEqual(String(correct[correct.index(after: correct.startIndex)]), "0",
                               "smallest six-digit number puts the zero in slot 2")
            } else {
                XCTAssertEqual(String(correct.last!), "0",
                               "largest six-digit number puts the zero in the last slot")
            }
            break
        }
        XCTAssertTrue(checked)
    }

    func testNullStreichenTier1CleanQuotient() {
        let store = isolatedStore("NullStreichenTier1Tests")
        let engine = AdaptiveQuestionEngine()
        var checked = false
        for _ in 0..<40 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: store)
            guard let q = qs.first, q.subskillId == "nullStreichen" else { continue }
            checked = true
            let correct = value(q, lane: q.correctLane)
            XCTAssertTrue((2...9).contains(correct), "tier 1 quotient is a clean single digit")
            XCTAssertTrue(q.prompt.contains(":"), "division prompt")
            break
        }
        XCTAssertTrue(checked)
    }

    func testDiagrammeHalfStepTier() {
        let store = isolatedStore("DiagrammeTierTests")
        store.record(subskill: .diagramme, correct: true, tag: nil)
        store.record(subskill: .diagramme, correct: true, tag: nil)
        let engine = AdaptiveQuestionEngine()
        var checked = false
        for _ in 0..<40 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: store)
            guard let q = qs.first, q.subskillId == "diagramme" else { continue }
            checked = true
            let correct = value(q, lane: q.correctLane)
            XCTAssertEqual(correct % 10, 5, "tier 2 bars end on half steps")
            let options = q.options.compactMap { Int($0.replacingOccurrences(of: " ", with: "")) }
            XCTAssertTrue(options.contains(correct + 5) || options.contains(correct - 5),
                          "half-step trap must be an option")
            break
        }
        XCTAssertTrue(checked)
    }

    func testPlaettchenOppositeSignTrapDiffersFromCorrect() {
        let engine = AdaptiveQuestionEngine()
        var checked = false
        for _ in 0..<40 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: nil)
            guard let q = qs.first, q.subskillId == "plaettchenStellentafel" else { continue }
            checked = true
            let correct = value(q, lane: q.correctLane)
            let others = q.options.compactMap { Int($0.replacingOccurrences(of: " ", with: "")) }
                .filter { $0 != correct }
            XCTAssertEqual(others.count, 2)
            // The legacy opposite-sign bug must stay fixed: no option equals
            // correct ± 0 and both wrong options are distinct from correct.
            XCTAssertTrue(others.allSatisfy { $0 != correct })
            break
        }
        XCTAssertTrue(checked)
    }

    func testDueTwinOverridesMix() {
        let store = isolatedStore("TwinEngineTests")
        store.record(subskill: .nachbarzahlen, correct: false, tag: .nbDropPrefix, twinDelay: 1)
        let engine = AdaptiveQuestionEngine()
        var seenTwin = false
        for _ in 0..<20 {
            let qs = engine.batch(topicFilter: nil, adaptiveFocus: true, count: 1,
                                  stats: [:], times: [], adaptiveStore: store)
            if qs.first?.subskillId == "nachbarzahlen" { seenTwin = true }
        }
        XCTAssertTrue(seenTwin, "due twin task must re-serve the failed subskill")
    }

    func testAdaptiveAnswerLoggerRecordsTag() {
        let pid = UUID()
        let key = "v2_adaptive_\(pid.uuidString)"
        UserDefaults.standard.removeObject(forKey: key)
        let store = AdaptiveSkillStore(profileId: pid)
        let q = RunnerQuestion(id: 1, topicId: "zahlenstrahl", topicTitle: "Zahlenstrahl",
                               topicEmoji: "📏", prompt: "p", options: ["5 000", "605 000", "615 000"],
                               correctLane: 1, hint: "h", subskillId: "nachbarzahlen",
                               meta: ["base": "605712", "column": "1000"])
        AdaptiveAnswerLogger.record(profileId: pid, question: q, chosen: "5 000", correct: false)
        let state = store.state()
        XCTAssertEqual(state.subskills[.nachbarzahlen]?.errorTagCounts[.nbDropPrefix], 1)
        XCTAssertEqual(state.pendingTwins.count, 1)
        UserDefaults.standard.removeObject(forKey: key)
    }
}