import Foundation

/// One hotbar slot: block id + stack count (matches `{id, count}` in game.js).
struct CraftSlot: Codable {
    var id: Int
    var count: Int
}

/// Last player position (matches `{x, y, z}` in game.js).
struct CraftPlayerPos: Codable {
    var x: Double
    var y: Double
    var z: Double
}

/// Compact MatheCraft world save: terrain seed + block-edit delta map +
/// hotbar inventory + player position. The island itself is rebuilt
/// deterministically from the seed, so only the deltas are stored.
struct CraftWorldSave: Codable {
    var seed: Int
    var edits: [String: Int]
    var inventory: [CraftSlot]
    var playerPos: CraftPlayerPos
}

/// Persists one `CraftWorldSave` per child as JSON in Application Support
/// (`CraftWorlds/craft_world_<uuid>.json`). World saves can grow with many
/// edits, so they live in files instead of UserDefaults.
enum CraftWorldStore {
    private static func fileURL(profileId: UUID) -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("CraftWorlds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("craft_world_\(profileId.uuidString).json")
    }

    static func load(profileId: UUID) -> CraftWorldSave? {
        guard let data = try? Data(contentsOf: fileURL(profileId: profileId)) else { return nil }
        return try? JSONDecoder().decode(CraftWorldSave.self, from: data)
    }

    static func save(_ world: CraftWorldSave, profileId: UUID) {
        guard let data = try? JSONEncoder().encode(world) else { return }
        try? data.write(to: fileURL(profileId: profileId), options: .atomic)
    }

    static func delete(profileId: UUID) {
        try? FileManager.default.removeItem(at: fileURL(profileId: profileId))
    }
}