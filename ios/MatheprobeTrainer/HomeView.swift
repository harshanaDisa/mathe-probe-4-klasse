import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Matheprobe Trainer")
                    .font(.title.bold())

                examBanner

                Text("🎬 Erklärvideos mit Ton:")
                    .font(.title3.bold())
                ForEach(VideoCatalog.all) { video in
                    Button { model.showVideo(video) } label: {
                        HStack {
                            Text("▶️").font(.title)
                            VStack(alignment: .leading) {
                                Text(video.title).font(.headline)
                                Text(video.desc).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }

                Divider().padding(.vertical, 4)

                Text("Wähle ein Thema:")
                    .font(.title3.bold())
                ForEach(Topic.allCases) { topic in
                    topicCard(topic)
                }

                Divider().padding(.vertical, 4)

                if confirmReset {
                    Text("Wirklich alle Fortschritte löschen?")
                    HStack {
                        Button("Ja, löschen") { model.resetStats(); confirmReset = false }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        Button("Abbrechen") { confirmReset = false }
                    }
                } else {
                    Button("Fortschritt zurücksetzen") { confirmReset = true }
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
    }

    private var examBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("📝 Matheprobe am 10.12.2026").font(.headline)
            Text("Zahlenraum bis 1 000 000 — jeden Tag ein bisschen üben und stark werden!")
                .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.accentColor.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func topicCard(_ topic: Topic) -> some View {
        let stats = model.statsAll()[topic.id] ?? TopicStats()
        return Button { model.startTopic(topic) } label: {
            HStack {
                Text(topic.emoji).font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title).font(.headline)
                    Text(topic.desc).font(.caption).foregroundStyle(.secondary)
                    Text("✓ \(stats.correct)   ✗ \(stats.wrong)   🔥 Beste Serie: \(stats.bestStreak)")
                        .font(.caption)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}