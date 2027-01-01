import Charts
import SwiftUI

/// 每天一根長條：完成度，或是件數、時間（顏色是誰做的）。點長條看那一天
struct DailyChart: View {
    var period: RecordsView.Period
    var metric: RecordsView.Metric
    /// 已經照區域和家事篩過
    var board: Board
    var member: String?
    @Environment(AppModel.self) private var model
    @State private var picked: Day?

    private struct Bar: Identifiable {
        var day: Day
        var order: Int
        var value: Double
        var color: Color
        var id: Int { day.number * 100 + order }
    }

    private var range: (from: Day, until: Day) { period.range(model.today) }
    private var days: [Day] { (range.from.number..<range.until.number).map { Day(number: $0) } }

    var body: some View {
        let today = model.today
        VStack(alignment: .leading, spacing: 12) {
            if metric == .rate {
                let rates = Logic.completion(board, from: range.from, until: range.until, today: today)
                if rates.isEmpty { empty } else {
                    title(rateTitle(rates), rateDetail(rates))
                    rateChart(rates)
                }
            } else {
                let list = Logic.records(board, from: range.from, until: range.until, member: member)
                if list.isEmpty { empty } else {
                    title(sumTitle(list), sumDetail(list))
                    sumChart(list)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var empty: some View { Text("這段時間沒有紀錄").foregroundStyle(.secondary) }

    private func title(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(a).font(.headline)
            Text(b).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: 完成度

    private func rateTitle(_ rates: [Logic.DayRate]) -> String {
        if let r = rates.first(where: { $0.day == picked }) { return "\(name(r.day))做完 \(Logic.percent(r.done, r.total))%" }
        let perfect = rates.filter { $0.done == $0.total }.count
        return perfect > 0 ? "有 \(perfect) 天全部做完" : "還沒有全部做完的一天"
    }

    private func rateDetail(_ rates: [Logic.DayRate]) -> String {
        if let r = rates.first(where: { $0.day == picked }) { return "\(r.total) 件裡做完 \(r.done) 件" }
        return "點長條看那一天"
    }

    private func rateChart(_ rates: [Logic.DayRate]) -> some View {
        framed(Chart(rates) { r in
            BarMark(x: .value("日期", r.day.key), y: .value("該做的", 100), width: .ratio(0.72), stacking: .unstacked)
                .foregroundStyle(Color(.systemGray5)).cornerRadius(radius)
                .accessibilityHidden(true)
            BarMark(x: .value("日期", r.day.key), y: .value("完成度", Logic.percent(r.done, r.total)), width: .ratio(0.72), stacking: .unstacked)
                .foregroundStyle(Color.accentColor.opacity(opacity(r.day))).cornerRadius(radius)
                .accessibilityLabel(Wording.long(r.day))
                .accessibilityValue("完成 \(Logic.percent(r.done, r.total))%，\(r.total) 件裡做完 \(r.done) 件")
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { v in
                AxisGridLine()
                AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)%") } }
            }
        })
    }

    // MARK: 件數與時間

    private func text(_ n: Double) -> String { metric == .minutes ? Wording.duration(Int(n.rounded())) : "\(Int(n.rounded())) 件" }

    private func total(_ list: [Entry]) -> Double {
        metric == .minutes ? Double(Logic.minutes(board, list).total) : Double(list.count)
    }

    private func sumTitle(_ list: [Entry]) -> String {
        if let picked { return "\(name(picked))\(text(total(list.filter { $0.date == picked })))" }
        let past = max(1, min(range.until.number, model.today.number + 1) - range.from.number), mean = total(list) / Double(past)
        return "平均每天 " + (metric == .minutes ? text(mean) : mean.formatted(.number.precision(.fractionLength(0...1))) + " 件")
    }

    private func sumDetail(_ list: [Entry]) -> String {
        guard let picked else { return member == nil ? "顏色是誰做的，點長條看那一天" : "點長條看那一天" }
        let day = list.filter { $0.date == picked }
        if let member { return board.members[member]?.name ?? "" }
        return board.memberList.compactMap { m in
            let mine = day.filter { $0.doneBys.contains(m.id) }
            return mine.isEmpty ? nil : "\(m.name) \(text(total(mine)))"
        }.joined(separator: "、")
    }

    private func sumChart(_ list: [Entry]) -> some View {
        let measure = metric.measure, sums = Logic.breakdown(board, list, measure, member: member) { $0.date }
        let top = sums.values.map { $0.values.reduce(0, +) }.max() ?? 0
        // 時間多的時候改用小時當刻度
        let hours = measure == .minutes && top >= 120, unit = hours ? 60.0 : 1.0
        var bars: [Bar] = []
        for (day, parts) in sums {
            for (k, m) in board.memberList.enumerated() {
                if let v = parts[m.id], v > 0 { bars.append(Bar(day: day, order: k, value: v / unit, color: Palette.color(m.color))) }
            }
            if let v = parts[""], v > 0 { bars.append(Bar(day: day, order: 99, value: v / unit, color: Color(.systemGray3))) }
        }
        bars.sort { $0.id < $1.id }
        return framed(Chart(bars) { b in
            BarMark(x: .value("日期", b.day.key), y: .value("數量", b.value), width: .ratio(0.72))
                .foregroundStyle(b.color.opacity(opacity(b.day))).cornerRadius(1)
                .accessibilityLabel(Wording.long(b.day) + (b.order < 99 ? "，\(board.memberList[b.order].name)" : ""))
                .accessibilityValue(text(b.value * unit))
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let n = v.as(Double.self), hours || n == n.rounded() {
                        Text(n.formatted(.number.precision(.fractionLength(0...1))) + (hours ? " 小時" : measure == .minutes ? " 分" : ""))
                    }
                }
            }
        })
    }

    // MARK: 共用

    private var week: Bool { days.count <= 7 }
    private var radius: CGFloat { week ? 4 : 2 }
    private func opacity(_ d: Day) -> Double { picked == nil || picked == d ? 1 : 0.35 }
    private func name(_ d: Day) -> String { d == model.today ? "今天到目前" : "\(Wording.long(d)) " }

    private func framed(_ chart: some View) -> some View {
        let marks = days.enumerated().filter { week || $0.offset % 7 == 0 }.map(\.element.key)
        return chart
            .chartXScale(domain: days.map(\.key))
            .chartXAxis {
                AxisMarks(values: marks) { v in
                    AxisValueLabel {
                        if let key = v.as(String.self), marks.contains(key), let d = Day(key) { Text(week ? Wording.weekdays[d.weekday] : Wording.monthDay(d)) }
                    }
                }
            }
            // 手指放開後留著選到的那天
            .chartXSelection(value: Binding<String?>(get: { picked?.key }, set: { key in
                if let d = Day(key), d <= model.today { picked = d }
            }))
            // 在清單裡，預設的手勢點一下不會選；只接點一下，才不會擋住上下捲動
            .chartGesture { c in SpatialTapGesture().onEnded { c.selectXValue(at: $0.location.x) } }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(height: 170)
    }
}
