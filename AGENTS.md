# music-album-art: a native Swift iOS app

Music Album Art: one saved Spotify album a day, shown on the phone
(SwiftUI) and in CarPlay (one list item, tap to play). Personal use
only; no App Store release. Playback happens in the Spotify app via
App Remote, with a Web API fallback. Bundle ID
`com.kevinnguy.musicalbumart`, iOS 17+, Swift 6 language mode.

Layout: app sources in `MusicAlbumArt/` (file-system-synchronized
group — new files there join the target automatically), tests in
`MusicAlbumArtTests/` (Swift Testing). The only dependency is
SpotifyiOS 5.0.1 via Swift Package Manager (spotify/ios-sdk).

Rules of the app:

- The picker (`DailyPicker.swift`) is pure and unit-tested; keep it
  that way. Its FNV-1a hash and seeded shuffle are ported faithfully
  from the original TypeScript — do not change the algorithm casually,
  it would reshuffle Kevin's rotation.
- Sign-in is OAuth PKCE; the Client ID lives in `Config.swift` and no
  client secret ever goes in this repo. Tokens live in the Keychain.
- Full albums only in the rotation; Skip is phone-only, never in
  CarPlay.
- The CarPlay entitlement (`com.apple.developer.carplay-audio`) makes
  device builds refuse to sign until Apple grants it. Test order:
  simulator, then phone with the entitlement temporarily removed,
  then restore. See README.

Swift here is compiled only on Kevin's Mac (this environment has no
Xcode); say plainly what remains untested after a change. Do not
commit or push without Kevin's explicit go-ahead.
