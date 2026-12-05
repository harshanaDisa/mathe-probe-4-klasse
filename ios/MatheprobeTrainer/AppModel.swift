import Foundation
import Combine

/// Explains one topic with a short video; narration is in German.
struct ExplainerVideo: Identifiable, Equatable {
    let id: String  // resource name without extension
    let title: String
    let desc: String
}

/// All bundled explainer videos, one per training topic.
enum VideoCatalog {
    static let all: [ExplainerVideo] = [
        ExplainerVideo(id: "rechenstrich", title: "Addieren am Rechenstrich",
                       desc: "306 + 333 Schritt für Schritt: erst Hunderte, dann Zehner, dann Einer."),
        ExplainerVideo(id: "zahlendiktat", title: "Zahlendiktat",
                       desc: "Wortzahl in Ziffern schreiben — und an Nullen als Platzhalter denken."),
        ExplainerVideo(id: "zahl_zerlegen", title: "Zahl zerlegen",
                       desc: "Stellenwerte als Plusaufgabe: 253 = 200 + 50 + 3 — und umgekehrt."),
        ExplainerVideo(id: "stellentafel", title: "Stellentafel",
                       desc: "Zahlen an der Stellentafel ablesen: HT, ZT, T, H, Z, E."),
        ExplainerVideo(id: "zahlenstrahl", title: "Zahlenstrahl",
                       desc: "Vorgänger und Nachfolger finden: plus eins oder minus eins."),
        ExplainerVideo(id: "plaettchen", title: "Plättchen",
                       desc: "Hunderter-, Zehner- und Tausenderplättchen an der Stellentafel legen."),
        ExplainerVideo(id: "sachaufgaben", title: "Sachaufgaben",
                       desc: "Erst die Frage unterstreichen, dann addieren oder subtrahieren.")
    ]
}

/// UI states of the app.
enum Screen: Equatable {
    case home
    case training(Topic)
    case summary(Topic, score: Int, total: Int)
    case video(ExplainerVideo)
}

/// Feedback shown after checking an answer.
struct Feedback {
    let correct: Bool
    let solution: [String]
    let hint: String?
}

final class AppModel: ObservableObject {

    private let generator = TaskGenerator()
    private let store = ProgressStore()

    @Published var screen: Screen = .home
    @Published var sessionLength: Int = 10

    /// Topic where help is needed most: lowest share of correct answers
    /// (tie: most attempts). Used by the quick-start button on the home tab.
    func weakestTopic() -> Topic {
        let stats = statsAll()
        return Topic.allCases.min { a, b in
            let sa = stats[a.id] ?? TopicStats()
            let sb = stats[b.id] ?? TopicStats()
            let ra = Double(sa.correct) / Double(max(1, sa.correct + sa.wrong))
            let rb = Double(sb.correct) / Double(max(1, sb.correct + sb.wrong))
            if ra != rb { return ra < rb }
            return (sa.correct + sa.wrong) > (sb.correct + sb.wrong)
        } ?? Topic.zahlDiktat
    }

    // current training state
    @Published var tasks: [Task] = []
    @Published var taskIndex: Int = 0
    @Published var answers: [String] = [""]
    @Published var feedback: Feedback? = nil
    @Published var score: Int = 0
    private var streak = 0
    @Published var checked: Bool = false

    // stats for home screen
    @Published var statsVersion: Int = 0

    func statsAll() -> [String: TopicStats] { store.allStats() }

    var currentTask: Task? {
        tasks.indices.contains(taskIndex) ? tasks[taskIndex] : nil
    }

    func startTopic(_ topic: Topic) {
        tasks = generator.generateSession(topic: topic, count: sessionLength)
        taskIndex = 0
        score = 0
        streak = 0
        feedback = nil
        checked = false
        answers = Array(repeating: "", count: tasks.first?.slotCount ?? 1)
        screen = .training(topic)
    }

    func setAnswer(_ index: Int, _ value: String) {
        if answers.indices.contains(index) { answers[index] = value }
    }

    func submit() {
        guard let task = currentTask, feedback == nil else { return }
        let result = AnswerChecker.check(task: task, answers: answers)
        if result.correct {
            score += 1
            streak += 1
        } else {
            streak = 0
        }
        store.record(topic: task.topic, correct: result.correct, streak: streak)
        feedback = Feedback(correct: result.correct, solution: result.solution, hint: task.hint)
        checked = true
    }

    func next() {
        feedback = nil
        checked = false
        let nextIndex = taskIndex + 1
        if nextIndex >= tasks.count {
            if case .training(let topic) = screen {
                store.recordSession(topic: topic, perfect: score >= tasks.count)
                screen = .summary(topic, score: score, total: tasks.count)
            }
            statsVersion += 1
        } else {
            taskIndex = nextIndex
            answers = Array(repeating: "", count: currentTask?.slotCount ?? 1)
        }
    }

    func showVideo(_ video: ExplainerVideo) {
        screen = .video(video)
    }

    func backHome() {
        screen = .home
        statsVersion += 1
    }

    func retryTopic() {
        if case .summary(let topic, _, _) = screen { startTopic(topic) }
    }

    func resetStats() {
        store.reset()
        statsVersion += 1
    }
}