#if os(macOS)
import SwiftUI

struct PawMarks: View {
    let day: PawDay
    let tint: Color
    var body: some View {
        HStack(spacing: GardenSpace.related) {
            ForEach(0..<4, id: \.self) { index in
                Image(systemName: day.prints > index ? "pawprint.fill" : "pawprint")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(day.prints >= 4 ? Color(hex: 0xBC782C) : tint)
                    .opacity(day.prints > index ? 1 : 0.36)
            }
            if day.prints > 4 { Text("+\(day.prints - 4)").font(.gardenMeta.weight(.semibold)).foregroundStyle(tint) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(day.countText)
        .help(day.countText)
    }
}

struct PawCalendar: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject private var style = BrewStyle.shared
    @State private var selection: Date?
    let edit: (String) -> Void

    private var book: PawBook { studio.paws }
    private var calendar: Calendar { book.calendar }
    private var selected: Date { selection ?? book.today }
    private var month: Date { calendar.dateInterval(of: .month, for: selected)?.start ?? selected }
    private var day: PawDay { book.day(selected) }

    private func label(_ date: Date, _ zh: String, _ en: String) -> String {
        let fmt = DateFormatter()
        fmt.locale = AppLanguage.shared.locale
        fmt.calendar = calendar
        fmt.timeZone = calendar.timeZone
        fmt.dateFormat = tr(zh, en)
        return fmt.string(from: date)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GardenSpace.section) {
                HStack(alignment: .top, spacing: GardenSpace.page) {
                    monthGrid.frame(maxWidth: .infinity)
                    detail.frame(maxWidth: .infinity)
                }
                Divider()
                weekly
            }
            .padding(.horizontal, GardenSurface.studio.pageInset)
            .padding(.top, GardenSpace.related).padding(.bottom, GardenSpace.page)
            .frame(maxWidth: 800).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .onChange(of: calendar.timeZone) { _,_ in selection = nil }
        .onChange(of: studio.systemLibraryID) { _,_ in selection = nil }
    }

    private func move(_ delta: Int) {
        guard let target = calendar.date(byAdding: .month, value: delta, to: month) else { return }
        let recent = book.days.keys.filter { calendar.isDate($0, equalTo: target, toGranularity: .month) }.max()
        selection = calendar.isDate(target, equalTo: book.today, toGranularity: .month) ? nil : (recent ?? target)
    }

