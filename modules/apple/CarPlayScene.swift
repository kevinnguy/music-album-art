// The CarPlay scene: one list, one item — today's album. Tap to play it
// through the Spotify app. No browsing, no search, nothing to read while
// driving.
//
// ACTIVATION: Exact cannot declare a CarPlay scene yet (expo/exact
// rules/DEFERRED.md: "Templates (CarPlay apps) await their own RFC"), so
// this app carries a local Exact patch — patches/exact-carplay.patch,
// applied to the Exact checkout — that adds a gated
// host.ios.carPlayAudio opt-in: the scene-manifest entry naming this
// delegate, the com.apple.developer.carplay-audio entitlement, and an
// app-delegate branch that loads the module artifact and hands the
// CarPlay role to this class. With the patch applied, the CarPlay
// Simulator shows this scene; a real car additionally needs Apple to
// grant the entitlement to the App ID (paid developer membership).
// Without the patch, the delegate compiles but never runs.
//
// The scene reads today's album from UserDefaults (written by the
// publishToday native call whenever the phone app resolves the day), so
// it needs no TypeScript, no network and no sign-in in the car. The
// client ID and redirect URI ride along in that store (not secrets);
// the access token does not, so a tap can still fail plainly until the
// phone app has connected Spotify and App Remote holds a session —
// the remaining open seam (see PLAN.md).
import Foundation
#if os(iOS)
import CarPlay
import UIKit

@objc(CarPlaySceneDelegate)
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
                    uri: today.uri, clientId: today.clientId,
                    redirectUri: today.redirectUri,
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
