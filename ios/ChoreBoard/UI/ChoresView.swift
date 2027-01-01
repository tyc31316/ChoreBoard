import SwiftUI

/// 家裡所有的家事，依區域、時間或多久做一次分組
struct ChoresView: View {
    private enum Grouping: String, CaseIterable { case area = "區域", time = "時間", frequency = "頻率" }
    private struct Link: Hashable { var id: String }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var by = Grouping.area
    @State private var classifying = false
    @State private var repeating: Chore?
    var board: Board

    var body: some View {
        let chores = Logic.listedChores(board, model.today)
        NavigationStack {
            Group {
                if chores.isEmpty {
                    ContentUnavailableView { Text("還沒有家事") } description: { Text("按右下角的「＋」加入。") }
                } else { list(chores) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .top, spacing: 0) {
                HoneyHeader(title: "家事") {
                    Picker("分組方式", selection: $by) { ForEach(Grouping.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                }
            }
            .overlay(alignment: .bottomTrailing) { AddMenu(board: board).padding(.trailing, 20).padding(.bottom, 16) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Link.self) { ChoreLogView(board: board, id: $0.id) }
        }
        .sheet(item: $repeating) { c in AgainSheet(board: board, title: c.title) { model.doAgain(c, by: $0) } }
        .sheet(isPresented: $classifying) { ClassifySheet(chores: chores.filter { $0.area == nil || $0.minutes == nil }) }
    }

    private func list(_ chores: [Chore]) -> some View {
        List {
            switch by {
            case .area:
                let known = Category.areas + Set(chores.compactMap(\.area)).subtracting(Category.areas).sorted()
                ForEach(known, id: \.self) { a in group(a, chores.filter { $0.area == a }) }
                unsorted(chores.filter { $0.area == nil })
            case .time:
                ForEach(Set(chores.compactMap(\.minutes)).sorted(), id: \.self) { m in group(Category.time(m), chores.filter { $0.minutes == m }) }
                unsorted(chores.filter { $0.minutes == nil })
            case .frequency:
                ForEach(Logic.byFrequency(chores), id: \.title) { group($0.title, $0.chores) }
            }
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .contentMargins(.bottom, 88, for: .scrollContent) // 最後一列不要被「＋」蓋住
        .animation(.default, value: by)
    }

    private func dayName(_ d: Day) -> String {
        d == model.today ? "今天" : d == model.today + 1 ? "明天" : "\(Wording.date(d, today: model.today)) \(Wording.weekday(d))"
    }

    @ViewBuilder private func group(_ title: String, _ chores: [Chore]) -> some View {
        if !chores.isEmpty { Section(title) { ForEach(chores, content: row) } }
    }

    @ViewBuilder private func unsorted(_ chores: [Chore]) -> some View {
        if !chores.isEmpty {
            Section("還沒分類") {
                Button("一次分類好", systemImage: "square.grid.2x2") { classifying = true }
                ForEach(chores, content: row)
            }
        }
    }

    @ViewBuilder private func row(_ c: Chore) -> some View {
        if Logic.isResting(board, c, model.today) { restingRow(c) } else { activeRow(c) }
    }

    /// 做完的一次性家事，可以直接再做一次
    private func restingRow(_ c: Chore) -> some View {
        let last = Logic.choreStats(board, c.id, model.today).last
        // 字很大時按鈕移到下面，名稱才不會被擠到斷行
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
        return NavigationLink(value: Link(id: c.id)) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).foregroundStyle(.secondary)
                    detailText([last.map { "\(Wording.date($0.date, today: model.today)) 做完" } ?? "", board.names(last?.doneBys ?? [])])?
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("再做一次") { repeating = c }.buttonStyle(.bordered).accessibilityLabel("再做一次：\(c.title)")
            }
        }
    }

    private func activeRow(_ c: Chore) -> some View {
        let next = Logic.nextDay(board, c, model.today).map { "下次 " + dayName($0) }
        let who = board.names(c.assignees)
        let parts = [Wording.schedule(c, today: model.today), c.rule == .daily || (c.rule == .monthly && c.every > 1) || c.rule == .once ? nil : next, who.isEmpty ? nil : who]
        return NavigationLink(value: Link(id: c.id)) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title)
                    detailText(parts.compactMap { $0 })?.font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if by != .time, let m = c.minutes { Text(Category.time(m)).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }
}

/// 一次替好幾件家事選區域和時間，先填好從名稱猜的
private struct ClassifySheet: View {
    @Environment(AppModel.self) private var model
    @State private var drafts: [Chore]

