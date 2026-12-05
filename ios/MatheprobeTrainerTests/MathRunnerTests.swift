import XCTest
@testable import MatheprobeTrainer

final class MathRunnerTests: XCTestCase {

    func testThousandsFormattingPreservesGroupOrder() {
        XCTAssertEqual(MathRunnerQuestionGenerator.fmt(0), "0")
        XCTAssertEqual(MathRunnerQuestionGenerator.fmt(999), "999")
        XCTAssertEqual(MathRunnerQuestionGenerator.fmt(1_000), "1 000")
        XCTAssertEqual(MathRunnerQuestionGenerator.fmt(10_000), "10 000")
        XCTAssertEqual(MathRunnerQuestionGenerator.fmt(305_020), "305 020")
    }

    func testBatchGeneratesThreeDistinctOptionsPerTopic() {
        let generator = MathRunnerQuestionGenerator()
        for topic in Topic.allCases {
            let batch = generator.batch(topicFilter: topic, count: 6)
            XCTAssertEqual(batch.count, 6)
            for question in batch {
                XCTAssertEqual(question.topicId, topic.id)
                XCTAssertEqual(question.options.count, 3)
                XCTAssertEqual(Set(question.options).count, 3)
                XCTAssertTrue((0...2).contains(question.correctLane))
            }
        }
    }

    func testBundledMathRunnerAssetsExist() {
        XCTAssertNotNil(Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "MathRunner"))
        XCTAssertNotNil(Bundle.main.url(forResource: "game", withExtension: "js", subdirectory: "MathRunner"))
        XCTAssertNotNil(Bundle.main.url(forResource: "three.min", withExtension: "js", subdirectory: "MathRunner"))
    }
}
