import SwiftUI

struct RecordsView: View {
    enum Period: Hashable {
        case week, month(Int) // 0 是這個月，-1 是上個月
        static let all: [Period] = [.week, .month(0), .month(-1), .month(-2)]
        var isCurrent: Bool { self == .week || self == .month(0) }

        func range(_ today: Day) -> (from: Day, until: Day?) {
            switch self {
            case .week: (today.weekStart, nil)
            case .month(let n): (today.addingMonths(n), today.addingMonths(n + 1))
            }
        }
        func name(_ today: Day) -> String {
            switch self {
            case .week: "這週"
            case .month(0): "這個月"
            case .month(let n): "\(today.addingMonths(n).month)月"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    private struct Person: Hashable { var id: String }
    @State private var period = Period.month(0)
    @State private var opened: Finished?
    var board: Board

    var body: some View {
        let r = period.range(model.today), n = Logic.memberCounts(board, from: r.from, until: r.until)
        NavigationStack {
            List {
                race(board.memberList.stableSorted { n[$0.id, default: 0] > n[$1.id, default: 0] }, n)
                if period.isCurrent { neglected }
                finished(r.from, r.until)
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) {
                HoneyHeader(title: "紀錄", board: board) {} below: {
                    Picker("統計期間", selection: $period) {
                        ForEach(Period.all, id: \.self) { Text($0.name(model.today)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Person.self) { p in
                if let m = board.members[p.id] { MemberScoreView(board: board, person: m, period: period) }
            }
        }
        .finishedSheet($opened, board: board)
    }

    // MARK: 家事競賽

    private func race(_ rank: [Member], _ n: [String: Int]) -> some View {
        let top = rank.first.map { n[$0.id, default: 0] } ?? 0
        let gap = top - (model.me.map { n[$0, default: 0] } ?? 0)
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(rank, n, top)).font(.headline)
                if period.isCurrent, top > 0, gap > 0 { Text("你再做 \(gap) 件就追上了").font(.subheadline).foregroundStyle(.tint) }
            }
            ForEach(rank) { m in
                let score = n[m.id, default: 0]
                NavigationLink(value: Person(id: m.id)) {
                    HStack(spacing: 12) {
                        AvatarSlot(members: [m])
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(m.name)
                                if top > 0, score == top { Image(systemName: "crown.fill").foregroundStyle(.yellow).accessibilityLabel("第一名") }
                                Spacer()
                                Text("\(score) 件").monospacedDigit().foregroundStyle(.secondary)
                            }
                            Meter(value: score, of: top, color: Palette.color(m.color))
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                }
            }
        } header: { Text("家事競賽") } footer: { Text("完成一件得一分，一起做的每人各得一分。點家人看詳細成績。") }
    }

    private func headline(_ rank: [Member], _ n: [String: Int], _ top: Int) -> String {
        let now = period.isCurrent
        guard top > 0 else { return now ? "還沒有人得分，第一件等你來做" : "這段時間沒有紀錄" }
        let first = rank.filter { n[$0.id, default: 0] == top }, names = first.map(\.name).joined(separator: "、")
        if first.count > 1 { return "\(names)並列第一" }
        guard now else { return "\(names)是\(period.name(model.today))冠軍" }
        let second = rank.first { n[$0.id, default: 0] < top }
        return names + (second.map { "領先 \(top - n[$0.id, default: 0]) 件" } ?? "領先中")
    }

    // MARK: 很久沒做了

    @ViewBuilder private var neglected: some View {
        let list = Logic.neglected(board, model.today)
        if !list.isEmpty {
            Section("很久沒做了") {
                ForEach(list) { x in
                    // 已經有人認領的就不用再催
                    let free = Logic.pickable(board, model.today).first { $0.chore.id == x.chore.id }
                    let now = Logic.todayItems(board, model.today).first { $0.chore.id == x.chore.id }
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.chore.title)
                            Text((x.daysAgo.map { "上次是 \($0) 天前" } ?? "最近還沒有人做過") + "・" + Wording.schedule(x.chore, today: model.today))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let free {
                            Button("今天做") { Task { await model.take([free.id]) } }.buttonStyle(.bordered).fontWeight(.semibold)
                        } else { Text(now?.off == true ? "今天不做" : "有人認領了").font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    // MARK: 最近做完

    @ViewBuilder private func finished(_ from: Day, _ until: Day?) -> some View {
        let days = Logic.finishedDays(board, from: from, until: until)
        if days.isEmpty { Section("做完的家事") { Text("這段時間還沒有紀錄").foregroundStyle(.secondary) } }
        ForEach(days, id: \.day) { day, chores in
            Section((day == days[0].day ? "做完的家事・" : "") + dayName(day)) {
                ForEach(chores) { f in
                    Button { opened = f } label: {
                        PersonRow(members: board.known(f.people), title: f.chore.title, detail: detailText([f.times.count > 1 ? "\(f.times.count) 次" : "", board.names(f.people)]))
                    }
                    .tint(.primary)
                    .accessibilityHint("更改是誰做的")
                }
            }
        }
    }

    private func dayName(_ d: Day) -> String {
        let ago = model.today - d
        return ago < 2 ? Wording.ago(ago) : "\(Wording.date(d, today: model.today)) \(Wording.weekday(d))"
    }
}

/// 一位家人的成績
private struct MemberScoreView: View {
    typealias Period = RecordsView.Period
    @Environment(AppModel.self) private var model
    var board: Board
    var person: Member
    var period: Period

    private func counts(_ p: Period) -> [String: Int] {
        let r = p.range(model.today)
        return Logic.memberCounts(board, from: r.from, until: r.until)
    }

    var body: some View {
        let r = period.range(model.today), n = counts(period), total = n[person.id, default: 0]
        let mine = Logic.choreCounts(board, member: person.id, from: r.from, until: r.until)
        let place = board.memberList.filter { n[$0.id, default: 0] > total }.count + 1
        List {
            Section {
                HStack(spacing: 12) {
                    Avatar(member: person, size: 48)
                    Text("\(period.name(model.today)) \(total) 件" + (total > 0 ? "・第 \(place) 名" : ""))
                }
                HStack {
                    ForEach([0, -1, -2], id: \.self) { k in
                        Stat(value: "\(counts(.month(k))[person.id, default: 0])", label: Period.month(k).name(model.today))
                    }
                }
            }
            Section("\(period.name(model.today))做了什麼") {
                if mine.isEmpty { Text("還沒有完成的家事").foregroundStyle(.secondary) }
                ForEach(mine, id: \.choreId) { c in
                    VStack(spacing: 6) {
                        HStack {
                            Text(board.chores[c.choreId]?.title ?? Logic.deletedTitle)
                            Spacer()
                            Text("\(c.count) 次").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Meter(value: c.count, of: mine[0].count, color: Palette.color(person.color))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("\(person.name)的成績")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct Meter: View {
    var value: Int, of: Int, color: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemGray5))
                if value > 0 { Capsule().fill(color).frame(width: max(6, g.size.width * CGFloat(value) / CGFloat(max(of, 1)))) }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct Stat: View {
    var value: String, label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 單一家事的詳細頁
struct ChoreLogView: View {
    @Environment(AppModel.self) private var model
    @State private var month = Day.today.monthStart
    @State private var editing = false
    var board: Board
    var id: String

    var body: some View {
        if let c = board.chores[id] { content(c) } else { ContentUnavailableView(Logic.deletedTitle, systemImage: "trash") }
    }

    private func content(_ c: Chore) -> some View {
        let today = model.today, s = Logic.choreStats(board, id, today), days = Logic.doneDays(board, id, month: month)
        let all = board.entryList.filter { $0.done && $0.choreId == id }
        let oldest = min(all.first?.date.monthStart ?? today, today.addingMonths(-2))
        let dots = Dictionary(grouping: all, by: \.date).mapValues { list in
            // 同一天做好幾次時，每個人只畫一種顏色
            [board.memberList.filter { m in list.contains { $0.doneBys.contains(m.id) } }.map { Palette.uiColor($0.color) }].map { $0.isEmpty ? [.systemGreen] : $0 }
        }
        let who = board.names(c.assignees)
        return List {
            Section {
                LabeledContent("多久做一次", value: Wording.schedule(c, today: today))
                LabeledContent("區域", value: c.area ?? "還沒選")
                LabeledContent("大概多久", value: c.minutes.map(Category.time) ?? "還沒選")
                LabeledContent("由誰負責", value: who.isEmpty ? "開放認領" : who)
                Button("編輯這件家事", systemImage: "pencil") { editing = true }
            }
            Section {
                HStack(alignment: .top) {
                    Stat(value: s.last.map { Wording.date($0.date, today: today) } ?? "—", label: s.last.map { "上次（\(Wording.ago(today - $0.date))）" } ?? "上次")
                    Stat(value: "\(s.week)", label: "這週次數")
                    Stat(value: "\(s.month)", label: "這個月次數")
                }
            }
            Section {
                MonthCalendar(range: oldest...today.addingMonths(1) - 1, dots: dots) { month = $0 }
            }
            Section("\(month.month)月的紀錄") {
                if days.isEmpty { Text("這個月沒有做過").foregroundStyle(.secondary) }
                ForEach(days.keys.sorted(by: >)) { d in
                    let times = all.filter { $0.date == d }.count
                    PersonRow(members: board.known(days[d]!), title: "\(Wording.monthDay(d)) \(Wording.weekday(d))", detail: detailText([times > 1 ? "\(times) 次" : "", board.names(days[d]!)]))
                }
            }
        }
        .sheet(isPresented: $editing) { ChoreEditor(board: board, chore: c) }
        .navigationTitle(c.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
