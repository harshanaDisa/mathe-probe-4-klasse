import SwiftUI
import WebKit

/// Weak bridge for the Mathe-Burg WebView (mirrors `CraftScriptMessageProxy`).
final class TowerScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: MathTowerCoordinator?

    init(delegate: MathTowerCoordinator) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.handle(message: message)
    }
}

/// Keeps a weak handle on the tower coordinator so SwiftUI events
/// (scene phase, tab switches, profile changes) can drive the game.
final class TowerBridge: ObservableObject {
    weak var coordinator: MathTowerCoordinator?

    func pause() { coordinator?.setPaused(true) }
    func resume() { coordinator?.setPaused(false) }
    func syncConfig() { coordinator?.pushConfig() }
    func resetTopic(_ filter: Topic?, focus: Bool = false) { coordinator?.applyTopicReset(filter: filter, focus: focus) }
    func restart() { coordinator?.applyRestart() }
    func flushSave() { coordinator?.flushSave() }
}

/// Payload pushed into `window.MathTower.configure` in game.js.
/// `savedRun` carries the compact run save (map, wave, hearts, gold,
/// score, towers, counters) so the battlefield rebuilds exactly where
/// the child left off.
private struct TowerConfig: Encodable {
    let name: String
    let avatar: String
    let accentHex: String
    let highContrast: Bool
    let highScore: Int
    let savedRun: TowerRunSave?
}

/// Handles messages coming from MathTower/game.js and pushes config,
/// questions and saves out. All persistence goes through `AppModel`.
final class MathTowerCoordinator: NSObject {
    weak var model: AppModel?
    weak var webView: WKWebView?
    var topicFilter: Topic? = nil
    /// "🎯 Schulprobe-Fokus": adaptive mock-test mix (phase 1, 2026-12-06).
    var adaptiveFocus: Bool = false

    private let generator = MathRunnerQuestionGenerator()
    private let engine = AdaptiveQuestionEngine()
    /// id → question, so `mathResult` can classify the chosen option.
    private var questionIndex: [Int: RunnerQuestion] = [:]

    private func adaptiveStore() -> AdaptiveSkillStore? {
        model.map { AdaptiveSkillStore(profileId: $0.activeProfile.id) }
    }

    private func adaptiveBatch(count: Int) -> [RunnerQuestion] {
        let (stats, times) = model?.telemetry() ?? ([:], [])
        let questions = engine.batch(topicFilter: topicFilter, adaptiveFocus: adaptiveFocus,
                                     count: count, stats: stats, times: times,
                                     adaptiveStore: adaptiveStore())
        questionIndex = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        return questions
    }

    /// Profile whose run is currently loaded in the WebView.
    private var runProfileId: UUID? = nil
    /// When a profile switch flushes the old run, the incoming `saveRun`
    /// must be written to the OLD profile, not the newly active one.
    private var flushTargetProfileId: UUID? = nil

    init(model: AppModel) {
        self.model = model
    }

    // MARK: Incoming messages from JS

