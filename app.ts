import { oauth } from '@exact/oauth';
import type { Answer, Result, Sources, Storage } from './app.contract.d.ts';
import { SPOTIFY_CLIENT_ID, SPOTIFY_REDIRECT_URI, SPOTIFY_SCOPES } from './config.ts';
import { reconcile, skip, type Album, type CycleState } from './picker.ts';

export const appId = 'com.kevinnguy.musicalbumart';

// Sign-in is OAuth with PKCE via @exact/oauth (Spotify has no discovery
// document, so the endpoints are named). The token is kept by the package
// under `spotify.session` and sent only to api.spotify.com. The cycle and
// the cached saved-albums pool live in one small JSON file.
const STATE_FILE = 'app:/data/state.json';
export const grants = [
  'net.fetch https://accounts.spotify.com',
  'net.fetch https://api.spotify.com',
  'auth.session https://accounts.spotify.com',
  'auth.callback musicalbumart:/spotify-callback',
  'secret.keep spotify.session',
  `fs.read ${STATE_FILE}`,
  `fs.write ${STATE_FILE}`,
].join('\n');

const spotify = oauth({
  issuer: 'https://accounts.spotify.com',
  endpoints: {
    authorization: 'https://accounts.spotify.com/authorize',
    token: 'https://accounts.spotify.com/api/token',
  },
  clientId: SPOTIFY_CLIENT_ID || 'not-configured',
  scopes: SPOTIFY_SCOPES,
  key: 'spotify.session',
  apis: ['https://api.spotify.com'],
  callback: SPOTIFY_REDIRECT_URI,
});

// Shown until Spotify is connected, labelled as sample in the view, so the
// screen and the daily rotation can be tried anywhere. Real saved albums
// replace this pool on connect; the cycle restarts from the real pool.
const SAMPLE_POOL: Album[] = [
  ['sample-1', 'Sample Album One', 'The Placeholders', '1971', 9],
  ['sample-2', 'Sample Album Two', 'Demo Reel', '1984', 11],
  ['sample-3', 'Sample Album Three', 'Placeholder Trio', '1997', 8],
  ['sample-4', 'Sample Album Four', 'The Stand-Ins', '2009', 12],
  ['sample-5', 'Sample Album Five', 'Mock Data', '2020', 10],
].map(([id, title, artist, year, trackCount]) => ({
  id: String(id),
  uri: '',
  title: String(title),
  artist: String(artist),
  year: String(year),
  trackCount: Number(trackCount),
  artworkUrl: '',
  albumType: 'album',
}));

interface SavedState {
  cycle: CycleState | null;
  /** Cached saved albums, so a launch offline (or in the car) still rotates. */
  albums: Album[];
  /** True once `albums` came from Spotify rather than the sample pool. */
  fromSpotify: boolean;
}

const loadState = (storage: Storage): Promise<SavedState> =>
  storage.fs.readFile(STATE_FILE).then(
    (bytes) => JSON.parse(new TextDecoder().decode(bytes)) as SavedState,
    (e) => {
      if (e.code === 'ENOENT') return { cycle: null, albums: [], fromSpotify: false };
      throw e; // 'bake' (the build) passes through
    },
  );

const saveState = async (storage: Storage, state: SavedState) => {
  await storage.fs.atomicWriteFile(STATE_FILE, new TextEncoder().encode(JSON.stringify(state)));
};

/** Every album saved in the library, following GET /me/albums pagination. */
async function fetchSavedAlbums(store: Parameters<typeof spotify.json>[0]): Promise<Album[]> {
  const albums: Album[] = [];
  let url: string | null = 'https://api.spotify.com/v1/me/albums?limit=50';
  while (url) {
    const page = (await spotify.json(store, url)) as {
      items?: { album?: Record<string, unknown> }[];
      next?: string | null;
    };
    for (const item of page.items ?? []) {
      const a = item.album;
      if (!a) continue;
      const artists = (a.artists as { name?: string }[] | undefined) ?? [];
      const images = (a.images as { url?: string }[] | undefined) ?? [];
      albums.push({
        id: String(a.id ?? ''),
        uri: String(a.uri ?? ''),
        title: String(a.name ?? ''),
        artist: artists.map((x) => x.name ?? '').filter(Boolean).join(', '),
        year: String(a.release_date ?? '').slice(0, 4),
        trackCount: Number(a.total_tracks ?? 0),
        artworkUrl: images[0]?.url ?? '',
        albumType: String(a.album_type ?? ''),
      });
    }
    url = page.next ?? null;
  }
  return albums.filter((a) => a.id !== '');
}

type Today = Result<'todayAlbum'>;

const toToday = (
  picked: ReturnType<typeof reconcile>,
  status: string,
  message: string,
): Today => ({
  status,
  title: picked.album?.title ?? '',
  artist: picked.album?.artist ?? '',
  year: picked.album?.year ?? '',
  trackCount: picked.album?.trackCount ?? 0,
  artworkUrl: picked.album?.artworkUrl ?? '',
  poolSize: picked.poolSize,
  cycleDay: picked.cycleDay,
  message,
});

