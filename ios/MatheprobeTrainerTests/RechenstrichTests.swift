import XCTest
@testable import MatheprobeTrainer

final class RechenstrichTests: XCTestCase {

    func testGeneratedStepsArePositiveAndMatchExpectedAnswers() throws {
        let generator = TaskGenerator()
        var boundaryCases = 0

        for _ in 0..<10_000 {
            let task = generator.generate(topic: .rechenstrich)
            XCTAssertEqual(task.details.count, 2)
            XCTAssertEqual(task.expected.count, task.slotLabels.count)

            let header = task.details[0]
            let entries = task.details[1].components(separatedBy: "  →  ")
            XCTAssertEqual(entries.count, 1 + task.expected.count * 2)
            guard entries.count == 1 + task.expected.count * 2 else { continue }

            var value = try XCTUnwrap(Int(entries[0]))
            for index in task.expected.indices {
                let step = entries[1 + index * 2]
                XCTAssertTrue(step.hasPrefix("+"))
                guard step.hasPrefix("+"),
                      let increment = Int(step.dropFirst()) else { continue }

                XCTAssertGreaterThan(increment, 0)
                XCTAssertEqual(entries[2 + index * 2], "?")
                value += increment
                XCTAssertEqual(try XCTUnwrap(Int(task.expected[index])), value)
            }

            if header.contains(" + ? = ") {
                let parts = header.components(separatedBy: " + ? = ")
                XCTAssertEqual(parts.count, 2)
                guard parts.count == 2 else { continue }
                let start = try XCTUnwrap(Int(parts[0]))
                let target = try XCTUnwrap(Int(parts[1]))
                XCTAssertEqual(start, try XCTUnwrap(Int(entries[0])))
                XCTAssertEqual(value, target)
                if (901...999).contains(start) { boundaryCases += 1 }
            } else {
                let parts = header.components(separatedBy: " + ")
                XCTAssertEqual(parts.count, 2)
                guard parts.count == 2 else { continue }
                XCTAssertEqual(value, try XCTUnwrap(Int(parts[0])) + XCTUnwrap(Int(parts[1])))
            }
        }

        XCTAssertGreaterThan(boundaryCases, 0)
    }

    func testRechenstrichAnswersAndLargeSolutionFormatting() {
        let task = Task(
            topic: .rechenstrich,
            prompt: "Schrittweise rechnen",
            kind: .slots,
            slotLabels: ["Zwischenstand 1", "Zwischenstand 2", "Zwischenstand 3"],
            expected: ["758", "1000", "12345"]
        )

        let result = AnswerChecker.check(task: task, answers: ["758", "1000", "12345"])

        XCTAssertTrue(result.correct)
        XCTAssertEqual(result.solution, ["758", "1 000", "12 345"])
    }
}
