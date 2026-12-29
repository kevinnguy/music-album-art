# Music Album Art — one saved album a day (native Swift)

A personal iOS app: it shows one album a day from the albums saved in
your Spotify library, rotating through all of them before any repeats,
and plays it in the Spotify app. The goal is a CarPlay screen with that
one album and a single tap to play. Personal use only; no App Store
release, no discovery — the pool is your saved albums.

Native SwiftUI app (iOS 17+, Swift 6), rewritten from the earlier
Exact/TypeScript version. Bundle ID: `com.kevinnguy.musicalbumart`.

## Status

**The Swift has never been compiled.** This was written in a Linux VM
with no Xcode or Swift toolchain. The first build on a Mac is the test;
expect small fix-ups there (most likely around the Spotify SDK's App
Remote API or the hand-authored project file).

## How it works

- UI: SwiftUI (`ContentView`) — today's album, artwork, Play, Skip,
  Connect/Disconnect. State lives in an `@Observable` `AppStore`.
- Picker (`DailyPicker.swift`): a deterministic no-repeat cycle — the
  pool is shuffled once (seeded, FNV-1a), walked one album per day,
  reshuffled with a bumped seed when exhausted. Newly saved albums join
  the remaining cycle; removed ones drop out; missed days advance the
  cycle; Skip moves to the next album today. Same album all day,
  rotating at local midnight. Full albums only; saved singles/EPs are
  excluded. Unit tests in `MusicAlbumArtTests` (Swift Testing).
- Sign-in (`SpotifyAuth.swift`): OAuth authorization code flow with
  PKCE (no client secret) via `ASWebAuthenticationSession`. Access and
  refresh tokens are stored in the Keychain and refreshed silently.
- Pool: `GET /me/albums` (paginated, `limit=50`), cached in
  Application Support (`state.json` alongside the cycle) so a launch
  offline still rotates. Until Spotify is connected, a labelled sample
  pool rotates so the screen and picker work anywhere; the cycle only
  carries over within the same pool source (sample vs Spotify).
- Playback: App Remote through the Spotify app (`SpotifyRemote.swift`,
  `SpotifyiOS` 5.0.1 via Swift Package Manager). Streaming is the
  Spotify app's job; Premium gives in-order album playback. If App
  Remote cannot play, playback falls back to the Web API
  (`PUT /me/player/play` on the active device).
- CarPlay (`CarPlaySceneDelegate.swift`): one `CPListTemplate`, one
  item — today's album; tap plays. The scene reads the same persisted
  state and Keychain token as the phone UI, so it needs no network
  fetch or sign-in in the car. No skip in the car, by design.

## Set up Spotify (once)

1. Create an app at https://developer.spotify.com/dashboard.
2. On that app, register:
   - Redirect URI: `musicalbumart://spotify-callback`
   - iOS bundle ID: `com.kevinnguy.musicalbumart`
3. Add your own Spotify account to the app's user allowlist
   (development mode: up to 5 users, and the app owner needs Premium).
4. Paste the app's Client ID into `MusicAlbumArt/Config.swift`
   (`spotifyClientID`). Never commit the Client Secret; PKCE sign-in
   does not need it.

## Run it

Open `MusicAlbumArt.xcodeproj` in Xcode 16+ on a Mac. Xcode resolves
the SpotifyiOS package on first open.

Order matters: the app carries the
`com.apple.developer.carplay-audio` entitlement
(`MusicAlbumArt/MusicAlbumArt.entitlements`), and a **device** build
refuses to sign until Apple grants that entitlement to the App ID
(paid developer membership, request via the developer portal). So test
in this order:

1. **Simulator first** (no signing): run on an iPhone simulator, then
   test CarPlay as below.
2. **Phone next**: temporarily remove the `carplay-audio` key from
   `MusicAlbumArt.entitlements`, run on the phone, then restore the
   key afterwards.
3. **Real car last**: paid membership, request the entitlement, and
   once granted the device build signs with it in place.

On the phone: **Connect Spotify**, approve, and today's album should
come from your saved albums. Tap **Play in Spotify** — with Spotify
installed and Premium, the album should start playing there.

A free Personal Team build expires after 7 days. A paid Apple
Developer membership ($99/yr) gives year-long development profiles and
is required before requesting the CarPlay entitlement from Apple.

## Test CarPlay in the simulator

Run the app on an iPhone simulator and open it once (connect Spotify
so a real album with a URI is today's pick; the sample pool shows
"No album yet" in the car). Then in the Simulator app:
**I/O → External Displays → CarPlay**. Expect the one-item list:
"Today: <album>" — artist. Tap it: playback should start in Spotify
(the simulator needs the Spotify app/session for App Remote, otherwise
the Web API fallback needs an active device). Also confirm the phone
scene still boots normally beside the CarPlay scene.

## Architecture

```
MusicAlbumArt/
  MusicAlbumArtApp.swift      @main SwiftUI app
  AppDelegate.swift           scene routing (window vs CarPlay)
  Config.swift                Spotify Client ID (fill in), scopes, redirect
  Models.swift                Album, CycleState, SavedState + StateStore
  DailyPicker.swift           the no-repeat daily cycle (pure, tested)
  SpotifyAuth.swift           OAuth PKCE + token refresh
  SpotifyAPI.swift            saved albums + Web API playback fallback
  SpotifyRemote.swift         App Remote playback (SpotifyiOS)
  Keychain.swift              token storage
  AppStore.swift              @Observable store behind the phone UI
  ContentView.swift           phone screen
  CarPlaySceneDelegate.swift  one-item CarPlay list
  Info.plist                  scene manifest, URL scheme, spotify query
  MusicAlbumArt.entitlements  carplay-audio
MusicAlbumArtTests/
  DailyPickerTests.swift      Swift Testing port of the picker tests
```

No backend, no third-party dependencies besides SpotifyiOS. Decisions
carried over from the original plan: full albums only, phone-only
Skip, no client secret anywhere.

## Repo

Source of truth is https://github.com/kevinnguy/music-album-art.
