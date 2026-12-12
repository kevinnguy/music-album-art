import { describe, expect, test } from 'bun:test';
import { daysBetween, poolOf, reconcile, skip, type Album } from './picker.ts';

const album = (id: string, albumType = 'album'): Album => ({
  id,
  uri: `spotify:album:${id}`,
  title: `Album ${id}`,
  artist: 'Someone',
  year: '2000',
  trackCount: 10,
  artworkUrl: '',
  albumType,
});
const pool = ['a', 'b', 'c', 'd', 'e'].map((id) => album(id));

describe('picker', () => {
  test('singles stay out of the pool', () => {
    expect(poolOf([...pool, album('s', 'single')]).length).toBe(5);
  });

  test('same album all day, next album tomorrow, no repeats in a cycle', () => {
    const day1 = reconcile(null, pool, '2026-12-12');
    const again = reconcile(day1.state, pool, '2026-12-12');
    expect(again.album?.id).toBe(day1.album?.id);

    const seen = new Set([day1.album?.id]);
    let state = day1.state;
    for (let d = 13; d <= 16; d++) {
      const next = reconcile(state, pool, `2026-12-${d}`);
      seen.add(next.album?.id);
      state = next.state;
    }
    expect(seen.size).toBe(5);
  });

  test('missing days advance by the days missed', () => {
    const day1 = reconcile(null, pool, '2026-12-12');
    const later = reconcile(day1.state, pool, '2026-12-15');
    expect(later.cycleDay).toBe(day1.cycleDay + 3);
  });

  test('a new cycle starts after the pool is exhausted', () => {
    const day1 = reconcile(null, pool, '2026-12-12');
    const later = reconcile(day1.state, pool, '2026-12-20');
    expect(later.album).not.toBeNull();
    expect(later.cycleDay).toBeGreaterThanOrEqual(1);
    expect(later.cycleDay).toBeLessThanOrEqual(5);
  });

  test('newly saved albums join, removed albums drop out', () => {
    const day1 = reconcile(null, pool, '2026-12-12');
    const grown = reconcile(day1.state, [...pool, album('f')], '2026-12-12');
    expect(grown.poolSize).toBe(6);
    expect(grown.album?.id).toBe(day1.album?.id);
    const shrunk = reconcile(
      grown.state,
      pool.filter((a) => a.id !== day1.album?.id),
      '2026-12-12',
    );
    expect(shrunk.album?.id).not.toBe(day1.album?.id);
  });

  test('skip moves to the next album today and rotation continues tomorrow', () => {
    const day1 = reconcile(null, pool, '2026-12-12');
    const skipped = skip(day1.state, pool, '2026-12-12');
    expect(skipped.album?.id).not.toBe(day1.album?.id);
    const tomorrow = reconcile(skipped.state, pool, '2026-12-13');
    expect(tomorrow.album?.id).not.toBe(skipped.album?.id);
  });

  test('daysBetween counts calendar days', () => {
    expect(daysBetween('2026-12-12', '2026-12-12')).toBe(0);
    expect(daysBetween('2026-12-31', '2027-01-01')).toBe(1);
    expect(daysBetween('2026-12-12', '2026-12-11')).toBe(-1);
  });
});
