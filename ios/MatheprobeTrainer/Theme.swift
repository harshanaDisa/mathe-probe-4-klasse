import SwiftUI

/// Kid-friendly palette and reusable building blocks for the redesign.
enum KidPalette {
    static let mint = Color(red: 0.30, green: 0.76, blue: 0.55)
    static let mintSoft = Color(red: 0.85, green: 0.95, blue: 0.89)
    static let coral = Color(red: 0.98, green: 0.48, blue: 0.38)
    static let coralSoft = Color(red: 1.00, green: 0.90, blue: 0.87)
    static let sunny = Color(red: 1.00, green: 0.76, blue: 0.20)
    static let sunnySoft = Color(red: 1.00, green: 0.95, blue: 0.80)
    static let sky = Color(red: 0.36, green: 0.64, blue: 0.95)
    static let skySoft = Color(red: 0.86, green: 0.93, blue: 1.00)
    static let grape = Color(red: 0.64, green: 0.48, blue: 0.93)
    static let grapeSoft = Color(red: 0.91, green: 0.88, blue: 1.00)
    static let bubblegum = Color(red: 0.95, green: 0.52, blue: 0.72)
    static let bubblegumSoft = Color(red: 1.00, green: 0.89, blue: 0.94)
    static let seafoam = Color(red: 0.20, green: 0.72, blue: 0.70)
    static let seafoamSoft = Color(red: 0.85, green: 0.95, blue: 0.94)
    static let gold = Color(red: 0.95, green: 0.70, blue: 0.10)
    static let goldSoft = Color(red: 1.00, green: 0.95, blue: 0.78)

    /// Signature color per topic; used on tiles, detail views, and the dashboard.
    static func color(for topic: Topic) -> Color {
        switch topic {
        case .zahlDiktat: return sunny
        case .zerlegen: return coral
        case .stellentafel: return sky
        case .zahlenstrahl: return seafoam
        case .rechenstrich: return mint
        case .plaettchen: return grape
        case .sachaufgaben: return bubblegum
        }
    }

    static func softColor(for topic: Topic) -> Color {
        switch topic {
        case .zahlDiktat: return sunnySoft
        case .zerlegen: return coralSoft
        case .stellentafel: return skySoft
        case .zahlenstrahl: return seafoamSoft
        case .rechenstrich: return mintSoft
        case .plaettchen: return grapeSoft
        case .sachaufgaben: return bubblegumSoft
        }
    }

    /// The Matheprobe exam date (school test this app prepares for).
    static let examDate: Date = {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 10
        return Calendar.current.date(from: c) ?? Date()
    }()

    /// Whole days until the exam; 0 today, negative when it has passed.
    static var daysUntilExam: Int {
        let cal = Calendar.current
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: Date()),
                                  to: cal.startOfDay(for: examDate)).day ?? 0
    }
}

/// Springy press effect, like a squishy toy.
struct BouncyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6),
                       value: configuration.isPressed)
    }
}

/// Big, high-contrast action button for a 10-year-old's fingers.
struct KidPrimaryButtonStyle: ButtonStyle {
    var tint: Color = KidPalette.mint
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(tint)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}