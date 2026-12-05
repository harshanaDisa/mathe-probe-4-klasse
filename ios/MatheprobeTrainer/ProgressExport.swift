import Foundation
import SwiftUI
import UIKit

/// One child's complete progress snapshot inside a JSON export.
struct ChildProgressExport: Codable {
    let profile: UserProfile
    let stats: [String: TopicStats]
    let totals: TopicTotals
    let badges: [ExportedBadge]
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
    static let formatVersion = 1

    /// Build the export document for all children.
    static func document(profiles: [UserProfile],
                         statsFor: (UUID) -> [String: TopicStats]) -> FamilyProgressExport {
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
            return ChildProgressExport(profile: profile, stats: stats, totals: totals, badges: badges)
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