import CarPlay
import UIKit

/// The CarPlay scene: one list, one item — today's album. Tap to play it
/// through the Spotify app. No browsing, no search, nothing to read while
/// driving; there is deliberately no skip in the car.
///
/// The scene reads the same persisted state as the phone UI (cached pool +
/// cycle in Application Support, tokens in the Keychain), so it needs no
/// network fetch and no sign-in in the car. A real car additionally needs
/// Apple to grant the `com.apple.developer.carplay-audio` entitlement to
/// the App ID (paid developer membership); the CarPlay Simulator works
/// without it. See README.
final class CarPlaySceneDelegate: UIResponder,
    CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        interfaceController.setRootTemplate(
            makeTemplate(), animated: false, completion: nil)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
    }

    /// Today's album from persisted state, reconciling the cycle for the
    /// current day exactly as the phone does (from the cached pool; the
    /// phone refreshes the pool from Spotify when it runs).
    @MainActor
    private func todaysAlbum() -> Album? {
        let saved = StateStore.load()
        let albums = saved.fromSpotify ? saved.albums : AppStore.samplePool
        let picked = DailyPicker.reconcile(
            saved: saved.cycle, albums: albums, today: DailyPicker.dayKey())
        StateStore.save(
            SavedState(
                cycle: picked.state, albums: albums,
                fromSpotify: saved.fromSpotify))
        return picked.album
    }

    private func makeTemplate() -> CPListTemplate {
        let item: CPListItem
        if let today = MainActor.assumeIsolated({ todaysAlbum() }),
           !today.uri.isEmpty {
            item = CPListItem(text: "Today: \(today.title)", detailText: today.artist)
            item.handler = { _, completion in
                Task { @MainActor in
                    await Self.play(today)
                    completion()
                }
            }
            loadArtwork(for: today, into: item)
        } else {
            item = CPListItem(
                text: "No album yet",
                detailText: "Open Music Album Art on your phone first")
        }
        let section = CPListSection(items: [item])
        return CPListTemplate(title: "Music Album Art", sections: [section])
    }

    /// Play through App Remote first, Web API fallback — same order as the
    /// phone. Errors are silent in the car; the phone screen is where they
    /// are explained.
    @MainActor
    private static func play(_ album: Album) async {
        let auth = SpotifyAuth()
        guard let accessToken = await auth.validAccessToken() else { return }
        if await SpotifyRemote.shared.play(
            uri: album.uri, accessToken: accessToken) != nil {
            _ = await SpotifyAPI().playViaWebAPI(
                accessToken: accessToken, albumURI: album.uri)
        }
    }

    private func loadArtwork(for album: Album, into item: CPListItem) {
        guard let url = URL(string: album.artworkURL),
              !album.artworkURL.isEmpty
        else { return }
        Task { @MainActor in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data)
            else { return }
            item.setImage(image)
        }
    }
}
