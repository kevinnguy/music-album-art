import SwiftUI

/// Music Album Art: one saved Spotify album a day, on the phone and in
/// CarPlay. Personal use only; playback happens in the Spotify app.
@main
struct MusicAlbumArtApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
