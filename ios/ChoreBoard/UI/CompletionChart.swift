import Charts
import SwiftUI

/// 全家每天做完了幾成。淺色的底是那天該做的，沒有底就是那天沒排家事
struct CompletionChart: View {
    var period: RecordsView.Period
    var board: Board
    var today: Day
    @State private var picked: Day?

    var body: some View {
        let r = period.range(today), until = r.until ?? r.from + 7
        let all = (r.from.number..<until.number).map(Day.init(number:))
        let rates = Logic.completion(board, from: r.from, until: until, today: today)
        Section {
            if rates.isEmpty {
                Text("這段時間沒有排家事").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    summary(rates)
                    chart(rates, all)
                }
                .padding(.vertical, 4)
            }
        } header: { Text("每天完成度") } footer: {
            Text("全家合計，點長條看那一天。跳過的不算；延後或晚做的，算在做完的那天。「再做一次」不會多算。")
        }
        .onChange(of: period) { picked = nil }
    }

    /// 點了某一天就顯示那天，不然是整段期間。今天還沒過完，不算進總計
    private func summary(_ rates: [Logic.DayRate]) -> some View {
        let past = rates.filter { $0.day < today }
        let one = rates.first { $0.day == picked } ?? (past.isEmpty ? rates.last : nil)
        let done = one?.done ?? past.map(\.done).reduce(0, +), total = one?.total ?? past.map(\.total).reduce(0, +)
        let name = one.map { $0.day == today ? "今天到目前" : Wording.long($0.day) } ?? period.name(today)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(name)做完 \(Logic.percent(done, total))%").font(.headline)
            Text((one == nil && period.isCurrent ? "到昨天為止，" : "") + "\(total) 件裡做完 \(done) 件").font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(_ rates: [Logic.DayRate], _ all: [Day]) -> some View {
        let week = all.count <= 7
        return Chart(rates) { r in
            BarMark(x: .value("日期", r.day.key), y: .value("該做的", 100), width: .ratio(0.72), stacking: .unstacked)
                .foregroundStyle(Color(.systemGray5)).cornerRadius(week ? 4 : 2)
                .accessibilityHidden(true)
            BarMark(x: .value("日期", r.day.key), y: .value("完成度", Logic.percent(r.done, r.total)), width: .ratio(0.72), stacking: .unstacked)
                .foregroundStyle(Color.accentColor.opacity(picked == nil || picked == r.day ? 1 : 0.4)).cornerRadius(week ? 4 : 2)
                .accessibilityLabel(Wording.long(r.day))
                .accessibilityValue("完成 \(Logic.percent(r.done, r.total))%，\(r.total) 件裡做完 \(r.done) 件")
        }
        .chartXScale(domain: all.map(\.key))
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: all.filter { week || $0.day % 7 == 1 }.map(\.key)) { v in
                AxisValueLabel {
                    if let d = Day(v.as(String.self)) { Text(week ? Wording.weekdays[d.weekday] : "\(d.day)") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { v in
                AxisGridLine()
                AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)%") } }
            }
        }
        // 手指放開後留著選到的那天；點沒有家事的日子就取消
        .chartXSelection(value: Binding { picked?.key } set: { key in
            if let d = Day(key) { picked = rates.contains { $0.day == d } ? d : nil }
        })
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(height: 160)
    }
}
