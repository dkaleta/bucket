#if os(iOS) || os(macOS)
  import Foundation

  /// Offline winter programme. Sources and map projection are documented in
  /// Diorama/Kaltenbach/README.md. All dates belong to the hut's local day.
  enum Kristallhuette {
    static let name = "Kristallhütte"
    static let location = SIMD2<Float>(-1669.89, -2011.16)
    static let programme = URL(string: "https://www.kristallhuette.at/move")!
    static let menu = URL(string: "https://www.kristallhuette.at/final_KuP-KH-ReturnOfLove.pdf")!
    static let reservations = URL(string: "https://reservation.kristallhuette.at/")!
    static let website = URL(string: "https://www.kristallhuette.at/eat")!

    static let calendar: Calendar = {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
      calendar.firstWeekday = 2  // Monday
      return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
      calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    static let season = day(2026, 12, 5)...day(2027, 4, 11)
    static let dateStyle = Date.FormatStyle(
      locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone)

    struct Event: Identifiable {
      let date: Date
      var id: Date { date }
      let title: String
      let occasion: String?

      init(_ date: Date, _ title: String, _ occasion: String? = nil) {
        self.date = date
        self.title = title
        self.occasion = occasion
      }
    }

    static let events = [
      Event(day(2026, 12, 5), "Hoody All the Way"),
      Event(day(2026, 12, 11), "Saintro P Sax Up! × Hoody", "The Return of Love"),
      Event(day(2026, 12, 12), "MBP × Zebrahut", "The Return of Love"),
      Event(day(2026, 12, 19), "Jo van de Meer × Hoody"),
      Event(day(2026, 12, 26), "Ozalid × Hoody", "Housecat"),
      Event(day(2026, 12, 30), "Pre Silvester Baby"),
      Event(day(2027, 1, 2), "Hoody All the Way"),
      Event(day(2027, 1, 9), "Hoody All the Way"),
      Event(day(2027, 1, 16), "Hoody All the Way"),
      Event(day(2027, 1, 23), "Hoody All the Way"),
      Event(day(2027, 1, 30), "Solvane × Hoody"),
      Event(day(2027, 2, 6), "Hoody All the Way"),
      Event(day(2027, 2, 8), "Dressed Up by Hoody", "Rosenmontag"),
      Event(day(2027, 2, 13), "Groove-Nomads × Hoody"),
      Event(day(2027, 2, 20), "Sahara Music"),
      Event(day(2027, 2, 27), "Urbanground × Malou"),
      Event(day(2027, 3, 6), "MBP × Hoody"),
      Event(day(2027, 3, 12), "Solvane × Prismode × Hoody", "Safari Weekend"),
      Event(day(2027, 3, 13), "Anna Ulrich × Hoody", "Safari Weekend"),
      Event(day(2027, 3, 14), "YOUPHORIA", "Safari Weekend"),
      Event(day(2027, 3, 19), "Alpcion Weekend"),
      Event(day(2027, 3, 20), "Alpcion Weekend"),
      Event(day(2027, 3, 27), "Hoody All the Way"),
      Event(day(2027, 4, 3), "Hoody All the Way"),
      Event(day(2027, 4, 4), "Moreland die Band", "Charity brunch"),
      Event(day(2027, 4, 10), "World Cup Season Closing Party"),
    ]

    // Calendar weekday 1 is Sunday. A dated listing supersedes the usual slot.
    static let weekly = [
      "Sunday Dance", "Standy", "David G.", "Half Time Baby", "Zebrahut", "Hoody",
      "Weekend Special",
    ]

    static func lineup(on date: Date) -> Event? {
      let day = calendar.startOfDay(for: date)
      guard season.contains(day) else { return nil }
      if let special = events.first(where: { $0.date == day }) { return special }
      return Event(day, weekly[calendar.component(.weekday, from: day) - 1])
    }

    // Keep the row still when choosing different days of the same week.
    static func week(containing date: Date, from first: Date) -> [Date] {
      let days = calendar.dateComponents([.day], from: first, to: date).day!
      let start = max(0, days / 7) * 7
      return (0..<7).compactMap { offset in
        let date = calendar.date(byAdding: .day, value: start + offset, to: first)!
        return season.contains(date) ? date : nil
      }
    }

    // Include the leading days of the first week to align dates with weekdays.
    static func monthGrid(for month: DateInterval) -> [Date] {
      let start = calendar.dateInterval(of: .weekOfYear, for: month.start)!.start
      let count = calendar.dateComponents([.day], from: start, to: month.end).day!
      return (0..<count).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    struct Item: Identifiable {
      let name: String
      var id: String { name }
      let detail: String
      let cents: Int

      init(_ name: String, _ detail: String, _ cents: Int) {
        self.name = name
        self.detail = detail
        self.cents = cents
      }

      var price: String {
        (Decimal(cents) / 100).formatted(.currency(code: "EUR"))
      }
    }

    // Selected dishes and drinks from the printed winter 2026/27 menu.
    static let food = [
      Item("Zillertaler Graukassuppe", "Local grey cheese soup with brown bread croutons", 990),
      Item("Kaiserschmarrn", "Torn pancakes, apple purée and stewed plums", 1690),
      Item("The Planty One", "Vegan BBQ oyster mushroom burger, slaw and fries", 2390),
      Item("The Original Schnitzel", "Veal, lingonberries and parsley potatoes or fries", 3240),
      Item("Hüttenfrühstück", "Fried eggs, bacon, toast and alpine cheese · until 11:00", 1590),
      Item("Apfelstrudel", "Warm apple strudel with whipped cream", 870),
    ]

    static let drinks = [
      Item("Kristallhütte Spritz", "Oxivita with sparkling wine and soda", 950),
      Item("Hot chocolate", "With whipped cream", 480),
      Item("Virgin Spicy Ingo", "Passion fruit, ginger and soda · alcohol-free", 890),
      Item("Cappuccino", "Espresso with steamed milk", 490),
      Item("Glühwein Weiss", "White mulled wine", 550),
      Item("Grüner Veltliner", "Kristall Blanc · 125 ml", 750),
    ]
  }
#endif
