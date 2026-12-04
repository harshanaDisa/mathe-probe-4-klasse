import SwiftUI

struct TrainingView: View {
    @EnvironmentObject var model: AppModel

    var body: AnyView {
        guard let task = model.currentTask else { return AnyView(EmptyView()) }
        return AnyView(
            ScrollView {
                VStack(spacing: 14) {
                    // header: topic, progress, score, back
                    HStack {
                        Button { model.backHome() } label: {
                            Label("Zurück", systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        VStack(alignment: .leading) {
                            Text("\(task.topic.emoji) \(task.topic.title)").font(.headline)
                            Text("Aufgabe \(model.taskIndex + 1) von \(model.tasks.count)   ·   Punkte: \(model.score)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    ProgressView(value: Double(model.taskIndex + (model.checked ? 1 : 0)),
                                 total: Double(model.tasks.count))

                    // task card
                    VStack(spacing: 8) {
                        Text(task.prompt).font(.headline)
                        ForEach(task.details, id: \.self) { line in
                            Text(line)
                                .font(.title2.bold())
                                .frame(maxWidth: .infinity, alignment: .center)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // answer inputs
                    switch task.kind {
                    case .number, .summe:
                        TextField(
                            task.kind == .summe ? "Plusaufgabe, z. B. 600000+30000+200" : "Deine Antwort",
                            text: Binding(
                                get: { model.answers.first ?? "" },
                                set: { model.setAnswer(0, $0) }
                            )
                        )
                        .font(.title2)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(task.kind == .summe ? .numbersAndPunctuation : .numberPad)
                        .disabled(model.feedback != nil)
                        .padding(.horizontal)
                    case .slots:
                        HStack(spacing: 8) {
                            ForEach(task.slotLabels.indices, id: \.self) { i in
                                VStack(spacing: 4) {
                                    Text(task.slotLabels[i]).font(.caption.bold())
                                    TextField("", text: Binding(
                                        get: { i < model.answers.count ? model.answers[i] : "" },
                                        set: { model.setAnswer(i, $0) }
                                    ))
                                    .font(.body)
                                    .multilineTextAlignment(.center)
                                    .keyboardType(.numberPad)
                                    .disabled(model.feedback != nil)
                                    .textFieldStyle(.roundedBorder)
                                }
                            }
                        }
                    }

                    // feedback
                    if let fb = model.feedback {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fb.correct ? "Richtig! 🎉" : "Leider falsch.")
                                .font(.headline)
                                .foregroundStyle(fb.correct ? Color.accentColor : .red)
                            if !fb.correct {
                                Text("Richtige Lösung: \(fb.solution.joined(separator: ", "))")
                                if let hint = fb.hint {
                                    Text("Tipp: \(hint)").font(.caption)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background((fb.correct ? Color.accentColor : .red).opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // actions
                    if model.feedback == nil {
                        Button("Prüfen") { model.submit() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.answers.allSatisfy({ !$0.isEmpty }))
                            .frame(maxWidth: .infinity)
                    } else {
                        Button(model.taskIndex + 1 >= model.tasks.count ? "Auswertung ansehen" : "Weiter →") {
                            model.next()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(16)
            }
        )
    }
}

struct SummaryView: View {
    @EnvironmentObject var model: AppModel
    let topic: Topic
    let score: Int
    let total: Int

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(score == total ? "🏆" : (score >= total / 2 ? "🎉" : "💪"))
                .font(.system(size: 72))
            Text("\(topic.title) — Auswertung").font(.title2.bold())
            Text("Punkte: \(score) / \(total)").font(.title.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                Button("Nochmal üben") { model.retryTopic() }
                    .buttonStyle(.borderedProminent)
                Button("Zurück zur Übersicht") { model.backHome() }
                    .buttonStyle(.bordered)
            }
            .padding(.top, 16)
            Spacer()
        }
        .padding(24)
    }

    private var message: String {
        if score == total { return "Perfekt! So macht die Matheprobe keinen Stress mehr." }
        if score >= total / 2 { return "Gut! Noch einmal üben und es wird perfekt." }
        return "Training macht stark. Probier es nochmal!"
    }
}