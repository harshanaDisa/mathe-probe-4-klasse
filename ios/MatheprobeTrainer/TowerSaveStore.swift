import Foundation

/// One placed tower inside a run save (matches `{type, col, row, level}`
/// in MathTower/game.js).
struct TowerSaveEntry: Codable {
    var type: String
    var col: Int
    var row: Int
    var level: Int
}

/// Compact Mathe-Burg run save: map, wave, hearts, gold, score, placed
/// towers plus streak & math counters. Sent by game.js (`saveRun`
/// message) on a 5-second debounce and flushed before WebView teardown,
/// tab switches and profile changes.
struct TowerRunSave: Codable {
    var mapId: String
    var wave: Int
    var hearts: Int
    var gold: Int
    var score: Int
    var towers: [TowerSaveEntry]
    var waveActive: Bool
    var bestStreak: Int
    var mathSolved: Int
    var totalPrompts: Int
    var towersBuilt: Int
}

/// Persists one `TowerRunSave` per child as JSON in Application Support
/// (`TowerSaves/tower_save_<uuid>.json`), so a paused wave defense survives
/// app restarts and profile switches. Mirrors `CraftWorldStore`.
enum TowerSaveStore {
    private static func fileURL(profileId: UUID) -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("TowerSaves", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tower_save_\(profileId.uuidString).json")
    }

    static func load(profileId: UUID) -> TowerRunSave? {
        guard let data = try? Data(contentsOf: fileURL(profileId: profileId)) else { return nil }
        return try? JSONDecoder().decode(TowerRunSave.self, from: data)
    }

    static func save(_ run: TowerRunSave, profileId: UUID) {
        guard let data = try? JSONEncoder().encode(run) else { return }
        try? data.write(to: fileURL(profileId: profileId), options: .atomic)
    }

    static func delete(profileId: UUID) {
        try? FileManager.default.removeItem(at: fileURL(profileId: profileId))
    }
}