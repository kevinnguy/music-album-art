import Foundation

/// Spotify app registration (https://developer.spotify.com/dashboard).
///
/// Create an app there, then:
///   1. Paste its Client ID below. A Client ID is not a secret; never put
///      the Client Secret in this repo — sign-in uses PKCE, which needs none.
///   2. Register this redirect URI on the Spotify app:
///        musicalbumart://spotify-callback
///   3. Register the iOS bundle ID: com.kevinnguy.musicalbumart
///   4. Add your own Spotify account to the app's user allowlist
///      (development mode allows up to 5 users; this app only needs you).
enum Config {
    static let spotifyClientID = ""

    static let spotifyRedirectURI = "musicalbumart://spotify-callback"

    /// user-library-read: the saved-albums pool.
    /// app-remote-control: play through the Spotify app (App Remote).
    /// user-read/modify-playback-state: Web API playback fallback.
    static let spotifyScopes = [
        "user-library-read",
        "app-remote-control",
        "user-read-playback-state",
        "user-modify-playback-state",
    ]
}
