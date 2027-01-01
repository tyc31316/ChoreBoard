import SwiftUI

struct TodayView: View {
    private enum Sheet: Identifiable {
        case item(Item), doers(Item), early, presets, newChore
        var id: String {
            switch self {
            case .item(let i): "item" + i.id
            case .doers(let i): "doers" + i.id
            case .early: "early"
            case .presets: "presets"
            case .newChore: "new"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: Sheet?
    @State private var showClosed = false
    var board: Board

    var body: some View {
        let items = Logic.todayItems(board, model.today)
        Group {
            if board.chores.isEmpty { empty } else { list(items) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .top, spacing: 0) { header(items) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .item(let i): ItemSheet(board: board, item: i)
            case .doers(let i): DoersSheet(board: board, item: i)
            case .early: EarlySheet(board: board)
            case .presets: PresetsSheet(board: board)
            case .newChore: ChoreEditor(board: board, chore: nil)
            }
        }
    }

    // MARK: 頁首

    private func header(_ items: [Item]) -> some View {
        let active = items.filter { !$0.off }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(board.familyName)・\(Wording.long(model.today))").font(.subheadline)
                Spacer()
                Menu {
                    Button("新增家事", systemImage: "plus") { sheet = .newChore }
                    Button("挑選常見家事", systemImage: "sparkles") { sheet = .presets }
                } label: {
                    Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
                }
                .accessibilityLabel("加入家事")
            }
            HStack {
                Text(board.chores.isEmpty ? "還沒有家事" : Logic.headline(items)).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if items.contains(where: { !$0.done && !$0.off }), !typeSize.isAccessibilitySize { Dog(size: 56) }
            }
            if !active.isEmpty { ProgressBar(items: active, tint: Brand.ink) }
        }
        .foregroundStyle(Brand.ink)
        .tint(Brand.ink)
        // 頁首固定在上面，字太大會把清單擠掉
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 32).padding(.bottom, 16)
        .background(Brand.honey, ignoresSafeAreaEdges: .top)
    }

    private var empty: some View {
        ContentUnavailableView {
            VStack(spacing: 16) { Dog(size: 120); Text("一起來做家事吧") }
        } description: {
            Text("先從常見的家事挑幾樣，或自己新增。")
        } actions: {
            Button("挑選常見家事") { sheet = .presets }.prominent()
            Button("自己新增") { sheet = .newChore }
        }
    }

    // MARK: 清單

