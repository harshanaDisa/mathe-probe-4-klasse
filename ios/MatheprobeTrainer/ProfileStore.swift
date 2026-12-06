import Foundation

/// Stores child profiles, the active profile, and per-profile stats.
/// UserDefaults keys:
///   v2_profiles             → JSON [UserProfile]
///   v2_active_profile_id    → UUID string
///   v2_show_launch_picker   → Bool
///   v2_stats_<uuid>         → JSON [String: TopicStats]
///   v2_tasktimes_<uuid>     → JSON [TaskTimeRecord]
///   v2_runner_highscore_<uuid> → Int (Math Runner best score)
///   v2_runner_stats_<uuid>     → JSON RunnerStats (cumulative Spiel stats)
///   v2_craft_highscore_<uuid>  → Int (MatheCraft best score)
///   v2_craft_stats_<uuid>      → JSON CraftStats (cumulative mining stats)
///   v2_tower_highscore_<uuid>  → Int (Mathe-Burg best score)
///   v2_tower_stats_<uuid>      → JSON TowerStats (cumulative defense stats)
/// Legacy "stats" key is preserved read-only after migration.

/// Cumulative Math Runner (Spiel) statistics for one child.
/// The high score lives in its own key (`v2_runner_highscore_`).
struct RunnerStats: Codable {
    var totalRuns = 0
    var totalCoins = 0
    var totalCorrect = 0
    var totalGates = 0
    /// Best combo/streak achieved inside a single run.
    var bestStreak = 0
}

/// Cumulative MatheCraft (mining & building) statistics for one child.
/// The high score lives in its own key (`v2_craft_highscore_`);
/// the voxel world itself is stored per profile via `CraftWorldStore`.
struct CraftStats: Codable {
    var totalSessions = 0
    var totalOresSolved = 0
    var totalBlocksMined = 0
    var totalBlocksPlaced = 0
    var totalScore = 0
    /// Best answer streak achieved inside a single session.
    var bestStreak = 0
}

/// Cumulative Mathe-Burg (tower defense) statistics for one child.
/// The high score lives in its own key (`v2_tower_highscore_`);
/// mid-run saves are stored per profile via `TowerSaveStore`.
struct TowerStats: Codable {
    var totalGames = 0
    /// Highest wave ever reached across all runs.
    var bestWave = 0
    var totalWavesCleared = 0
    var totalMathSolved = 0
    var totalTowersBuilt = 0
    /// Best answer streak achieved inside a single run.
    var bestStreak = 0
}

final class ProfileStore {

    static let shared = ProfileStore()

    private let defaults: UserDefaults
    private let profilesKey = "v2_profiles"
    private let activeKey = "v2_active_profile_id"
    private let launchPickerKey = "v2_show_launch_picker"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Profiles

    var profiles: [UserProfile] {
        guard let data = defaults.data(forKey: profilesKey),
              let list = try? JSONDecoder().decode([UserProfile].self, from: data)
        else { return [] }
        return list
    }

