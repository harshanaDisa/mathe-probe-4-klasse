import SwiftUI

/// Safety gate for destructive actions: the child must solve a quick
/// multiplication so siblings cannot wipe each other's scores by accident.
struct ParentGateView: View {
    let action: String
    let onPassed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var a = Int.random(in: 6...9)
    @State private var b = Int.random(in: 6...9)
    @State private var answer = ""
    @State private var wrongCount = 0

    private var answerCorrect: Bool {
        Int(answer) == a * b
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text("🔒")
                    .font(.system(size: 56))
                Text("Nur für Eltern")
                    .font(.title2.bold())
                Text("Löse diese Aufgabe, um „\(action)“ freizugeben:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Text("\(a) × \(b) = ?")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .monospacedDigit()

                TextField("Antwort", text: $answer)
                    .font(.title)
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .frame(width: 140)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if wrongCount > 0 {
                    Text("Noch nicht ganz — überleg es nochmal! 💪")
                        .font(.caption)
                        .foregroundStyle(KidPalette.coral)
                }

                Button {
                    if answerCorrect {
                        onPassed()
                    } else {
                        wrongCount += 1
                        // Fresh numbers so guessing by trial fails.
                        a = Int.random(in: 6...9)
                        b = Int.random(in: 6...9)
                        answer = ""
                    }
                } label: {
                    Label("Prüfen", systemImage: "checkmark.seal.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(KidPrimaryButtonStyle(tint: KidPalette.sky))
                .disabled(answer.isEmpty)
                .padding(.horizontal, 24)

                Button("Abbrechen") { dismiss() }
                    .font(.headline)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(24)
            .navigationTitle("Eltern-Sperre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }
}