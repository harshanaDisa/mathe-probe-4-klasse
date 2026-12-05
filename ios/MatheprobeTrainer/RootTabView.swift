import SwiftUI

/// Bottom-tab destinations of the redesigned shell.
enum AppTab: Int, CaseIterable, Identifiable {
    case home, practice, game, videos, progress
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Haus"
        case .practice: return "Üben"
        case .game: return "Spiel"
        case .videos: return "Videos"
        case .progress: return "Fortschritt"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .practice: return "pencil.and.outline"
        case .game: return "gamecontroller.fill"
        case .videos: return "play.rectangle.fill"
        case .progress: return "chart.bar.fill"
        }
    }
}

/// Tab shell shown while no training session is running.
struct RootTabView: View {
    @State private var tab: AppTab = .home

    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab)
                .tabItem { Label(AppTab.home.title, systemImage: AppTab.home.symbol) }
                .tag(AppTab.home)

            PracticeView()
                .tabItem { Label(AppTab.practice.title, systemImage: AppTab.practice.symbol) }
                .tag(AppTab.practice)

            MathRunnerView(tab: $tab)
                .tabItem { Label(AppTab.game.title, systemImage: AppTab.game.symbol) }
                .tag(AppTab.game)

            VideosView()
                .tabItem { Label(AppTab.videos.title, systemImage: AppTab.videos.symbol) }
                .tag(AppTab.videos)

            MyProgressView()  // renamed: SwiftUI already has a ProgressView
                .tabItem { Label(AppTab.progress.title, systemImage: AppTab.progress.symbol) }
                .tag(AppTab.progress)
        }
    }
}