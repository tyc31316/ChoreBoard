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
    @State private var period = Period.month(0)
    @State private var who: String?
    var board: Board

    private func counts(_ p: Period) -> [String: Int] {
        let r = p.range(model.today)
        return Logic.memberCounts(board, from: r.from, until: r.until)
    }

    var body: some View {
        let n = counts(period), rank = board.memberList.stableSorted { n[$0.id, default: 0] > n[$1.id, default: 0] }
        NavigationStack {
            List {
                Section {
                    Picker("統計期間", selection: $period) {
                        ForEach(Period.all, id: \.self) { Text($0.name(model.today)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                race(rank, n)
                if let person = who.flatMap({ board.members[$0] }) ?? model.myself { score(person, rank, n) }
                chores
            }
            .navigationTitle("紀錄")
            .navigationDestination(for: ChoreLink.self) { ChoreLogView(board: board, id: $0.id) }
        }
    }

    // MARK: 家事競賽

    private func race(_ rank: [Member], _ n: [String: Int]) -> some View {
        let top = rank.first.map { n[$0.id, default: 0] } ?? 0
        let gap = top - (model.me.map { n[$0, default: 0] } ?? 0)
        let shown = who.flatMap { board.members[$0] }?.id ?? model.me
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(rank, n, top)).font(.headline)
                if period.isCurrent, top > 0, gap > 0 { Text("你再做 \(gap) 件就追上了").font(.subheadline).foregroundStyle(.tint) }
            }
            ForEach(rank) { m in
                let score = n[m.id, default: 0]
                Button { who = m.id } label: {
                    HStack(spacing: 12) {
                        Avatar(member: m)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(m.name)
                                if top > 0, score == top { Image(systemName: "crown.fill").foregroundStyle(.yellow).accessibilityLabel("第一名") }
                                Spacer()
                                Text("\(score) 件").monospacedDigit().foregroundStyle(.secondary)
                            }
                            Meter(value: score, of: top, color: Palette.color(m.color))
                        }
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).opacity(m.id == shown ? 1 : 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(m.id == shown ? .isSelected : [])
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

    // MARK: 個人成績

    private func score(_ p: Member, _ rank: [Member], _ n: [String: Int]) -> some View {
        let r = period.range(model.today), mine = Logic.choreCounts(board, member: p.id, from: r.from, until: r.until)
        let total = n[p.id, default: 0], place = (rank.firstIndex { n[$0.id, default: 0] == total } ?? 0) + 1
        return Section {
            HStack(spacing: 12) {
                Avatar(member: p, size: 48)
                Text("\(period.name(model.today)) \(total) 件" + (total > 0 ? "・第 \(place) 名" : ""))
            }
            HStack {
                ForEach([-2, -1, 0], id: \.self) { k in
                    Stat(value: "\(counts(.month(k))[p.id, default: 0])", label: Period.month(k).name(model.today))
                }
            }
            if mine.isEmpty { Text("還沒有完成的家事").foregroundStyle(.secondary) }
            ForEach(mine, id: \.choreId) { c in
                VStack(spacing: 6) {
                    HStack {
                        Text(board.chores[c.choreId]?.title ?? Logic.deletedTitle)
                        Spacer()
                        Text("\(c.count) 次").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Meter(value: c.count, of: mine[0].count, color: Palette.color(p.color))
                }
                .accessibilityElement(children: .combine)
            }
        } header: { Text("\(p.name)的成績") }
    }

    // MARK: 每項家事

    private struct ChoreLink: Hashable { var id: String }

    @ViewBuilder private var chores: some View {
        // 一次性的家事，做完或跳過後只留到月底
        let list = board.choreList.filter { c in
            guard c.rule == .once, let e = board.entries[c.id], e.done || e.skipped else { return true }
            return e.date >= model.today.monthStart
        }.stableSorted { $0.createdAt < $1.createdAt }
        if list.isEmpty { Section("每項家事") { Text("還沒有家事").foregroundStyle(.secondary) } }
        ForEach(Logic.byFrequency(list), id: \.title) { title, chores in
            Section("每項家事・\(title)") {
                ForEach(chores) { c in
                    let s = Logic.choreStats(board, c.id, model.today)
                    NavigationLink(value: ChoreLink(id: c.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title)
                                Text(s.last.map { "上次 \(Wording.date($0.date, today: model.today))（\(Wording.ago(model.today - $0.date))）" } ?? "最近還沒有人做過")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Stat(value: "\(s.week)", label: "這週").fixedSize()
                            Stat(value: "\(s.month)", label: "這個月").fixedSize()
                        }
                    }
                }
            }
        }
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
            [board.known(list.flatMap(\.doneBys)).map { Palette.uiColor($0.color) }].map { $0.isEmpty ? [.systemGreen] : $0 }
        }
        return List {
            Section {
                HStack(alignment: .top) {
                    Stat(value: s.last.map { Wording.date($0.date, today: today) } ?? "—", label: s.last.map { "上次（\(Wording.ago(today - $0.date))）" } ?? "上次")
                    Stat(value: "\(s.week)", label: "這週次數")
                    Stat(value: "\(s.month)", label: "這個月次數")
                }
            } footer: { Text(Wording.schedule(c, today: today)) }
            Section {
                MonthCalendar(range: oldest...today.addingMonths(1) - 1, dots: dots) { month = $0 }
            }
            Section("\(month.month)月的紀錄") {
                if days.isEmpty { Text("這個月沒有做過").foregroundStyle(.secondary) }
                ForEach(days.keys.sorted(by: >)) { d in
                    PersonRow(members: board.known(days[d]!), title: "\(Wording.monthDay(d)) \(Wording.weekday(d))", detail: detailText([board.names(days[d]!)]))
                }
            }
        }
        .navigationTitle(c.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