    init(chores: [Chore]) { _drafts = State(initialValue: chores.map(Category.guess)) }

    var body: some View {
        SheetForm(title: "分類家事", confirm: "儲存", onConfirm: { model.classify(drafts) }) {
            Section {} footer: { Text("已經先幫你猜好一部分，不對的再改。都可以不選。") }
            ForEach($drafts) { $c in
                Section(c.title) {
                    Picker("區域", selection: $c.area) {
                        Text("不選").tag(String?.none)
                        ForEach(Category.areas, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("大概多久", selection: $c.minutes) {
                        Text("不選").tag(Int?.none)
                        ForEach(Category.minutes, id: \.self) { Text(Category.time($0)).tag(Int?.some($0)) }
                    }
                }
            }
        }
    }
}

/// 依有多少時間、在哪一區，挑幾件來做
struct PickSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var limit: Int?
    @State private var area: String?
    @State private var picked: Set<String> = []
    var board: Board

    var body: some View {
        let all = Logic.pickable(board, model.today), areas = Category.areas.filter { a in all.contains { $0.chore.area == a } }
        let inArea = all.filter { area == nil || $0.chore.area == area }
        let shown = inArea.filter { i in limit.map { (i.chore.minutes ?? .max) <= $0 } ?? true }
        let untimed = limit == nil ? 0 : inArea.filter { $0.chore.minutes == nil }.count
        SheetForm(title: "挑幾件來做", bottom: AnyView(confirm(all.filter { picked.contains($0.id) }))) {
            Section("你有多少時間") { ChipPicker(options: [5, 15, 30], selection: $limit, allName: "不限") { "\($0) 分內" } }
            if !areas.isEmpty { Section("在哪裡") { ChipPicker(options: areas, selection: $area, allName: "全部") { $0 } } }
            Section {
                if shown.isEmpty { Text("沒有符合的家事").foregroundStyle(.secondary) }
                ForEach(shown, content: row)
            } header: { Text("可以做的 \(shown.count) 件") } footer: {
                if untimed > 0 { Text("另外 \(untimed) 件還沒填大概多久，選「不限」就看得到。") }
            }
        }
    }

    private func row(_ i: Item) -> some View {
        let on = picked.contains(i.id)
        let when = i.overdue > 0 ? "" : i.early ? "原定 \(Wording.monthDay(i.occurrence)) \(Wording.weekday(i.occurrence))" : "今天"
        return Button { if on { picked.remove(i.id) } else { picked.insert(i.id) } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.accentColor : Color(.tertiaryLabel))
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.chore.title).foregroundStyle(Color.primary)
                    detailText(overdue: i.overdue, [when, board.names(i.assignees)])?.font(.subheadline).foregroundStyle(Color.secondary)
                }
                Spacer()
                if let m = i.chore.minutes { Text(Category.time(m)).font(.subheadline).foregroundStyle(Color.secondary) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func confirm(_ items: [Item]) -> some View {
        let sum = items.compactMap(\.chore.minutes).reduce(0, +), partial = items.contains { $0.chore.minutes == nil }
        let time = sum == 0 ? "" : "・\(partial ? "至少" : "約") \(sum) 分鐘"
        return Button {
            dismiss()
            Task { await model.take(items.map(\.id)) }
        } label: {
            Text(items.isEmpty ? "勾選想做的家事" : "我來做這 \(items.count) 件\(time)").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
        }
        .prominent().controlSize(.large).disabled(items.isEmpty)
        .padding(.horizontal).padding(.vertical, 8)
        .background(Color(.systemGroupedBackground)) // 清單捲到後面時不要透出來
    }
}
