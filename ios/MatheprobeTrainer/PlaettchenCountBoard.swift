import SwiftUI

/// splitmix64 — deterministic scatter so a task always shows the same board.
struct SeededIntGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Phase 2 repair widget #3 (`ERR_PV_COUNT_OFF_BY_ONE`): Tap-to-Count
/// Plättchen board. Six place-value columns (HT ZT T H Z E), each holding
/// 5–9 dots scattered as slightly irregular, dice-like clusters (golden-angle
/// spiral + jitter) — never neat 2×3 / 2×4 grids, so the child must actually
/// tap-count like on paper. Tapping a dot stamps the running count
/// (1, 2, 3 …) to enforce physical counting before typing the answer.
struct PlaettchenCountBoard: View {
    let theme: TopicTheme
    let seed: Int

    static let columnLabels = ["HT", "ZT", "T", "H", "Z", "E"]
    static let cell = CGSize(width: 84, height: 170)
    static let dotSize: CGFloat = 22

    @State private var tapped: [[Int]] = []

    /// 5–9 dots per column, deterministic from the seed.
    static func columnCounts(seed: Int) -> [Int] {
        var rng = SeededIntGenerator(seed: UInt64(seed &* 977 &+ 13))
        return (0..<columnLabels.count).map { _ in 5 + Int(rng.next() % 5) }
    }

    /// Golden-angle spiral + per-dot jitter: irregular cluster, never a grid.
    static func dotPositions(column: Int, count: Int, seed: Int, cell: CGSize) -> [CGPoint] {
        let mixed = seed &* 977 &+ column &* 131 &+ 7
        var rng = SeededIntGenerator(seed: UInt64(bitPattern: Int64(mixed)))
        // Seeded rejection sampling: irregular, dice-like scatter that never
        // overlaps and never forms neat rows/columns.
        let minX = dotSize / 2 + 2
        let maxX = cell.width - dotSize / 2 - 2
        let minY = dotSize / 2 + 2
        let maxY = cell.height - dotSize / 2 - 2
        let minDist = dotSize + 6
        var out: [CGPoint] = []
        var attempts = 0
        while out.count < count && attempts < 400 {
            attempts += 1
            let x = minX + CGFloat(Double(rng.next() % 1000) / 1000) * CGFloat(maxX - minX)
            let y = minY + CGFloat(Double(rng.next() % 1000) / 1000) * CGFloat(maxY - minY)
            let p = CGPoint(x: x, y: y)
            var ok = true
            for q in out {
                let dx = p.x - q.x
                let dy = p.y - q.y
                if dx * dx + dy * dy < minDist * minDist { ok = false; break }
            }
            if ok { out.append(p) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tippe jedes Plättchen an und zähle laut mit — 1, 2, 3 …")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<PlaettchenCountBoard.columnLabels.count, id: \.self) { col in
                        columnView(col)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(theme.border, lineWidth: theme.borderWidth)
        )
    }

    private func columnView(_ col: Int) -> some View {
        let count = PlaettchenCountBoard.columnCounts(seed: seed)[col]
        let positions = PlaettchenCountBoard.dotPositions(column: col, count: count, seed: seed, cell: PlaettchenCountBoard.cell)
        let done = tapped.indices.contains(col) ? tapped[col] : []
        return VStack(spacing: 6) {
            Text(PlaettchenCountBoard.columnLabels[col])
                .font(.caption.weight(.bold))
                .foregroundStyle(theme.ink)
            ZStack {
                ForEach(positions.indices, id: \.self) { i in
                    let stamp = done.firstIndex(of: i).map { $0 + 1 }
                    Circle()
                        .fill(theme.fill)
                        .frame(width: PlaettchenCountBoard.dotSize, height: PlaettchenCountBoard.dotSize)
                        .overlay(
                            Group {
                                if let stamp {
                                    Text("\(stamp)")
                                        .font(.caption2.weight(.black))
                                        .foregroundStyle(theme.onFill)
                                }
                            }
                        )
                        .position(positions[i])
                        .onTapGesture {
                            tap(col, i)
                        }
                }
            }
            .frame(width: PlaettchenCountBoard.cell.width, height: PlaettchenCountBoard.cell.height)
            if done.count == count {
                Text("✓ \(count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.ink)
            } else {
                Text(" ")
                    .font(.caption)
            }
        }
    }

    private func tap(_ col: Int, _ dot: Int) {
        if tapped.indices.contains(col) {
            if let idx = tapped[col].firstIndex(of: dot) {
                tapped[col].remove(at: idx)   // tapping again un-stamps
            } else {
                tapped[col].append(dot)
            }
        } else {
            var all = Array(repeating: [Int](), count: PlaettchenCountBoard.columnLabels.count)
            all[col] = [dot]
            tapped = all
        }
    }
}