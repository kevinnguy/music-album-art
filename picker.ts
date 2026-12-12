// The daily picker: a deterministic no-repeat cycle over the saved-albums
// pool, not a daily random draw. The pool is shuffled once (seeded), walked
// one album per day, and reshuffled with a new seed when exhausted, so every
// saved album gets its day before any repeats. Pure functions; app.ts owns
// persistence and the Spotify fetch.

export interface Album {
  id: string;
  uri: string;
  title: string;
  artist: string;
  year: string;
  trackCount: number;
  artworkUrl: string;
  /** Spotify's album_type: "album", "single" or "compilation". */
  albumType: string;
}

export interface CycleState {
  /** Album ids in this cycle's order. */
  order: string[];
  /** Position in `order` of the current album. */
  index: number;
  /** Day key (YYYY-MM-DD, local) the current album was assigned. */
  lastDate: string;
  /** Shuffle seed; bumped each time a cycle is exhausted. */
  seed: number;
}

/** Full albums only: saved singles/EPs stay out of the rotation. */
export const poolOf = (albums: Album[]): Album[] =>
  albums.filter((a) => a.albumType === 'album' || a.albumType === '');

/** Stable string hash (FNV-1a), so a shuffle is reproducible across launches. */
export function hash(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

const shuffledIds = (ids: string[], seed: number): string[] =>
  [...ids].sort((a, b) => hash(`${seed}:${a}`) - hash(`${seed}:${b}`));

/** Whole days from one YYYY-MM-DD key to another; negative if `to` is earlier. */
export function daysBetween(from: string, to: string): number {
  const ms = Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`);
  return Math.round(ms / 86_400_000);
}

function advance(state: CycleState, steps: number, ids: string[]): CycleState {
  let { order, index, seed } = state;
  index += steps;
  while (index >= order.length) {
    index -= order.length;
    seed += 1;
    order = shuffledIds(ids, seed);
  }
  return { ...state, order, index, seed };
}

/**
 * Reconcile the saved cycle with today's pool and date, and answer today's
 * album. Newly saved albums join the end of the remaining cycle; albums
 * removed from the library drop out. Missing days advance the cycle by the
 * number of days missed, so the album still rotates daily.
 */
export function reconcile(
  saved: CycleState | null,
  albums: Album[],
  today: string,
): { state: CycleState | null; album: Album | null; cycleDay: number; poolSize: number } {
  const pool = poolOf(albums);
  if (pool.length === 0) return { state: saved, album: null, cycleDay: 0, poolSize: 0 };
  const byId = new Map(pool.map((a) => [a.id, a]));
  const ids = pool.map((a) => a.id);

  let state: CycleState;
  if (!saved || saved.order.length === 0) {
    const seed = hash(today);
    state = { order: shuffledIds(ids, seed), index: 0, lastDate: today, seed };
  } else {
    // Drop removed albums, keep the current position where possible.
    const kept = saved.order.filter((id) => byId.has(id));
    const currentId = saved.order[saved.index];
    let index = kept.indexOf(currentId);
    if (index < 0) index = Math.min(saved.index, Math.max(kept.length - 1, 0));
    // Newly saved albums join the remaining cycle, in seeded order.
    const known = new Set(kept);
    const fresh = shuffledIds(ids.filter((id) => !known.has(id)), saved.seed);
    state = { order: [...kept, ...fresh], index, lastDate: saved.lastDate, seed: saved.seed };
    if (state.order.length === 0) {
      state = { order: shuffledIds(ids, saved.seed), index: 0, lastDate: today, seed: saved.seed };
    }
    const missed = daysBetween(state.lastDate, today);
    if (missed > 0) {
      state = { ...advance(state, missed, ids), lastDate: today };
    }
  }
  const album = byId.get(state.order[state.index]) ?? pool[0];
  return { state, album, cycleDay: state.index + 1, poolSize: pool.length };
}

/** Pass on today's album: move to the next in the cycle, effective today. */
export function skip(
  saved: CycleState | null,
  albums: Album[],
  today: string,
): { state: CycleState | null; album: Album | null; cycleDay: number; poolSize: number } {
  const now = reconcile(saved, albums, today);
  if (!now.state || !now.album) return now;
  const ids = poolOf(albums).map((a) => a.id);
  const state = { ...advance(now.state, 1, ids), lastDate: today };
  const album = albums.find((a) => a.id === state.order[state.index]) ?? now.album;
  return { state, album, cycleDay: state.index + 1, poolSize: now.poolSize };
}
