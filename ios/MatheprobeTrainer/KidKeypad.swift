import SwiftUI

/// Big touch-friendly number pad kids use instead of the system keyboard.
/// Elevated keys with crisp 2pt borders; coral backspace; long-press ⌫ clears
/// the active slot (shows "C").
struct KidKeypad: View {
    let allowPlus: Bool
    let onDigit: (String) -> Void
    let onBackspace: () -> Void
    var onClear: (() -> Void)? = nil

    @State private var longPressActive = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9"], id: \.self) { d in
                    key(d, tint: nil) { onDigit(d) }
                }
                if allowPlus {
                    key("+", tint: nil) { onDigit("+") }
                } else {
                    Color.clear.frame(height: 0)
                }
                key("0", tint: nil) { onDigit("0") }
                backspaceKey
            }
        }
    }

    private var backspaceKey: some View {
        Button {
            onBackspace()
        } label: {
            Text(longPressActive ? "C" : "⌫")
                .font(.title.bold())
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(KidPalette.coralSoft)
                .foregroundStyle(KidPalette.coral)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(KidPalette.coral, lineWidth: KidThemeConfig.outlineWidth)
                )
                .shadow(color: .black.opacity(0.10), radius: 2, y: 2)
        }
        .buttonStyle(BouncyStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.6)
                .onEnded { _ in
                    longPressActive = true
                    onClear?()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        longPressActive = false
                    }
                }
        )
    }

    private func key(_ label: String, tint: Color?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.title.bold())
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(KidPalette.card)
                .foregroundStyle(.primary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(KidThemeConfig.highContrast ? 0.5 : 0.18),
                                      lineWidth: KidThemeConfig.outlineWidth)
                )
                .shadow(color: .black.opacity(0.12), radius: 2, y: 2)
        }
        .buttonStyle(BouncyStyle())
    }
}