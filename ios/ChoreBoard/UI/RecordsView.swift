import SwiftUI

/// 一打開是全家的比較；期間、家人、區域、家事都可以篩，整頁跟著變
struct RecordsView: View {
    enum Period: Hashable {
        case days(Int), month(Int) // month 的 0 是這個月，-1 是上個月
        static let all: [Period] = [.days(7), .days(30), .month(0), .month(-1), .month(-2)]
        var isCurrent: Bool { if case .month(let n) = self { n == 0 } else { true } }

        func range(_ today: Day) -> (from: Day, until: Day) {
            switch self {
            case .days(let n): (today - (n - 1), today + 1)
            case .month(let n): (today.addingMonths(n), today.addingMonths(n + 1))
            }
        }
        /// 拿來比的前一段。這個月還沒過完，只比到上個月的同一天；再之前的紀錄沒有載入，不比
        func previous(_ today: Day) -> (from: Day, until: Day, name: String)? {
            switch self {
            case .days(let n): return (today - (2 * n - 1), today - (n - 1), "前 \(n) 天")
            case .month(0):
                let from = today.addingMonths(-1)
                return (from, min(from + today.day, today.monthStart), "上個月同期")
            case .month(-1): return (today.addingMonths(-2), today.addingMonths(-1), "\(today.addingMonths(-2).month)月")
            case .month: return nil
            }
        }
        func name(_ today: Day) -> String {
            switch self {
            case .days(let n): "\(n) 天"
            case .month(let n): "\(today.addingMonths(n).month)月"
            }
        }
    }

    enum Metric: Hashable {
        case rate, count, minutes
        var measure: Logic.Measure { self == .minutes ? .minutes : .count }
    }

    private struct Filter: Hashable { var member: String?, area: String?, chore: String? }
    private struct Link: Hashable { var id: String }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var period = Period.days(30)
    @State private var filter = Filter()
    @State private var chosen = Metric.rate
    var board: Board

    /// 完成度是全家合計，只看一個人時改看件數
    private var metric: Metric { filter.member != nil && chosen == .rate ? .count : chosen }

