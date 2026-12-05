import SwiftUI
import WebKit

/// Weak bridge between WKUserContentController and the coordinator.
///
/// `WKUserContentController` retains this proxy strongly, while the proxy only
/// holds a **weak** reference to `MathRunnerCoordinator` — that breaks the
/// WKWebView ↔ coordinator retain cycle the runner plan warns about.
final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: MathRunnerCoordinator?

    init(delegate: MathRunnerCoordinator) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.handle(message: message)
    }
}

/// Keeps a weak handle on the WebView coordinator so SwiftUI events
/// (scene phase, tab switches, profile changes, topic filter) can drive
/// the game without holding the coordinator alive themselves.
final class RunnerBridge: ObservableObject {
    weak var coordinator: MathRunnerCoordinator?

    func pause() { coordinator?.setPaused(true) }
    func resume() { coordinator?.setPaused(false) }
    func syncConfig() { coordinator?.pushConfig() }
    func resetTopic(_ filter: Topic?) { coordinator?.applyTopicReset(filter: filter) }
    func restart() { coordinator?.applyTopicReset(filter: coordinator?.topicFilter) }
}

/// Payloads pushed into `window.MathRunner` in game.js.
private struct RunnerConfig: Encodable {
    let name: String
    let avatar: String
    let accentHex: String
    let highContrast: Bool
    let highScore: Int
}

private struct TopicResetPayload: Encodable {
    let topicLabel: String
    let questions: [RunnerQuestion]
}

/// Handles messages coming from game.js and pushes config/questions out.
/// All persistence goes through `AppModel` → `ProgressStore` / `ProfileStore`.
final class MathRunnerCoordinator: NSObject {
    weak var model: AppModel?
    weak var webView: WKWebView?
    var topicFilter: Topic? = nil

    private let generator = MathRunnerQuestionGenerator()

    init(model: AppModel) {
        self.model = model
    }

    // MARK: Incoming messages from JS

    func handle(message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            pushConfig()
            pushQuestions()

        case "requestQuestions":
            pushQuestions()

        case "gateResult":
            let topicId = body["topicId"] as? String ?? ""
            let correct = body["correct"] as? Bool ?? false
            let seconds = body["seconds"] as? Int ?? 0
            let streak = body["streak"] as? Int ?? 0
            model?.recordRunnerAnswer(topicId: topicId, correct: correct,
                                      seconds: seconds, streak: streak)

        case "coinCollected":
            if let m = model {
                SoundEffects.shared.keypadTap(hapticsEnabled: m.activeProfile.hapticsEnabled)
            }

        case "gameOver":
            let score = body["score"] as? Int ?? 0
            let correctCount = body["correctCount"] as? Int ?? 0
            let totalGates = body["totalGates"] as? Int ?? 0
            let bestStreak = body["bestStreak"] as? Int ?? 0
            let coins = body["coins"] as? Int ?? 0
            model?.recordRunnerRunFinished(score: score,
                                           correctCount: correctCount,
                                           totalGates: totalGates,
                                           bestStreak: bestStreak,
                                           coins: coins)

        case "error":
            let msg = body["message"] as? String ?? "unbekannt"
            NSLog("MathRunner JS error: %@", msg)

        default:
            break
        }
    }

    // MARK: Outgoing calls into JS

    func eval(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Pushes the active child's look + personal best into the game.
    func pushConfig() {
        guard let m = model else { return }
        let p = m.activeProfile
        let config = RunnerConfig(name: p.name,
                                  avatar: p.avatar,
                                  accentHex: hexString(FavoriteColor.color(p.favoriteColorId)),
                                  highContrast: p.highContrast,
                                  highScore: m.runnerHighScore)
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }
        eval("window.MathRunner && window.MathRunner.configure(\(json));")
    }

    /// Feeds the next batch of questions (12) for the current topic filter.
    func pushQuestions() {
        guard model != nil else { return }
        let questions = generator.batch(topicFilter: topicFilter, count: 12)
        let json = encodeJSON(questions)
        eval("window.MathRunner && window.MathRunner.enqueueQuestions(\(json));")
    }

    /// Topic filter changed (or restart tapped): fresh queue + reset the run.
    func applyTopicReset(filter: Topic?) {
        topicFilter = filter
        guard model != nil else { return }
        let label = filter.map { "\($0.emoji) \($0.title)" } ?? "Alle Themen (Mix)"
        let payload = TopicResetPayload(topicLabel: label,
                                        questions: generator.batch(topicFilter: filter, count: 12))
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else { return }
        eval("window.MathRunner && window.MathRunner.setTopicReset(\(json));")
    }

    func setPaused(_ paused: Bool) {
        eval("window.MathRunner && window.MathRunner.setPaused(\(paused));")
    }

    // MARK: Helpers

    private func encodeJSON<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let s = String(data: data, encoding: .utf8) else { return "[]" }
        return s
    }

    private func hexString(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X",
                      Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

/// The bundled offline runner: `MathRunner/index.html` + `game.js` + `three.min.js`
/// live in the app bundle as a folder reference and load via `file://`.
struct MathRunnerWebView: UIViewRepresentable {
    let model: AppModel
    let bridge: RunnerBridge

    func makeCoordinator() -> MathRunnerCoordinator {
        MathRunnerCoordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let proxy = ScriptMessageProxy(delegate: context.coordinator)
        config.userContentController.add(proxy, name: "mathRunner")

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.webView = webView
        bridge.coordinator = context.coordinator

        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 0x5c / 255.0,
                                          green: 0xc8 / 255.0,
                                          blue: 0xff / 255.0,
                                          alpha: 1)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html",
                                     subdirectory: "MathRunner") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        bridge.coordinator = context.coordinator
    }
}

