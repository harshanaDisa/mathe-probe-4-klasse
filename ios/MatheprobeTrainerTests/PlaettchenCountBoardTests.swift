import XCTest
@testable import MatheprobeTrainer

/// Phase 2 tap-to-count board: deterministic, in-bounds, irregular (never a
/// neat grid) dot scatter with 5–9 dots per column.
final class PlaettchenCountBoardTests: XCTestCase {

    func testColumnCountsFiveToNineDeterministic() {
        let a = PlaettchenCountBoard.columnCounts(seed: 42)
        let b = PlaettchenCountBoard.columnCounts(seed: 42)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, 6)
        for n in a { XCTAssertTrue((5...9).contains(n), "column must hold 5–9 dots") }
        XCTAssertNotEqual(a, PlaettchenCountBoard.columnCounts(seed: 43))
    }

    func testDotPositionsInBoundsScatterAndNoOverlap() {
        let count = 9
        let cell = PlaettchenCountBoard.cell
        let p = PlaettchenCountBoard.dotPositions(column: 2, count: count, seed: 5, cell: cell)
        XCTAssertEqual(p.count, count)
        XCTAssertEqual(p, PlaettchenCountBoard.dotPositions(column: 2, count: count, seed: 5, cell: cell))
        let half = PlaettchenCountBoard.dotSize / 2
        for pt in p {
            XCTAssertGreaterThanOrEqual(pt.x, half)
            XCTAssertLessThanOrEqual(pt.x, cell.width - half)
            XCTAssertGreaterThanOrEqual(pt.y, half)
            XCTAssertLessThanOrEqual(pt.y, cell.height - half)
        }
        // A neat 2×3 / 2×4 grid would stack dots into shared rows; a scatter
        // keeps the rows distinct.
        let rowBuckets = Set(p.map { Int($0.y / 10) })
        XCTAssertGreaterThanOrEqual(rowBuckets.count, 5, "dots must not sit in neat rows")
        // No overlapping dots.
        for i in 0..<p.count {
            for j in i + 1..<p.count {
                let dx = p[i].x - p[j].x
                let dy = p[i].y - p[j].y
                let d = sqrt(dx * dx + dy * dy)
                XCTAssertGreaterThan(d, PlaettchenCountBoard.dotSize,
                                     "dots must stay tappable apart")
            }
        }
    }
}