    var body: some View {
        let shown = board.only(area: filter.area, chore: filter.chore)
        NavigationStack {
            List {
                Section {
                    tiles(shown)
                    DailyChart(period: period, metric: metric, board: shown, member: filter.member)
                        .id("\(period)\(filter)\(metric)") // 換了篩選就不再停在之前點的那天
                } footer: { Text(chartNote(shown)) }
                race(shown)
                if let id = filter.chore {
                    Section { NavigationLink("看「\(board.chores[id]?.title ?? Logic.deletedTitle)」每次是誰做的", value: Link(id: id)) }
                } else { groups(shown) }
                findings(shown)
                if period.isCurrent, filter.member == nil { neglected(shown) }
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) {
                HoneyHeader(title: "紀錄") {
                    Picker("統計期間", selection: $period) {
                        ForEach(Period.all, id: \.self) { Text($0.name(model.today)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    filters
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Link.self) { ChoreLogView(board: board, id: $0.id) }
        }
    }

    private func set(_ edit: (inout Filter) -> Void) {
        var f = filter
        edit(&f)
        withAnimation { filter = f }
    }

    // MARK: 篩選

    private var filters: some View {
        let used = Set(board.chores.values.map { $0.area ?? Logic.noArea })
        let areas = Category.areas.filter(used.contains) + used.subtracting(Category.areas).sorted()
        let chores = board.choreList.filter { filter.area == nil || ($0.area ?? Logic.noArea) == filter.area }
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if filter != Filter() {
                    Button { set { $0 = Filter() } } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.semibold)).frame(width: 34, height: 34).background(Brand.ink.opacity(0.1), in: .circle)
                    }
                    .accessibilityLabel("清除篩選")
                }
                chip("家人", filter.member.flatMap { board.members[$0]?.name }, board.memberList.map { ($0.id, $0.name) }, filter.member) { id in set { $0.member = id } }
                chip("區域", filter.area, areas.map { ($0, $0) }, filter.area) { a in
                    set { $0.area = a; $0.chore = nil }
                }
                chip("家事", filter.chore.flatMap { board.chores[$0]?.title }, chores.map { ($0.id, $0.title) }, filter.chore) { id in set { $0.chore = id } }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, _ value: String?, _ options: [(id: String, name: String)], _ now: String?, _ pick: @escaping (String?) -> Void) -> some View {
        Menu {
            Picker(title, selection: Binding<String?>(get: { now }, set: { pick($0) })) {
                Text("全部").tag(String?.none)
                ForEach(options, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(value ?? title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(value == nil ? Brand.ink : Brand.honey)
            .padding(.horizontal, 14).frame(minHeight: 34)
            .background(value == nil ? Brand.ink.opacity(0.1) : Brand.ink, in: .capsule)
        }
        .accessibilityLabel("篩選\(title)：\(value ?? "全部")")
    }

    // MARK: 總覽

    /// 三個數字，點了就換下面的圖表
    private func tiles(_ b: Board) -> some View {
        let today = model.today, r = period.range(today), old = period.previous(today)
        let list = Logic.records(b, from: r.from, until: r.until, member: filter.member)
        let before = old.map { Logic.records(b, from: $0.from, until: $0.until, member: filter.member) } ?? []
        let minutes = Logic.minutes(b, list).total
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if filter.member == nil {
                // 今天還沒過完，不算進總計；只有今天的話就先看今天
                let rates = Logic.completion(b, from: r.from, until: r.until, today: today), past = rates.filter { $0.day < today }
                let sum = past.isEmpty ? rates : past
                let done = sum.map(\.done).reduce(0, +), total = sum.map(\.total).reduce(0, +)
                tile(.rate, "完成度", total == 0 ? "—" : "\(Logic.percent(done, total))%", "\(done)／\(total) 件")
            }
            tile(.count, "件數", "\(list.count)", change(list.count, before.count, before.isEmpty) { "\($0) 件" })
            tile(.minutes, "時間", short(minutes), change(minutes, Logic.minutes(b, before).total, before.isEmpty, short))
        }
        .padding(.vertical, 4)
        .listRowSeparator(.hidden)
    }

    private func short(_ m: Int) -> String {
        m < 60 ? "\(m) 分" : (Double(m) / 60).formatted(.number.precision(.fractionLength(0...1))) + " 小時"
    }

    private func change(_ now: Int, _ before: Int, _ unknown: Bool, _ unit: (Int) -> String) -> String {
        unknown ? " " : now == before ? "一樣" : (now > before ? "多 " : "少 ") + unit(abs(now - before))
    }

    private func tile(_ m: Metric, _ name: String, _ value: String, _ detail: String) -> some View {
        let on = metric == m
        return Button { withAnimation { chosen = m } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.caption.weight(.medium)).foregroundStyle(on ? Brand.ink : .secondary)
                Text(value).font(.title2.bold()).monospacedDigit().foregroundStyle(on ? Brand.ink : .primary)
                Text(detail).font(.caption).foregroundStyle(on ? Brand.ink : .secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(on ? Brand.honey : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func chartNote(_ b: Board) -> String {
        let r = period.range(model.today)
        var out = period.previous(model.today).map { ["多或少是和\($0.name)比。"] } ?? []
        switch metric {
        case .rate: out.append("完成度是全家合計，到昨天為止。跳過的不算，晚做的算在做完的那天。")
        case .count: if filter.member == nil { out.append("一起做的算一件，顏色平分。") }
        case .minutes:
            let n = Logic.minutes(b, Logic.records(b, from: r.from, until: r.until, member: filter.member)).untimed
            out.append("用每件家事的「大概多久」加總。" + (n > 0 ? "有 \(n) 次沒填時間，沒有算進去。" : ""))
        }
        return out.joined()
    }

    // MARK: 家人比一比

    private func race(_ b: Board) -> some View {
        let r = period.range(model.today), timed = metric == .minutes
        let counts = Logic.memberCounts(b, from: r.from, until: r.until), minutes = Logic.memberMinutes(b, from: r.from, until: r.until).minutes
        let n = timed ? minutes : counts
        let unit: (Int) -> String = { timed ? Wording.duration($0) : "\($0) 件" }
        let rank = board.memberList.stableSorted { n[$0.id, default: 0] > n[$1.id, default: 0] }
        let top = rank.first.map { n[$0.id, default: 0] } ?? 0
        let gap = top - (model.me.map { n[$0, default: 0] } ?? 0)
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(rank, n, top, unit)).font(.headline)
                if period.isCurrent, top > 0, gap > 0 { Text("你再做 \(unit(gap))就追上了").font(.subheadline).foregroundStyle(.tint) }
            }
            .listRowSeparator(.hidden)
            if typeSize.isAccessibilitySize || rank.count > 5 {
                ForEach(rank) { m in
                    person(m) {
                        HStack(spacing: 12) {
                            AvatarSlot(members: [m])
                            VStack(alignment: .leading, spacing: 6) {
                                ScoreLine(score: unit(n[m.id, default: 0])) { Text(m.name) }
                                StackBar(parts: [(Palette.color(m.color), Double(n[m.id, default: 0]))], of: Double(top))
                            }
                        }
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(rank) { m in
                        let score = n[m.id, default: 0]
                        person(m) {
                            VStack(spacing: 6) {
                                Image(systemName: "crown.fill").font(.subheadline).foregroundStyle(.yellow).opacity(top > 0 && score == top ? 1 : 0).accessibilityHidden(true)
                                Avatar(member: m, size: 44)
                                UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(Palette.color(m.color))
                                    .frame(height: 6 + 84 * CGFloat(score) / CGFloat(max(top, 1)))
                                Text(m.name).font(.subheadline.weight(.semibold))
                                Text(unit(score)).font(.subheadline).monospacedDigit()
                                Text(timed ? "\(counts[m.id, default: 0]) 件" : Wording.duration(minutes[m.id, default: 0])).font(.caption).foregroundStyle(.secondary)
                            }
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: 110)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)
            }
        } header: { Text(timed ? "家人比時間" : "家人比件數") } footer: {
            Text("點家人只看那個人，再點一次看全家。一起做的每人都算。")
        }
    }

    /// 點了就只看這位家人
    private func person(_ m: Member, @ViewBuilder _ label: () -> some View) -> some View {
        let on = filter.member == m.id
        return Button { set { $0.member = on ? nil : m.id } } label: { label().contentShape(.rect) }
            .buttonStyle(.plain)
            .opacity(filter.member == nil || on ? 1 : 0.35)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func headline(_ rank: [Member], _ n: [String: Int], _ top: Int, _ unit: (Int) -> String) -> String {
        let now = period.isCurrent
        guard top > 0 else { return now ? "還沒有人得分，第一件等你來做" : "這段時間沒有紀錄" }
        let first = rank.filter { n[$0.id, default: 0] == top }, names = first.map(\.name).joined(separator: "、")
        if first.count > 1 { return "\(names)並列第一" }
        guard now else { return "\(names)是\(period.name(model.today))冠軍" }
        let second = rank.first { n[$0.id, default: 0] < top }
        return names + (second.map { "領先 \(unit(top - n[$0.id, default: 0]))" } ?? "領先中")
    }

    // MARK: 都在做什麼

    private struct Slice: Identifiable { var id: String, name: String, parts: [String: Double], total: Double }

    /// 先看區域，點進去看那一區的家事，再點就只看那件家事。只列前幾名，不列全部
    @ViewBuilder private func groups(_ b: Board) -> some View {
        let r = period.range(model.today), list = Logic.records(b, from: r.from, until: r.until, member: filter.member)
        let areas = Logic.breakdown(b, list, metric.measure, member: filter.member) { b.chores[$0.choreId]?.area ?? Logic.noArea }
        let byArea = filter.area == nil && areas.count > 1
        let all = slices(byArea ? areas : Logic.breakdown(b, list, metric.measure, member: filter.member) { b.chores[$0.choreId] == nil ? "" : $0.choreId }) { k in
            byArea ? k : b.chores[k]?.title ?? Logic.deletedTitle
        }
        if !all.isEmpty {
            Section {
                ForEach(all.prefix(6)) { g in
                    groupRow(g, of: all[0].total) {
                        if byArea { set { $0.area = g.id } } else if b.chores[g.id] != nil { set { $0.chore = g.id } }
                    }
                }
            } header: { Text(byArea ? "都在忙哪一區" : "最常做的家事") } footer: { Text(groupNote(all.count)) }
        }
    }

    /// 由多到少
    private func slices(_ sums: [String: [String: Double]], name: (String) -> String) -> [Slice] {
        var out: [Slice] = []
        for (k, v) in sums {
            let total: Double = v.values.reduce(0, +)
            if total > 0 { out.append(Slice(id: k, name: name(k), parts: v, total: total)) }
        }
        return out.sorted { $0.total != $1.total ? $0.total > $1.total : $0.id < $1.id }
    }

    private func groupRow(_ g: Slice, of top: Double, _ tapped: @escaping () -> Void) -> some View {
        let n = Int(g.total.rounded()), score = metric == .minutes ? Wording.duration(n) : "\(n) 件"
        var parts: [(Color, Double)] = board.memberList.map { (Palette.color($0.color), g.parts[$0.id] ?? 0) }
        parts.append((Color(.systemGray3), g.parts[""] ?? 0))
        return Button(action: tapped) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    ScoreLine(score: score) { Text(g.name) }
                    StackBar(parts: parts, of: top)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func groupNote(_ n: Int) -> String {
        "點一列看得更細。" + (filter.member == nil ? "顏色是誰做的，和上面的家人同色。" : "") + (n > 6 ? "只列前 6 名，另外還有 \(n - 6) 項。" : "")
    }

    // MARK: 小發現

    @ViewBuilder private func findings(_ b: Board) -> some View {
        let r = period.range(model.today), list = Logic.records(b, from: r.from, until: r.until, member: filter.member)
        let day = Logic.busiestWeekday(list, from: r.from, until: min(r.until, model.today + 1))
        let solo = filter.member == nil ? Logic.soloChore(b, list) : nil
        if day != nil || solo != nil {
            Section("小發現") {
                if let day {
                    Label("星期\(Wording.weekdays[day.weekday])最忙，平均 \(day.mean.formatted(.number.precision(.fractionLength(0...1)))) 件", systemImage: "calendar")
                }
                if let solo {
                    Label("「\(solo.chore.title)」有 \(solo.percent)% 是\(solo.member.name)做的", systemImage: "person.fill.checkmark")
                }
            }
        }
    }

    // MARK: 很久沒做了

    @ViewBuilder private func neglected(_ board: Board) -> some View {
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
}

/// 左邊名稱、右邊分數。字太大、一行放不下時，分數移到下一行
private struct ScoreLine<Label: View>: View {
    var score: String
    @ViewBuilder var label: Label

    var body: some View {
        let value = Text(score).monospacedDigit().foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
            HStack { label; Spacer(); value }.lineLimit(1)
            VStack(alignment: .leading, spacing: 2) { HStack { label }; value }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 一條橫的長條，可以分成好幾種顏色
private struct StackBar: View {
    var parts: [(Color, Double)]
    var of: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemGray5))
                HStack(spacing: 0) {
                    ForEach(parts.indices, id: \.self) { i in
                        Rectangle().fill(parts[i].0).frame(width: of > 0 ? g.size.width * parts[i].1 / of : 0)
                    }
                }
                .clipShape(.capsule)
            }
        }
        .frame(height: 10)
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
    @State private var opened: Finished?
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
                    Button { opened = Logic.finished(board, on: d).first { $0.chore.id == id } } label: {
                        PersonRow(members: board.known(days[d]!), title: "\(Wording.monthDay(d)) \(Wording.weekday(d))", detail: detailText([times > 1 ? "\(times) 次" : "", board.names(days[d]!)]))
                    }
                    .tint(.primary)
                    .accessibilityHint("更改是誰做的")
                }
            }
        }
        .sheet(isPresented: $editing) { ChoreEditor(board: board, chore: c) }
        .finishedSheet($opened, board: board)
        .navigationTitle(c.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
