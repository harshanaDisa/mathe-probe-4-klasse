import SwiftUI
import UIKit

// MARK: - Color helpers

extension UIColor {
    convenience init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = CGFloat((v >> 16) & 0xFF) / 255
        let g = CGFloat((v >> 8) & 0xFF) / 255
        let b = CGFloat(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}

extension Color {
    init(hex: String) {
        self.init(UIColor(hex: hex))
    }

    /// Adaptive color: `lightHex` in Light Mode, `darkHex` in Dark Mode.
    init(lightHex: String, darkHex: String) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: darkHex) : UIColor(hex: lightHex)
        })
    }
}

// MARK: - High-contrast config

/// Per-profile visibility switch. When on, outlines grow to 3pt and
/// fills stay fully opaque so every boundary is unmistakable.
enum KidThemeConfig {
    static var highContrast: Bool = false
    static var outlineWidth: CGFloat { highContrast ? 3 : 2 }
    static var fillOpacity: Double { highContrast ? 1.0 : 0.92 }
}

// MARK: - Topic theme tokens

/// Four visibility tokens per topic:
/// - `fill`:    deep vibrant hue for CTAs, active rings, progress bars
/// - `onFill`:  text on `fill` (white on every deep hue, >= 4.5:1)
/// - `ink`:     colored headings/numbers on `surface` (>= 5.5:1)
/// - `surface`: card background — soft tint in Light, dark tinted slate in Dark
/// - `border`:  crisp 2pt outline (3pt in High-Contrast Mode)
struct TopicTheme {
    let fill: Color
    let onFill: Color
    let ink: Color
    let surface: Color

    var border: Color { fill.opacity(KidThemeConfig.fillOpacity) }
    var borderWidth: CGFloat { KidThemeConfig.outlineWidth }
}

enum TopicThemes {
    static func theme(for topic: Topic) -> TopicTheme {
        switch topic {
        case .zahlDiktat:
            return TopicTheme(
                fill: Color(lightHex: "#C85A00", darkHex: "#E07A18"),
                onFill: .white,
                ink: Color(lightHex: "#8A3B00", darkHex: "#FFD08A"),
                surface: Color(lightHex: "#FFF6E0", darkHex: "#2D2214"))
        case .zerlegen:
            return TopicTheme(
                fill: Color(lightHex: "#D6362A", darkHex: "#F05446"),
                onFill: .white,
                ink: Color(lightHex: "#961B12", darkHex: "#FFB0A8"),
                surface: Color(lightHex: "#FEECE9", darkHex: "#2E1918"))
        case .stellentafel:
            return TopicTheme(
                fill: Color(lightHex: "#1B66D6", darkHex: "#4A90F5"),
                onFill: .white,
                ink: Color(lightHex: "#163F8F", darkHex: "#A8CCFF"),
                surface: Color(lightHex: "#E8F2FF", darkHex: "#142236"))
        case .zahlenstrahl:
            return TopicTheme(
                fill: Color(lightHex: "#0B827A", darkHex: "#26A69D"),
                onFill: .white,
                ink: Color(lightHex: "#0B5652", darkHex: "#99EAE4"),
                surface: Color(lightHex: "#E3F7F5", darkHex: "#122B2A"))
        case .rechenstrich:
            return TopicTheme(
                fill: Color(lightHex: "#15804B", darkHex: "#2CA86B"),
                onFill: .white,
                ink: Color(lightHex: "#0A5430", darkHex: "#9AE8BF"),
                surface: Color(lightHex: "#E5F7EE", darkHex: "#122B1F"))
        case .plaettchen:
            return TopicTheme(
                fill: Color(lightHex: "#6B3CD4", darkHex: "#946EF0"),
                onFill: .white,
                ink: Color(lightHex: "#4C229E", darkHex: "#D2BFFF"),
                surface: Color(lightHex: "#F0EAFF", darkHex: "#211936"))
        case .sachaufgaben:
            return TopicTheme(
                fill: Color(lightHex: "#C22570", darkHex: "#E64D97"),
                onFill: .white,
                ink: Color(lightHex: "#87144B", darkHex: "#FFAAD3"),
                surface: Color(lightHex: "#FCE8F3", darkHex: "#301726"))
        }
    }

