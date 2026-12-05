import SwiftUI
import AVKit

struct VideoView: View {
    @EnvironmentObject var model: AppModel
    let video: ExplainerVideo
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { model.backHome() } label: {
                Label("Zurück", systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)

            Text("🎬 \(video.title)").font(.title2.bold())
            Text(video.desc).font(.caption).foregroundStyle(.secondary)

            if let url = Bundle.main.url(forResource: video.id, withExtension: "mp4") {
                VideoPlayer(player: player ?? AVPlayer(url: url))
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .onAppear {
                        if player == nil { player = AVPlayer(url: url) }
                    }
                    .onDisappear {
                        player?.pause()
                    }
            } else {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.secondarySystemBackground))
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(Text("Video nicht gefunden").foregroundStyle(.secondary))
            }

            Text("💡 Nach dem Video: Übe das Thema gleich hier in der App!")
                .font(.subheadline)
        }
        .padding(16)
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            switch model.screen {
            case .home:
                RootTabView()
            case .training:
                TrainingView()
            case .summary(let topic, let score, let total):
                SummaryView(topic: topic, score: score, total: total)
            case .video(let video):
                VideoView(video: video)
            case .profilePicker:
                ProfilePickerView(isLaunchPicker: true)
            }
        }
        .animation(.default, value: model.screen == .home)
    }
}

@main
struct MatheprobeTrainerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}