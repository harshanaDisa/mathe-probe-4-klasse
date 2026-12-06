import XCTest
@testable import MatheprobeTrainer

/// Unit tests for the Mathe-Burg (tower defense) integration:
/// bundled assets, Spiel tab wiring, per-profile stats storage,
/// run saves, AppModel recording and progress-export compatibility.
final class MathTowerTests: XCTestCase {

    private var suiteName: String?
    private var isolatedDefaults: UserDefaults?

    override func tearDown() {
        if let name = suiteName {
            isolatedDefaults?.removePersistentDomain(forName: name)
            suiteName = nil
            isolatedDefaults = nil
        }
        super.tearDown()
    }

    /// Isolated ProfileStore backed by a private UserDefaults suite,
    /// pre-seeded with one silent test child.
    private func makeIsolatedProfileStore() -> (ProfileStore, UUID) {
        let name = "MatheprobeTests.burg.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        suiteName = name
        isolatedDefaults = defaults
        let store = ProfileStore(defaults: defaults)
        let profile = UserProfile(name: "Burg-Kind", soundEnabled: false, hapticsEnabled: false)
        store.upsertProfile(profile)
        store.setActiveProfile(profile.id)
        return (store, profile.id)
    }

    // MARK: Bundle & Spiel wiring

    func testBundledMathTowerAssetsExist() {
        XCTAssertNotNil(Bundle.main.url(forResource: "index", withExtension: "html",
                                        subdirectory: "MathTower"))
        XCTAssertNotNil(Bundle.main.url(forResource: "game", withExtension: "js",
                                        subdirectory: "MathTower"))
    }

    func testSpielGameIncludesTower() {
        XCTAssertTrue(SpielGame.allCases.contains(.tower))
        XCTAssertEqual(SpielGame.tower.title, "Mathe-Burg")
        XCTAssertEqual(SpielGame.tower.emoji, "🏰")
        XCTAssertEqual(SpielGame.tower.rawValue, "tower")
    }

    // MARK: ProfileStore scoping

    func testProfileStoreTowerStatsRoundTripAndDelete() throws {
        let (store, id) = makeIsolatedProfileStore()
        XCTAssertEqual(store.towerHighScore(for: id), 0)
        XCTAssertEqual(store.towerStats(for: id).totalGames, 0)

        store.saveTowerHighScore(420, for: id)
        var stats = TowerStats()
        stats.totalGames = 2
        stats.bestWave = 8
        stats.totalWavesCleared = 15
        stats.totalMathSolved = 9
        stats.totalTowersBuilt = 6
        stats.bestStreak = 4
        store.saveTowerStats(stats, for: id)

        XCTAssertEqual(store.towerHighScore(for: id), 420)
        let loaded = store.towerStats(for: id)
        XCTAssertEqual(loaded.totalGames, 2)
        XCTAssertEqual(loaded.bestWave, 8)
        XCTAssertEqual(loaded.totalWavesCleared, 15)
        XCTAssertEqual(loaded.totalMathSolved, 9)
        XCTAssertEqual(loaded.totalTowersBuilt, 6)
        XCTAssertEqual(loaded.bestStreak, 4)

        // A stored run save must exist for this profile …
        let run = TowerRunSave(mapId: "wueste", wave: 4, hearts: 12, gold: 210,
                               score: 300,
                               towers: [TowerSaveEntry(type: "arrow", col: 3, row: 2, level: 2)],
                               waveActive: true, bestStreak: 3, mathSolved: 5,
                               totalPrompts: 7, towersBuilt: 3)
        TowerSaveStore.save(run, profileId: id)
        XCTAssertNotNil(TowerSaveStore.load(profileId: id))

        // … and deleting the profile wipes stats keys AND the run file.
        store.deleteProfile(id)
        XCTAssertEqual(store.towerHighScore(for: id), 0)
        XCTAssertEqual(store.towerStats(for: id).totalGames, 0)
        XCTAssertNil(TowerSaveStore.load(profileId: id))
        XCTAssertEqual(store.profiles.count, 0)
    }

