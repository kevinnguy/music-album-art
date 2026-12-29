import Foundation

/// The daily picker: a deterministic no-repeat cycle over the saved-albums
/// pool, not a daily random draw. The pool is shuffled once (seeded), walked
/// one album per day, and reshuffled with a new seed when exhausted, so every
/// saved album gets its day before any repeats. Pure functions; `AppStore`
/// owns persistence and the Spotify fetch.
///
/// Ported faithfully from the original TypeScript picker, including the
/// FNV-1a hash over UTF-16 code units, so the rotation behaves identically.
enum DailyPicker {
    struct Pick: Equatable, Sendable {
        var state: CycleState?
        var album: Album?
        var cycleDay: Int
        var poolSize: Int
    }

    /// Full albums only: saved singles/EPs stay out of the rotation.
    static func pool(of albums: [Album]) -> [Album] {
        albums.filter { $0.albumType == "album" || $0.albumType.isEmpty }
    }

    /// Stable string hash (FNV-1a over UTF-16 code units, matching the
    /// original `charCodeAt` loop), so a shuffle is reproducible.
    static func hash(_ text: String) -> UInt32 {
        var h: UInt32 = 0x811c_9dc5
        for unit in text.utf16 {
            h ^= UInt32(unit)
            h &*= 0x0100_0193
        }
        return h
    }

    private static func shuffledIDs(_ ids: [String], seed: UInt32) -> [String] {
        ids.sorted { hash("\(seed):\($0)") < hash("\(seed):\($1)") }
    }

    /// Whole days from one YYYY-MM-DD key to another; negative if `to` is earlier.
    static func daysBetween(from: String, to: String) -> Int {
        dayNumber(to) - dayNumber(from)
    }

    /// Days since 1970-01-01 for a YYYY-MM-DD key (civil-date arithmetic,
    /// no time zones involved).
    private static func dayNumber(_ key: String) -> Int {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return 0 }
        var (year, month, day) = (parts[0], parts[1], parts[2])
        // Howard Hinnant's days_from_civil.
        year -= month <= 2 ? 1 : 0
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let shiftedMonth = month + (month > 2 ? -3 : 9)
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func advance(
        _ state: CycleState, steps: Int, ids: [String]
    ) -> CycleState {
        var order = state.order
        var index = state.index + steps
        var seed = state.seed
        while index >= order.count {
            index -= order.count
            seed &+= 1
            order = shuffledIDs(ids, seed: seed)
        }
        return CycleState(
            order: order, index: index, lastDate: state.lastDate, seed: seed)
    }

    /// Reconcile the saved cycle with today's pool and date, and answer
    /// today's album. Newly saved albums join the end of the remaining
    /// cycle; albums removed from the library drop out. Missing days
    /// advance the cycle by the number of days missed, so the album still
    /// rotates daily.
    static func reconcile(
        saved: CycleState?, albums: [Album], today: String
    ) -> Pick {
        let pool = pool(of: albums)
        guard !pool.isEmpty else {
            return Pick(state: saved, album: nil, cycleDay: 0, poolSize: 0)
        }
        let byID = Dictionary(uniqueKeysWithValues: pool.map { ($0.id, $0) })
        let ids = pool.map(\.id)

        var state: CycleState
        if let saved, !saved.order.isEmpty {
            // Drop removed albums, keep the current position where possible.
            let kept = saved.order.filter { byID[$0] != nil }
            let currentID = saved.order.indices.contains(saved.index)
                ? saved.order[saved.index] : nil
            var index = currentID.flatMap { kept.firstIndex(of: $0) } ?? -1
            if index < 0 {
                index = min(saved.index, max(kept.count - 1, 0))
            }
            // Newly saved albums join the remaining cycle, in seeded order.
            let known = Set(kept)
            let fresh = shuffledIDs(
                ids.filter { !known.contains($0) }, seed: saved.seed)
            state = CycleState(
                order: kept + fresh, index: index,
                lastDate: saved.lastDate, seed: saved.seed)
            if state.order.isEmpty {
                state = CycleState(
                    order: shuffledIDs(ids, seed: saved.seed), index: 0,
                    lastDate: today, seed: saved.seed)
            }
            let missed = daysBetween(from: state.lastDate, to: today)
            if missed > 0 {
                state = advance(state, steps: missed, ids: ids)
                state.lastDate = today
            }
        } else {
            let seed = hash(today)
            state = CycleState(
                order: shuffledIDs(ids, seed: seed), index: 0,
                lastDate: today, seed: seed)
        }
        let album = state.order.indices.contains(state.index)
            ? (byID[state.order[state.index]] ?? pool[0])
            : pool[0]
        return Pick(
            state: state, album: album,
            cycleDay: state.index + 1, poolSize: pool.count)
    }

    /// Pass on today's album: move to the next in the cycle, effective today.
    static func skip(
        saved: CycleState?, albums: [Album], today: String
    ) -> Pick {
        let now = reconcile(saved: saved, albums: albums, today: today)
        guard let nowState = now.state, let nowAlbum = now.album else {
            return now
        }
        let ids = pool(of: albums).map(\.id)
        var state = advance(nowState, steps: 1, ids: ids)
        state.lastDate = today
        let album = albums.first { $0.id == state.order[state.index] } ?? nowAlbum
        return Pick(
            state: state, album: album,
            cycleDay: state.index + 1, poolSize: now.poolSize)
    }

    /// The local day key (YYYY-MM-DD) for a date; rotation happens at
    /// local midnight.
    static func dayKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
