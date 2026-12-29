import Foundation
import Observation

/// The phone screen's state and actions: resolve today's album (refreshing
/// the pool from Spotify when connected, falling back to the cache offline,
/// rotating a labelled sample pool until then), play it, skip it, and
/// connect/disconnect Spotify.
@MainActor
@Observable
final class AppStore {
    enum Status: Equatable {
        /// Not connected; rotating the labelled sample pool.
        case sample
        /// Today's album comes from the saved albums.
        case ready
        /// Connected, but no saved albums yet.
        case empty
    }

    private(set) var status: Status = .sample
    private(set) var album: Album?
    private(set) var cycleDay = 0
    private(set) var poolSize = 0
    private(set) var message = ""
    private(set) var playMessage = ""
    private(set) var problem = ""
    private(set) var isConnected = false
    private(set) var isLoading = true
    private(set) var isBusy = false

    private let auth = SpotifyAuth()
    private let api = SpotifyAPI()
    private var currentDayKey = ""

    /// Shown until Spotify is connected, labelled as sample in the view, so
    /// the screen and the daily rotation work anywhere. Real saved albums
    /// replace this pool on connect; the cycle restarts from the real pool.
    static let samplePool: [Album] = [
        ("sample-1", "Sample Album One", "The Placeholders", "1971", 9),
        ("sample-2", "Sample Album Two", "Demo Reel", "1984", 11),
        ("sample-3", "Sample Album Three", "Placeholder Trio", "1997", 8),
        ("sample-4", "Sample Album Four", "The Stand-Ins", "2009", 12),
        ("sample-5", "Sample Album Five", "Mock Data", "2020", 10),
    ].map { id, title, artist, year, trackCount in
        Album(
            id: id, uri: "", title: title, artist: artist, year: year,
            trackCount: trackCount, artworkURL: "", albumType: "album")
    }

    func load() async {
        isConnected = auth.isConnected
        await resolve(move: DailyPicker.reconcile)
        isLoading = false
    }

    /// Rotation happens at local midnight; the view ticks once a minute and
    /// calls this so a screen left open overnight rolls over.
    func refreshIfDayChanged() async {
        if DailyPicker.dayKey() != currentDayKey {
            await load()
        }
    }

    func connect() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await auth.signIn()
            problem = ""
        } catch {
            problem = error.localizedDescription
        }
        await load()
    }

    func disconnect() async {
        auth.signOut()
        problem = ""
        playMessage = ""
        await load()
    }

    func skip() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        playMessage = ""
        await resolve(move: DailyPicker.skip)
    }

    func play() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        guard let album, !album.uri.isEmpty else {
            playMessage = "Connect Spotify first — sample albums cannot play."
            return
        }
        guard let accessToken = await auth.validAccessToken() else {
            playMessage = "Connect Spotify first — sample albums cannot play."
            return
        }
        // First choice: play through the Spotify app (App Remote).
        if let failure = await SpotifyRemote.shared.play(
            uri: album.uri, accessToken: accessToken) {
            // App Remote could not play; fall back to the Web API on the
            // active device before giving up.
            if let webFailure = await api.playViaWebAPI(
                accessToken: accessToken, albumURI: album.uri) {
                // Prefer the Web API's specific guidance (no active device);
                // otherwise surface the App Remote failure.
                playMessage = webFailure.hasPrefix("No active Spotify device")
                    ? webFailure : failure
            } else {
                playMessage = "Playing \(album.title) in Spotify."
            }
        } else {
            playMessage = "Playing \(album.title) in Spotify."
        }
    }

    // MARK: - Resolving today

    private typealias Move = (
        _ saved: CycleState?, _ albums: [Album], _ today: String
    ) -> DailyPicker.Pick

    private func resolve(move: Move) async {
        let today = DailyPicker.dayKey()
        currentDayKey = today
        let saved = StateStore.load()
        var albums = saved.albums
        var fromSpotify = saved.fromSpotify
        var message = ""

        if auth.isConnected {
            if let accessToken = await auth.validAccessToken(),
               let fetched = try? await api.fetchSavedAlbums(
                   accessToken: accessToken) {
                albums = fetched
                fromSpotify = true
            } else {
                message = albums.isEmpty
                    ? "Couldn't reach Spotify. Check the connection and reopen the app."
                    : "Couldn't reach Spotify; rotating your cached saved albums."
            }
        }
        if !fromSpotify {
            albums = Self.samplePool
            message = Config.spotifyClientID.isEmpty
                ? "Sample albums — add your Spotify Client ID in Config.swift, then connect."
                : "Sample albums — connect Spotify to rotate your saved albums."
        }
        // The cycle only carries over within the same pool source.
        let cycle = fromSpotify == saved.fromSpotify ? saved.cycle : nil
        let picked = move(cycle, albums, today)
        StateStore.save(
            SavedState(
                cycle: picked.state, albums: albums, fromSpotify: fromSpotify))

        album = picked.album
        cycleDay = picked.cycleDay
        poolSize = picked.poolSize
        status = !fromSpotify ? .sample : (picked.album != nil ? .ready : .empty)
        if status == .empty && message.isEmpty {
            message = "No saved albums yet. Save some albums in Spotify and reopen the app."
        }
        self.message = message
        isConnected = auth.isConnected
    }
}