    func saveProfiles(_ list: [UserProfile]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: profilesKey)
        }
    }

    var activeProfileId: UUID? {
        guard let s = defaults.string(forKey: activeKey) else { return nil }
        return UUID(uuidString: s)
    }

    func setActiveProfile(_ id: UUID) {
        defaults.set(id.uuidString, forKey: activeKey)
    }

    var showLaunchPicker: Bool {
        defaults.bool(forKey: launchPickerKey)
    }

    func setShowLaunchPicker(_ show: Bool) {
        defaults.set(show, forKey: launchPickerKey)
    }

    var activeProfile: UserProfile? {
        if let id = activeProfileId {
            return profiles.first { $0.id == id }
        }
        return profiles.first
    }

    func upsertProfile(_ profile: UserProfile) {
        var list = profiles
        if let idx = list.firstIndex(where: { $0.id == profile.id }) {
            list[idx] = profile
        } else {
            list.append(profile)
        }
        saveProfiles(list)
    }

    func deleteProfile(_ id: UUID) {
        var list = profiles
        list.removeAll { $0.id == id }
        saveProfiles(list)
        defaults.removeObject(forKey: "v2_stats_\(id.uuidString)")
        defaults.removeObject(forKey: "v2_tasktimes_\(id.uuidString)")
        defaults.removeObject(forKey: "v2_runner_highscore_\(id.uuidString)")
        defaults.removeObject(forKey: runnerStatsKey(for: id))
        defaults.removeObject(forKey: "v2_craft_highscore_\(id.uuidString)")
        defaults.removeObject(forKey: craftStatsKey(for: id))
        defaults.removeObject(forKey: "v2_tower_highscore_\(id.uuidString)")
        defaults.removeObject(forKey: towerStatsKey(for: id))
        CraftWorldStore.delete(profileId: id)
        TowerSaveStore.delete(profileId: id)
        if activeProfileId == id {
            defaults.removeObject(forKey: activeKey)
        }
    }

    // MARK: Stats scoped per profile

    func statsKey(for profileId: UUID) -> String { "v2_stats_\(profileId.uuidString)" }

    func stats(for profileId: UUID) -> [String: TopicStats] {
        guard let data = defaults.data(forKey: statsKey(for: profileId)),
              let obj = try? JSONDecoder().decode([String: TopicStats].self, from: data)
        else { return [:] }
        return obj
    }

    func saveStats(_ obj: [String: TopicStats], for profileId: UUID) {
        if let data = try? JSONEncoder().encode(obj) {
            defaults.set(data, forKey: statsKey(for: profileId))
        }
    }

    func resetStats(for profileId: UUID) {
        defaults.removeObject(forKey: statsKey(for: profileId))
        defaults.removeObject(forKey: runnerHighScoreKey(for: profileId))
        defaults.removeObject(forKey: runnerStatsKey(for: profileId))
        defaults.removeObject(forKey: craftHighScoreKey(for: profileId))
        defaults.removeObject(forKey: craftStatsKey(for: profileId))
        defaults.removeObject(forKey: towerHighScoreKey(for: profileId))
        defaults.removeObject(forKey: towerStatsKey(for: profileId))
    }

    // MARK: Math Runner high score scoped per profile

    func runnerHighScoreKey(for profileId: UUID) -> String { "v2_runner_highscore_\(profileId.uuidString)" }

    func runnerHighScore(for profileId: UUID) -> Int {
        defaults.integer(forKey: runnerHighScoreKey(for: profileId))
    }

    func saveRunnerHighScore(_ score: Int, for profileId: UUID) {
        defaults.set(score, forKey: runnerHighScoreKey(for: profileId))
    }

    // MARK: Cumulative Spiel (Math Runner) stats scoped per profile

    func runnerStatsKey(for profileId: UUID) -> String { "v2_runner_stats_\(profileId.uuidString)" }

    func runnerStats(for profileId: UUID) -> RunnerStats {
        guard let data = defaults.data(forKey: runnerStatsKey(for: profileId)),
              let obj = try? JSONDecoder().decode(RunnerStats.self, from: data)
        else { return RunnerStats() }
        return obj
    }

    func saveRunnerStats(_ stats: RunnerStats, for profileId: UUID) {
        if let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: runnerStatsKey(for: profileId))
        }
    }

    // MARK: MatheCraft high score scoped per profile

    func craftHighScoreKey(for profileId: UUID) -> String { "v2_craft_highscore_\(profileId.uuidString)" }

    func craftHighScore(for profileId: UUID) -> Int {
        defaults.integer(forKey: craftHighScoreKey(for: profileId))
    }

    func saveCraftHighScore(_ score: Int, for profileId: UUID) {
        defaults.set(score, forKey: craftHighScoreKey(for: profileId))
    }

    // MARK: Cumulative MatheCraft stats scoped per profile

    func craftStatsKey(for profileId: UUID) -> String { "v2_craft_stats_\(profileId.uuidString)" }

    func craftStats(for profileId: UUID) -> CraftStats {
        guard let data = defaults.data(forKey: craftStatsKey(for: profileId)),
              let obj = try? JSONDecoder().decode(CraftStats.self, from: data)
        else { return CraftStats() }
        return obj
    }

    func saveCraftStats(_ stats: CraftStats, for profileId: UUID) {
        if let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: craftStatsKey(for: profileId))
        }
    }

    // MARK: Mathe-Burg high score scoped per profile

    func towerHighScoreKey(for profileId: UUID) -> String { "v2_tower_highscore_\(profileId.uuidString)" }

    func towerHighScore(for profileId: UUID) -> Int {
        defaults.integer(forKey: towerHighScoreKey(for: profileId))
    }

    func saveTowerHighScore(_ score: Int, for profileId: UUID) {
        defaults.set(score, forKey: towerHighScoreKey(for: profileId))
    }

    // MARK: Cumulative Mathe-Burg stats scoped per profile

    func towerStatsKey(for profileId: UUID) -> String { "v2_tower_stats_\(profileId.uuidString)" }

    func towerStats(for profileId: UUID) -> TowerStats {
        guard let data = defaults.data(forKey: towerStatsKey(for: profileId)),
              let obj = try? JSONDecoder().decode(TowerStats.self, from: data)
        else { return TowerStats() }
        return obj
    }

    func saveTowerStats(_ stats: TowerStats, for profileId: UUID) {
        if let data = try? JSONEncoder().encode(stats) {
            defaults.set(data, forKey: towerStatsKey(for: profileId))
        }
    }

    // MARK: Task times scoped per profile
    // One entry per answered task: topic, submit time, seconds spent.

    func taskTimesKey(for profileId: UUID) -> String { "v2_tasktimes_\(profileId.uuidString)" }

    func taskTimes(for profileId: UUID) -> [TaskTimeRecord] {
        guard let data = defaults.data(forKey: taskTimesKey(for: profileId)),
              let list = try? JSONDecoder().decode([TaskTimeRecord].self, from: data)
        else { return [] }
        return list
    }

    /// Keeps only the newest 500 entries so storage stays small.
    func saveTaskTimes(_ records: [TaskTimeRecord], for profileId: UUID) {
        if let data = try? JSONEncoder().encode(Array(records.suffix(500))) {
            defaults.set(data, forKey: taskTimesKey(for: profileId))
        }
    }

    func resetTaskTimes(for profileId: UUID) {
        defaults.removeObject(forKey: taskTimesKey(for: profileId))
    }

    // MARK: Migration from v1.1 (zero data loss)

    /// One-time migration: create a default profile, copy legacy "stats"
    /// into its per-profile key, and backfill stars from the correct count.
    /// The legacy "stats" key is left untouched as a read-only fallback.
    @discardableResult
    func migrateIfNeeded() -> Bool {
        guard defaults.data(forKey: profilesKey) == nil else { return false }

        var profile = UserProfile(name: "Chanuk", avatar: "🦊", favoriteColorId: "cobalt")

        if let legacy = defaults.data(forKey: "stats"),
           let obj = try? JSONDecoder().decode([String: TopicStats].self, from: legacy) {
            saveStats(obj, for: profile.id)
            profile.stars = obj.values.reduce(0) { $0 + $1.correct }
        }

        saveProfiles([profile])
        setActiveProfile(profile.id)
        setShowLaunchPicker(false)
        return true
    }
}