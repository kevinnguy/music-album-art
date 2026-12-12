# Music Album Art — plan

Personal use only. No App Store release, no discovery: the rotation
pool is the albums saved in Kevin's Spotify library, one album a day,
shown on the phone and (the goal) in CarPlay with one tap to play.
Playback happens in the Spotify app (App Remote), not in this app.
Kevin has Spotify Premium; no paid Apple Developer membership yet
(planned eventually).

## Build order

1. **Phone app + picker + playback (built 2026-12-12, uncompiled Swift).**
   Exact app like sourdough/grocery (pinned Exact commit `b1f3a902`),
   OAuth PKCE sign-in via `@exact/oauth`, `GET /me/albums` pool with a
   local cache, deterministic no-repeat daily cycle (`picker.ts`,
   unit-tested), native module playing via App Remote with a Web API
   fallback. Next: Kevin registers the Spotify app, fills in the
   Client ID, builds on his Mac/iPhone and reports what breaks.
2. **CarPlay scene activation (local Exact patch applied 2026-12-12,
   simulator test pending on Kevin's Mac).** Exact cannot yet declare
   the CarPlay scene manifest entry or the
   `com.apple.developer.carplay-audio` entitlement (expo/exact
   `rules/DEFERRED.md`: "Templates (CarPlay apps) await their own
   RFC"), so `patches/exact-carplay.patch` adds a gated
   `host.ios.carPlayAudio` opt-in to the Exact checkout: schema field,
   scene-manifest entry naming `CarPlaySceneDelegate`, entitlement
   signing + profile requirement, and an app-delegate branch that
   dlopens the module artifact and routes the CarPlay role to the
   delegate. Verified in the VM: the generated Info.plist carries the
   `CPTemplateApplicationSceneSessionRoleApplication` configuration
   and the entitlements carry `carplay-audio`, only when opted in.
   Not verified: Swift compilation, the scene actually connecting in
   the CarPlay Simulator, and the phone scene beside a second scene
   role. Credentials seam: Client ID + redirect URI now ride along in
   UserDefaults via `publishToday` (not secrets); the access token
   does not, so a tap proves playback only once App Remote holds a
   session from the phone app — decide later whether the token may
   be persisted (short-lived bearer token in plaintext defaults) or
   read from the OAuth store natively. A device build refuses to
   sign until Apple's grant lands in the profile (expected).
3. **Apple entitlement + real car.** With a paid developer membership,
   request `com.apple.developer.carplay-audio` (draft below), then
   test in a real car: does a tap in the CarPlay scene reliably start
   Spotify playback with zero phone interaction?
4. **Daily-use polish.** Artwork caching, token-refresh edge cases,
   midnight rotation, connect-before-driving flow.

## Decisions

- Full albums only in the rotation; saved singles/EPs excluded
  (default, confirm with Kevin).
- Phone-only Skip is allowed; the CarPlay screen has no skip.
- No backend. Client ID in `config.ts`, no client secret anywhere.

## Draft CarPlay entitlement request

- App type: Audio
- About the app: "A personal audio app that presents one album per day
  from the user's own saved Spotify library and starts playback of
  that album. The CarPlay interface is a single list item showing
  today's album artwork, title, and artist; tapping it begins
  playback. There is no browsing, search, or text entry in the car."
- CarPlay features: "Single-item list template for today's album;
  playback controls are handled by the system's Now Playing interface.
  Designed for one tap with no reading or scrolling while driving."