    private var monthGrid: some View {
        let first = (calendar.component(.weekday, from: month) + 5) % 7
        let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let names = uiEnglish ? ["M","T","W","T","F","S","S"] : ["一","二","三","四","五","六","日"]
        return VStack(spacing: GardenSpace.related) {
            HStack(spacing: GardenSpace.label) {
                Text(label(month, "yyyy 年 M 月", "MMMM yyyy")).font(.gardenSection)
                    .lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 0)
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .accessibilityLabel(tr("上个月", "Previous month")).accessibilityIdentifier("paws.previous")
                Button(tr("今天", "Today")) { selection = nil }.foregroundStyle(Color.moss).font(.gardenDetail.weight(.semibold))
                    .frame(minHeight: 28).contentShape(Rectangle()).accessibilityIdentifier("paws.today")
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .disabled(calendar.isDate(month, equalTo: book.today, toGranularity: .month))
                    .accessibilityLabel(tr("下个月", "Next month")).accessibilityIdentifier("paws.next")
            }
            Grid(horizontalSpacing: 1, verticalSpacing: 3) {
                GridRow {
                    ForEach(0..<7, id: \.self) { i in
                        Text(names[i]).font(.gardenMeta.weight(.medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<((first + length + 6) / 7), id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            let index = row * 7 + column - first
                            if index >= 0, index < length {
                                cell(book.offset(month, days: index), number: index + 1)
                            } else {
                                Color.clear.frame(height: 35)
                            }
                        }
                    }
                }
            }
            Text(tr("每 25 分钟一枚爪印 · 圆点表示不足一枚", "A dot marks less than 25 minutes"))
                .font(.gardenMeta).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func cell(_ date: Date, number: Int) -> some View {
        let record = book.day(date)
        let isSelected = calendar.isDate(date, inSameDayAs: selected)
        let ink: Color = isSelected ? .white : .ink
        let desc = label(date, "M 月 d 日", "MMM d") + " · " + record.duration + " · " + record.countText
        return Button { selection = date } label: {
            VStack(spacing: 1) {
                Text(verbatim: String(number)).font(.system(size: 12, weight: isSelected ? .bold : .medium))
                HStack(spacing: 2) {
                    if record.prints > 0 {
                        Image(systemName: "pawprint.fill").font(.system(size: 9))
                        Text(verbatim: String(record.prints)).font(.gardenMeta.weight(.semibold))
                    } else if record.seconds > 0 {
                        Circle().frame(width: 4, height: 4)
                    } else { Color.clear.frame(width: 1, height: 1) }
                }.frame(height: 11)
            }
            .foregroundStyle(ink).frame(maxWidth: .infinity).frame(height: 35)
            .background(isSelected ? Color.moss : Color.moss.opacity(record.seconds > 0 ? 0.10 : 0),
                        in: RoundedRectangle(cornerRadius: GardenRadius.small))
            .contentShape(Rectangle())
        }
        .disabled(date > book.today)
        .opacity(date > book.today ? 0.4 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(desc).help(desc)
        .accessibilityIdentifier("paws.day.\(number)")
    }

    private var detail: some View {
        let invested = book.invested(through: selected)
        let art = BrewFrame(coat: style.coat ?? studio.personalProject?.coat ?? .honey, pose: .waiting,
                            growth: Studio.growthStage(invested: invested), cup: style.cup, charm: style.equipped(invested: invested),
                            dailyStage: day.stage, decor: style.unlocked(invested))
        return VStack(alignment: .leading, spacing: GardenSpace.related) {
            HStack {
                Text(label(selected, "M 月 d 日 EEEE", "EEE, MMM d")).font(.gardenDetail.weight(.semibold))
                Spacer()
                PawMarks(day: day, tint: .moss)
            }
            HStack(alignment: .bottom, spacing: 0) {
                Text(day.duration).font(.gardenTitle.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.65).padding(.bottom, 4)
                Spacer(minLength: 0)
                Canvas { context, size in
                    context.withCGContext { StudioPicture.PetPicture.draw($0, size: size, art: art) }
                }.frame(width: 125, height: 72).padding(.top, -20).accessibilityHidden(true)
            }
            Divider()
            if day.entries.isEmpty {
                Text(tr("这天还没有专注记录", "No focus saved for this day.")).font(.gardenDetail).foregroundStyle(Color.muted)
            } else {
                ForEach(day.entries.sorted { $0.session.started > $1.session.started }) { entry in
                    Button { edit(entry.id) } label: {
                        HStack(spacing: GardenSpace.related) {
                            Text(studio.recordLabel(entry.session))
                                .lineLimit(1).help(studio.recordLabel(entry.session))
                            Spacer(minLength: 2)
                            if let outcome = entry.session.outcome {
                                Text(outcome.title).font(.gardenMeta.weight(.medium)).fixedSize()
                                    .foregroundStyle(outcome == .interrupted ? Color.terra : Color.moss)
                            }
                            Text(uiDuration(entry.seconds)).fixedSize().monospacedDigit().foregroundStyle(Color.muted)
                            Image(systemName: "chevron.right").font(.gardenMeta)
                        }.font(.gardenDetail).padding(.vertical, 3).contentShape(Rectangle())
                    }.accessibilityIdentifier("paws.entry." + entry.id)
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .background(Color.moss.opacity(0.065), in: RoundedRectangle(cornerRadius: GardenRadius.card))
    }

    private var weekly: some View {
        let dates = book.week(of: selected)
        let stats = book.weekTotals(of: selected)
        let high = max(1, dates.map { book.day($0).seconds }.max() ?? 0)
        let range = label(dates[0], "M.d", "MMM d") + " – " + label(dates[6], "M.d", "MMM d")
        let total = PawDay(seconds: stats.seconds).duration
        let daysText = stats.days == 1 ? "1 day" : "\(stats.days) days"
        let printsText = stats.prints == 1 ? "1 print" : "\(stats.prints) prints"
        return VStack(alignment: .leading, spacing: GardenSpace.group) {
            HStack {
                Text(tr("陪伴周报", "Our week")).font(.gardenSection)
                Text(range).font(.gardenMeta).foregroundStyle(Color.muted)
                Spacer()
                Text(tr("\(stats.days) 天 · \(total) · \(stats.prints) 枚爪印",
                        "\(daysText) · \(total) · \(printsText)"))
                    .font(.gardenDetail.weight(.medium)).foregroundStyle(Color.moss)
            }
            HStack(alignment: .bottom, spacing: GardenSpace.related) {
                ForEach(dates, id: \.self) { date in
                    let stat = book.day(date)
                    let chose = calendar.isDate(date, inSameDayAs: selected)
                    Button { selection = date } label: {
                        VStack(spacing: GardenSpace.label) {
                            Text(stat.compact).font(.gardenMeta.monospacedDigit())
                            Capsule().fill(chose ? Color.moss : Color.moss.opacity(stat.seconds == 0 ? 0.12 : 0.5))
                                .frame(height: max(3, 30 * CGFloat(stat.seconds) / CGFloat(high)))
                            Text(label(date, "EEE", "EEE")).font(.gardenMeta).foregroundStyle(Color.muted)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.disabled(date > book.today)
                        .accessibilityLabel(label(date, "M 月 d 日", "MMM d") + " · " + stat.duration)
                }
            }
        }
    }
}
#endif
