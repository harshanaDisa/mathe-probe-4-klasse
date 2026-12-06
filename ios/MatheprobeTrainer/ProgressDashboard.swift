import SwiftUI

/// Progress tab: per-topic stats, totals, and reset.
struct MyProgressView: View {
    @EnvironmentObject var model: AppModel
    @State private var showParentGate = false
    @State private var exportFile: ExportFile?
    @State private var exportError: String?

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
                    if model.profiles.count >= 2 {
                        familyBoard
                    }
                    totalsCard(correct: totals.correct, wrong: totals.wrong, sessionsText: sessionsText)
                    Text("Pro Thema")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Topic.allCases) { topic in
                        topicRow(topic, stats[topic.id] ?? TopicStats())
                    }
                    badgesShelf
                    spielStatsCard
                    craftStatsCard
                    towerStatsCard
                    exportSection
                    resetSection
                }
                .padding(16)
            }
            .navigationTitle("Fortschritt")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ProfilePill()
                }
            }
            .sheet(isPresented: $showParentGate) {
                ParentGateView(action: "Fortschritt zurücksetzen", onPassed: {
                    showParentGate = false
                    model.resetStats()
                })
            }
            .sheet(item: $exportFile) { file in
                ShareSheet(url: file.url)
            }
        }
    }

    /// Backup: writes all children's progress to a JSON file and opens the
    /// share sheet (Save to Files, Mail, …). Read-only — no parent gate.
    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Sicherung", systemImage: "square.and.arrow.up")
                .font(.headline)
                .foregroundStyle(KidPalette.seafoam)
            Text("Exportiert alle Kinder mit Punkten, Sternen, Serien, Abzeichen und der Zeit pro Aufgabe als JSON-Datei.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                performExport()
            } label: {
                Label("Jetzt exportieren", systemImage: "doc.badge.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(KidPrimaryButtonStyle(tint: KidPalette.seafoam))
            if let exportError {
                Text(exportError)
                    .font(.caption)
                    .foregroundStyle(KidPalette.coral)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.seafoam.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private func performExport() {
        do {
            let doc = ProgressExporter.document(profiles: model.profiles) { id in
                model.profileStore.stats(for: id)
            } taskTimesFor: { id in
                model.profileStore.taskTimes(for: id)
            } runnerHighScoreFor: { id in
                model.profileStore.runnerHighScore(for: id)
            } runnerStatsFor: { id in
                model.profileStore.runnerStats(for: id)
            } craftHighScoreFor: { id in
                model.profileStore.craftHighScore(for: id)
            } craftStatsFor: { id in
                model.profileStore.craftStats(for: id)
            } towerHighScoreFor: { id in
                model.profileStore.towerHighScore(for: id)
            } towerStatsFor: { id in
                model.profileStore.towerStats(for: id)
            }
            exportFile = ExportFile(url: try ProgressExporter.writeJSON(doc))
            exportError = nil
        } catch {
            exportError = "Export fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    /// 🎮 Spiel (Math Runner) statistics for the active child.
    private var spielStatsCard: some View {
        let rs = model.runnerStats
        let high = model.runnerHighScore
        return VStack(alignment: .leading, spacing: 10) {
            Label("Mein Spiel", systemImage: "gamecontroller.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.grape)
            if rs.totalRuns == 0 {
                Text("Noch keine Spielrunde gespielt. Im Spiel-Tab sammelst du Rekord, Münzen und Serien!")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    spielStatRow("🏆", "Rekord", "\(high)")
                    spielStatRow("🎮", "Runden gespielt", "\(rs.totalRuns)")
                    spielStatRow("🪙", "Münzen gesammelt", "\(rs.totalCoins)")
                    spielStatRow("✅", "Richtige Antworten", "\(rs.totalCorrect) von \(rs.totalGates)")
                    spielStatRow("🔥", "Beste Serie", "\(rs.bestStreak)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.grape.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private func spielStatRow(_ emoji: String, _ label: String, _ value: String) -> some View {
        HStack {
            Text("\(emoji) \(label)")
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(KidPalette.grape)
        }
    }

    /// Cumulative MatheCraft (mining & building) statistics of the child.
    private var craftStatsCard: some View {
        let cs = model.craftStats
        let high = model.craftHighScore
        return VStack(alignment: .leading, spacing: 10) {
            Label("Mein Bau", systemImage: "cube.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.mint)
            if cs.totalSessions == 0 {
                Text("Noch keine MatheCraft-Runde gespielt. Im Spiel-Tab mine und baue du die Insel!")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    craftStatRow("🏆", "Rekord", "\(high)")
                    craftStatRow("⛏️", "Sitzungen", "\(cs.totalSessions)")
                    craftStatRow("💎", "Erze gelöst", "\(cs.totalOresSolved)")
                    craftStatRow("🧱", "Blöcke abgebaut", "\(cs.totalBlocksMined)")
                    craftStatRow("🏗️", "Blöcke gesetzt", "\(cs.totalBlocksPlaced)")
                    craftStatRow("🔥", "Beste Serie", "\(cs.bestStreak)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.mint.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private func craftStatRow(_ emoji: String, _ label: String, _ value: String) -> some View {
        HStack {
            Text("\(emoji) \(label)")
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(KidPalette.mint)
        }
    }

    /// Cumulative Mathe-Burg (tower defense) statistics of the child.
    private var towerStatsCard: some View {
        let ts = model.towerStats
        let high = model.towerHighScore
        return VStack(alignment: .leading, spacing: 10) {
            Label("Meine Burg", systemImage: "castle.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.gold)
            if ts.totalGames == 0 {
                Text("Noch keine Mathe-Burg-Runde gespielt. Im Spiel-Tab verteidigst du deine Burg mit Türmen und Mathe!")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 7) {
                    towerStatRow("🏆", "Rekord", "\(high)")
                    towerStatRow("🎮", "Runden gespielt", "\(ts.totalGames)")
                    towerStatRow("🌊", "Beste Welle", "\(ts.bestWave)")
                    towerStatRow("✅", "Aufgaben gelöst", "\(ts.totalMathSolved)")
                    towerStatRow("🏰", "Türme gebaut", "\(ts.totalTowersBuilt)")
                    towerStatRow("🔥", "Beste Serie", "\(ts.bestStreak)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.gold.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private func towerStatRow(_ emoji: String, _ label: String, _ value: String) -> some View {
        HStack {
            Text("\(emoji) \(label)")
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(KidPalette.gold)
        }
    }

    /// Positive, non-shaming comparison across children (no wrong-answer counts).
    private var familyBoard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Familien-Übersicht", systemImage: "house.heart.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.bubblegum)
            ForEach(model.profiles) { profile in
                HStack(spacing: 12) {
                    Text(profile.avatar).font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.headline)
                        Text(profile.rankTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("⭐ \(profile.stars)")
                            .font(.subheadline.bold())
                            .foregroundStyle(KidPalette.gold)
                        Text("🔥 \(profile.dailyStreak) Tage")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(FavoriteColor.color(profile.favoriteColorId).opacity(0.12))
                )
            }
            Text("Jede/r übt für sich — hier zählt nur, wie stark ihr alle seid! 💪")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.bubblegum.opacity(0.6), lineWidth: KidThemeConfig.outlineWidth)
        )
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

    /// Sticker grid of collectible badges — unlocked ones glow, locked stay dim.
    private var badgesShelf: some View {
        let unlocked = Set(model.activeProfile.unlockedBadges)
        return VStack(alignment: .leading, spacing: 10) {
            Label("Abzeichen", systemImage: "rosette")
                .font(.headline)
                .foregroundStyle(KidPalette.grape)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(BadgeCatalog.all) { badge in
                    let isUnlocked = unlocked.contains(badge.id)
                    VStack(spacing: 4) {
                        Text(badge.emoji)
                            .font(.system(size: 30))
                            .grayscale(isUnlocked ? 0 : 1)
                            .opacity(isUnlocked ? 1 : 0.35)
                        Text(badge.title)
                            .font(.caption2.bold())
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .foregroundStyle(isUnlocked ? KidPalette.grape : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isUnlocked ? KidPalette.grapeSoft : Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isUnlocked ? KidPalette.grape : Color.primary.opacity(0.15),
                                          lineWidth: isUnlocked ? KidThemeConfig.outlineWidth : 1)
                    )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(KidPalette.grape.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private var resetSection: some View {
        Button("Fortschritt zurücksetzen", role: .destructive) {
            showParentGate = true
        }
        .font(.subheadline)
        .padding(.top, 8)
    }
}