import SwiftUI

/// Big touch-friendly number pad kids use instead of the system keyboard.
/// Digits are strings; `summe` tasks additionally allow "+".
struct KidKeypad: View {
    let allowPlus: Bool
    let onDigit: (String) -> Void
    let onBackspace: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9"], id: \.self) { d in
                    key(d) { onDigit(d) }
                }
                if allowPlus {
                    key("+") { onDigit("+") }
                } else {
                    Color.clear.frame(height: 0)
                }
                key("0") { onDigit("0") }
                key("⌫") { onBackspace() }
            }
        }
    }

    private func key(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.title.bold())
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color(.systemBackground))
                .foregroundStyle(.primary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.black.opacity(0.06), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        }
        .buttonStyle(BouncyStyle())
    }
}