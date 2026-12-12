# Music Album Art — one saved album a day (Exact)

A personal app: it shows one album a day from the albums saved in your
Spotify library, rotating through all of them before any repeats, and
plays it in the Spotify app. The goal is a CarPlay screen with that one
album and a single tap to play. Personal use only; no App Store release,
no discovery — the pool is your saved albums.

## Status

Step 1 is built: the Exact phone app, the daily picker, Spotify sign-in
and saved-albums fetch, and the native playback module. Two things are
**not** done, and both are outside this repo:

1. **CarPlay is dormant.** `modules/apple/CarPlayScene.swift` is the
   scene (one list item, tap to play), but Exact cannot declare a
   CarPlay scene or the `com.apple.developer.carplay-audio` entitlement
   yet — as of 2026-12-12, expo/exact's `rules/DEFERRED.md` says
   "Templates (CarPlay apps) await their own RFC", `host.ios.entitlements`
   admits no keys, and Apple-namespace Info.plist keys are refused. The
   scene compiles with the native module and activates the day Exact
   grows that support. A real car also needs Apple's entitlement grant,
   which needs a paid Apple Developer membership.
2. **The Swift has never been compiled.** This was scaffolded in a Linux
   VM with no Xcode. The first iOS build on a Mac is the test.

## How it works

- UI: Exact Contract (`app.contract`) — today's album, artwork, Play,
  Skip, Connect/Disconnect.
- Logic: TypeScript (`app.ts`, `picker.ts`). Sign-in is OAuth with PKCE
  via `@exact/oauth` against Spotify's endpoints (no client secret).
  The pool is `GET /me/albums` (paginated, cached locally so a launch
  offline still rotates); full albums only, saved singles/EPs excluded.
- Picker: a deterministic no-repeat cycle — the pool is shuffled once
  (seeded), walked one album per day, reshuffled when exhausted. Newly
  saved albums join the remaining cycle; removed ones drop out; missed
  days advance the cycle. Same album all day, rotating at local
  midnight. Unit tests in `picker.test.ts`.
- Playback: the native module (`modules/apple/SpotifyPlayer.swift`)
  plays through the Spotify app via App Remote (`SpotifyiOS` 5.0.1,
  Swift Package Manager via `host.ios.swiftPackages`). Streaming is the
  Spotify app's job; Premium gives in-order album playback. If a build
  has no Spotify SDK, playback falls back to the Web API
  (`PUT /me/player/play` on the active device).
- CarPlay: `modules/apple/CarPlayScene.swift` reads today's album from
  UserDefaults (written by the `publishToday` native call), so the car
  needs no TypeScript, network or sign-in. Dormant — see Status.
- Until Spotify is connected, a labelled sample pool rotates so the
  screen and picker work anywhere.

Exact is pinned to commit
`b1f3a9029a329894daf2d15fe6a4d115918dacb8` (the same commit the
sourdough and grocery apps use). Bundle ID:
`com.kevinnguy.musicalbumart`.

## Set up Spotify (once)

1. Create an app at https://developer.spotify.com/dashboard.
2. On that app, register:
   - Redirect URI: `musicalbumart://spotify-callback`
   - iOS bundle ID: `com.kevinnguy.musicalbumart`
3. Add your own Spotify account to the app's user allowlist
   (development mode: up to 5 users, and the app owner needs Premium).
4. Paste the app's Client ID into `config.ts` (`SPOTIFY_CLIENT_ID`).
   Never commit the Client Secret; PKCE sign-in does not need it.

## Run it

On a Mac with Xcode:

```sh
git pull
bun exact.mjs ios --device   # first build: ten to fifteen minutes
```

Then on the phone: **Connect Spotify**, approve, and today's album
should come from your saved albums. Tap **Play in Spotify** — with
Spotify installed and Premium, the album should start playing there.

What would mean step 1 failed: the iOS build errors in
`modules/apple/*.swift` (most likely the Spotify SDK package or an
App Remote API mismatch — the Swift is uncompiled), sign-in loops or
errors after approving (check the redirect URI and allowlist above), or
Play does nothing with Spotify open (check Premium and that Spotify is
the active device).

A free Personal Team build expires after 7 days. A paid Apple
Developer membership ($99/yr) gives year-long development profiles and
is required before requesting the CarPlay entitlement from Apple.

## Verify on the web (works anywhere)

```sh
bun exact.mjs contract build app.contract --json --errors-only   # must be []
bun exact.mjs test web
bun test picker.test.ts
bun exact.mjs verify web
```

## Repo

Source of truth is https://github.com/kevinnguy/music-album-art.
See `PLAN.md` for the build order and the CarPlay entitlement draft.
