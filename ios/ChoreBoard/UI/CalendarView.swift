import SwiftUI

struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @State private var selected = Day.today
    @State private var month = Day.today.monthStart
    @State private var doers: Item?
    var board: Board

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // 紀錄只載入到兩個月前
                    MonthCalendar(range: model.today.addingMonths(-2)...model.today.addingMonths(61) - 1, dots: dots, selection: $selected) { m in
                        month = m
                        if selected.monthStart != m { selected = m == model.today.monthStart ? model.today : m }
                    }
                } footer: { Text("圓點是每天以外的家事，顏色代表負責的人，空心是還沒人認領。") }
                Section(Wording.long(selected) + (selected == model.today ? "（今天）" : "")) {
                    let items = Logic.dayItems(board, selected, model.today)
                    if items.isEmpty {
                        Text(selected < model.today ? "這天沒有完成的家事" : "這天沒有排家事").foregroundStyle(.secondary)
                    }
                    ForEach(items, content: row)
                }
            }
            .navigationTitle("日曆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if selected != model.today { Button("今天") { selected = model.today } }
            }
        }
        .doersSheet($doers, board: board)
        .onChange(of: model.today) { selected = model.today }
    }

    /// 前後多算一個月，滑動換月時圓點就已經在了。每天的家事天天都有，不畫點
    private var dots: [Day: [MonthCalendar.Dot]] {
        let first = max(month.addingMonths(-1), model.today.addingMonths(-2)), last = month.addingMonths(2)
        return (first.number..<last.number).reduce(into: [:]) { out, n in
            let day = Day(number: n)
            let list = Logic.dayItems(board, day, model.today).filter { $0.chore.rule != .daily }
            if !list.isEmpty {
                out[day] = list.map { i in board.known(i.done ? i.doneBys : i.assignees).map { Palette.uiColor($0.color) } }
            }
        }
    }

    @ViewBuilder private func row(_ i: Item) -> some View {
        let people = i.done ? i.doneBys : i.assignees, who = board.names(people)
        let text = detailText(overdue: i.overdue, Wording.status(i, board) + [i.done ? (who.isEmpty ? "已" : who) + "完成" : who.isEmpty ? "開放認領" : who])
        let content = PersonRow(members: board.known(people), title: i.chore.title, detail: text, struck: i.done)
        if i.done {
            Button { doers = i } label: { content }.buttonStyle(.plain).accessibilityHint("更改是誰做的")
        } else {
            content
        }
    }
}
