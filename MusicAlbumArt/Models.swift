import Foundation

/// One album in the rotation pool, as mapped from Spotify's
/// `GET /me/albums` (or from the labelled sample pool before sign-in).
struct Album: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var uri: String
    var title: String
    var artist: String
    var year: String
    var trackCount: Int
    var artworkURL: String
    /// Spotify's album_type: "album", "single" or "compilation".
    var albumType: String
}

/// The deterministic no-repeat cycle: the pool shuffled once (seeded),
/// walked one album per day, reshuffled with a bumped seed when exhausted.
struct CycleState: Codable, Equatable, Sendable {
    /// Album ids in this cycle's order.
    var order: [String]
    /// Position in `order` of the current album.
    var index: Int
    /// Day key (YYYY-MM-DD, local) the current album was assigned.
    var lastDate: String
    /// Shuffle seed; bumped each time a cycle is exhausted.
    var seed: UInt32
}

/// What persists between launches, as one small JSON file in Application
/// Support. The phone UI and the CarPlay scene (same process) both read it.
struct SavedState: Codable, Equatable, Sendable {
    var cycle: CycleState?
    /// Cached saved albums, so a launch offline (or in the car) still rotates.
    var albums: [Album]
    /// True once `albums` came from Spotify rather than the sample pool.
    var fromSpotify: Bool

    static let empty = SavedState(cycle: nil, albums: [], fromSpotify: false)
}

/// Reads and writes `SavedState`. Deliberately tiny and synchronous: the
/// file is a few kilobytes and both callers are on the main actor.
enum StateStore {
    private static var fileURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0]
        return base.appendingPathComponent("state.json")
    }

    static func load() -> SavedState {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(SavedState.self, from: data)
        else { return .empty }
        return state
    }

    static func save(_ state: SavedState) {
        let url = fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
