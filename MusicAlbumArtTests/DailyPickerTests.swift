import Testing
@testable import MusicAlbumArt

private func album(_ id: String, albumType: String = "album") -> Album {
    Album(
        id: id, uri: "spotify:album:\(id)", title: "Album \(id)",
        artist: "Someone", year: "2000", trackCount: 10,
        artworkURL: "", albumType: albumType)
}

private let pool = ["a", "b", "c", "d", "e"].map { album($0) }

@Suite("DailyPicker")
struct DailyPickerTests {
    @Test("singles stay out of the pool")
    func singlesStayOut() {
        #expect(DailyPicker.pool(of: pool + [album("s", albumType: "single")]).count == 5)
    }

    @Test("same album all day, next album tomorrow, no repeats in a cycle")
    func noRepeatsInCycle() {
        let day1 = DailyPicker.reconcile(saved: nil, albums: pool, today: "2026-12-12")
        let again = DailyPicker.reconcile(
            saved: day1.state, albums: pool, today: "2026-12-12")
        #expect(again.album?.id == day1.album?.id)

        var seen: Set<String?> = [day1.album?.id]
        var state = day1.state
        for day in 13...16 {
            let next = DailyPicker.reconcile(
                saved: state, albums: pool, today: "2026-12-\(day)")
            seen.insert(next.album?.id)
            state = next.state
        }
        #expect(seen.count == 5)
    }

    @Test("missing days advance by the days missed")
    func missingDaysAdvance() {
        let day1 = DailyPicker.reconcile(saved: nil, albums: pool, today: "2026-12-12")
        let later = DailyPicker.reconcile(
            saved: day1.state, albums: pool, today: "2026-12-15")
        #expect(later.cycleDay == day1.cycleDay + 3)
    }

    @Test("a new cycle starts after the pool is exhausted")
    func newCycleAfterExhaustion() {
        let day1 = DailyPicker.reconcile(saved: nil, albums: pool, today: "2026-12-12")
        let later = DailyPicker.reconcile(
            saved: day1.state, albums: pool, today: "2026-12-20")
        #expect(later.album != nil)
        #expect(later.cycleDay >= 1)
        #expect(later.cycleDay <= 5)
    }

    @Test("newly saved albums join, removed albums drop out")
    func poolChanges() {
        let day1 = DailyPicker.reconcile(saved: nil, albums: pool, today: "2026-12-12")
        let grown = DailyPicker.reconcile(
            saved: day1.state, albums: pool + [album("f")], today: "2026-12-12")
        #expect(grown.poolSize == 6)
        #expect(grown.album?.id == day1.album?.id)
        let shrunk = DailyPicker.reconcile(
            saved: grown.state,
            albums: pool.filter { $0.id != day1.album?.id },
            today: "2026-12-12")
        #expect(shrunk.album?.id != day1.album?.id)
    }

    @Test("skip moves to the next album today and rotation continues tomorrow")
    func skipMovesToNext() {
        let day1 = DailyPicker.reconcile(saved: nil, albums: pool, today: "2026-12-12")
        let skipped = DailyPicker.skip(
            saved: day1.state, albums: pool, today: "2026-12-12")
        #expect(skipped.album?.id != day1.album?.id)
        let tomorrow = DailyPicker.reconcile(
            saved: skipped.state, albums: pool, today: "2026-12-13")
        #expect(tomorrow.album?.id != skipped.album?.id)
    }

    @Test("daysBetween counts calendar days")
    func daysBetween() {
        #expect(DailyPicker.daysBetween(from: "2026-12-12", to: "2026-12-12") == 0)
        #expect(DailyPicker.daysBetween(from: "2026-12-31", to: "2027-01-01") == 1)
        #expect(DailyPicker.daysBetween(from: "2026-12-12", to: "2026-12-11") == -1)
    }
}
