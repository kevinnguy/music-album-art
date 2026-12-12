// The native module: two calls from app.ts.
//
//   publishToday {title, artist, uri, artworkUrl, clientId, redirectUri}
//     Keeps today's album in UserDefaults, where the CarPlay scene
//     (CarPlayScene.swift) can read it without running the app's
//     TypeScript in the car.
//   playAlbum {uri, clientId, redirectUri, accessToken}
//     Plays the album through the Spotify app via App Remote
//     (SPTAppRemote). Playback, streaming and offline caching are the
//     Spotify app's; this module only tells it what to play.
//
// The Spotify SDK arrives through Swift Package Manager (host.ios.
// swiftPackages in app.json: spotify/ios-sdk, product SpotifyiOS). The
// canImport guard keeps this file compiling in a build without the SDK —
// playAlbum then answers `unavailable` and app.ts falls back to the
// Spotify Web API.
//
// NOT YET COMPILED: this environment has no Xcode, so the Swift here has
// never been built. The first `bun exact.mjs ios --device` on a Mac is
// the test (see README).
import Foundation
#if canImport(SpotifyiOS)
import SpotifyiOS
#endif

/// Today's album as the CarPlay scene reads it.
enum TodayAlbumStore {
    private static let key = "todayAlbum"

    static func save(title: String, artist: String, uri: String, artworkUrl: String,
                     clientId: String, redirectUri: String) {
        // The client ID and redirect URI are not secrets; they ride along
        // so the CarPlay scene can configure App Remote without the phone
        // app's TypeScript. The access token deliberately does not: it
        // stays in the OAuth store, so a CarPlay tap still needs the
        // phone app to have connected Spotify (see PLAN.md).
        UserDefaults.standard.set(
            ["title": title, "artist": artist, "uri": uri, "artworkUrl": artworkUrl,
             "clientId": clientId, "redirectUri": redirectUri],
            forKey: key)
    }

    static var current: (title: String, artist: String, uri: String, artworkUrl: String,
                         clientId: String, redirectUri: String)? {
        guard let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String],
              let title = saved["title"], let uri = saved["uri"], !uri.isEmpty
        else { return nil }
        return (title, saved["artist"] ?? "", uri, saved["artworkUrl"] ?? "",
                saved["clientId"] ?? "", saved["redirectUri"] ?? "")
    }
}

final class SpotifyPlayerModule: ExactModule {
    override func later(_ request: [String: Any], reply: ExactReply) {
        switch request["op"] as? String {
        case "publishToday":
            TodayAlbumStore.save(
                title: request["title"] as? String ?? "",
                artist: request["artist"] as? String ?? "",
                uri: request["uri"] as? String ?? "",
                artworkUrl: request["artworkUrl"] as? String ?? "",
                clientId: request["clientId"] as? String ?? "",
                redirectUri: request["redirectUri"] as? String ?? "")
            reply.send(["status": "ok"])
        case "playAlbum":
            SpotifyRemote.shared.play(
                uri: request["uri"] as? String ?? "",
                clientId: request["clientId"] as? String ?? "",
                redirectUri: request["redirectUri"] as? String ?? "",
                accessToken: request["accessToken"] as? String ?? "") { result in
                reply.send(result)
            }
        default:
            reply.fail("Music Album Art answers no native.later for this request")
        }
    }
}

let exactModule: ExactModule.Type = SpotifyPlayerModule.self

/// App Remote playback, shared by the phone screen (through the module
/// above) and the CarPlay scene's tap.
final class SpotifyRemote {
    static let shared = SpotifyRemote()

    #if canImport(SpotifyiOS)
    private var appRemote: SPTAppRemote?
    private var pending: (uri: String, done: ([String: Any]) -> Void)?
    private var delegate: RemoteDelegate?

    func play(uri: String, clientId: String, redirectUri: String,
              accessToken: String, done: @escaping ([String: Any]) -> Void) {
        guard !uri.isEmpty, !clientId.isEmpty,
              let redirect = URL(string: redirectUri) else {
            done(["status": "error",
                  "message": "Spotify is not configured in this build."])
            return
        }
        if let remote = appRemote, remote.isConnected {
            playNow(remote, uri: uri, done: done)
            return
        }
        let configuration = SPTConfiguration(clientID: clientId, redirectURL: redirect)
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.connectionParameters.accessToken = accessToken
        let delegate = RemoteDelegate { [weak self] connected, message in
            guard let self, let pending = self.pending else { return }
            self.pending = nil
            if connected, let remote = self.appRemote {
                self.playNow(remote, uri: pending.uri, done: pending.done)
            } else {
                pending.done([
                    "status": "error",
                    "message": message ?? "Couldn't connect to the Spotify app. Open Spotify, then try again.",
                ])
            }
        }
        self.delegate = delegate
        remote.delegate = delegate
        appRemote = remote
        pending = (uri, done)
        // Wakes the Spotify app if needed; connecting before driving is
        // the reliable path, since a cold connect can switch apps.
        remote.connect()
    }

    private func playNow(_ remote: SPTAppRemote, uri: String, done: @escaping ([String: Any]) -> Void) {
        remote.playerAPI?.play(uri) { _, error in
            if let error {
                done(["status": "error",
                      "message": "Spotify couldn't play that album: \(error.localizedDescription)"])
            } else {
                done(["status": "playing", "message": ""])
            }
        }
    }
    #else
    func play(uri: String, clientId: String, redirectUri: String,
              accessToken: String, done: @escaping ([String: Any]) -> Void) {
        // Built without the Spotify SDK: app.ts falls back to the Web API.
        done(["status": "unavailable",
              "message": "This build has no Spotify SDK."])
    }
    #endif
}

#if canImport(SpotifyiOS)
private final class RemoteDelegate: NSObject, SPTAppRemoteDelegate {
    private let done: (Bool, String?) -> Void
    private var finished = false

    init(done: @escaping (Bool, String?) -> Void) { self.done = done }

    private func finish(_ connected: Bool, _ message: String?) {
        guard !finished else { return }
        finished = true
        done(connected, message)
    }

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        finish(true, nil)
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        finish(false, error?.localizedDescription)
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        finish(false, error?.localizedDescription)
    }
}
#endif