/**
 * Resolve today's album: refresh the pool from Spotify when connected
 * (falling back to the cache offline), otherwise rotate the sample pool.
 * Also hands today's album to the native module, which keeps it where the
 * CarPlay scene can read it without running this code in the car.
 */
async function resolveToday(
  today: string,
  signedIn: boolean,
  store: Parameters<typeof spotify.json>[0],
  storage: Storage,
  native: Parameters<Answer>[4],
  move: typeof reconcile,
): Promise<{ today: Today; album: Album | null }> {
  const saved = await loadState(storage);
  let albums = saved.albums;
  let fromSpotify = saved.fromSpotify;
  let message = '';
  if (signedIn) {
    try {
      albums = await fetchSavedAlbums(store);
      fromSpotify = true;
    } catch {
      message = albums.length
        ? "Couldn't reach Spotify; rotating your cached saved albums."
        : "Couldn't reach Spotify. Check the connection and reopen the app.";
    }
  }
  if (!fromSpotify) {
    albums = SAMPLE_POOL;
    message = SPOTIFY_CLIENT_ID
      ? 'Sample albums — connect Spotify to rotate your saved albums.'
      : 'Sample albums — add your Spotify Client ID in config.ts, then connect.';
  }
  // The cycle only carries over within the same pool source.
  const cycle = fromSpotify === saved.fromSpotify ? saved.cycle : null;
  const picked = move(cycle, albums, today);
  await saveState(storage, { cycle: picked.state, albums, fromSpotify });
  if (picked.album && native?.available) {
    await native.later({
      op: 'publishToday',
      title: picked.album.title,
      artist: picked.album.artist,
      uri: picked.album.uri,
      artworkUrl: picked.album.artworkUrl,
      clientId: SPOTIFY_CLIENT_ID,
      redirectUri: SPOTIFY_REDIRECT_URI,
    }).catch(() => undefined);
  }
  const status = !fromSpotify ? 'sample' : picked.album ? 'ready' : 'empty';
  if (status === 'empty' && !message) {
    message = 'No saved albums yet. Save some albums in Spotify and reopen the app.';
  }
  return { today: toToday(picked, status, message), album: picked.album };
}

const sources: Sources = {
  session: (_args, store) =>
    SPOTIFY_CLIENT_ID
      ? spotify.session(store)
      : Promise.resolve({
          signedIn: false, subject: '', expiresAt: 0, scopes: [],
          error: '', ended: false,
        }),
  signIn: (_args, store) =>
    SPOTIFY_CLIENT_ID
      ? spotify.signIn(store)
      : Promise.resolve({
          ok: false, code: 'config', retryable: false, status: 0,
          error: 'Add your Spotify Client ID in config.ts first (see README).',
        }),
  signOut: (_args, store) => spotify.signOut(store),
  todayAlbum: async ([today, signedIn], store, storage, native) =>
    (await resolveToday(today, signedIn, store, storage, native, reconcile)).today,
  skipToday: async ([today], store, storage, native) => {
    const session = SPOTIFY_CLIENT_ID ? await spotify.session(store) : null;
    return (await resolveToday(today, session?.signedIn ?? false, store, storage, native, skip)).today;
  },
  playToday: async ([today], store, storage, native) => {
    const session = SPOTIFY_CLIENT_ID ? await spotify.session(store) : null;
    const { album } = await resolveToday(
      today, session?.signedIn ?? false, store, storage, native, reconcile,
    );
    if (!album || !album.uri) {
      return {
        status: 'unavailable',
        message: 'Connect Spotify first — sample albums cannot play.',
      };
    }
    // First choice: the native module plays through the Spotify app
    // (App Remote). The access token goes only to that module, never to
    // the view.
    if (native?.available) {
      const result = (await native.later({
        op: 'playAlbum',
        uri: album.uri,
        clientId: SPOTIFY_CLIENT_ID,
        redirectUri: SPOTIFY_REDIRECT_URI,
        accessToken: spotify.accessToken(store) ?? '',
      }).catch(() => null)) as { status?: string; message?: string } | null;
      if (result?.status === 'playing') {
        return { status: 'playing', message: `Playing ${album.title} in Spotify.` };
      }
      if (result?.status === 'unavailable') {
        // No Spotify SDK in this build yet: fall through to the Web API.
      } else if (result?.message) {
        return { status: 'error', message: result.message };
      }
    }
    // Fallback: start playback on the active Spotify device via the Web API
    // (Premium; needs Spotify open on some device).
    try {
      const response = await spotify.fetch(store, 'https://api.spotify.com/v1/me/player/play', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ context_uri: album.uri }),
      });
      if (response.ok) {
        return { status: 'playing', message: `Playing ${album.title} in Spotify.` };
      }
      return {
        status: 'error',
        message: response.status === 404
          ? "No active Spotify device. Open Spotify on this phone, then tap Play again."
          : `Spotify refused playback (HTTP ${response.status}).`,
      };
    } catch {
      return { status: 'error', message: "Couldn't start playback. Is Spotify open?" };
    }
  },
};
export const answer: Answer = (source, args, store, storage, native) =>
  sources[source](args, store, storage, native);
