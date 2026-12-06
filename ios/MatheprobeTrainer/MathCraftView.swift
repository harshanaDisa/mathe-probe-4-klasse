import SwiftUI
import WebKit

/// Weak bridge for the MatheCraft WebView (mirrors `ScriptMessageProxy`).
final class CraftScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: MathCraftCoordinator?

    init(delegate: MathCraftCoordinator) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.handle(message: message)
    }
}

/// Keeps a weak handle on the craft coordinator so SwiftUI events
/// (scene phase, tab switches, profile changes) can drive the game.
final class CraftBridge: ObservableObject {
    weak var coordinator: MathCraftCoordinator?

    func pause() { coordinator?.setPaused(true) }
    func resume() { coordinator?.setPaused(false) }
    func syncConfig() { coordinator?.pushConfig() }
    func resetTopic(_ filter: Topic?, focus: Bool = false) { coordinator?.applyTopicReset(filter: filter, focus: focus) }
    func restart() { coordinator?.applyRestart() }
    func flushWorld() { coordinator?.flushSave() }
}

/// Payload pushed into `window.MathCraft.configure` in game.js.
/// `savedWorld` carries the compact delta save (seed + edits + inventory +
/// player position) so the island rebuilds exactly where the child left off.
private struct CraftConfig: Encodable {
    let name: String
    let avatar: String
    let accentHex: String
    let highContrast: Bool
    let highScore: Int
    let savedWorld: CraftWorldSave?
}

/// Handles messages coming from MathCraft/game.js and pushes config,
/// questions and saves out. All persistence goes through `AppModel`.
final class MathCraftCoordinator: NSObject {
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

    /// Profile whose world is currently loaded in the WebView.
    private var worldProfileId: UUID? = nil
    /// When a profile switch flushes the old world, the incoming `saveWorld`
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
            worldProfileId = nil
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
            let oreTier = number(body, "oreTier")
            model?.recordCraftAnswer(topicId: topicId, correct: correct,
                                     seconds: seconds, streak: streak, oreTier: oreTier)
            // Adaptive layer: classify the chosen option (additive, after legacy).
            if let qid = body["questionId"] as? Int, let q = questionIndex[qid],
               let pid = model?.activeProfile.id {
                AdaptiveAnswerLogger.record(profileId: pid, question: q,
                                            chosen: body["chosen"] as? String, correct: correct)
            }

        case "blockEvent":
            // Gentle feedback tap for mining/placing blocks.
            if let m = model {
                SoundEffects.shared.keypadTap(hapticsEnabled: m.activeProfile.hapticsEnabled)
            }

        case "saveWorld":
            guard let m = model else { return }
            let target = flushTargetProfileId ?? m.activeProfile.id
            flushTargetProfileId = nil
            var edits: [String: Int] = [:]
            if let raw = body["edits"] as? [String: NSNumber] {
                for (key, value) in raw { edits[key] = value.intValue }
            }
            var inventory: [CraftSlot] = []
            if let raw = body["inventory"] as? [[String: NSNumber]] {
                for slot in raw {
                    inventory.append(CraftSlot(id: slot["id"]?.intValue ?? 0,
                                              count: slot["count"]?.intValue ?? 0))
                }
            }
            var playerPos = CraftPlayerPos(x: 16, y: 8, z: 16)
            if let raw = body["playerPos"] as? [String: NSNumber] {
                playerPos = CraftPlayerPos(x: raw["x"]?.doubleValue ?? 16,
                                           y: raw["y"]?.doubleValue ?? 8,
                                           z: raw["z"]?.doubleValue ?? 16)
            }
            m.saveCraftWorld(seed: number(body, "seed"),
                             edits: edits,
                             inventory: inventory,
                             playerPos: playerPos,
                             profileId: target)

        case "sessionSummary":
            let score = number(body, "score")
            let oresSolved = number(body, "oresSolved")
            let totalPrompts = number(body, "totalPrompts")
            let bestStreak = number(body, "bestStreak")
            let blocksMined = number(body, "blocksMined")
            let blocksPlaced = number(body, "blocksPlaced")
            model?.recordCraftSession(score: score,
                                      oresSolved: oresSolved,
                                      totalPrompts: totalPrompts,
                                      bestStreak: bestStreak,
                                      blocksMined: blocksMined,
                                      blocksPlaced: blocksPlaced)

