import SwiftUI

/// Lightweight falling-confetti overlay: animated shapes on a Canvas, no hit testing.
struct ConfettiView: View {
    var count: Int = 60
    var fallSeconds: Double = 2.5

    private struct Piece: Identifiable {
        let id = UUID()
        let x: CGFloat          // 0...1 horizontal start
        let phase: Double       // 0...1 start offset in the loop
        let size: CGFloat
        let spin: Double
        let color: Color
    }

    private let pieces: [Piece]

    init(count: Int = 60, fallSeconds: Double = 2.5) {
        self.count = count
        self.fallSeconds = fallSeconds
        self.pieces = ConfettiView.makePieces(count: count)
    }

    private static func makePieces(count: Int) -> [Piece] {
        let palette = [KidPalette.mint, KidPalette.coral, KidPalette.sunny,
                       KidPalette.sky, KidPalette.grape, KidPalette.bubblegum]
        return (0..<count).map { _ in
            Piece(x: CGFloat.random(in: 0...1),
                  phase: Double.random(in: 0...1),
                  size: CGFloat.random(in: 6...12),
                  spin: Double.random(in: 180...540),
                  color: palette.randomElement()!)
        }
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                for p in pieces {
                    // Each piece loops fallSeconds; phase staggers them.
                    let progress = ((t / fallSeconds) + p.phase)
                        .truncatingRemainder(dividingBy: 1)
                    guard progress >= 0 else { continue }
                    let y = -20 + CGFloat(progress) * (size.height + 40)
                    let w = p.size
                    let h = p.size * 0.6
                    context.drawLayer { layer in
                        layer.translateBy(x: p.x * size.width, y: y)
                        layer.rotate(by: .degrees(p.spin * progress))
                        layer.fill(Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)),
                                   with: .color(p.color))
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}