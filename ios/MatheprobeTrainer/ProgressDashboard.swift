import SwiftUI

/// Progress tab: per-topic stats, totals, and reset.
struct MyProgressView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            let stats = model.statsAll()
            let totals = Topic.allCases.reduce(into: (correct: 0, wrong: 0)) { acc, topic in
                let s = stats[topic.id] ?? TopicStats()
                acc.correct += s.correct
                acc.wrong += s.wrong
            }
            return ScrollView {
                VStack(spacing: 14) {
                    totalsCard(correct: totals.correct, wrong: totals.wrong, sessionsText: sessionsText)
                    Text("Pro Thema")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Topic.allCases) { topic in
                        topicRow(topic, stats[topic.id] ?? TopicStats())
                    }
                    resetSection
                }
                .padding(16)
            }
            .navigationTitle("Fortschritt")
        }
    }

    private var sessionsText: String {
        let sessions = model.statsAll().values.reduce(0) { $0 + $1.sessions }
        let perfect = model.statsAll().values.reduce(0) { $0 + $1.perfectSessions }
        if sessions == 0 { return "" }
        return "🎯 \(sessions) Trainingseinheiten   ·   🏅 \(perfect) perfekt"
    }

    private func totalsCard(correct: Int, wrong: Int, sessionsText: String) -> some View {
        let total = correct + wrong
        let pct = total > 0 ? Int(Double(correct) / Double(total) * 100) : 0
        return VStack(spacing: 8) {
            Text(total > 0 ? "\(pct)%" : "–")
                .font(.system(size: 48, weight: .heavy, design: .rounded))
                .foregroundStyle(KidPalette.mint)
            Text(total > 0 ? "Richtig gesamt" : "Noch keine Aufgaben gelöst")
                .font(.headline)
            HStack(spacing: 20) {
                Label("✓ \(correct)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(KidPalette.mint)
                Label("✗ \(wrong)", systemImage: "xmark.circle.fill")
                    .foregroundStyle(KidPalette.coral)
            }
            .font(.subheadline)
            if !sessionsText.isEmpty {
                Text(sessionsText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(KidPalette.mintSoft)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func topicRow(_ topic: Topic, _ stats: TopicStats) -> some View {
        let total = stats.correct + stats.wrong
        let pct = total > 0 ? Int(Double(stats.correct) / Double(total) * 100) : 0
        return HStack(spacing: 12) {
            Text(topic.emoji).font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(topic.title).font(.headline)
                ProgressView(value: Double(stats.correct), total: Double(max(1, total)))
                    .tint(KidPalette.color(for: topic))
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(total > 0 ? "\(pct)%" : "–")
                    .font(.headline)
                    .foregroundStyle(KidPalette.color(for: topic))
                Text("🔥 \(stats.bestStreak)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if stats.perfectSessions > 0 {
                Text("🏅\(stats.perfectSessions)")
                    .font(.title3)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(KidPalette.goldSoft))
                    .foregroundStyle(KidPalette.gold)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var resetSection: some View {
        Group {
            if confirmReset {
                VStack(spacing: 10) {
                    Text("Wirklich alle Fortschritte löschen?")
                        .font(.subheadline)
                    HStack(spacing: 12) {
                        Button("Ja, löschen") { model.resetStats(); confirmReset = false }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        Button("Abbrechen") { confirmReset = false }
                            .buttonStyle(.bordered)
                    }
                }
            } else {
                Button("Fortschritt zurücksetzen", role: .destructive) { confirmReset = true }
                    .font(.subheadline)
            }
        }
        .padding(.top, 8)
    }
}