    func testResetStatsClearsTowerKeys() {
        let (store, id) = makeIsolatedProfileStore()
        store.saveTowerHighScore(100, for: id)
        store.saveTowerStats(TowerStats(), for: id)
        XCTAssertEqual(isolatedDefaults?.integer(forKey: store.towerHighScoreKey(for: id)), 100)

        store.resetStats(for: id)
        XCTAssertEqual(isolatedDefaults?.integer(forKey: store.towerHighScoreKey(for: id)), 0)
        XCTAssertNil(isolatedDefaults?.data(forKey: store.towerStatsKey(for: id)))
    }

    // MARK: TowerSaveStore

    func testTowerSaveStoreRoundTrip() {
        let id = UUID()
        XCTAssertNil(TowerSaveStore.load(profileId: id))
        let run = TowerRunSave(mapId: "burggraben", wave: 9, hearts: 7, gold: 480,
                               score: 1250,
                               towers: [
                                   TowerSaveEntry(type: "arrow", col: 1, row: 0, level: 3),
                                   TowerSaveEntry(type: "bolt", col: 5, row: 3, level: 1)
                               ],
                               waveActive: false, bestStreak: 6, mathSolved: 11,
                               totalPrompts: 14, towersBuilt: 8)
        TowerSaveStore.save(run, profileId: id)

        let loaded = try? XCTUnwrap(TowerSaveStore.load(profileId: id))
        XCTAssertEqual(loaded?.mapId, "burggraben")
        XCTAssertEqual(loaded?.wave, 9)
        XCTAssertEqual(loaded?.hearts, 7)
        XCTAssertEqual(loaded?.gold, 480)
        XCTAssertEqual(loaded?.score, 1250)
        XCTAssertEqual(loaded?.towers.count, 2)
        XCTAssertEqual(loaded?.towers.first?.type, "arrow")
        XCTAssertEqual(loaded?.towers.first?.level, 3)
        XCTAssertEqual(loaded?.waveActive, false)
        XCTAssertEqual(loaded?.bestStreak, 6)
        XCTAssertEqual(loaded?.mathSolved, 11)
        XCTAssertEqual(loaded?.totalPrompts, 14)
        XCTAssertEqual(loaded?.towersBuilt, 8)

        TowerSaveStore.delete(profileId: id)
        XCTAssertNil(TowerSaveStore.load(profileId: id))
    }

    // MARK: AppModel recording

    func testRecordTowerAnswerUpdatesStatsStarsAndTaskTimes() {
        let (store, id) = makeIsolatedProfileStore()
        let model = AppModel(profileStore: store)
        let topic = Topic.allCases[0]

        model.recordTowerAnswer(topicId: topic.id, correct: true, seconds: 12,
                                streak: 2, source: "gold")
        let stats = model.statsAll()[topic.id] ?? TopicStats()
        XCTAssertEqual(stats.correct, 1)
        XCTAssertEqual(stats.wrong, 0)
        let times = store.taskTimes(for: id)
        XCTAssertEqual(times.count, 1)
        XCTAssertEqual(times.first?.seconds, 12)
        XCTAssertEqual(store.profiles.first?.stars, 1)
        XCTAssertEqual(store.profiles.first?.tasksToday, 1)

        // A wrong answer counts as wrong but awards no star.
        model.recordTowerAnswer(topicId: topic.id, correct: false, seconds: 5,
                                streak: 0, source: "upgrade")
        let stats2 = model.statsAll()[topic.id] ?? TopicStats()
        XCTAssertEqual(stats2.wrong, 1)
        XCTAssertEqual(store.profiles.first?.stars, 1)

        // Seconds are clamped to the 3600 s cap.
        model.recordTowerAnswer(topicId: topic.id, correct: true, seconds: 99_999,
                                streak: 1, source: "boss")
        XCTAssertEqual(store.taskTimes(for: id).last?.seconds, 3600)
    }