    /// Semantic themes shared across topics.
    static let success = TopicTheme(
        fill: Color(lightHex: "#15804B", darkHex: "#2CA86B"),
        onFill: .white,
        ink: Color(lightHex: "#0A5430", darkHex: "#9AE8BF"),
        surface: Color(lightHex: "#E5F7EE", darkHex: "#122B1F"))

    static let retry = TopicTheme(
        fill: Color(lightHex: "#D6362A", darkHex: "#F05446"),
        onFill: .white,
        ink: Color(lightHex: "#961B12", darkHex: "#FFB0A8"),
        surface: Color(lightHex: "#FEECE9", darkHex: "#2E1918"))

    static let star = TopicTheme(
        fill: Color(lightHex: "#B77900", darkHex: "#E3A81E"),
        onFill: .white,
        ink: Color(lightHex: "#854D0E", darkHex: "#FCD34D"),
        surface: Color(lightHex: "#FEF7D6", darkHex: "#2E2612"))
}

// MARK: - Kid palette (adaptive, WCAG-safe)

/// Kid-friendly palette and reusable building blocks.
/// All colors adapt to Light/Dark Mode; fills are deep hues so white
/// text stays legible, soft variants are dark tinted slate in Dark Mode.
enum KidPalette {
    // Success / correct (Rechenstrich green family)
    static var mint: Color { TopicThemes.success.fill }
    static var mintSoft: Color { TopicThemes.success.surface }

    // Error / retry (Zerlegen coral family)
    static var coral: Color { TopicThemes.retry.fill }
    static var coralSoft: Color { TopicThemes.retry.surface }

    // Topic families mapped onto the v2 theme tokens
    static var sunny: Color { TopicThemes.theme(for: .zahlDiktat).fill }
    static var sunnySoft: Color { TopicThemes.theme(for: .zahlDiktat).surface }
    static var sky: Color { TopicThemes.theme(for: .stellentafel).fill }
    static var skySoft: Color { TopicThemes.theme(for: .stellentafel).surface }
    static var seafoam: Color { TopicThemes.theme(for: .zahlenstrahl).fill }
    static var seafoamSoft: Color { TopicThemes.theme(for: .zahlenstrahl).surface }
    static var grape: Color { TopicThemes.theme(for: .plaettchen).fill }
    static var grapeSoft: Color { TopicThemes.theme(for: .plaettchen).surface }
    static var bubblegum: Color { TopicThemes.theme(for: .sachaufgaben).fill }
    static var bubblegumSoft: Color { TopicThemes.theme(for: .sachaufgaben).surface }

    // Star / gold badges
    static var gold: Color { TopicThemes.star.ink }
    static var goldSoft: Color { TopicThemes.star.surface }

    /// Signature color per topic; used on tiles, detail views, and the dashboard.
    static func color(for topic: Topic) -> Color {
        TopicThemes.theme(for: topic).fill
    }

    static func softColor(for topic: Topic) -> Color {
        TopicThemes.theme(for: topic).surface
    }

    /// Elevated card surface (white in Light, dark slate in Dark).
    static var card: Color { Color(lightHex: "#FFFFFF", darkHex: "#1C2029") }

    /// App canvas background behind cards.
    static var canvas: Color { Color(lightHex: "#F5F7FC", darkHex: "#111318") }

    /// The Matheprobe exam date (school test this app prepares for).
    static let examDate: Date = {
        var c = DateComponents()
        c.year = 2026; c.month = 12; c.day = 10
        return Calendar.current.date(from: c) ?? Date()
    }()

    /// Whole days until a date; 0 today, negative when it has passed.
    static func daysUntil(_ date: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: Date()),
                                  to: cal.startOfDay(for: date)).day ?? 0
    }

    static var daysUntilExam: Int { daysUntil(examDate) }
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
/// `tint` is a deep fill; the label is always white on it (>= 4.5:1).
struct KidPrimaryButtonStyle: ButtonStyle {
    var tint: Color = KidPalette.mint
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(tint)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(KidThemeConfig.highContrast ? 0.9 : 0.25),
                                  lineWidth: KidThemeConfig.outlineWidth)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}