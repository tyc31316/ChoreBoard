import SwiftUI

struct ChoreEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var rule: Repeat
    @State private var days: Set<Int>
    @State private var every: Int
    /// 隔幾天，用文字才能直接打字
    @State private var gap: String
    @FocusState private var typingGap: Bool
    @State private var first: Date
    @State private var monthDay: Int
    @State private var start: Day?
    @State private var date: Date
    @State private var people: Set<String>
    @State private var area: String?
    @State private var minutes: Int?
    @State private var deleting = false
    var board: Board
    var chore: Chore?

    init(board: Board, chore: Chore?) {
        self.board = board; self.chore = chore
        _title = State(initialValue: chore?.title ?? "")
        _rule = State(initialValue: chore?.rule ?? .daily)
        _days = State(initialValue: Set(chore?.days ?? [Day.today.weekday]))
        let interval = chore?.rule == .interval ? chore : nil
        _gap = State(initialValue: String(interval?.every ?? 3))
        _first = State(initialValue: (interval?.start ?? .today).date)
        _every = State(initialValue: chore?.rule == .monthly ? chore!.every : 1)
        _monthDay = State(initialValue: chore?.monthDay ?? Day.today.day)
        _start = State(initialValue: chore?.rule == .monthly ? chore?.start : nil)
        _date = State(initialValue: (chore?.rule == .once ? chore?.date ?? .today : .today).date)
        _people = State(initialValue: Set(chore?.assignees ?? []))
        _area = State(initialValue: chore?.area)
        _minutes = State(initialValue: chore?.minutes)
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 1 到 365 天，打錯或還沒打完時是 nil
    private var gapDays: Int? { Int(gap).flatMap { (1...365).contains($0) ? $0 : nil } }
    /// 以前做過的話，從上次那天算
    private var last: Day? { chore.flatMap { board.last($0) } }
    private var startOptions: [Day] { Logic.startMonths(monthDay: monthDay, every: every, today: model.today) }
    /// 選項跟著間隔和日期變；原本選的週期還在就沿用，不然用第一個
    private var startChoice: Day { startOptions.first { Logic.samePhase($0, start, every) } ?? startOptions[0] }

    var body: some View {
        SheetForm(title: chore == nil ? "新增家事" : "編輯家事", confirm: "儲存",
                  canConfirm: !trimmed.isEmpty && (rule != .weekly || !days.isEmpty) && (rule != .interval || gapDays != nil), onConfirm: save) {
            Section("家事名稱") {
                TextField("例如：洗碗", text: $title).onChange(of: title) { title = String(title.prefix(40)) }
            }
            Section("區域") { ChipPicker(options: Category.areas, selection: $area) { $0 } }
            Section("大概多久") { ChipPicker(options: Category.minutes, selection: $minutes, name: Category.time) }
            Section {
                Picker("多久做一次", selection: $rule) {
                    Text("每天").tag(Repeat.daily); Text("每週").tag(Repeat.weekly)
                    Text("每月").tag(Repeat.monthly)
                    Text("每幾天").tag(Repeat.interval); Text("只有一次").tag(Repeat.once)
                }
                .pickerStyle(.segmented)
                switch rule {
                case .daily: EmptyView()
                case .interval: interval
                case .weekly: weekdays
                case .monthly: monthly
                case .once: DatePicker("日期", selection: $date, displayedComponents: .date).environment(\.calendar, Calendar(identifier: .gregorian))
                }
            } header: { Text("多久做一次") } footer: { if rule == .interval { Text(gapNote) } }
            Section {
                PeoplePicker(members: board.memberList, selection: $people)
            } header: { Text("由誰負責") } footer: { Text("可以選好幾位一起做；都不選就是開放認領。") }
            if let chore {
                Button("刪除家事", role: .destructive) { deleting = true }
                    .confirmationDialog("要刪除「\(chore.title)」嗎？", isPresented: $deleting, titleVisibility: .visible) {
                        Button("刪除", role: .destructive) { dismiss(); model.delete(chore) }
                    }
            }
        }
    }

    private var weekdays: some View {
        HStack(spacing: 6) {
            ForEach(Wording.weekOrder, id: \.self) { d in
                let on = days.contains(d)
                Button { if on { days.remove(d) } else { days.insert(d) } } label: {
                    Text(Wording.weekdays[d]).fontWeight(on ? .semibold : .regular)
                        .foregroundStyle(on ? Color(.systemBackground) : .primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(on ? Color.accentColor : Color(.systemGray5), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("星期" + Wording.weekdays[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var interval: some View {
        HStack {
            Text("每隔幾天")
            Spacer()
            TextField("天數", text: $gap).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(minWidth: 44).fixedSize()
                .onChange(of: gap) { gap = String(gap.filter(\.isNumber).prefix(3)) }
                .accessibilityLabel("天數")
                .focused($typingGap)
                // 數字鍵盤沒有換行鍵，要給一顆按鈕才收得起來
                .toolbar { ToolbarItemGroup(placement: .keyboard) { if typingGap { Spacer(); Button("完成") { typingGap = false } } } }
            Text("天")
            Stepper("天數", value: Binding { gapDays ?? 1 } set: { gap = String($0) }, in: 1...365).labelsHidden()
        }
        if last == nil {
            DatePicker("第一次", selection: $first, displayedComponents: .date).environment(\.calendar, Calendar(identifier: .gregorian))
        }
    }

    private var gapNote: String {
        guard let gapDays else { return "請輸入 1 到 365 天。" }
        guard let last else { return "做完之後，從那天起隔 \(gapDays) 天再做。提早或晚做，下次的日期都會跟著改。" }
        // 沒改天數就是原本排的那天；改了就從今天起算，不會一下子變成晚了
        let same = chore.flatMap { $0.rule == .interval && $0.every == gapDays ? board.due($0) : nil }
        let next = same ?? max(last + gapDays, model.today)
        return "上次是 \(Wording.date(last, today: model.today))，下次 \(Wording.date(next, today: model.today))。之後每次做完都會重新算。"
    }

    @ViewBuilder private var monthly: some View {
        Picker("每幾個月", selection: $every) { ForEach(1...12, id: \.self) { Text(Logic.everyText($0)).tag($0) } }
        Picker("幾號", selection: $monthDay) {
            ForEach(1...31, id: \.self) { Text("\($0) 日" + ($0 > 28 ? "（沒有這天就排月底）" : "")).tag($0) }
        }
        if every > 1 {
            Picker("下一次是哪個月", selection: Binding { startChoice } set: { start = $0 }) {
                ForEach(startOptions) { Text("\(String($0.year))年\($0.month)月").tag($0) }
            }
        }
    }

    private func save() {
        var c = Chore(id: chore?.id ?? Logic.newCode(), title: trimmed, rule: rule)
        c.assignees = board.ordered(people)
        c.createdAt = chore?.createdAt ?? 0
        c.area = area; c.minutes = minutes
        switch rule {
        case .daily: break
        case .interval:
            c.every = gapDays ?? 1
            c.start = last == nil ? Day(first) : chore?.rule == .interval ? chore?.start : model.today
        case .weekly: c.days = days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 } // 星期一開頭，和網頁版存的順序一樣
        case .monthly:
            c.monthDay = monthDay
            c.every = every
            c.start = every > 1 ? startChoice : nil
        case .once: c.date = Day(date)
        }
        model.save(c)
    }
}
