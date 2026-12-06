import Foundation
import SwiftUI
import UIKit

/// Snapshot of the cumulative Spiel (Math Runner) statistics of one child.
struct RunnerStatsExport: Codable {
    let highScore: Int
    let totalRuns: Int
    let totalCoins: Int
    let totalCorrect: Int
    let totalGates: Int
    let bestStreak: Int
}

/// Snapshot of the cumulative MatheCraft (mining & building) statistics
/// of one child.
struct CraftStatsExport: Codable {
    let highScore: Int
    let totalSessions: Int
    let totalOresSolved: Int
    let totalBlocksMined: Int
    let totalBlocksPlaced: Int
    let totalScore: Int
    let bestStreak: Int
}

/// Snapshot of the cumulative Mathe-Burg (tower defense) statistics
/// of one child.
struct TowerStatsExport: Codable {
    let highScore: Int
    let totalGames: Int
    let bestWave: Int
    let totalWavesCleared: Int
    let totalMathSolved: Int
    let totalTowersBuilt: Int
    let bestStreak: Int
}

/// One child's complete progress snapshot inside a JSON export.
struct ChildProgressExport: Codable {
    let profile: UserProfile
    let stats: [String: TopicStats]
    let totals: TopicTotals
    let badges: [ExportedBadge]
    /// Seconds spent per answered task (newest entries kept, max 500).
    let taskTimes: [ExportedTaskTime]
    /// Time aggregated per topic for a quick overview.
    let timePerTopic: [String: TopicTimeSummary]
    /// Spiel (Math Runner) stats; nil in files exported before format v3.
    let runner: RunnerStatsExport?
    /// MatheCraft (mining & building) stats; nil in files exported before v4.
    let craft: CraftStatsExport?
    /// Mathe-Burg (tower defense) stats; nil in files exported before v5.
    let tower: TowerStatsExport?
}

/// Seconds spent on one task, including when it was answered.
struct ExportedTaskTime: Codable {
    let topic: String
    let answeredAt: Date
    let seconds: Int
}

/// Duration aggregated per topic.
struct TopicTimeSummary: Codable {
    let secondsTotal: Int
    let tasksCounted: Int
    let avgSeconds: Int
}

/// Aggregated numbers across all topics for one child.
struct TopicTotals: Codable {
    let correct: Int
    let wrong: Int
    let bestStreak: Int
    let sessions: Int
    let perfectSessions: Int
}

/// A collected badge as plain data (id + display info).
struct ExportedBadge: Codable {
    let id: String
    let title: String
    let emoji: String
}

/// The whole-family export document written to a .json file.
struct FamilyProgressExport: Codable {
    let format: String
    let version: Int
    let exportedAt: Date
    let children: [ChildProgressExport]
}

/// Builds and writes the JSON progress export.
enum ProgressExporter {
    static let formatName = "matheprobe-progress"
    /// v2 adds per-task times (`taskTimes`) and per-topic durations (`timePerTopic`).
    /// v3 adds cumulative Spiel (Math Runner) stats (`runner`).
    /// v4 adds cumulative MatheCraft stats (`craft`).
    /// v5 adds cumulative Mathe-Burg stats (`tower`).
    static let formatVersion = 5

    /// Build the export document for all children.
    static func document(profiles: [UserProfile],
                         statsFor: (UUID) -> [String: TopicStats],
                         taskTimesFor: (UUID) -> [TaskTimeRecord],
                         runnerHighScoreFor: (UUID) -> Int,
                         runnerStatsFor: (UUID) -> RunnerStats,
                         craftHighScoreFor: (UUID) -> Int,
                         craftStatsFor: (UUID) -> CraftStats,
                         towerHighScoreFor: (UUID) -> Int,
                         towerStatsFor: (UUID) -> TowerStats) -> FamilyProgressExport {
        let children = profiles.map { profile in
            let stats = statsFor(profile.id)
            let totals = TopicTotals(
                correct: stats.values.reduce(0) { $0 + $1.correct },
                wrong: stats.values.reduce(0) { $0 + $1.wrong },
                bestStreak: stats.values.map(\.bestStreak).max() ?? 0,
                sessions: stats.values.reduce(0) { $0 + $1.sessions },
                perfectSessions: stats.values.reduce(0) { $0 + $1.perfectSessions }
            )
            let badges = profile.unlockedBadges.compactMap { BadgeCatalog.badge($0) }.map {
                ExportedBadge(id: $0.id, title: $0.title, emoji: $0.emoji)
            }
            let times = taskTimesFor(profile.id)
            let runnerStats = runnerStatsFor(profile.id)
            let craftStats = craftStatsFor(profile.id)
            let towerStats = towerStatsFor(profile.id)
            let taskTimes = times.map {
                ExportedTaskTime(topic: $0.topicId, answeredAt: $0.answeredAt, seconds: $0.seconds)
            }
            var secondsByTopic: [String: [Int]] = [:]
            for t in times { secondsByTopic[t.topicId, default: []].append(t.seconds) }
            let timePerTopic = secondsByTopic.mapValues { secs in
                let total = secs.reduce(0, +)
                return TopicTimeSummary(secondsTotal: total,
                                        tasksCounted: secs.count,
                                        avgSeconds: secs.isEmpty ? 0 : total / secs.count)
            }
            return ChildProgressExport(profile: profile, stats: stats, totals: totals,
                                       badges: badges, taskTimes: taskTimes,
                                       timePerTopic: timePerTopic,
                                       runner: RunnerStatsExport(
                                           highScore: runnerHighScoreFor(profile.id),
                                           totalRuns: runnerStats.totalRuns,
                                           totalCoins: runnerStats.totalCoins,
                                           totalCorrect: runnerStats.totalCorrect,
                                           totalGates: runnerStats.totalGates,
                                           bestStreak: runnerStats.bestStreak),
                                       craft: CraftStatsExport(
                                           highScore: craftHighScoreFor(profile.id),
                                           totalSessions: craftStats.totalSessions,
                                           totalOresSolved: craftStats.totalOresSolved,
                                           totalBlocksMined: craftStats.totalBlocksMined,
                                           totalBlocksPlaced: craftStats.totalBlocksPlaced,
                                           totalScore: craftStats.totalScore,
                                           bestStreak: craftStats.bestStreak),
                                       tower: TowerStatsExport(
                                           highScore: towerHighScoreFor(profile.id),
                                           totalGames: towerStats.totalGames,
                                           bestWave: towerStats.bestWave,
                                           totalWavesCleared: towerStats.totalWavesCleared,
                                           totalMathSolved: towerStats.totalMathSolved,
                                           totalTowersBuilt: towerStats.totalTowersBuilt,
                                           bestStreak: towerStats.bestStreak))
        }
        return FamilyProgressExport(format: formatName, version: formatVersion,
                                    exportedAt: Date(), children: children)
    }

    /// Encode pretty-printed JSON and write it to a temporary file.
    /// Returns the file URL for sharing.
    static func writeJSON(_ doc: FamilyProgressExport) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(doc)
        let filename = "Matheprobe-Export-\(UserProfile.dayString()).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// Identifiable wrapper so SwiftUI can drive `.sheet(item:)` for sharing.
struct ExportFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// iOS share sheet presenting the exported JSON file
/// (Share to Files, Mail, Messages, …).
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}