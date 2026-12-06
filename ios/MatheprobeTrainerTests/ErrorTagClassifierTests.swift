import XCTest
@testable import MatheprobeTrainer

/// Mock-test error patterns from Schulprobe 1.1 (2026-12-06) must be detected
/// deterministically — and near-miss distractors must NOT be mis-tagged.
final class ErrorTagClassifierTests: XCTestCase {

    func testNeighborDropPrefix() {
        // 605 000 answered as 5 000 (leading thousands dropped).
        XCTAssertEqual(ErrorTagClassifier.classifyNeighbor(expected: 605_000, user: 5_000,
                                                           base: 605_712, column: 1_000),
                       .nbDropPrefix)
        // 535 000 answered as 5 000 (HT and ZT dropped).
        XCTAssertEqual(ErrorTagClassifier.classifyNeighbor(expected: 535_000, user: 5_000,
                                                           base: 535_825, column: 1_000),
                       .nbDropPrefix)
        // 610 000 (ends in four zeros) answered as 10 000 (HT dropped).
        XCTAssertEqual(ErrorTagClassifier.classifyNeighbor(expected: 610_000, user: 10_000,
                                                           base: 610_412, column: 10_000),
                       .nbDropPrefix)
        // Remainder 0 must never match a positive user answer.
        XCTAssertNil(ErrorTagClassifier.classifyNeighbor(expected: 610_000, user: 0,
                                                         base: 610_412, column: 10_000))
    }

    func testNeighborWrongColumn() {
        // Nachbar-T asked (535 000); child answered the Nachbar-ZT value 530 000.
        XCTAssertEqual(ErrorTagClassifier.classifyNeighbor(expected: 535_000, user: 530_000,
                                                           base: 535_825, column: 1_000),
                       .nbWrongColumn)
        // Right neighbour of ZT (530 000 + 10 000) is also a wrong-column answer.
        XCTAssertEqual(ErrorTagClassifier.classifyNeighbor(expected: 535_000, user: 540_000,
                                                           base: 535_825, column: 1_000),
                       .nbWrongColumn)
    }

    func testNeighborNearMissIsNotTagged() {
        // Structural near-miss (one chip less at the asked column) is not a
        // known mock-test pattern.
        XCTAssertNil(ErrorTagClassifier.classifyNeighbor(expected: 535_000, user: 534_000,
                                                         base: 535_825, column: 1_000))
    }

    func testDigitZeroMisplaced() {
        // 102 359 answered as 123 059: same digit set, zero moved.
        XCTAssertEqual(ErrorTagClassifier.classifyDigits(expected: 102_359, user: 123_059),
                       .digitZeroMisplaced)
        // 953 210 answered as 953 021.
        XCTAssertEqual(ErrorTagClassifier.classifyDigits(expected: 953_210, user: 953_021),
                       .digitZeroMisplaced)
        // Same digit set but zero stays in place (near-miss distractor): no tag.
        XCTAssertNil(ErrorTagClassifier.classifyDigits(expected: 102_359, user: 102_539))
    }

    func testPlaceValueOffByOne() {
        // 245 164 answered as 244 174: two columns off by exactly ±1.
        XCTAssertEqual(ErrorTagClassifier.classifyCount(expected: 245_164, user: 244_174),
                       .pvCountOffByOne)
        // Single column off by one is the same pattern.
        XCTAssertEqual(ErrorTagClassifier.classifyCount(expected: 245_164, user: 244_164),
                       .pvCountOffByOne)
        // Unrelated wrong answer: no tag.
        XCTAssertNil(ErrorTagClassifier.classifyCount(expected: 245_164, user: 300_000))
    }

    func testMentalZeroAsymmetric() {
        // 360:60 answered as 60 (×10).
        XCTAssertEqual(ErrorTagClassifier.classifyZero(expected: 6, user: 60),
                       .mentalZeroAsymmetric)
        // Over-striking: 60:6 answered as 600 style (÷10).
        XCTAssertEqual(ErrorTagClassifier.classifyZero(expected: 60, user: 6),
                       .mentalZeroAsymmetric)
        XCTAssertNil(ErrorTagClassifier.classifyZero(expected: 6, user: 5))
    }

    func testChartHalfStep() {
        // Bar between 100 and 110 read as 110 instead of 105.
        XCTAssertEqual(ErrorTagClassifier.classifyChart(expected: 105, user: 110, step: 10),
                       .chartHalfStep)
        XCTAssertNil(ErrorTagClassifier.classifyChart(expected: 105, user: 115, step: 10))
    }

    func testDispatchBySubskill() {
        XCTAssertEqual(ErrorTagClassifier.classify(ErrorContext(subskill: .nachbarzahlen,
                                                                expected: 605_000, user: 5_000,
                                                                base: 605_712, column: 1_000)),
                       .nbDropPrefix)
        XCTAssertNil(ErrorTagClassifier.classify(ErrorContext(subskill: .textaufgaben,
                                                              expected: 100, user: 200)))
        XCTAssertNil(ErrorTagClassifier.classify(ErrorContext(subskill: .auffrischer,
                                                              expected: 100, user: 200)))
    }

    func testMedian() {
        XCTAssertNil(ErrorTagClassifier.median([]))
        XCTAssertEqual(ErrorTagClassifier.median([10, 20]), 15.0)
        XCTAssertEqual(ErrorTagClassifier.median([30, 10, 20]), 20.0)
    }
}