    func testRecordTowerSessionUpdatesHighScoreStatsAndStars() {
        let (store, id) = makeIsolatedProfileStore()
        let model = AppModel(profileStore: store)

        model.recordTowerSession(score: 500, bestWave: 7, wavesCleared: 7,
                                 towersBuilt: 4, mathSolved: 3, totalPrompts: 5,
                                 bestStreak: 3)
        XCTAssertEqual(store.towerHighScore(for: id), 500)
        var ts = store.towerStats(for: id)
        XCTAssertEqual(ts.totalGames, 1)
        XCTAssertEqual(ts.bestWave, 7)
        XCTAssertEqual(ts.totalWavesCleared, 7)
        XCTAssertEqual(ts.totalMathSolved, 3)
        XCTAssertEqual(ts.totalTowersBuilt, 4)
        XCTAssertEqual(ts.bestStreak, 3)
        // ≥3 solved questions → +2 bonus stars.
        XCTAssertEqual(store.profiles.first?.stars, 2)

        // A weaker second run accumulates but sets no new record.
        model.recordTowerSession(score: 100, bestWave: 3, wavesCleared: 3,
                                 towersBuilt: 1, mathSolved: 1, totalPrompts: 2,
                                 bestStreak: 1)
        ts = store.towerStats(for: id)
        XCTAssertEqual(store.towerHighScore(for: id), 500)
        XCTAssertEqual(ts.totalGames, 2)
        XCTAssertEqual(ts.bestWave, 7)
        XCTAssertEqual(ts.totalWavesCleared, 10)
        XCTAssertEqual(ts.totalMathSolved, 4)
        XCTAssertEqual(ts.totalTowersBuilt, 5)
        // mathSolved < 3 → no bonus stars this time.
        XCTAssertEqual(store.profiles.first?.stars, 2)
    }

    // MARK: Progress export compatibility

    func testProgressExportV5IncludesTowerSection() throws {
        let (store, id) = makeIsolatedProfileStore()
        store.saveTowerHighScore(321, for: id)
        var ts = TowerStats()
        ts.totalGames = 4
        ts.bestWave = 9
        ts.totalWavesCleared = 30
        ts.totalMathSolved = 21
        ts.totalTowersBuilt = 12
        ts.bestStreak = 5
        store.saveTowerStats(ts, for: id)

        let doc = ProgressExporter.document(profiles: store.profiles,
                                            statsFor: { store.stats(for: $0) },
                                            taskTimesFor: { store.taskTimes(for: $0) },
                                            runnerHighScoreFor: { store.runnerHighScore(for: $0) },
                                            runnerStatsFor: { store.runnerStats(for: $0) },
                                            craftHighScoreFor: { store.craftHighScore(for: $0) },
                                            craftStatsFor: { store.craftStats(for: $0) },
                                            towerHighScoreFor: { store.towerHighScore(for: $0) },
                                            towerStatsFor: { store.towerStats(for: $0) })
        XCTAssertEqual(doc.version, 5)

        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(FamilyProgressExport.self, from: data)
        let tower = try XCTUnwrap(decoded.children.first?.tower)
        XCTAssertEqual(tower.highScore, 321)
        XCTAssertEqual(tower.totalGames, 4)
        XCTAssertEqual(tower.bestWave, 9)
        XCTAssertEqual(tower.totalWavesCleared, 30)
        XCTAssertEqual(tower.totalMathSolved, 21)
        XCTAssertEqual(tower.totalTowersBuilt, 12)
        XCTAssertEqual(tower.bestStreak, 5)
    }

    /// Older (v4-shaped) export files have no `tower` key — they must
    /// still decode with `tower == nil` instead of failing.
    func testLegacyExportWithoutTowerDecodesGracefully() throws {
        let (store, _) = makeIsolatedProfileStore()
        let doc = ProgressExporter.document(profiles: store.profiles,
                                            statsFor: { store.stats(for: $0) },
                                            taskTimesFor: { store.taskTimes(for: $0) },
                                            runnerHighScoreFor: { store.runnerHighScore(for: $0) },
                                            runnerStatsFor: { store.runnerStats(for: $0) },
                                            craftHighScoreFor: { store.craftHighScore(for: $0) },
                                            craftStatsFor: { store.craftStats(for: $0) },
                                            towerHighScoreFor: { store.towerHighScore(for: $0) },
                                            towerStatsFor: { store.towerStats(for: $0) })
        let data = try JSONEncoder().encode(doc)
        var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var children = (obj["children"] as? [[String: Any]]) ?? []
        for index in children.indices { children[index].removeValue(forKey: "tower") }
        obj["children"] = children
        let legacyData = try JSONSerialization.data(withJSONObject: obj)

        let decoded = try JSONDecoder().decode(FamilyProgressExport.self, from: legacyData)
        XCTAssertEqual(decoded.children.count, 1)
        XCTAssertNil(decoded.children.first?.tower)
    }
}