    private func list(_ items: [Item]) -> some View {
        let open = Logic.openItems(items, me: model.me)
        let my = open.filter(mine), free = open.filter(\.assignees.isEmpty), others = open.filter { !mine($0) && !$0.assignees.isEmpty }
        let done = items.filter(\.done), off = items.filter(\.off)
        let early = !Logic.upcoming(board, model.today).isEmpty
        return List {
            if open.isEmpty { allDone(didSomething: !done.isEmpty) }
            if !my.isEmpty { Section("輪到你") { ForEach(my, content: row) } }
            if !free.isEmpty || early {
                Section {
                    ForEach(free, content: row)
                    if early { Button("提前做之後的家事", systemImage: "calendar.badge.plus") { sheet = .early } }
                } header: { if !free.isEmpty { Text("還沒人做") } }
            }
            if !others.isEmpty { Section("家人在做") { ForEach(others, content: row) } }
            if !done.isEmpty || !off.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showClosed) { ForEach(done + off, content: row) } label: {
                        Text([done.isEmpty ? nil : "做完 \(done.count) 件", off.isEmpty ? nil : "今天不做 \(off.count) 件"].compactMap { $0 }.joined(separator: "・"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !model.store.isShared {
                Section {} footer: { Text("試用模式：資料只在這台裝置，家人還看不到。") }
            }
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .animation(.default, value: items)
    }

    private func allDone(didSomething: Bool) -> some View {
        VStack(spacing: 12) {
            Dog(size: 120)
            Text(didSomething ? "辛苦了！" : "好好休息").font(.title2.bold())
            Text(didSomething ? "今天的家事都做完了。" : "今天沒有要做的家事。").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        .listRowBackground(Color.clear)
    }

    private func mine(_ i: Item) -> Bool { model.me.map(i.assignees.contains) ?? false }

    // MARK: 一列家事

    private func row(_ i: Item) -> some View {
        // 字很大時按鈕移到下面，家事名稱才不會被擠到斷行
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { sheet = i.done ? .doers(i) : .item(i) } label: { label(i) }
                .buttonStyle(.plain)
                .disabled(i.off)
                .accessibilityHint(i.done ? "更改是誰做的" : i.off ? "" : "指派、延後或編輯")
            action(i)
        }
        .swipeActions(edge: .leading) {
            if !i.done, !i.off {
                if i.assignees.isEmpty, !i.early { Button("我來做", systemImage: "hand.raised") { claim(i) }.tint(.orange) }
                else { Button("完成", systemImage: "checkmark") { model.finish(i.id) }.tint(.green) }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !i.done, !i.off, !i.early { DeferButtons(item: i) }
            if i.done, model.item(i.id)?.done == true { Button("復原", systemImage: "arrow.uturn.backward") { model.undo(i.id) } }
        }
    }

    private func label(_ i: Item) -> some View {
        let who = board.names(i.done ? i.doneBys : i.assignees), people: String
        if i.done { people = who.isEmpty ? "已完成" : who + "完成" }
        else if mine(i) {
            let partners = board.names(i.assignees.filter { $0 != model.me })
            people = partners.isEmpty ? "" : "和\(partners)一起"
        } else { people = who }
        let detail = detailText(overdue: i.overdue, Wording.status(i, board) + [people])
        return HStack(spacing: 12) {
            // 還沒人做的就不留頭像的位置
            if !i.done, i.assignees.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.chore.title)
                    detail?.font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                PersonRow(members: board.known(i.done ? i.doneBys : i.assignees), title: i.chore.title, detail: detail, struck: i.done)
            }
            if !i.done, !i.off, !i.assignees.isEmpty, !mine(i) {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .frame(minHeight: 40)
        .contentShape(.rect)
    }

    private func claim(_ i: Item) { Task { await model.claim(i.id) } }

    /// 一列最多一顆按鈕，實心的只有輪到我的「完成」。家人在做的點進去才能完成
    @ViewBuilder private func action(_ i: Item) -> some View {
        if i.off {
            Button("改回今天做") { model.restore(i.id) }.buttonStyle(.bordered)
        } else if !i.done {
            if mine(i) {
                Button { model.finish(i.id) } label: { same("完成") }.prominent().accessibilityLabel("完成")
            } else if i.assignees.isEmpty {
                if i.early {
                    Button { model.finish(i.id) } label: { same("完成") }.buttonStyle(.bordered).accessibilityLabel("完成")
                } else {
                    Button { claim(i) } label: { same("我來做") }.buttonStyle(.bordered).accessibilityLabel("我來做")
                }
            }
        }
    }

    /// 每顆按鈕一樣寬
    private func same(_ title: String) -> some View {
        ZStack { Text("我來做").hidden(); Text(title) }.fontWeight(.semibold)
    }
}

/// 明天本來就有排的話，延後等於跳過，所以只給跳過
private struct DeferButtons: View {
    @Environment(AppModel.self) private var model
    var item: Item
    /// 滑動按鈕需要底色，視窗裡就用主色
    var swipe = true
    var then: () -> Void = {}

    var body: some View {
        if !item.chore.isOn(model.today + 1) {
            Button("延到明天", systemImage: "moon") { then(); model.snooze(item.id) }.tint(swipe ? .indigo : nil)
        }
        Button(item.chore.rule == .once ? "跳過，不做了" : "跳過這次", systemImage: "forward.end") { then(); model.skip(item.id) }.tint(swipe ? .gray : nil)
    }
}

/// 點一件還沒做的家事：換人、完成、延後、編輯都在這裡
private struct ItemSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String>
    @State private var editing = false
    var board: Board
    var item: Item

    init(board: Board, item: Item) {
        self.board = board; self.item = item
        _selection = State(initialValue: Set(item.assignees))
    }

    var body: some View {
        SheetForm(title: item.chore.title, confirm: "確定", canConfirm: selection != Set(item.assignees),
                  onConfirm: { model.assign(item.id, to: board.ordered(selection)) }) {
            Section { PeoplePicker(members: board.memberList, selection: $selection) } header: { Text("今天誰做") } footer: {
                Text("可以選好幾位一起做，完成時每人各算一件。都不選就是開放認領。")
            }
            Section {
                Button("完成了", systemImage: "checkmark") { dismiss(); model.finish(item.id, by: board.ordered(selection)) }
                if item.early {
                    Button("不提前做了", systemImage: "calendar.badge.minus") { dismiss(); model.cancelEarly(item.id) }
                } else {
                    DeferButtons(item: item, swipe: false) { dismiss() }
                }
            }
            Section {
                Button("編輯這件家事", systemImage: "pencil") { editing = true }
            } footer: { Text(Wording.schedule(item.chore, today: model.today)) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
        .sheet(isPresented: $editing) { ChoreEditor(board: board, chore: board.chores[item.chore.id] ?? item.chore) }
        // 編輯時刪掉了，這個視窗就沒有意義了
        .onChange(of: model.board?.chores[item.chore.id] == nil) { _, gone in if gone { dismiss() } }
    }
}

private struct DoersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String>
    var board: Board
    var item: Item

    init(board: Board, item: Item) {
        self.board = board; self.item = item
        _selection = State(initialValue: Set(item.doneBys))
    }

    var body: some View {
        SheetForm(title: "「\(item.chore.title)」是誰做的？", confirm: "確定", canConfirm: !board.ordered(selection).isEmpty,
                  onConfirm: { model.setDoers(item.id, board.ordered(selection)) }) {
            Section { PeoplePicker(members: board.memberList, selection: $selection) } footer: {
                Text("可以選好幾位，每人各算一件。")
            }
            if model.item(item.id)?.done == true {
                Button("復原成還沒做") { dismiss(); model.undo(item.id) }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

private struct EarlySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var board: Board

    var body: some View {
        SheetForm(title: "提前做") {
            Section {
                ForEach(Logic.upcoming(board, model.today)) { i in
                    Button { dismiss(); model.pullIn(i.id) } label: {
                        PersonRow(members: board.known(i.assignees), title: i.chore.title,
                                  detail: Text("原定 \(Wording.monthDay(i.occurrence)) \(Wording.weekday(i.occurrence))"))
                    }
                    .tint(.primary)
                }
            } footer: { Text("點一下就會排進今天，由你認領。") }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

/// 日曆裡改「是誰做的」也用同一個視窗
extension View {
    func doersSheet(_ item: Binding<Item?>, board: Board) -> some View {
        sheet(item: item) { DoersSheet(board: board, item: $0) }
    }
}
