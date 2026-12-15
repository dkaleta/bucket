#if os(iOS) || os(macOS)
  import SwiftUI

  struct KristallhuetteView: View {
    private typealias Hut = Kristallhuette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Date?
    @State private var showingDates = false
    @State private var visibleMonth: Date?
    @State private var drinks = false
    @State private var scrolledPastPhoto = false

    private let accent = HutMarker.ink
    private let ink = Color(red: 0.13, green: 0.16, blue: 0.17)
    private let muted = Color(red: 0.33, green: 0.36, blue: 0.37)
    private let paper = Color(red: 0.995, green: 0.991, blue: 0.978)
    private let photoHeight: CGFloat = 182
    private let headerHeight: CGFloat = 60

    var body: some View {
      TimelineView(.everyMinute) { clock in
        let today = Hut.calendar.startOfDay(for: clock.date)
        let first = max(today, Hut.season.lowerBound)
        let selected = max(first, picked ?? first)
        if showingDates && first <= Hut.season.upperBound {
          calendar(starting: first, selected: selected)
            .transition(.move(edge: .trailing))
        } else {
          ScrollView {
            photo
            VStack(alignment: .leading, spacing: 18) {
              hours(today: today)
              Divider()
              if let event = Hut.lineup(on: selected) {
                music(event, today: today, first: first)
              } else {
                Link("See the latest music programme ↗", destination: Hut.programme)
                  .foregroundStyle(accent)
              }
              Divider()
              menu(archived: today > Hut.season.upperBound)
              Divider()
              credits
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 24)
          }
          .onScrollGeometryChange(for: Bool.self) { scroll in
            scroll.contentOffset.y + scroll.contentInsets.top > photoHeight - headerHeight
          } action: { _, pastPhoto in
            scrolledPastPhoto = pastPhoto
          }
          .overlay(alignment: .topTrailing) {
            ZStack(alignment: .trailing) {
              if scrolledPastPhoto {
                Text(verbatim: Hut.name)
                  .font(.system(size: 19, weight: .semibold, design: .serif))
                  .frame(maxWidth: .infinity, minHeight: headerHeight)
                  .background(.regularMaterial)
                  .overlay(alignment: .bottom) { Divider() }
              }
              closeButton.padding(.horizontal, 10)
            }
            .frame(height: headerHeight)
          }
        }
      }
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showingDates)
      .background(paper)
      .foregroundStyle(ink)
      .tint(accent)
      .buttonStyle(.plain)
      .environment(\.calendar, Hut.calendar)
      .environment(\.timeZone, Hut.calendar.timeZone)
      .preferredColorScheme(.light)
    }

    private var closeButton: some View {
      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(ink)
          .frame(width: 30, height: 30)
          .background(paper.opacity(0.94), in: Circle())
          .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("Close restaurant")
      .keyboardShortcut(.cancelAction)
    }

    private var photo: some View {
      Color.clear
        .frame(height: photoHeight)
        .overlay {
          Image("Kristallhuette")
            .resizable().scaledToFill().accessibilityHidden(true)
        }
        .clipped()
        .overlay {
          LinearGradient(
            colors: [.clear, .black.opacity(0.05), .black.opacity(0.48), .black.opacity(0.8)],
            startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .bottomLeading) {
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: Hut.name)
              .font(.system(size: 34, weight: .bold, design: .serif))
              .accessibilityAddTraits(.isHeader)
            Label("2,147 m  ·  Kristall-Express", systemImage: "mountain.2.fill")
              .font(.system(size: 14, weight: .medium))
          }
          .foregroundStyle(.white)
          .shadow(color: .black.opacity(0.38), radius: 4, y: 1)
          .padding(.horizontal, 22)
          .padding(.bottom, 17)
        }
    }

    private func hours(today: Date) -> some View {
      HStack {
        if Hut.season.contains(today) {
          Label("Daily 08:00–16:00", systemImage: "clock")
        } else if today < Hut.season.lowerBound {
          Text("Opens 5 Dec 2026")
        } else {
          Text("Season ended 11 Apr 2027")
        }
        Spacer(minLength: 4)
        if today > Hut.season.upperBound {
          Link(destination: Hut.website) { external("Restaurant") }
        } else {
          Link(destination: Hut.reservations) { external("Reserve a table") }
        }
      }
      .font(.system(size: 14, weight: .medium))
      .lineLimit(1).minimumScaleFactor(0.85)
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
      Text(title).font(.system(size: 22, weight: .bold, design: .serif))
        .accessibilityAddTraits(.isHeader)
    }

    private func external(_ title: LocalizedStringKey) -> some View {
      HStack(spacing: 4) {
        Text(title)
        Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).accessibilityHidden(true)
      }
      .font(.system(size: 14, weight: .semibold))
      .foregroundStyle(accent)
      .padding(.vertical, 14).contentShape(Rectangle()).padding(.vertical, -14)
    }

    private func music(_ event: Hut.Event, today: Date, first: Date) -> some View {
      let days = Hut.week(containing: event.date, from: first)
      let date = event.date.formatted(Hut.dateStyle.month(.abbreviated).day())
      return VStack(alignment: .leading, spacing: 14) {
        HStack {
          heading("Music & events")
          Spacer()
          Button {
            showingDates = true
          } label: {
            HStack(spacing: 4) {
              Text("All dates")
              Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
            .padding(.vertical, 14).contentShape(Rectangle()).padding(.vertical, -14)
          }
        }
        HStack(spacing: 4) {
          ForEach(days, id: \.self) { day in
            dayButton(day, selected: event.date == day)
          }
          ForEach(days.count..<7, id: \.self) { _ in
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
          }
        }
        HStack(spacing: 12) {
          Image(systemName: "music.note")
            .font(.system(size: 19, weight: .semibold)).foregroundStyle(accent)
            .frame(width: 42, height: 42).background(accent.opacity(0.1), in: Circle())
          VStack(alignment: .leading, spacing: 3) {
            if let occasion = event.occasion {
              Text(occasion).font(.subheadline.weight(.medium)).foregroundStyle(accent)
            }
            Text(event.title).font(.system(size: 17, weight: .semibold))
            Text("\(event.date == today ? "Today, " : "")\(date) · DJ lounge from 11:00")
              .foregroundStyle(muted).font(.system(size: 14))
          }
          .accessibilityElement(children: .combine)
          Spacer(minLength: 0)
          if days.first != first {
            Button {
              picked = nil
            } label: {
              Text(first == today ? "Today" : "Opening day")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
          }
        }
        if let next = Hut.events.first(where: { $0.date > event.date }) {
          Button {
            picked = next.date
          } label: {
            HStack(spacing: 8) {
              Text(next.date.formatted(Hut.dateStyle.month(.abbreviated).day()))
                .fontWeight(.semibold).foregroundStyle(accent)
              Text(next.title)
              Spacer(minLength: 0)
              Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(muted)
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 44)
            .background(accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
          }.accessibilityHint("Show the next event")
        }
      }
    }

    private func dayButton(_ day: Date, selected: Bool, inMonth: Bool = false) -> some View {
      let special = Hut.events.contains { $0.date == day }
      return Button {
        picked = day
        visibleMonth = nil
      } label: {
        VStack(spacing: 2) {
          if !inMonth {
            Text(day.formatted(Hut.dateStyle.weekday(.abbreviated)))
              .font(.system(size: 11, weight: .medium))
          }
          Text(day.formatted(Hut.dateStyle.day()))
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .padding(.top, inMonth ? 6 : 0)
          Circle().frame(width: 5, height: 5)
            .foregroundStyle(selected ? .white : accent).opacity(special ? 1 : 0)
        }
        .foregroundStyle(selected ? .white : ink)
        .frame(maxWidth: .infinity, minHeight: inMonth ? 42 : 54)
        .background(
          selected ? ink : ink.opacity(inMonth ? 0 : 0.045), in: RoundedRectangle(cornerRadius: 10)
        )
        .contentShape(Rectangle())
      }
      .accessibilityLabel(day.formatted(Hut.dateStyle.weekday(.wide).day().month(.wide)))
      .accessibilityValue(Hut.lineup(on: day)?.title ?? "")
      .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func monthPicker(_ date: Date, first: Date, selected: Date) -> some View {
      let month = Hut.calendar.dateInterval(of: .month, for: date)!
      let days = Hut.monthGrid(for: month)
      return VStack(spacing: 4) {
        HStack {
          Text(date.formatted(Hut.dateStyle.month(.wide).year())).font(.headline)
          Spacer()
          Button {
            visibleMonth = Hut.calendar.date(byAdding: .day, value: -1, to: month.start)
          } label: {
            Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
          }.disabled(month.start <= first).accessibilityLabel("Previous month")
          Button {
            visibleMonth = month.end
          } label: {
            Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(
              Rectangle())
          }.disabled(month.end > Hut.season.upperBound).accessibilityLabel("Next month")
        }
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2
        ) {
          ForEach(0..<7) { index in
            Text(days[index].formatted(Hut.dateStyle.weekday(.abbreviated)))
              .font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
              .accessibilityHidden(true)
          }
          ForEach(days, id: \.self) { day in
            if day < month.start {
              Color.clear
            } else {
              let available = (first...Hut.season.upperBound).contains(day)
              dayButton(day, selected: day == selected, inMonth: true)
                .disabled(!available).opacity(available ? 1 : 0.25)
            }
          }
        }
        HStack(spacing: 5) {
          Circle().fill(accent).frame(width: 5, height: 5)
          Text("Special event").font(.caption).foregroundStyle(muted)
        }
      }
    }

    private func menu(archived: Bool) -> some View {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          heading(archived ? "Winter 2026–27" : "On the menu")
          Spacer()
          Link(destination: archived ? Hut.website : Hut.menu) {
            external(archived ? "Latest menu" : "Full menu")
          }
        }
        Picker("Menu highlights", selection: $drinks) {
          Text("Food").tag(false)
          Text("Drinks").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
          #if os(macOS)
            .controlSize(.large).frame(maxWidth: .infinity)
          #endif
        ForEach(drinks ? Hut.drinks : Hut.food) { item in
          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Text(item.name).fontWeight(.semibold)
              Spacer(minLength: 0)
              Text(item.price).monospacedDigit().fixedSize()
            }.font(.system(size: 15))
            Text(item.detail).font(.system(size: 14)).foregroundStyle(muted)
          }
          .accessibilityElement(children: .combine)
        }
      }
    }

    private var credits: some View {
      VStack(alignment: .leading, spacing: 7) {
        Text("Winter 2026–27 · 5 Dec to 11 Apr")
          .fontWeight(.semibold)
        Text("Ski or snowboard access only in winter. Times are local to the hut.")
        Text("Menu and events checked 14 Dec 2026. Details may change.")
        HStack {
          Link("Restaurant ↗", destination: Hut.website)
          Link("Official events ↗", destination: Hut.programme)
        }
        .foregroundStyle(accent).fontWeight(.medium)
        Text(
          "Photo by [DARIUSzpre](https://commons.wikimedia.org/wiki/File:Kristallh%C3%BCtte_-_panoramio.jpg), 2011 · [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)"
        )
      }
      .font(.system(size: 13)).foregroundStyle(muted)
    }

    private func calendar(starting first: Date, selected: Date) -> some View {
      let upcoming = Hut.events.filter { event in
        guard event.date >= first else { return false }
        guard let visibleMonth else { return true }
        return Hut.calendar.isDate(event.date, equalTo: visibleMonth, toGranularity: .month)
      }
      return VStack(spacing: 0) {
        HStack {
          Button {
            showingDates = false
          } label: {
            Image(systemName: "chevron.left").font(.headline)
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.accessibilityLabel("Back to Kristallhütte")
          Spacer()
          heading("Music & events")
          Spacer()
          closeButton
        }.padding(10)
        Divider()
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            // An inline picker keeps dismissal taps off the event rows.
            Button {
              visibleMonth = visibleMonth == nil ? selected : nil
            } label: {
              HStack {
                Text("Choose a day").font(.headline)
                Spacer()
                Label(
                  selected.formatted(Hut.dateStyle.day().month(.abbreviated).year()),
                  systemImage: "calendar"
                )
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(accent.opacity(0.08), in: Capsule())
              }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Choose a day")
            .accessibilityValue(selected.formatted(Hut.dateStyle.weekday(.wide).day().month(.wide)))
            if let visibleMonth {
              monthPicker(visibleMonth, first: first, selected: selected)
            } else if let event = Hut.lineup(on: selected) {
              Button {
                showingDates = false
              } label: {
                HStack {
                  Text(event.title).fontWeight(.semibold)
                  Spacer()
                  Image(systemName: "chevron.right")
                }
                .padding(14).foregroundStyle(.white)
                .background(ink, in: RoundedRectangle(cornerRadius: 12))
              }
              Text("The DJ lounge opens daily at 11:00 local time. Set times vary.")
                .font(.system(size: 14)).foregroundStyle(muted)
            }
            if !upcoming.isEmpty { heading("Special events").padding(.top, 4) }
            ForEach(upcoming) { event in
              Button {
                picked = event.date
                showingDates = false
              } label: {
                HStack(spacing: 14) {
                  VStack(spacing: 1) {
                    Text(event.date.formatted(Hut.dateStyle.month(.abbreviated))).textCase(
                      .uppercase
                    )
                    .font(.system(size: 11, weight: .bold))
                    Text(event.date.formatted(Hut.dateStyle.day()))
                      .font(.system(size: 20, weight: .semibold, design: .rounded))
                  }.frame(width: 50, height: 50).background(
                    accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 10)
                  ).foregroundStyle(accent)
                  VStack(alignment: .leading, spacing: 3) {
                    let weekday = event.date.formatted(Hut.dateStyle.weekday(.wide))
                    Text(weekday + (event.occasion.map { " · " + $0 } ?? ""))
                      .font(.system(size: 14)).foregroundStyle(muted)
                    Text(event.title).font(.system(size: 16, weight: .semibold))
                  }
                  Spacer(minLength: 0)
                  Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(muted)
                }.contentShape(Rectangle())
              }
            }
            Link(destination: Hut.programme) { external("Official events") }
          }
          .padding(22)
        }
      }
      .onDisappear { visibleMonth = nil }
    }
  }
#endif
