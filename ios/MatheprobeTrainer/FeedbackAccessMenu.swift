import SwiftUI

struct FeedbackAccessMenu: View {
    @EnvironmentObject private var model: AppModel
    @State private var presentation: FeedbackPresentation?

    var body: some View {
        Menu {
            Button {
                open(.bug)
            } label: {
                Label("Fehler melden", systemImage: "ladybug")
            }
            Button {
                open(.feature)
            } label: {
                Label("Wunsch / Idee senden", systemImage: "lightbulb")
            }
        } label: {
            Label("Feedback", systemImage: "bubble.left.and.bubble.right")
                .font(.subheadline.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(KidPalette.sky, in: Capsule())
                .foregroundStyle(.white)
        }
        .accessibilityLabel("Fehler melden oder Wunsch senden")
        .sheet(item: $presentation) { draft in
            FeedbackSheet(
                initialKind: draft.kind,
                diagnostic: draft.diagnostic,
                screenshotData: draft.screenshotData,
                screenshotCaptureFailed: draft.screenshotCaptureFailed
            )
        }
    }

    private func open(_ kind: FeedbackKind) {
        var diagnostic: FeedbackDiagnostic?
        if kind == .bug, case .training(_) = model.screen, let task = model.currentTask {
            diagnostic = FeedbackDiagnostic(
                topic: task.topic.id,
                taskNumber: model.taskIndex + 1,
                taskCount: model.tasks.count,
                prompt: task.prompt,
                details: task.details,
                answers: model.answers,
                expected: task.expected,
                checkedResult: model.feedback.map { $0.correct ? "Richtig" : "Falsch" }
            )
        }

        let screenshotData = kind == .bug ? FeedbackScreenCapture.jpeg() : nil
        presentation = FeedbackPresentation(
            kind: kind,
            diagnostic: diagnostic,
            screenshotData: screenshotData,
            screenshotCaptureFailed: kind == .bug && screenshotData == nil
        )
    }
}

private struct FeedbackPresentation: Identifiable {
    let id = UUID()
    let kind: FeedbackKind
    let diagnostic: FeedbackDiagnostic?
    let screenshotData: Data?
    let screenshotCaptureFailed: Bool
}
