import SwiftUI

struct TrainingView: View {
    @EnvironmentObject var model: AppModel
    @State private var selectedSlot = 0

    var body: AnyView {
        guard let task = model.currentTask else {
            return AnyView(EmptyView())
        }
        let accent = KidPalette.color(for: task.topic)
        let soft = KidPalette.softColor(for: task.topic)

        return AnyView(
            ScrollView {
                VStack(spacing: 16) {
                    // Header: back button + progress + topic badge
                    HStack(spacing: 12) {
                        Button {
                            model.backHome()
                        } label: {
                            Image(systemName: "chevron.left")
                                .bold()
                                .padding(12)
                                .background(Circle().fill(soft))
                                .foregroundStyle(accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(task.topic.emoji)
                                Text(task.topic.title)
                                    .font(.headline)
                            }
                            ProgressView(
                                value: Double(model.taskIndex + (model.checked ? 1 : 0)),
                                total: Double(model.tasks.count)
                            )
                            .tint(accent)
                            Text("Aufgabe \(model.taskIndex + 1) von \(model.tasks.count)   ·   Punkte: \(model.score)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    // Task prompt card
                    VStack(alignment: .leading, spacing: 10) {
                        Text(task.prompt)
                            .font(.headline)
                        ForEach(task.details, id: \.self) { line in
                            Text(line)
                                .font(.title2.bold())
                                .frame(maxWidth: .infinity, alignment: .center)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 20).fill(soft.opacity(0.5)))

                    // Answer display: big tappable boxes
                    AnswerBoxes(
                        task: task,
                        selectedSlot: $selectedSlot,
                        accent: accent,
                        locked: model.feedback != nil
                    )

                    // Feedback banner
                    if let fb = model.feedback {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(fb.correct ? "🎉 Richtig!" : "💪 Noch nicht ganz.")
                                    .font(.headline)
                                Spacer()
                            }
                            if !fb.correct {
                                Text("Lösung: \(fb.solution.joined(separator: ", "))")
                                    .font(.body.bold())
                            }
                            if let hint = fb.hint {
                                Text("Tipp: \(hint)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16).fill((fb.correct ? KidPalette.mint : KidPalette.coral).opacity(0.15)))
                    }

                    // Keypad while answering
                    if model.feedback == nil {
                        KidKeypad(
                            allowPlus: task.kind == .summe,
                            onDigit: { digit in
                                guard selectedSlot < model.answers.count else { return }
                                model.setAnswer(selectedSlot, model.answers[selectedSlot] + digit)
                            },
                            onBackspace: {
                                guard selectedSlot < model.answers.count else { return }
                                let s = model.answers[selectedSlot]
                                model.setAnswer(selectedSlot, String(s.dropLast()))
                            }
                        )
                        .padding(.horizontal, 20)

                        Button {
                            model.submit()
                        } label: {
                            Text("Antwort prüfen")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(KidPrimaryButtonStyle(tint: accent))
                        .disabled(!model.answers.allSatisfy({ !$0.isEmpty }))
                        .padding(.horizontal, 20)
                    } else {
                        Button {
                            model.next()
                            selectedSlot = 0
                        } label: {
                            Text(model.taskIndex + 1 >= model.tasks.count ? "🏁 Auswertung ansehen" : "Weiter →")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(KidPrimaryButtonStyle(tint: accent))
                        .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 20)
                }
                .padding(.top, 8)
            }
        )
    }
}

/// Big answer boxes above the keypad; tap to choose the active slot.
private struct AnswerBoxes: View {
    let task: Task
    @Binding var selectedSlot: Int
    let accent: Color
    let locked: Bool

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<task.slotCount, id: \.self) { i in
                VStack(spacing: 6) {
                    if task.kind == .slots {
                        Text(i < task.slotLabels.count ? task.slotLabels[i] : "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Text(model_text(i))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color(.secondarySystemGroupedBackground))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .strokeBorder(selectedSlot == i && !locked ? accent : Color.gray.opacity(0.25),
                                                      lineWidth: selectedSlot == i && !locked ? 3 : 1.5)
                                )
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !locked { selectedSlot = i }
                        }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    @EnvironmentObject private var model: AppModel

    private func model_text(_ i: Int) -> String {
        guard i < model.answers.count else { return "" }
        let a = model.answers[i]
        return a.isEmpty ? "–" : a
    }
}

struct SummaryView: View {
    let topic: Topic?
    let score: Int
    let total: Int

    @EnvironmentObject var model: AppModel

    private var celebration: Bool { score >= total / 2 && total > 0 }
    private var accent: Color {
        topic.map { KidPalette.color(for: $0) } ?? KidPalette.sunny
    }
    private var titleText: String {
        topic?.title ?? "Matheprobe-Mix"
    }

    var body: some View {
        ZStack {
            VStack(spacing: 16) {
                Text(score == total ? "🏆" : (score >= total / 2 ? "🎉" : "💪"))
                    .font(.system(size: 72))
                Text("\(titleText) — Auswertung")
                    .font(.title2.bold())
                Text("Punkte: \(score) / \(total)")
                    .font(.title.bold())
                    .foregroundStyle(accent)
                Text(message)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(spacing: 12) {
                    Button {
                        model.retryTopic()
                    } label: {
                        Text("🔁 Nochmal üben")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KidPrimaryButtonStyle(tint: accent))

                    Button {
                        model.backHome()
                    } label: {
                        Text("Zurück zur Übersicht")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding(.top, 8)

                Spacer()
            }
            .padding(24)

            if celebration {
                ConfettiView(count: 70)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    private var message: String {
        if score == total {
            return "Perfekt! So macht die Matheprobe keinen Stress mehr."
        } else if score >= total / 2 {
            return "Gut! Noch einmal üben und es wird perfekt."
        } else {
            return "Training macht stark. Probier es nochmal!"
        }
    }
}