import Foundation
import SwiftUI

/// One child on the device: isolated progress, avatar, color, preferences.
struct UserProfile: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var avatar: String              // 🦊 🦖 🚀 🦄 🐼 🤖 🦁 🐬 🦉 🐉
    var favoriteColorId: String     // maps to a curated high-contrast accent
    var examDate: Date?            // default: 2026-12-10; nil hides the countdown
    var dailyGoalTasks: Int        // default: 10
    var soundEnabled: Bool         // default: true
    var hapticsEnabled: Bool       // default: true
    var highContrast: Bool         // default: false
    var stars: Int                // lifetime stars earned
    var dailyStreak: Int          // consecutive calendar days practiced
    var lastPracticeDay: String?   // "yyyy-MM-dd"
    var tasksToday: Int           // reset automatically when the calendar day changes
    var unlockedBadges: [String]  // badge IDs
    var createdAt: Date

    init(id: UUID = UUID(),
         name: String,
         avatar: String = "🦊",
         favoriteColorId: String = "cobalt",
         examDate: Date? = KidPalette.examDate,
         dailyGoalTasks: Int = 10,
         soundEnabled: Bool = true,
         hapticsEnabled: Bool = true,
         highContrast: Bool = false,
         stars: Int = 0,
         dailyStreak: Int = 0,
         lastPracticeDay: String? = nil,
         tasksToday: Int = 0,
         unlockedBadges: [String] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.favoriteColorId = favoriteColorId
        self.examDate = examDate
        self.dailyGoalTasks = dailyGoalTasks
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.highContrast = highContrast
        self.stars = stars
        self.dailyStreak = dailyStreak
        self.lastPracticeDay = lastPracticeDay
        self.tasksToday = tasksToday
        self.unlockedBadges = unlockedBadges
        self.createdAt = createdAt
    }

    /// "yyyy-MM-dd" for a date in the current calendar.
    static func dayString(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.string(from: date)
    }

    /// Whether `tasksToday`/`dailyStreak` must roll over for a new calendar day.
    func needsDayRollover(reference: Date = Date()) -> Bool {
        lastPracticeDay != UserProfile.dayString(reference)
    }

    /// Rank title from lifetime stars (6 kid ranks).
    var rankTitle: String {
        switch stars {
        case 0..<25: return "Rechen-Starter"
        case 25..<75: return "Zahlen-Entdecker"
        case 75..<150: return "Stellen-Detektiv"
        case 150..<300: return "Mathe-Profi"
        case 300..<500: return "Rechen-Meister"
        default: return "Mathe-Champion"
        }
    }

    /// Progress toward the next rank (0...1); 1 when max rank reached.
    var rankProgress: Double {
        let thresholds = [0, 25, 75, 150, 300, 500]
        guard let idx = thresholds.lastIndex(where: { $0 <= stars }) else { return 0 }
        if idx == thresholds.count - 1 { return 1 }
        let lo = Double(thresholds[idx])
        let hi = Double(thresholds[idx + 1])
        return min(1, max(0, (Double(stars) - lo) / (hi - lo)))
    }
}

/// Curated high-contrast favorite colors (id → deep fill).
enum FavoriteColor {
    static let all: [(id: String, name: String, color: Color)] = [
        ("cobalt", "Blau", Color(lightHex: "#1B66D6", darkHex: "#4A90F5")),
        ("coral", "Rot", Color(lightHex: "#D6362A", darkHex: "#F05446")),
        ("amber", "Orange", Color(lightHex: "#C85A00", darkHex: "#E07A18")),
        ("teal", "Türkis", Color(lightHex: "#0B827A", darkHex: "#26A69D")),
        ("green", "Grün", Color(lightHex: "#15804B", darkHex: "#2CA86B")),
        ("purple", "Lila", Color(lightHex: "#6B3CD4", darkHex: "#946EF0")),
        ("berry", "Magenta", Color(lightHex: "#C22570", darkHex: "#E64D97")),
        ("gold", "Gold", Color(lightHex: "#B77900", darkHex: "#E3A81E"))
    ]

    static func color(_ id: String) -> Color {
        all.first { $0.id == id }?.color ?? Color(lightHex: "#1B66D6", darkHex: "#4A90F5")
    }

    static func name(_ id: String) -> String {
        all.first { $0.id == id }?.name ?? "Blau"
    }
}

/// The 10 kid-friendly avatar icons.
enum AvatarChoices {
    static let all: [String] = ["🦊", "🦖", "🚀", "🦄", "🐼", "🤖", "🦁", "🐬", "🦉", "🐉"]
}