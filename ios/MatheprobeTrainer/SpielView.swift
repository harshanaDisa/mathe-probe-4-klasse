import SwiftUI

/// The three bundled games in the "Spiel" tab. Only the selected
/// game's WKWebView is instantiated, so there is never more than one
/// active WebGL context on the iPad.
enum SpielGame: String, CaseIterable, Identifiable {
    case runner, craft, tower
    var id: String { rawValue }

    var title: String {
        switch self {
        case .runner: return "Math Runner"
        case .craft: return "MatheCraft"
        case .tower: return "Mathe-Burg"
        }
    }

    var subtitle: String {
        switch self {
        case .runner: return "Lauf, weiche Zügen aus und sammle Sterne!"
        case .craft: return "Baue, mine und löse Mathe-Aufgaben!"
        case .tower: return "Baue Türme, stoppe Wellen und löse Mathe!"
        }
    }

    var emoji: String {
        switch self {
        case .runner: return "🏃"
        case .craft: return "⛏️"
        case .tower: return "🏰"
        }
    }

    var accent: Color {
        switch self {
        case .runner: return KidPalette.sky
        case .craft: return KidPalette.mint
        case .tower: return KidPalette.grape
        }
    }

    var accentSoft: Color {
        switch self {
        case .runner: return KidPalette.skySoft
        case .craft: return KidPalette.mintSoft
        case .tower: return KidPalette.grapeSoft
        }
    }
}

/// The "Spiel" tab: a kid-friendly picker between Math Runner,
/// MatheCraft and Mathe-Burg. Picking a game creates its WKWebView;
/// going back to the picker tears it down (saves are flushed first).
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
        case .tower:
            MathTowerView(tab: $tab, onSwitchGame: { backToPicker() })
        }
    }

    private func backToPicker() {
        // Flush the world/run save before the WebView is torn down so the
        // last edits are never lost when switching games.
        if game == .craft {
            model.craftCoordinator?.flushSave()
        }
        if game == .tower {
            model.towerCoordinator?.flushSave()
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