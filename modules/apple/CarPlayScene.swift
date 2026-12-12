// The CarPlay scene: one list, one item — today's album. Tap to play it
// through the Spotify app. No browsing, no search, nothing to read while
// driving.
//
// DORMANT, and why: a CarPlay audio app needs two things in the built
// bundle that Exact cannot declare yet (checked 2026-12-12 against the
// pinned Exact commit and expo/exact main, where rules/DEFERRED.md says
// "Templates (CarPlay apps) await their own RFC"):
//   1. A UIApplicationSceneManifest entry naming this delegate under
//      CPTemplateApplicationSceneSessionRoleApplication. Exact refuses
//      Apple-namespace Info.plist keys, so app.json cannot add it.
//   2. The com.apple.developer.carplay-audio entitlement. Exact admits no
//      host.ios.entitlements keys at all, and Apple must grant the
//      entitlement to the App ID besides (paid developer membership).
// Until Exact grows that support (or the bundle is post-processed before
// signing), this delegate never runs — but it compiles as part of the
// native module, so the day the manifest entry lands, the scene is here.
//
// The scene reads today's album from UserDefaults (written by the
// publishToday native call whenever the phone app resolves the day), so
// it needs no TypeScript, no network and no sign-in in the car. The
// client ID / redirect / token for App Remote are the open seam: they
// live in the phone app's config and secret store, and how a CarPlay
// scene should receive them is part of the Exact RFC this waits on.
// For now the tap answers through SpotifyRemote with empty credentials,
// which fails plainly rather than pretending.
import Foundation
#if os(iOS)
import CarPlay
import UIKit

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        interfaceController.setRootTemplate(makeTemplate(), animated: false, completion: nil)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
    }

    private func makeTemplate() -> CPListTemplate {
        let item: CPListItem
        if let today = TodayAlbumStore.current {
            item = CPListItem(text: "Today: \(today.title)", detailText: today.artist)
            item.handler = { _, completion in
                // See the header: credentials are the open seam, and
                // the phone screen is where errors are explained.
                SpotifyRemote.shared.play(
                    uri: today.uri, clientId: "", redirectUri: "",
                    accessToken: "") { _ in }
                completion()
            }
        } else {
            item = CPListItem(
                text: "No album yet",
                detailText: "Open Music Album Art on your phone first")
        }
        let section = CPListSection(items: [item])
        return CPListTemplate(title: "Music Album Art", sections: [section])
    }
}

#endif