        case "error":
            let msg = body["message"] as? String ?? "unbekannt"
            NSLog("MathCraft JS error: %@", msg)

        default:
            break
        }
    }

    // MARK: Outgoing calls into JS

    func eval(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Pushes the active child's look, personal best and saved world.
    /// If a different profile's world is loaded, its pending edits are
    /// flushed first so nothing is lost on a profile switch.
    func pushConfig() {
        guard let m = model else { return }
        let p = m.activeProfile
        if let loaded = worldProfileId, loaded != p.id {
            flushTargetProfileId = loaded
            eval("window.MathCraft && window.MathCraft.flushSave();")
        }
        worldProfileId = p.id
        let config = CraftConfig(name: p.name,
                                 avatar: p.avatar,
                                 accentHex: hexString(FavoriteColor.color(p.favoriteColorId)),
                                 highContrast: p.highContrast,
                                 highScore: m.craftHighScore,
                                 savedWorld: CraftWorldStore.load(profileId: p.id))
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }
        eval("window.MathCraft && window.MathCraft.configure(\(json));")
    }

    /// Feeds the next batch of questions (12) for the current topic filter.
    func pushQuestions() {
        guard model != nil else { return }
        let questions = adaptiveBatch(count: 12)
        let json = encodeJSON(questions)
        eval("window.MathCraft && window.MathCraft.enqueueQuestions(\(json));")
    }

    /// Topic filter changed: refill the question queue (world stays as is).
    func applyTopicReset(filter: Topic?, focus: Bool = false) {
        topicFilter = filter
        adaptiveFocus = focus
        guard model != nil else { return }
        let questions = adaptiveBatch(count: 12)
        let json = encodeJSON(questions)
        eval("window.MathCraft && window.MathCraft.setTopicReset(\(json));")
    }

    /// "Neu starten": fresh island (new seed) + counters reset; the old run
    /// is summarized and persisted by game.js before the reset.
    func applyRestart() {
        eval("window.MathCraft && window.MathCraft.resetWorld();")
    }

    func setPaused(_ paused: Bool) {
        eval("window.MathCraft && window.MathCraft.setPaused(\(paused));")
    }

    func flushSave() {
        eval("window.MathCraft && window.MathCraft.flushSave();")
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

/// The bundled offline sandbox: `MathCraft/index.html` + `game.js` +
/// `three.min.js` live in the app bundle and load via `file://`.
struct MathCraftWebView: UIViewRepresentable {
    let model: AppModel
    let bridge: CraftBridge

    func makeCoordinator() -> MathCraftCoordinator {
        MathCraftCoordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let proxy = CraftScriptMessageProxy(delegate: context.coordinator)
        config.userContentController.add(proxy, name: "mathCraft")

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.webView = webView
        context.coordinator.model?.craftCoordinator = context.coordinator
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
                                     subdirectory: "MathCraft") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        bridge.coordinator = context.coordinator
    }
}

/// MatheCraft game screen: voxel island + HUD question cards, hosted in a
/// WKWebView with a kid-friendly top bar (profile pill, topic filter,
/// restart, switch-to-other-game).
struct MathCraftView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    var onSwitchGame: (() -> Void)? = nil
    @StateObject private var bridge = CraftBridge()
    @State private var topicFilter: Topic? = nil
    @State private var adaptiveFocus = false

    private var isActive: Bool { tab == .game }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            MathCraftWebView(model: model, bridge: bridge)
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
                bridge.flushWorld()
            }
        }
        .onChange(of: tab) { newTab in
            if newTab == .game {
                bridge.resume()
            } else {
                bridge.pause()
                bridge.flushWorld()
            }
        }
        .onDisappear {
            bridge.pause()
            bridge.flushWorld()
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
            .accessibilityLabel("Neue Insel")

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