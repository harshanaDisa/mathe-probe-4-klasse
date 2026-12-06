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

    /// The explainer video matching a topic, if bundled.
    static func video(for topic: Topic) -> ExplainerVideo? {
        let candidates: [Topic: String] = [
            .zahlDiktat: "zahlendiktat",
            .zerlegen: "zahl_zerlegen",
            .stellentafel: "stellentafel",
            .zahlenstrahl: "zahlenstrahl",
            .rechenstrich: "rechenstrich",
            .plaettchen: "plaettchen",
            .sachaufgaben: "sachaufgaben"
        ]
        guard let id = candidates[topic] else { return nil }
        return all.first { $0.id == id }
    }
}

/// UI states of the app. `training`/`summary` carry an optional topic
/// (nil for mixed exam-simulation or mistake-retry sessions).
enum Screen: Equatable {
    case home
    case training(Topic?)
    case summary(Topic?, score: Int, total: Int)
    case video(ExplainerVideo)
    case profilePicker
}

/// Feedback shown after checking an answer.
struct Feedback {
    let correct: Bool
    let slotResults: [Bool]
    let solution: [String]
    let hint: String?
}

final class AppModel: ObservableObject {

    private let generator = TaskGenerator()
    let profileStore: ProfileStore
    private var store: ProgressStore

    /// Telemetry snapshot for the adaptive layer (per-topic stats + task times).
    func telemetry() -> ([String: TopicStats], [TaskTimeRecord]) {
        (store.allStats(), store.taskTimes())
    }

    @Published var screen: Screen = .home
    /// Newest badge unlocked in the current session — shown as a toast.
    @Published var latestBadge: KidBadge? = nil
    @Published var sessionLength: Int = 10

    // Multi-user state
    @Published var profiles: [UserProfile] = []
    @Published var activeProfile: UserProfile

    /// Designated initializer. `profileStore` defaults to the shared
    /// instance; tests inject an isolated store backed by a private
    /// UserDefaults suite.
    init(profileStore: ProfileStore = .shared) {
        self.profileStore = profileStore
        profileStore.migrateIfNeeded()
        profiles = profileStore.profiles
        let initial = profileStore.activeProfile ?? UserProfile(name: "Chanuk")
        activeProfile = initial
        store = ProgressStore(profileId: initial.id, store: profileStore)
        KidThemeConfig.highContrast = activeProfile.highContrast
        if profiles.count >= 2 && profileStore.showLaunchPicker {
            screen = .profilePicker
        }
    }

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
    /// Tasks answered wrongly in the current session — powers "Fehler nochmal üben".
    @Published var missedTasks: [Task] = []
    /// True while a mistake-retry session runs (awards Fehler-Bezwinger when clean).
    @Published var isRetrySession: Bool = false
    /// When the current task was shown — used to measure time per task.
    private var taskStartedAt: Date?

    // stats for home screen
    @Published var statsVersion: Int = 0

    func statsAll() -> [String: TopicStats] { store.allStats() }

    var currentTask: Task? {
        tasks.indices.contains(taskIndex) ? tasks[taskIndex] : nil
    }

    // MARK: Sessions

    func startTopic(_ topic: Topic) {
        isRetrySession = false
        tasks = generator.generateSession(topic: topic, count: sessionLength)
        beginSession(topic: topic)
    }

    /// Exam simulation: 2 tasks from each of the 7 topics, shuffled (14 total).
    func startMix() {
        isRetrySession = false
        var mixed: [Task] = []
        for topic in Topic.allCases {
            mixed += generator.generateSession(topic: topic, count: 2)
        }
        mixed.shuffle()
        tasks = mixed
        beginSession(topic: nil)
    }

    /// Mini-session with only the tasks missed in the last run.
    func retryMistakes() {
        guard !missedTasks.isEmpty else { return }
        isRetrySession = true
        tasks = missedTasks
        beginSession(topic: nil)
    }