/// The "Spiel" tab: hosts the Three.js Math Runner inside a WKWebView with
/// a kid-friendly top bar (profile pill, topic filter, restart).
struct MathRunnerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    var onSwitchGame: (() -> Void)? = nil
    @StateObject private var bridge = RunnerBridge()
    @State private var topicFilter: Topic? = nil

    private var isActive: Bool { tab == .game }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            MathRunnerWebView(model: model, bridge: bridge)
                .ignoresSafeArea()
        }
        .onChange(of: model.activeProfile.id) { _ in
            bridge.syncConfig()
        }
        .onChange(of: topicFilter) { newFilter in
            bridge.resetTopic(newFilter)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                if isActive { bridge.resume() }
            } else {
                bridge.pause()
            }
        }
        .onChange(of: tab) { newTab in
            if newTab == .game {
                bridge.resume()
            } else {
                bridge.pause()
            }
        }
        .onDisappear {
            bridge.pause()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            ProfilePill()

            Spacer()

            Menu {
                Button {
                    topicFilter = nil
                } label: {
                    Label("Alle Themen (Mix)", systemImage: "square.grid.3x3")
                }
                ForEach(Topic.allCases) { topic in
                    Button {
                        topicFilter = topic
                    } label: {
                        Label("\(topic.emoji) \(topic.title)",
                              systemImage: topicFilter == topic ? "checkmark" : "circle")
                    }
                }
            } label: {
                Label(filterLabel, systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KidPalette.sunnySoft, in: Capsule())
            }

            Button {
                bridge.restart()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.headline)
                    .padding(8)
                    .background(KidPalette.coralSoft, in: Circle())
            }
            .accessibilityLabel("Neu starten")

            if let onSwitchGame {
                Button(action: onSwitchGame) {
                    Image(systemName: "rectangle.grid.1x2")
                        .font(.headline)
                        .padding(8)
                        .background(KidPalette.skySoft, in: Circle())
                }
                .accessibilityLabel("Anderes Spiel")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(KidPalette.card)
    }

    private var filterLabel: String {
        topicFilter.map { "\($0.emoji) \($0.title)" } ?? "Mix"
    }
}