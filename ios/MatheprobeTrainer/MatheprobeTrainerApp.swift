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
        .animation(.default, value: model.screen)
        .overlay(alignment: .top) {
            if let badge = model.latestBadge {
                BadgeToastView(badge: badge) { model.latestBadge = nil }
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .topTrailing) {
            FeedbackAccessMenu()
                .padding(.top, 8)
                .padding(.trailing, 12)
        }
    }
}

/// Celebratory toast shown when a new badge unlocks; taps or timeout dismiss it.
struct BadgeToastView: View {
    let badge: KidBadge
    let dismiss: () -> Void
    @State private var appear = false

    var body: some View {
        Button(action: dismiss) {
            HStack(spacing: 12) {
                Text(badge.emoji)
                    .font(.system(size: 36))
                    .scaleEffect(appear ? 1.1 : 0.8)
                    .animation(.spring(response: 0.4, dampingFraction: 0.5), value: appear)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Neues Abzeichen!")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(badge.title)
                        .font(.headline)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(KidPalette.goldSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(TopicThemes.star.fill, lineWidth: 2)
            )
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .onAppear {
            appear = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { dismiss() }
        }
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