import SwiftUI

/// Practice tab: colorful topic tiles; tap opens a detail sheet with session options.
struct PracticeView: View {
    @EnvironmentObject var model: AppModel

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Topic.allCases) { topic in
                        topicTile(topic)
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

    private func topicTile(_ topic: Topic) -> some View {
        NavigationLink {
            TopicDetailView(topic: topic)
        } label: {
            VStack(spacing: 8) {
                Text(topic.emoji).font(.system(size: 40))
                Text(topic.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(KidPalette.softColor(for: topic))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(KidPalette.color(for: topic).opacity(0.5), lineWidth: 2)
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