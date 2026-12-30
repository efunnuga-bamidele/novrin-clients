import Foundation
import Testing
@testable import ClientsCore

@Suite struct RepeatsTests {
    @Test func theEndOfTheMonthIsNotLost() {
        let r = Repeats(every: 1, .month, from: day("2027-01-31"))
        #expect((0..<5).map { r.date($0)!.text } == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31"])
        #expect(Repeats(every: 1, .month, from: day("2028-01-31")).date(1)!.text == "2028-02-29")
        #expect(Repeats(every: 3, .month, from: day("2026-11-30")).date(1)!.text == "2027-02-28")
    }
    @Test func leapDaysComeBack() {
        let r = Repeats(every: 1, .year, from: day("2028-02-29"))
        #expect((0..<5).map { r.date($0)!.text } == ["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
        #expect(Repeats(every: 4, .year, from: day("2096-02-29")).date(1)!.text == "2100-02-28")
    }
    @Test func daysAndWeeksDoNotShiftWithTheClocks() {
        // 28 March 2027 and 31 October 2027: the clocks change in Europe
        let r = Repeats(every: 1, .day, from: day("2027-03-27"))
        #expect((0..<3).map { r.date($0)!.text } == ["2027-03-27", "2027-03-28", "2027-03-29"])
        #expect(Repeats(every: 1, .week, from: day("2027-10-25")).date(1)!.text == "2027-11-01")
    }
    @Test func doneGoesOnAfterToday() throws {
        var r = Repeats(every: 1, .month, from: day("2026-01-31"))
        // In time
        var n = try #require(r.next(done: day("2026-01-31")))
        #expect(n.repeats.turn.text == "2026-02-28" && n.missed == 0)
        // Early: the date that was done does not come again
        r.turn = day("2026-03-31")
        n = try #require(r.next(done: day("2026-03-20")))
        #expect(n.repeats.turn.text == "2026-04-30" && n.missed == 0)
        // Late: what passed in between is counted
        n = try #require(r.next(done: day("2026-07-01")))
        #expect(n.repeats.turn.text == "2026-07-31" && n.missed == 3)
        // Exactly on a later date: that one is over too
        n = try #require(r.next(done: day("2026-05-31")))
        #expect(n.repeats.turn.text == "2026-06-30" && n.missed == 2)
    }
    @Test func countedFromTheDayItWasDone() throws {
        let r = Repeats(every: 2, .week, from: day("2026-12-01"), fromDone: true), n = try #require(r.next(done: day("2026-12-30")))
        #expect(n.repeats.turn.text == "2027-01-13" && n.repeats.anchor == n.repeats.turn && n.missed == 0)
    }
    @Test func itEndsWithTheCalendar() throws {
        #expect(Repeats(every: 999, .year, from: today).next(done: today) == nil)
        #expect(Repeats(every: 1, .day, from: day("2200-12-30")).next(done: day("2200-12-31")) == nil)
        #expect(Repeats(every: 1, .day, from: day("1900-01-01")).next(done: day("2200-01-01"))?.repeats.turn.text == "2200-01-02")
        var e = editor()
        let c = try e.put(person("Ada")), f = try e.put(FollowUp(contact: c, "Look", day: today, repeats: Repeats(every: 999, .year, from: today)))
        #expect(try e.finish(followUp: f, today: today).isOver)
        #expect(e.document.followUps[id: f]?.done == today)
    }
    /// Every way of going on, compared with counting one by one.
    @Test func likeCountingOneByOne() {
        for u in Repeats.Unit.allCases { for every in [1, 2, 5] { for start in ["2023-12-31", "2024-02-29", "2024-08-30"] { for late in stride(from: 0, through: 900, by: 37) {
            let r = Repeats(every: every, u, from: day(start)), done = day(start).adding(days: late)
            var k = 1
            while r.date(k)! <= done { k += 1 }
            let n = r.next(done: done)
            #expect(n?.repeats.turn == r.date(k) && n?.missed == k - 1)
        } } } }
    }
    @Test func doneAndLaterInTheData() throws {
        var e = editor()
        let c = try e.put(person("Ada")), f = try e.put(FollowUp(contact: c, "Call", day: day("2026-11-30"), repeats: Repeats(every: 1, .month, from: day("2026-08-31"))))
        // The series says 31 August; this one was put off
        var x = e.document.followUps[id: f]!
        x.repeats!.turn = day("2026-11-30"); try e.put(x)
        try e.postpone(followUp: f, to: day("2026-12-05"))
        #expect(e.document.followUps[id: f]?.repeats?.turn.text == "2026-11-30")
        let r = try e.finish(followUp: f, today: today)
        // 31 December has not come; 30 November was the one that is done
        #expect(r.next?.text == "2026-12-31" && r.missed == 0)
        #expect(e.document.followUps.count == 2 && e.document.followUps.filter { $0.done == today }.count == 1)
        #expect(e.undo() == "Follow-Up Done")
        #expect(e.document.followUps.count == 1 && e.document.followUps[id: f]?.day.text == "2026-12-05")
        _ = try e.finish(followUp: f, today: today, stop: true)
        #expect(e.document.followUps.count == 1 && e.document.followUps[id: f]?.repeats == nil && e.document.followUps[id: f]?.done == today)
        #expect(throws: (any Error).self) { try e.finish(followUp: f, today: today) }
    }
    @Test func typedInAHurry() {
        func w(_ s: String, _ look: DayLook = .words) -> String? { When.read(s, today: today, look)?.text }
        // 30 December 2026 is a Wednesday
        #expect(w("3d") == "2027-01-02" && w("in 2 weeks") == "2027-01-13" && w("2w") == "2027-01-13" && w("tomorrow") == "2026-12-31" && w("today") == "2026-12-30")
        #expect(w("fri") == "2027-01-01" && w("wed") == "2027-01-06" && w("Tuesday") == "2027-01-05" && w("next week") == "2027-01-06")
        #expect(w("2 months") == "2027-02-28" && w("1y") == "2027-12-30" && w("12 Jan") == "2027-01-12" && w("Jan 12") == "2027-01-12")
        #expect(w("31.1.") == "2027-01-31" && w("1/2", .monthFirst) == "2027-01-02" && w("1/2") == "2027-02-01" && w("29 Feb") == "2028-02-29")
        #expect(w("2027-01-31") == "2027-01-31" && w("31.12.26") == "2026-12-31")
        for s in ["", "yesterday", "0d", "-3d", "31 Feb", "2020-01-01", "12", "friend", "99999d", "2201-01-01", "1.2.3.4"] { #expect(w(s) == nil, "\(s)") }
    }
    @Test func yearlyDays() {
        let y = Yearly("Birthday", month: 2, day: 29, year: 1984)
        #expect(y.isRight && y.next(from: day("2027-01-01")).text == "2027-02-28" && y.next(from: day("2028-01-01")).text == "2028-02-29" && y.years(on: day("2027-02-28")) == 43)
        #expect(!Yearly("x", month: 2, day: 29, year: 1985).isRight && !Yearly("x", month: 2, day: 30).isRight && Yearly("x", month: 2, day: 29).isRight)
        #expect(Yearly("x", month: 1, day: 2).next(from: today).text == "2027-01-02" && Yearly("x", month: 12, day: 30).next(from: today) == today)
    }
    /// For the history: a day that has been.
    @Test func daysThatHaveBeen() {
        let t = Day(2027, 3, 1)!
        func d(_ s: String, _ l: DayLook = .words) -> String? { When.day(s, today: t, l)?.text }
        #expect(d("28 Dec") == "2026-12-28" && d("1.3.") == "2027-03-01" && d("28.2.") == "2027-02-28" && d("29 Feb") == "2024-02-29")
        #expect(d("28.12.2025") == "2025-12-28" && d("2025-12-28") == "2025-12-28" && d("3.4.27") == "2027-04-03" && d("12/28", .monthFirst) == "2026-12-28")
        for s in ["", "31.2.", "x", "1", "99.99.", String(repeating: "1", count: 50)] { #expect(d(s) == nil, "\(s)") }
    }
}
