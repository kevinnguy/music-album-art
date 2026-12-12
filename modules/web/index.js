// The web side of the native module: there is no Spotify app to remote-
// control in a browser, so playback answers `unavailable` and app.ts falls
// back to the Web API. `publishToday` is a no-op here (it exists so the
// CarPlay scene can read today's album on iOS).
export function connect() {}

export async function later(request) {
  if (request?.op === 'publishToday') return { status: 'ok' };
  if (request?.op === 'playAlbum') {
    return { status: 'unavailable', message: 'No Spotify app on the web.' };
  }
  throw new Error('Music Album Art answers no native.later for this request');
}
