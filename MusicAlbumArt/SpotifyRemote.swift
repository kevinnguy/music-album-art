import Foundation
import SpotifyiOS

/// App Remote playback, shared by the phone screen and the CarPlay scene's
/// tap. Playback, streaming and offline caching are the Spotify app's job;
/// this only tells it what to play.
@MainActor
final class SpotifyRemote {
    static let shared = SpotifyRemote()

    private var appRemote: SPTAppRemote?
    private var pending: (uri: String, continuation: CheckedContinuation<String?, Never>)?
    private var delegate: RemoteDelegate?

    /// Play an album URI through the Spotify app. Returns nil on success,
    /// or the message to show.
    func play(uri: String, accessToken: String) async -> String? {
        guard !uri.isEmpty, !Config.spotifyClientID.isEmpty,
              let redirectURL = URL(string: Config.spotifyRedirectURI)
        else { return "Spotify is not configured in this build." }

        if let remote = appRemote, remote.isConnected {
            return await playNow(remote, uri: uri)
        }
        // One connect attempt at a time; a second tap while connecting
        // answers plainly instead of queueing.
        guard pending == nil else {
            return "Still connecting to Spotify. Try again in a moment."
        }

        let configuration = SPTConfiguration(
            clientID: Config.spotifyClientID, redirectURL: redirectURL)
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.connectionParameters.accessToken = accessToken
        let delegate = RemoteDelegate { [weak self] connected, message in
            Task { @MainActor [weak self] in
                guard let self, let pending = self.pending else { return }
                self.pending = nil
                if connected, let remote = self.appRemote {
                    pending.continuation.resume(
                        returning: await self.playNow(remote, uri: pending.uri))
                } else {
                    pending.continuation.resume(
                        returning: message
                            ?? "Couldn't connect to the Spotify app. Open Spotify, then try again.")
                }
            }
        }
        self.delegate = delegate
        remote.delegate = delegate
        appRemote = remote

        // App Remote connect does not wake Spotify; it needs the Spotify
        // app already running (ideally playing), otherwise the Web API
        // fallback in AppStore is the path. A timeout keeps a CarPlay tap
        // from hanging if Spotify never answers.
        return await withCheckedContinuation { continuation in
            pending = (uri, continuation)
            remote.connect()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard let self, let pending = self.pending else { return }
                self.pending = nil
                pending.continuation.resume(
                    returning:
                        "Couldn't connect to the Spotify app. Open Spotify, then try again.")
            }
        }
    }

    private func playNow(_ remote: SPTAppRemote, uri: String) async -> String? {
        guard let playerAPI = remote.playerAPI else {
            return "Couldn't connect to the Spotify app. Open Spotify, then try again."
        }
        return await withCheckedContinuation { continuation in
            playerAPI.play(uri) { _, error in
                if let error {
                    continuation.resume(
                        returning:
                            "Spotify couldn't play that album: \(error.localizedDescription)")
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

/// Bridges `SPTAppRemoteDelegate` callbacks (queue unspecified) to a single
/// finish call. The finish closure hops to the main actor itself.
private final class RemoteDelegate: NSObject, SPTAppRemoteDelegate,
    @unchecked Sendable {
    private let finish: @Sendable (Bool, String?) -> Void
    private let lock = NSLock()
    private var finished = false

    init(finish: @escaping @Sendable (Bool, String?) -> Void) {
        self.finish = finish
    }

    private func complete(_ connected: Bool, _ message: String?) {
        lock.lock()
        let alreadyFinished = finished
        finished = true
        lock.unlock()
        guard !alreadyFinished else { return }
        finish(connected, message)
    }

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        complete(true, nil)
    }

    func appRemote(
        _ appRemote: SPTAppRemote,
        didFailConnectionAttemptWithError error: Error?
    ) {
        complete(false, error?.localizedDescription)
    }

    func appRemote(
        _ appRemote: SPTAppRemote, didDisconnectWithError error: Error?
    ) {
        complete(false, error?.localizedDescription)
    }
}
