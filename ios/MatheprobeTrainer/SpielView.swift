import SwiftUI

/// The two bundled Three.js games in the "Spiel" tab. Only the selected
/// game's WKWebView is instantiated, so there is never more than one
/// active WebGL context on the iPad.
enum SpielGame: String, CaseIterable, Identifiable {
    case runner, craft
    var id: String { rawValue }

    var title: String {
        self == .runner ? "Math Runner" : "MatheCraft"
    }

    var subtitle: String {
        self == .runner ? "Lauf, weiche Zügen aus und sammle Sterne!"
                       : "Baue, mine und löse Mathe-Aufgaben!"
    }

    var emoji: String {
        self == .runner ? "🏃" : "⛏️"
    }

    var accent: Color {
        self == .runner ? KidPalette.sky : KidPalette.mint
    }

    var accentSoft: Color {
        self == .runner ? KidPalette.skySoft : KidPalette.mintSoft
    }
}

/// The "Spiel" tab: a kid-friendly picker between Math Runner and
/// MatheCraft. Picking a game creates its WKWebView; going back to the
/// picker tears it down (the world save is flushed first for MatheCraft).
struct SpielView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    @State private var game: SpielGame? = nil

    var body: some View {
        Group {
            if let game {
                gameScreen(game)
            } else {
                picker
            }
        }
    }

    @ViewBuilder
    private func gameScreen(_ game: SpielGame) -> some View {
        switch game {
        case .runner:
            MathRunnerView(tab: $tab, onSwitchGame: { backToPicker() })
        case .craft:
            MathCraftView(tab: $tab, onSwitchGame: { backToPicker() })
        }
    }

    private func backToPicker() {
        // Flush the voxel world before the WebView is torn down so the
        // last edits are never lost when switching games.
        if game == .craft {
            model.craftCoordinator?.flushSave()
        }
        game = nil
    }

    private var picker: some View {
        VStack(spacing: 16) {
            Text("Welches Spiel möchtest du spielen?")
                .font(.title2.weight(.bold))
                .foregroundStyle(KidPalette.grape)
                .multilineTextAlignment(.center)
                .padding(.top)

            ForEach(SpielGame.allCases) { game in
                Button {
                    self.game = game
                } label: {
                    HStack(spacing: 14) {
                        Text(game.emoji)
                            .font(.system(size: 44))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(game.title)
                                .font(.title3.weight(.heavy))
                                .foregroundStyle(.primary)
                            Text(game.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.headline)
                            .foregroundStyle(game.accent)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(game.accentSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(game.accent.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(.horizontal)
    }
}