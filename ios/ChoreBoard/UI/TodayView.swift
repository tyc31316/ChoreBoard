import SwiftUI

struct TodayView: View {
    private enum Sheet: Identifiable {
        case assign(Item), doers(Item), early, presets, newChore, me(Member)
        var id: String {
            switch self {
            case .assign(let i): "assign" + i.id
            case .doers(let i): "doers" + i.id
            case .early: "early"
            case .presets: "presets"
            case .newChore: "new"
            case .me: "me"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    var board: Board

    var body: some View {
        let items = Logic.todayItems(board, model.today)
        NavigationStack {
            Group {
                if board.chores.isEmpty { empty } else { list(items) }
            }
            .navigationTitle(headline(items))
            .toolbar {
                if let me = model.myself {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { sheet = .me(me) } label: { Avatar(member: me, size: 32) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("編輯\(me.name)的資料")
                    }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .assign(let i): AssignSheet(board: board, item: i)
            case .doers(let i): DoersSheet(board: board, item: i)
            case .early: EarlySheet(board: board)
            case .presets: PresetsSheet(board: board)
            case .newChore: ChoreEditor(board: board, chore: nil)
            case .me(let m): MemberEditor(board: board, member: m)
            }
        }
    }

    private func headline(_ items: [Item]) -> String {
        let active = items.filter { !$0.off }, left = active.filter { !$0.done }.count
        return items.isEmpty ? "今天沒有排家事" : left > 0 ? "今天還剩 \(left) 件" : active.isEmpty ? "今天先休息" : "今天的家事都做完了"
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("還沒有家事", systemImage: "house")
        } description: {
            Text("先從常見的家事挑幾樣，或自己新增。")
        } actions: {
            Button("挑選常見家事") { sheet = .presets }.buttonStyle(.borderedProminent)
            Button("自己新增") { sheet = .newChore }
        }
    }

    private func list(_ items: [Item]) -> some View {
        let active = items.filter { !$0.off }, open = active.filter { !$0.done }
        let free = open.filter(\.assignees.isEmpty)
        // 我負責的排在前面
        let claimed = open.filter { !$0.assignees.isEmpty }.stableSorted { mine($0) && !mine($1) }
        let done = items.filter(\.done), off = items.filter(\.off)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(board.familyName)・\(Wording.long(model.today))").foregroundStyle(.secondary)
                    if !active.isEmpty { ProgressBar(items: active) }
                    if !model.store.isShared {
                        Text("試用模式：資料只在這台裝置，家人還看不到。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            Section {
                rows(free, empty: claimed.isEmpty ? "沒有要做的家事" : "都有人認領了")
                if !Logic.upcoming(board, model.today).isEmpty {
                    Button("提前做之後的家事", systemImage: "calendar.badge.plus") { sheet = .early }
                }
            } header: { header("還沒人做", free.count) }
            Section { rows(claimed, empty: "還沒有人認領") } header: { header("已認領", claimed.count) }
            Section { rows(done, empty: "完成的家事會出現在這裡") } header: { header("做完了", done.count) }
            if !off.isEmpty { Section { rows(off, empty: "") } header: { header("今天不做", off.count) } }
        }
        .animation(.default, value: items)
    }

    private func mine(_ i: Item) -> Bool { model.me.map(i.assignees.contains) ?? false }
    private func header(_ title: String, _ n: Int) -> some View { Text("\(title)　\(n)") }

    @ViewBuilder private func rows(_ items: [Item], empty: String) -> some View {
        if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
        ForEach(items) { row($0) }
    }

    private func row(_ i: Item) -> some View {
        let people = i.done ? i.doneBys : i.assignees, who = board.names(people)
        let status = Wording.status(i, board) + [who.isEmpty ? (i.done ? "已完成" : "") : who + (i.done ? "完成" : "")]
        return HStack(spacing: 8) {
            Button { tap(i) } label: {
                PersonRow(members: board.known(people), title: i.chore.title, detail: detailText(overdue: i.overdue, status), struck: i.done)
            }
            .buttonStyle(.plain)
            .disabled(i.off)
            .accessibilityHint(i.done ? "更改是誰做的" : i.off ? "" : "指派給家人")
            actions(i)
        }
        .swipeActions(edge: .leading) {
            if !i.done, !i.off {
                if i.assignees.isEmpty, !i.early { Button("我來做", systemImage: "hand.raised") { claim(i) }.tint(.accentColor) }
                else { Button("完成", systemImage: "checkmark") { model.finish(i.id) }.tint(.green) }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !i.done, !i.off, !i.early { deferButtons(i) }
            if i.done, model.item(i.id)?.done == true { Button("復原", systemImage: "arrow.uturn.backward") { model.undo(i.id) } }
        }
    }

    private func tap(_ i: Item) { sheet = i.done ? .doers(i) : .assign(i) }
    private func claim(_ i: Item) { Task { await model.claim(i.id) } }

    @ViewBuilder private func actions(_ i: Item) -> some View {
        if i.off {
            Button("改回今天做") { model.restore(i.id) }.buttonStyle(.bordered)
        } else if !i.done {
            Menu {
                Button("指派給…", systemImage: "person.2") { sheet = .assign(i) }
                if i.early { Button("不提前做了", systemImage: "calendar.badge.minus") { model.cancelEarly(i.id) } } else { deferButtons(i) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 36, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("「\(i.chore.title)」的其他動作")
            if i.assignees.isEmpty, !i.early {
                Button("我來做") { claim(i) }.buttonStyle(.borderedProminent)
            } else if mine(i) {
                Button("完成") { model.finish(i.id) }.buttonStyle(.borderedProminent)
            } else {
                Button("完成") { model.finish(i.id) }.buttonStyle(.bordered)
            }
        }
    }

    /// 明天本來就有排的話，延後等於跳過，所以只給跳過
    @ViewBuilder private func deferButtons(_ i: Item) -> some View {
        if !i.chore.isOn(model.today + 1) {
            Button("延到明天", systemImage: "moon") { model.snooze(i.id) }.tint(.indigo)
        }
        Button(i.chore.rule == .once ? "跳過，不做了" : "跳過這次", systemImage: "forward.end") { model.skip(i.id) }.tint(.gray)
    }
}

/// 今天的進度，一件一格：綠色做完了，金色有人認領，灰色還沒人做
private struct ProgressBar: View {
    var items: [Item]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { i in
                Capsule().fill(i.done ? Color.green : i.assignees.isEmpty ? Color(.systemGray4) : Color.yellow).frame(height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(items.count) 件裡做完了 \(items.filter(\.done).count) 件")
    }
}

private struct AssignSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String>
    var board: Board
    var item: Item

    init(board: Board, item: Item) {
        self.board = board; self.item = item
        _selection = State(initialValue: Set(item.assignees))
    }

    var body: some View {
        SheetForm(title: "「\(item.chore.title)」今天給誰做？", confirm: "確定", onConfirm: { model.assign(item.id, to: board.ordered(selection)) }) {
            Section { PeoplePicker(members: board.memberList, selection: $selection) } footer: {
                Text("可以選好幾位一起做，完成時每人各算一件。")
            }
            if !item.assignees.isEmpty {
                Button("放回，開放認領") { dismiss(); model.assign(item.id, to: []) }
            }
        }
        .presentationDetents([.medium, .large])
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
    }
}

/// 日曆裡改「是誰做的」也用同一個視窗
extension View {
    func doersSheet(_ item: Binding<Item?>, board: Board) -> some View {
        sheet(item: item) { DoersSheet(board: board, item: $0) }
    }
}