    func handle(message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            // Fresh WebView load: any stale flush target is void.
            runProfileId = nil
            flushTargetProfileId = nil
            pushConfig()
            pushQuestions()

        case "requestQuestions":
            pushQuestions()

        case "mathResult":
            let topicId = body["topicId"] as? String ?? ""
            let correct = body["correct"] as? Bool ?? false
            let seconds = number(body, "seconds")
            let streak = number(body, "streak")
            let source = body["source"] as? String ?? "gold"
            model?.recordTowerAnswer(topicId: topicId, correct: correct,
                                     seconds: seconds, streak: streak, source: source)
            // Adaptive layer: classify the chosen option (additive, after legacy).
            if let qid = body["questionId"] as? Int, let q = questionIndex[qid],
               let pid = model?.activeProfile.id {
                AdaptiveAnswerLogger.record(profileId: pid, question: q,
                                            chosen: body["chosen"] as? String, correct: correct)
            }

        case "soundEvent":
            // Gentle feedback tap for hits, waves, builds & boss breaks.
            if let m = model {
                SoundEffects.shared.keypadTap(hapticsEnabled: m.activeProfile.hapticsEnabled)
            }

        case "saveRun":
            guard let m = model else { return }
            let target = flushTargetProfileId ?? m.activeProfile.id
            flushTargetProfileId = nil
            if body["cleared"] as? Bool == true {
                m.clearTowerRun(profileId: target)
                return
            }
            var towers: [TowerSaveEntry] = []
            if let raw = body["towers"] as? [[String: Any]] {
                for entry in raw {
                    towers.append(TowerSaveEntry(type: entry["type"] as? String ?? "arrow",
                                                col: number(entry, "col"),
                                                row: number(entry, "row"),
                                                level: number(entry, "level")))
                }
            }
            let save = TowerRunSave(mapId: body["mapId"] as? String ?? "wiese",
                                    wave: number(body, "wave"),
                                    hearts: number(body, "hearts"),
                                    gold: number(body, "gold"),
                                    score: number(body, "score"),
                                    towers: towers,
                                    waveActive: body["waveActive"] as? Bool ?? false,
                                    bestStreak: number(body, "bestStreak"),
                                    mathSolved: number(body, "mathSolved"),
                                    totalPrompts: number(body, "totalPrompts"),
                                    towersBuilt: number(body, "towersBuilt"))
            m.saveTowerRun(save, profileId: target)

        case "sessionSummary":
            model?.recordTowerSession(score: number(body, "score"),
                                      bestWave: number(body, "bestWave"),
                                      wavesCleared: number(body, "wavesCleared"),
                                      towersBuilt: number(body, "towersBuilt"),
                                      mathSolved: number(body, "mathSolved"),
                                      totalPrompts: number(body, "totalPrompts"),
                                      bestStreak: number(body, "bestStreak"))

        case "error":
            let msg = body["message"] as? String ?? "unbekannt"
            NSLog("MathTower JS error: %@", msg)

        default:
            break
        }
    }

    // MARK: Outgoing calls into JS

    func eval(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Pushes the active child's look, personal best and saved run.
    /// If a different profile's run is loaded, its pending save is
    /// flushed first so nothing is lost on a profile switch.
    func pushConfig() {
        guard let m = model else { return }
        let p = m.activeProfile
        if let loaded = runProfileId, loaded != p.id {
            flushTargetProfileId = loaded
            eval("window.MathTower && window.MathTower.flushSave();")
        }
        runProfileId = p.id
        let config = TowerConfig(name: p.name,
                                 avatar: p.avatar,
                                 accentHex: hexString(FavoriteColor.color(p.favoriteColorId)),
                                 highContrast: p.highContrast,
                                 highScore: m.towerHighScore,
                                 savedRun: TowerSaveStore.load(profileId: p.id))
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }
        eval("window.MathTower && window.MathTower.configure(\(json));")
    }

    /// Feeds the next batch of questions (12) for the current topic filter.
    func pushQuestions() {
        guard model != nil else { return }
        let questions = adaptiveBatch(count: 12)
        let json = encodeJSON(questions)
        eval("window.MathTower && window.MathTower.enqueueQuestions(\(json));")
    }

    /// Topic filter changed: refill the question queue (battlefield stays).
    func applyTopicReset(filter: Topic?, focus: Bool = false) {
        topicFilter = filter
        adaptiveFocus = focus
        guard model != nil else { return }
        let questions = adaptiveBatch(count: 12)
        let json = encodeJSON(questions)
        eval("window.MathTower && window.MathTower.setTopicReset(\(json));")
    }

    /// "Neu starten": the current run is summarized and persisted by
    /// game.js before it resets to map selection.
    func applyRestart() {
        eval("window.MathTower && window.MathTower.resetGame();")
    }

    func setPaused(_ paused: Bool) {
        eval("window.MathTower && window.MathTower.setPaused(\(paused));")
    }

    func flushSave() {
        eval("window.MathTower && window.MathTower.flushSave();")
    }

    // MARK: Helpers

    /// JS sends integers and one Double (seconds) — normalize to Int.
    private func number(_ body: [String: Any], _ key: String) -> Int {
        if let d = body[key] as? Double { return Int(d.rounded()) }
        if let n = body[key] as? NSNumber { return n.intValue }
        return 0
    }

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

/// The bundled offline game: `MathTower/index.html` + `game.js` live in
/// the app bundle and load via `file://`.
struct MathTowerWebView: UIViewRepresentable {
    let model: AppModel
    let bridge: TowerBridge

    func makeCoordinator() -> MathTowerCoordinator {
        MathTowerCoordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let proxy = TowerScriptMessageProxy(delegate: context.coordinator)
        config.userContentController.add(proxy, name: "mathTower")

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.webView = webView
        context.coordinator.model?.towerCoordinator = context.coordinator
        bridge.coordinator = context.coordinator

        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 0x78 / 255.0,
                                          green: 0xc8 / 255.0,
                                          blue: 0xff / 255.0,
                                          alpha: 1)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html",
                                     subdirectory: "MathTower") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        bridge.coordinator = context.coordinator
    }
}

/// Mathe-Burg game screen: grid tower defense + HUD question overlay,
/// hosted in a WKWebView with a kid-friendly top bar (profile pill,
/// topic filter, restart, switch-to-other-game).
struct MathTowerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    var onSwitchGame: (() -> Void)? = nil
    @StateObject private var bridge = TowerBridge()
    @State private var topicFilter: Topic? = nil
    @State private var adaptiveFocus = false

    private var isActive: Bool { tab == .game }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            MathTowerWebView(model: model, bridge: bridge)
                .ignoresSafeArea()
        }
        .onChange(of: model.activeProfile.id) { _ in
            bridge.syncConfig()
        }
        .onChange(of: topicFilter) { newFilter in
            bridge.resetTopic(newFilter, focus: adaptiveFocus)
        }
        .onChange(of: adaptiveFocus) { on in
            bridge.resetTopic(topicFilter, focus: on)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                if isActive { bridge.resume() }
            } else {
                bridge.pause()
                bridge.flushSave()
            }
        }
        .onChange(of: tab) { newTab in
            if newTab == .game {
                bridge.resume()
            } else {
                bridge.pause()
                bridge.flushSave()
            }
        }
        .onDisappear {
            bridge.pause()
            bridge.flushSave()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            ProfilePill()

            Spacer()

            Menu {
                Button {
                    topicFilter = nil
                    adaptiveFocus = false
                } label: {
                    Label("Alle Themen (Mix)", systemImage: "square.grid.3x3")
                }
                Button {
                    adaptiveFocus = true
                    topicFilter = nil
                } label: {
                    Label("🎯 Schulprobe-Fokus", systemImage: adaptiveFocus ? "checkmark" : "circle")
                }
                ForEach(Topic.allCases) { topic in
                    Button {
                        topicFilter = topic
                        adaptiveFocus = false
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
            .accessibilityLabel("Neue Runde")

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
        if adaptiveFocus { return "🎯 Schulprobe-Fokus" }
        return topicFilter.map { "\($0.emoji) \($0.title)" } ?? "Mix"
    }
}