    private func beginSession(topic: Topic?) {
        taskIndex = 0
        score = 0
        streak = 0
        feedback = nil
        checked = false
        missedTasks = []
        answers = Array(repeating: "", count: tasks.first?.slotCount ?? 1)
        taskStartedAt = Date()
        rollDayIfNeeded()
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
            addStar(1)
        } else {
            streak = 0
            missedTasks.append(task)
        }
        store.record(topic: task.topic, correct: result.correct, streak: streak)
        // Time per task: seconds from display until submit (capped at one hour
        // so a suspended app doesn't produce nonsense values).
        if let start = taskStartedAt {
            let elapsed = min(3600, max(0, Int(Date().timeIntervalSince(start))))
            store.recordTaskTime(topic: task.topic, seconds: elapsed)
        }
        taskStartedAt = nil
        bumpTasksToday()
        let profile = activeProfile
        if result.correct {
            SoundEffects.shared.correct(soundEnabled: profile.soundEnabled,
                                        hapticsEnabled: profile.hapticsEnabled)
        } else {
            SoundEffects.shared.incorrect(soundEnabled: profile.soundEnabled,
                                         hapticsEnabled: profile.hapticsEnabled)
        }
        feedback = Feedback(correct: result.correct, slotResults: result.slotResults, solution: result.solution, hint: task.hint)
        checked = true
    }

    func next() {
        feedback = nil
        checked = false
        let nextIndex = taskIndex + 1
        if nextIndex >= tasks.count {
            finishSession()
        } else {
            taskIndex = nextIndex
            answers = Array(repeating: "", count: currentTask?.slotCount ?? 1)
            taskStartedAt = Date()
        }
    }

    private func finishSession() {
        let perfect = !tasks.isEmpty && score >= tasks.count
        // Session bonus stars: +3 to finish, +5 extra for a perfect round.
        addStar(3)
        if perfect { addStar(5) }

        // Session counters are recorded per topic for single-topic sessions.
        if case .training(let topic) = screen, let topic = topic {
            store.recordSession(topic: topic, perfect: perfect)
        }

        let cleanRetry = isRetrySession && perfect && !tasks.isEmpty
        evaluateBadges(justFinishedRetryCleanly: cleanRetry)
        saveProfile(activeProfile)
        statsVersion += 1
        screen = .summary(currentSessionTopic, score: score, total: tasks.count)
    }

    /// Topic of the session that just ended (nil for mix/retry sessions).
    private var currentSessionTopic: Topic? {
        if case .training(let topic) = screen { return topic }
        return nil
    }

    func showVideo(_ video: ExplainerVideo) {
        screen = .video(video)
    }

    func backHome() {
        screen = .home
        statsVersion += 1
    }

    func retryTopic() {
        if case .summary(let topic, _, _) = screen, let topic = topic {
            startTopic(topic)
        } else if isRetrySession {
            retryMistakes()
        } else {
            startMix()
        }
    }

    func resetStats() {
        store.reset()
        statsVersion += 1
    }

    // MARK: Stars, streak, daily goal

    private func addStar(_ count: Int) {
        activeProfile.stars += count
        saveProfile(activeProfile)
    }

    /// Calendar-day rollover: reset the daily counter, extend or reset the streak.
    func rollDayIfNeeded(reference: Date = Date()) {
        let today = UserProfile.dayString(reference)
        guard activeProfile.lastPracticeDay != today else { return }
        let yesterday = UserProfile.dayString(reference.addingTimeInterval(-86_400))
        if activeProfile.lastPracticeDay == yesterday {
            activeProfile.dailyStreak += 1
        } else {
            activeProfile.dailyStreak = 1
        }
        activeProfile.lastPracticeDay = today
        activeProfile.tasksToday = 0
        saveProfile(activeProfile)
    }

    private func bumpTasksToday() {
        activeProfile.tasksToday += 1
        saveProfile(activeProfile)
    }

    func evaluateBadges(justFinishedRetryCleanly: Bool = false) {
        let newBadges = BadgeEngine.newlyUnlocked(stats: statsAll(),
                                                  profile: activeProfile,
                                                  justFinishedRetryCleanly: justFinishedRetryCleanly)
        guard !newBadges.isEmpty else { return }
        activeProfile.unlockedBadges.append(contentsOf: newBadges)
        latestBadge = newBadges.compactMap { BadgeCatalog.badge($0) }.first
        saveProfile(activeProfile)
    }

    // MARK: Math Runner (Three.js game)

    /// Personal best score of the active child in the Math Runner.
    var runnerHighScore: Int {
        profileStore.runnerHighScore(for: activeProfile.id)
    }

    /// Cumulative Spiel statistics of the active child (runs, coins, …).
    var runnerStats: RunnerStats {
        profileStore.runnerStats(for: activeProfile.id)
    }

    /// Records one answered runner gate: stats, per-task time, stars, daily
    /// goal, streak and sound — exactly like the classic training flow.
    func recordRunnerAnswer(topicId: String, correct: Bool, seconds: Int, streak: Int) {
        guard let topic = Topic(rawValue: topicId) else { return }
        rollDayIfNeeded()
        let clamped = min(3600, max(0, seconds))
        store.record(topic: topic, correct: correct, streak: streak)
        store.recordTaskTime(topic: topic, seconds: clamped)
        if correct { addStar(1) }
        bumpTasksToday()
        let profile = activeProfile
        if correct {
            SoundEffects.shared.correct(soundEnabled: profile.soundEnabled,
                                        hapticsEnabled: profile.hapticsEnabled)
        } else {
            SoundEffects.shared.incorrect(soundEnabled: profile.soundEnabled,
                                          hapticsEnabled: profile.hapticsEnabled)
        }
    }

    /// End of a runner run: high score, cumulative Spiel stats, bonus stars
    /// for ≥3 correct gates, badges and dashboard refresh.
    func recordRunnerRunFinished(score: Int, correctCount: Int, totalGates: Int,
                                 bestStreak: Int = 0, coins: Int = 0) {
        if score > runnerHighScore {
            profileStore.saveRunnerHighScore(score, for: activeProfile.id)
        }
        var rs = profileStore.runnerStats(for: activeProfile.id)
        rs.totalRuns += 1
        rs.totalCoins += max(0, coins)
        rs.totalCorrect += max(0, correctCount)
        rs.totalGates += max(0, totalGates)
        rs.bestStreak = max(rs.bestStreak, max(0, bestStreak))
        profileStore.saveRunnerStats(rs, for: activeProfile.id)
        if correctCount >= 3 {
            addStar(2)
            SoundEffects.shared.celebration(soundEnabled: activeProfile.soundEnabled,
                                            hapticsEnabled: activeProfile.hapticsEnabled)
        }
        evaluateBadges()
        statsVersion += 1
    }

    // MARK: MatheCraft (Three.js mining & building)

    /// Weak handle on the craft coordinator so the game picker can flush
    /// the world save before the WebView is torn down.
    weak var craftCoordinator: MathCraftCoordinator?

    /// Personal best score of the active child in MatheCraft.
    var craftHighScore: Int {
        profileStore.craftHighScore(for: activeProfile.id)
    }

    /// Cumulative MatheCraft statistics of the active child.
    var craftStats: CraftStats {
        profileStore.craftStats(for: activeProfile.id)
    }

    /// Records one answered ore question: stats, per-task time, stars,
    /// daily goal, streak and sound — exactly like the runner flow.
    func recordCraftAnswer(topicId: String, correct: Bool, seconds: Int,
                           streak: Int, oreTier: Int) {
        guard let topic = Topic(rawValue: topicId) else { return }
        rollDayIfNeeded()
        let clamped = min(3600, max(0, seconds))
        store.record(topic: topic, correct: correct, streak: streak)
        store.recordTaskTime(topic: topic, seconds: clamped)
        if correct { addStar(1) }
        bumpTasksToday()
        let profile = activeProfile
        if correct {
            SoundEffects.shared.correct(soundEnabled: profile.soundEnabled,
                                        hapticsEnabled: profile.hapticsEnabled)
        } else {
            SoundEffects.shared.incorrect(soundEnabled: profile.soundEnabled,
                                          hapticsEnabled: profile.hapticsEnabled)
        }
    }

    /// End of a craft session: high score, cumulative stats, bonus stars
    /// for ≥3 solved ores, badges and dashboard refresh.
    func recordCraftSession(score: Int, oresSolved: Int, totalPrompts: Int,
                            bestStreak: Int, blocksMined: Int, blocksPlaced: Int) {
        if score > craftHighScore {
            profileStore.saveCraftHighScore(score, for: activeProfile.id)
        }
        var cs = profileStore.craftStats(for: activeProfile.id)
        cs.totalSessions += 1
        cs.totalOresSolved += max(0, oresSolved)
        cs.totalBlocksMined += max(0, blocksMined)
        cs.totalBlocksPlaced += max(0, blocksPlaced)
        cs.totalScore += max(0, score)
        cs.bestStreak = max(cs.bestStreak, max(0, bestStreak))
        profileStore.saveCraftStats(cs, for: activeProfile.id)
        if oresSolved >= 3 {
            addStar(2)
            SoundEffects.shared.celebration(soundEnabled: activeProfile.soundEnabled,
                                            hapticsEnabled: activeProfile.hapticsEnabled)
        }
        evaluateBadges()
        statsVersion += 1
    }

    /// Persist the compact world save (seed + edits + inventory + position)
    /// sent by game.js (`saveWorld` message). `profileId` defaults to the
    /// active child but can target the previous child during a profile switch.
    func saveCraftWorld(seed: Int, edits: [String: Int], inventory: [CraftSlot],
                        playerPos: CraftPlayerPos, profileId: UUID? = nil) {
        let world = CraftWorldSave(seed: seed, edits: edits,
                                   inventory: inventory, playerPos: playerPos)
        CraftWorldStore.save(world, profileId: profileId ?? activeProfile.id)
    }

    // MARK: Mathe-Burg (grid tower defense)

    /// Weak handle on the tower coordinator so the game picker can flush
    /// the run save before the WebView is torn down.
    weak var towerCoordinator: MathTowerCoordinator?

    /// Personal best score of the active child in Mathe-Burg.
    var towerHighScore: Int {
        profileStore.towerHighScore(for: activeProfile.id)
    }

    /// Cumulative Mathe-Burg statistics of the active child.
    var towerStats: TowerStats {
        profileStore.towerStats(for: activeProfile.id)
    }

    /// Records one answered tower-defense question (gold quest, upgrade,
    /// discount build, boss duel or spell): stats, per-task time, stars,
    /// daily goal, streak and sound — exactly like the craft flow.
    func recordTowerAnswer(topicId: String, correct: Bool, seconds: Int,
                           streak: Int, source: String) {
        guard let topic = Topic(rawValue: topicId) else { return }
        rollDayIfNeeded()
        let clamped = min(3600, max(0, seconds))
        store.record(topic: topic, correct: correct, streak: streak)
        store.recordTaskTime(topic: topic, seconds: clamped)
        if correct { addStar(1) }
        bumpTasksToday()
        let profile = activeProfile
        if correct {
            SoundEffects.shared.correct(soundEnabled: profile.soundEnabled,
                                        hapticsEnabled: profile.hapticsEnabled)
        } else {
            SoundEffects.shared.incorrect(soundEnabled: profile.soundEnabled,
                                          hapticsEnabled: profile.hapticsEnabled)
        }
    }

    /// End of a Mathe-Burg run: high score, cumulative stats, bonus stars
    /// for ≥3 solved questions, badges and dashboard refresh.
    func recordTowerSession(score: Int, bestWave: Int, wavesCleared: Int,
                            towersBuilt: Int, mathSolved: Int, totalPrompts: Int,
                            bestStreak: Int) {
        if score > towerHighScore {
            profileStore.saveTowerHighScore(score, for: activeProfile.id)
        }
        var ts = profileStore.towerStats(for: activeProfile.id)
        ts.totalGames += 1
        ts.bestWave = max(ts.bestWave, max(0, bestWave))
        ts.totalWavesCleared += max(0, wavesCleared)
        ts.totalMathSolved += max(0, mathSolved)
        ts.totalTowersBuilt += max(0, towersBuilt)
        ts.bestStreak = max(ts.bestStreak, max(0, bestStreak))
        profileStore.saveTowerStats(ts, for: activeProfile.id)
        if mathSolved >= 3 {
            addStar(2)
            SoundEffects.shared.celebration(soundEnabled: activeProfile.soundEnabled,
                                            hapticsEnabled: activeProfile.hapticsEnabled)
        }
        evaluateBadges()
        statsVersion += 1
    }

    /// Persist the compact run save (map, wave, hearts, gold, towers)
    /// sent by game.js (`saveRun` message). `profileId` defaults to the
    /// active child but can target the previous child during a switch.
    func saveTowerRun(_ save: TowerRunSave, profileId: UUID? = nil) {
        TowerSaveStore.save(save, profileId: profileId ?? activeProfile.id)
    }

    /// Remove the stored run (after a finished, restarted or summarized run).
    func clearTowerRun(profileId: UUID? = nil) {
        TowerSaveStore.delete(profileId: profileId ?? activeProfile.id)
    }

    // MARK: Profile management

    func switchProfile(_ profile: UserProfile) {
        profileStore.setActiveProfile(profile.id)
        profiles = profileStore.profiles
        activeProfile = profile
        store = ProgressStore(profileId: profile.id)
        KidThemeConfig.highContrast = profile.highContrast
        profileStore.setShowLaunchPicker(false)
        screen = .home
        statsVersion += 1
    }

    func addProfile(_ profile: UserProfile) {
        profileStore.upsertProfile(profile)
        profiles = profileStore.profiles
        switchProfile(profile)
    }

    func updateProfile(_ profile: UserProfile) {
        profileStore.upsertProfile(profile)
        profiles = profileStore.profiles
        if profile.id == activeProfile.id {
            activeProfile = profile
            KidThemeConfig.highContrast = profile.highContrast
            statsVersion += 1
        }
    }

    func deleteProfile(_ id: UUID) {
        profileStore.deleteProfile(id)
        profiles = profileStore.profiles
        if let next = profileStore.activeProfile {
            switchProfile(next)
        } else {
            // Last profile deleted: recreate a fresh default so the app keeps working.
            let fresh = UserProfile(name: "Chanuk")
            addProfile(fresh)
        }
    }

    private func saveProfile(_ profile: UserProfile) {
        profileStore.upsertProfile(profile)
    }
}