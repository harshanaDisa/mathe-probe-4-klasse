import SwiftUI

/// Training screen. iPad (regular width) gets a two-column layout:
/// progress/prompt/answers/feedback on the left, keypad + action on the right.
/// Compact widths (iPhone, narrow Split View) stay single-column.
struct TrainingView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedSlot = 0
    @State private var showHint = false
    @State private var showBugReport = false
    @State private var bugDiagnostic: FeedbackDiagnostic?
    @State private var bugScreenshot: Data?
    @State private var screenshotCaptureFailed = false

    var body: AnyView {
        guard let task = model.currentTask else {
            return AnyView(EmptyView())
        }
        let theme = TopicThemes.theme(for: task.topic)

        let leftColumn = leftColumnContent(task, theme)
        let rightColumn = rightColumnContent(task, theme)

        return AnyView(
            Group {
                if sizeClass == .regular {
                    HStack(alignment: .top, spacing: 24) {
                        leftColumn
                        rightColumn
                            .frame(maxWidth: 360)
                    }
                    .padding(20)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            leftColumn
                            rightColumn
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 16)
                    }
                }
            }
            .background(KidPalette.canvas)
            .sheet(isPresented: $showBugReport) {
                FeedbackSheet(
                    initialKind: .bug,
                    diagnostic: bugDiagnostic,
                    screenshotData: bugScreenshot,
                    screenshotCaptureFailed: screenshotCaptureFailed
                )
            }
        )
    }

    // MARK: Left column — progress, prompt, answers, feedback

    @ViewBuilder
    private func leftColumnContent(_ task: Task, _ theme: TopicTheme) -> some View {
        VStack(spacing: 16) {
            // Header: back button + progress + topic badge
            HStack(spacing: 12) {
                Button {
                    model.backHome()
                } label: {
                    Image(systemName: "chevron.left")
                        .bold()
                        .padding(12)
                        .background(Circle().fill(theme.surface))
                        .foregroundStyle(theme.ink)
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
                    .tint(theme.fill)
                    Text("Aufgabe \(model.taskIndex + 1) von \(model.tasks.count)   ·   Punkte: \(model.score)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    openBugReport(for: task)
                } label: {
                    Image(systemName: "ladybug")
                        .font(.title3.bold())
                        .padding(10)
                        .background(Circle().fill(theme.surface))
                        .foregroundStyle(theme.ink)
                }
                .accessibilityLabel("Fehler melden")
            }

            // Task prompt card
            promptCard(task, theme)

            // Answer display: big tappable boxes
            AnswerBoxes(
                task: task,
                selectedSlot: $selectedSlot,
                theme: theme,
                locked: model.feedback != nil
            )

            // Feedback banner with mascot reaction
            if let fb = model.feedback {
                feedbackBanner(fb, theme)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func openBugReport(for task: Task) {
        bugDiagnostic = FeedbackDiagnostic(
            topic: task.topic.id,
            taskNumber: model.taskIndex + 1,
            taskCount: model.tasks.count,
            prompt: task.prompt,
            details: task.details,
            answers: model.answers,
            expected: task.expected,
            checkedResult: model.feedback.map { $0.correct ? "Richtig" : "Falsch" }
        )
        bugScreenshot = FeedbackScreenCapture.jpeg()
        screenshotCaptureFailed = bugScreenshot == nil
        showBugReport = true
    }

    private func promptCard(_ task: Task, _ theme: TopicTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(task.prompt)
                .font(.headline)
            ForEach(task.details, id: \.self) { line in
                Text(line)
                    .font(.title2.bold())
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
            if let hint = task.hint {
                if showHint {
                    Text("💡 \(hint)")
                        .font(.subheadline)
                        .foregroundStyle(theme.ink)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                } else if model.feedback == nil {
                    Button {
                        showHint = true
                    } label: {
                        Label("Tipp zeigen", systemImage: "lightbulb")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.fill)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(theme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(theme.border, lineWidth: theme.borderWidth)
        )
    }

    private func feedbackBanner(_ fb: Feedback, _ theme: TopicTheme) -> some View {
        let success = fb.correct
        let accent = success ? TopicThemes.success : TopicThemes.retry
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                // Mascot reaction with the child's avatar
                Text(model.activeProfile.avatar)
                    .font(.system(size: 34))
                    .scaleEffect(success ? 1.15 : 1.0)
                    .animation(.spring(response: 0.35, dampingFraction: 0.5), value: success)
                VStack(alignment: .leading, spacing: 2) {
                    Text(success ? "🎉 Richtig!" : "💪 Noch nicht ganz.")
                        .font(.headline)
                        .foregroundStyle(accent.ink)
                    Text(success
                         ? ["Super!", "Weiter so, \(model.activeProfile.name)!", "Genau richtig!"].randomElement()!
                         : "Kein Problem — schau dir den Tipp an!")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if !fb.correct {
                Text("Lösung: \(fb.solution.joined(separator: ", "))")
                    .font(.body.bold())
                    .monospacedDigit()
            }
            if let hint = fb.hint {
                Text("Tipp: \(hint)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(accent.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(accent.border, lineWidth: accent.borderWidth)
        )
    }

    // MARK: Right column — keypad + action

    @ViewBuilder
    private func rightColumnContent(_ task: Task, _ theme: TopicTheme) -> some View {
        VStack(spacing: 14) {
            if model.feedback == nil {
            // "Nächstes Feld" convenience for multi-slot tasks
                if task.kind == .slots {
                    Button {
                        advanceToNextEmptySlot(task)
                    } label: {
                        Label("Nächstes Feld →", systemImage: "arrow.right.circle")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.fill)
                }

                KidKeypad(
                    allowPlus: task.kind == .summe,
                    onDigit: { digit in
                        SoundEffects.shared.keypadTap(hapticsEnabled: model.activeProfile.hapticsEnabled)
                        guard selectedSlot < model.answers.count else { return }
                        model.setAnswer(selectedSlot, model.answers[selectedSlot] + digit)
                    },
                    onBackspace: {
                        SoundEffects.shared.keypadTap(hapticsEnabled: model.activeProfile.hapticsEnabled)
                        guard selectedSlot < model.answers.count else { return }
                        let s = model.answers[selectedSlot]
                        model.setAnswer(selectedSlot, String(s.dropLast()))
                    },
                    onClear: {
                        guard selectedSlot < model.answers.count else { return }
                        model.setAnswer(selectedSlot, "")
                    }
                )

                Button {
                    model.submit()
                } label: {
                    Text("Antwort prüfen")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(KidPrimaryButtonStyle(tint: theme.fill))
                .disabled(!model.answers.allSatisfy({ !$0.isEmpty }))
            } else {
                Button {
                    model.next()
                    selectedSlot = 0
                    showHint = false
                } label: {
                    Text(model.taskIndex + 1 >= model.tasks.count ? "🏁 Auswertung ansehen" : "Weiter →")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(KidPrimaryButtonStyle(tint: theme.fill))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func advanceToNextEmptySlot(_ task: Task) {
        guard task.kind == .slots else { return }
        for offset in 1..<task.slotCount {
            let idx = (selectedSlot + offset) % task.slotCount
            if idx < model.answers.count && model.answers[idx].isEmpty {
                selectedSlot = idx
                return
            }
        }
    }
}

/// Big answer boxes; tap to choose the active slot. For `.number` tasks the
/// typed digits are shown thousands-grouped (e.g. "605 200") while the raw
/// string stays intact for the answer checker. After checking, each slot gets
/// a green/red validation border.
private struct AnswerBoxes: View {
    let task: Task
    @Binding var selectedSlot: Int
    let theme: TopicTheme
    let locked: Bool

    @EnvironmentObject private var model: AppModel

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
                    boxContent(i)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func boxContent(_ i: Int) -> some View {
        let raw = answer(i)
        let display = task.kind == .number ? groupDigits(raw) : raw
        let isActive = selectedSlot == i && !locked
        let (borderColor, borderWidth) = validationStyle(i)

        Text(display.isEmpty ? "–" : display)
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(KidPalette.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(borderColor, lineWidth: borderWidth)
                    )
            )
            .shadow(color: isActive ? theme.fill.opacity(0.35) : .clear, radius: 6)
            .contentShape(Rectangle())
            .onTapGesture {
                if !locked { selectedSlot = i }
            }
    }

    /// Green/red borders per slot once the answer has been checked.
    private func validationStyle(_ i: Int) -> (Color, CGFloat) {
        guard locked else {
            if selectedSlot == i { return (theme.fill, 3) }
            return (Color.primary.opacity(KidThemeConfig.highContrast ? 0.4 : 0.18), KidThemeConfig.outlineWidth)
        }
        let ok: Bool
        if let results = model.feedback?.slotResults, i < results.count {
            ok = results[i]
        } else {
            let raw = answer(i)
            let expected = i < task.expected.count ? task.expected[i] : ""
            let normalized = AnswerChecker.normalize(raw)
            ok = !normalized.isEmpty && normalized == expected
        }
        return ok ? (TopicThemes.success.fill, 3) : (TopicThemes.retry.fill, 3)
    }

    private func answer(_ i: Int) -> String {
        guard i < model.answers.count else { return "" }
        return model.answers[i]
    }

    /// "605200" → "605 200"; groups digits from the right in threes.
    private func groupDigits(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber }
        guard !digits.isEmpty else { return "" }
        let chars = Array(digits)
        let fromRight = chars.count % 3
        var out = ""
        for (idx, c) in chars.enumerated() {
            if idx != 0 && (idx - fromRight) % 3 == 0 { out.append(" ") }
            out.append(c)
        }
        return out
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
        topic?.title ?? (model.isRetrySession ? "Fehler-Wiederholung" : "Matheprobe-Mix")
    }

    var body: some View {
        ZStack {
            KidPalette.canvas.ignoresSafeArea()
            VStack(spacing: 16) {
                Text(score == total ? "🏆" : (score >= total / 2 ? "🎉" : "💪"))
                    .font(.system(size: 72))
                if score >= total / 2 && total > 0 {
                    // Mascot cheer with the child's avatar
                    Text(model.activeProfile.avatar)
                        .font(.system(size: 40))
                        .scaleEffect(1.1)
                        .animation(.spring(response: 0.4, dampingFraction: 0.5), value: score)
                }
                Text("\(titleText) — Auswertung")
                    .font(.title2.bold())
                Text("Punkte: \(score) / \(total)")
                    .font(.title.bold())
                    .monospacedDigit()
                    .foregroundStyle(accent)
                Text(starsEarnedText)
                    .font(.subheadline.bold())
                    .foregroundStyle(KidPalette.gold)
                Text(message)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(spacing: 12) {
                    // Retry mistakes first when there are any — the whole point.
                    if !model.missedTasks.isEmpty {
                        Button {
                            model.retryMistakes()
                        } label: {
                            Text("🎯 Fehler nochmal üben (\(model.missedTasks.count))")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(KidPrimaryButtonStyle(tint: TopicThemes.retry.fill))
                    }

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
        .onAppear {
            if celebration {
                let profile = model.activeProfile
                SoundEffects.shared.celebration(soundEnabled: profile.soundEnabled,
                                               hapticsEnabled: profile.hapticsEnabled)
            }
        }
    }

    private var starsEarnedText: String {
        var earned = 3 // session bonus
        if score >= total && total > 0 { earned += 5 }
        earned += score // +1 per correct answer
        return "⭐ +\(earned) Sterne für \(model.activeProfile.name)"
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