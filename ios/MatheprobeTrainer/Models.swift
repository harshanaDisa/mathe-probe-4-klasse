import Foundation

/// Training topics taken from the Matheprobe Lernzettel (Zahlenraum bis 1 000 000).
enum Topic: String, CaseIterable, Identifiable {
    case zahlDiktat = "zahlendiktat"
    case zerlegen = "zerlegen"
    case stellentafel = "stellentafel"
    case zahlenstrahl = "zahlenstrahl"
    case rechenstrich = "rechenstrich"
    case plaettchen = "plaettchen"
    case sachaufgaben = "sachaufgaben"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zahlDiktat: return "Zahlendiktat"
        case .zerlegen: return "Zahl zerlegen"
        case .stellentafel: return "Stellentafel"
        case .zahlenstrahl: return "Zahlenstrahl"
        case .rechenstrich: return "Rechenstrich"
        case .plaettchen: return "Plättchen"
        case .sachaufgaben: return "Sachaufgaben"
        }
    }

    var emoji: String {
        switch self {
        case .zahlDiktat: return "🔢"
        case .zerlegen: return "🧩"
        case .stellentafel: return "📊"
        case .zahlenstrahl: return "📏"
        case .rechenstrich: return "➕"
        case .plaettchen: return "🟦"
        case .sachaufgaben: return "📚"
        }
    }

    var desc: String {
        switch self {
        case .zahlDiktat: return "Schreibe große Zahlen in Ziffern – Achtung, die Nullen!"
        case .zerlegen: return "Stellenwerte als Plusaufgabe – und zurück"
        case .stellentafel: return "Zahlen eintragen und von der Tafel ablesen"
        case .zahlenstrahl: return "Vorgänger, Nachfolger und Nachbarzahlen"
        case .rechenstrich: return "Schrittweise rechnen mit großen Zahlen"
        case .plaettchen: return "An der Stellentafel: Plättchen dazu- oder wegnehmen"
        case .sachaufgaben: return "Textaufgaben mit Frage, Rechnung und Antwortsatz"
        }
    }
}

/// How the answer fields of a task are checked.
enum TaskKind {
    case number   /// One numeric field.
    case summe    /// One field accepting a sum like 600000+30000+200 (order irrelevant).
    case slots    /// Several fields, one per column label.
}

struct Task {
    let topic: Topic
    let prompt: String
    var details: [String] = []
    var hint: String? = nil
    var kind: TaskKind = .number
    var slotLabels: [String] = []
    let expected: [String]

    var slotCount: Int {
        switch kind {
        case .number, .summe: return 1
        case .slots: return slotLabels.count
        }
    }
}

struct TopicStats: Codable {
    var correct: Int = 0
    var wrong: Int = 0
    var bestStreak: Int = 0
    var sessions: Int = 0
    var perfectSessions: Int = 0
}