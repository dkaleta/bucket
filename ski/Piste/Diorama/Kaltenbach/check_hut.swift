// Run via test_overview.py against the same offline schedule used by the app.
import Foundation

@main
struct CheckHut {
  static func main() {
    typealias Hut = Kristallhuette
    let first = Hut.day(2026, 12, 14)
    precondition(Hut.lineup(on: first)?.title == "Standy")
    let mondayNightUTC = ISO8601DateFormatter().date(from: "2026-12-14T23:30:00Z")!
    precondition(Hut.lineup(on: mondayNightUTC)?.title == "David G.", "Wrong local day")
    precondition(Hut.lineup(on: Hut.day(2026, 12, 19))?.title == "Jo van de Meer × Hoody")
    for day in [19, 20] {
      precondition(Hut.lineup(on: Hut.day(2027, 3, day))?.title == "Alpcion Weekend")
    }

    let dates = Hut.events.map(\.date)
    precondition(dates == Set(dates).sorted(), "Duplicate or out-of-order event")
    precondition(dates.allSatisfy(Hut.season.contains))
    precondition(Hut.lineup(on: Hut.season.lowerBound.addingTimeInterval(-1)) == nil)
    precondition(Hut.lineup(on: Hut.season.lowerBound) != nil)
    precondition(Hut.lineup(on: Hut.day(2027, 4, 12)) == nil)
    let last = Hut.season.upperBound
    precondition(Hut.week(containing: last, from: last) == [last])

    // Vienna switches to summer time on 28 March. No lost days or drifting hours.
    let spring = Hut.day(2027, 3, 26)
    let week = Hut.week(containing: Hut.day(2027, 3, 29), from: spring)
    precondition(week.count == 7 && week.last == Hut.day(2027, 4, 1))
    for day in week {
      precondition(Hut.calendar.startOfDay(for: day) == day)
      precondition(Hut.week(containing: day, from: spring) == week)
    }
    var month = Hut.calendar.dateInterval(of: .month, for: first)!
    while month.start <= last {
      let days = Hut.monthGrid(for: month)
      precondition(Hut.calendar.component(.weekday, from: days[0]) == 2, "Week starts on Monday")
      precondition(days.contains(month.start) && !days.contains(month.end))
      precondition(Hut.calendar.date(byAdding: .day, value: 1, to: days.last!) == month.end)
      precondition(days.allSatisfy { Hut.calendar.startOfDay(for: $0) == $0 })
      month = Hut.calendar.dateInterval(of: .month, for: month.end)!
    }

    for items in [Hut.food, Hut.drinks] {
      precondition(!items.isEmpty && Set(items.map(\.id)).count == items.count)
      precondition(items.allSatisfy { $0.cents > 0 && !$0.price.isEmpty && !$0.detail.isEmpty })
    }
  }
}
