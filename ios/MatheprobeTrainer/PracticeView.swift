import SwiftUI

/// Practice tab: colorful topic tiles; tap opens a detail sheet with session options.
struct PracticeView: View {
    @EnvironmentObject var model: AppModel

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    mixBanner
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Topic.allCases) { topic in
                            topicTile(topic)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Üben")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ProfilePill()
                }
            }
        }
    }

    /// Hero banner: full exam simulation across all 7 topics (14 tasks).
    private var mixBanner: some View {
        Button {
            model.startMix()
        } label: {
            HStack(spacing: 12) {
                Text("📝").font(.system(size: 36))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Matheprobe-Mix")
                        .font(.title3.bold())
                    Text("14 Aufgaben — 2 aus jedem Thema, wie in der echten Probe")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(KidPalette.sunny)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(KidPalette.sunnySoft)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(KidPalette.sunny, lineWidth: 2)
            )
        }
        .buttonStyle(BouncyStyle())
    }

    private func topicTile(_ topic: Topic) -> some View {
        let theme = TopicThemes.theme(for: topic)
        let stats = model.statsAll()[topic.id] ?? TopicStats()
        let total = stats.correct + stats.wrong
        let pct = total > 0 ? Int(Double(stats.correct) / Double(total) * 100) : 0
        return NavigationLink {
            TopicDetailView(topic: topic)
        } label: {
            VStack(spacing: 8) {
                Text(topic.emoji).font(.system(size: 40))
                Text(topic.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                ProgressView(value: Double(stats.correct), total: Double(max(1, total)))
                    .tint(theme.fill)
                HStack(spacing: 8) {
                    Text(total > 0 ? "\(pct)%" : "–")
                        .font(.caption.bold())
                        .foregroundStyle(theme.ink)
                    if stats.perfectSessions > 0 {
                        Text("🏅\(stats.perfectSessions)")
                            .font(.caption)
                            .foregroundStyle(KidPalette.gold)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: theme.borderWidth)
            )
        }
        .buttonStyle(BouncyStyle())
    }
}

/// Detail sheet for one topic: pick session length, then start.
struct TopicDetailView: View {
    @EnvironmentObject var model: AppModel
    let topic: Topic
    @Environment(\.dismiss) private var dismiss

    private let options = [5, 10, 15]

    var body: some View {
        let stats = model.statsAll()[topic.id] ?? TopicStats()
        return ScrollView {
            VStack(spacing: 16) {
                Text(topic.emoji).font(.system(size: 64))
                Text(topic.title).font(.title.bold())
                Text(topic.desc)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                statsBox(stats)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Wie viele Aufgaben?")
                        .font(.headline)
                    HStack(spacing: 10) {
                        ForEach(options, id: \.self) { count in
                            Button {
                                model.sessionLength = count
                            } label: {
                                Text("\(count)")
                                    .font(.title3.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(model.sessionLength == count
                                                ? KidPalette.color(for: topic)
                                                : KidPalette.softColor(for: topic))
                                    .foregroundStyle(model.sessionLength == count
                                                     ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(BouncyStyle())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Button {
                    dismiss()
                    model.startTopic(topic)
                } label: {
                    Label("Los geht's!", systemImage: "play.fill")
                }
                .buttonStyle(KidPrimaryButtonStyle(tint: KidPalette.color(for: topic)))

                if let video = VideoCatalog.video(for: topic) {
                    Button {
                        dismiss()
                        model.showVideo(video)
                    } label: {
                        Label("Erklärvideo ansehen", systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .tint(KidPalette.color(for: topic))
                }

                Button {
                    dismiss()
                } label: {
                    Text("Später")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statsBox(_ stats: TopicStats) -> some View {
        HStack(spacing: 0) {
            statItem("✓ Richtig", "\(stats.correct)", KidPalette.mint)
            statItem("✗ Falsch", "\(stats.wrong)", KidPalette.coral)
            statItem("🔥 Serie", "\(stats.bestStreak)", KidPalette.sunny)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func statItem(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.bold())
                .foregroundStyle(tint)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}