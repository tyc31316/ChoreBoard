import Foundation

enum Wording {
    static let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
    /// 星期一開頭
    static let weekOrder = [1, 2, 3, 4, 5, 6, 0]

    static func monthDay(_ d: Day) -> String { let v = d.ymd; return "\(v.month)/\(v.day)" }
    /// 不是今年的才加上年份
    static func date(_ d: Day, today: Day) -> String { (d.year == today.year ? "" : "\(d.year)/") + monthDay(d) }
    static func weekday(_ d: Day) -> String { "星期" + weekdays[d.weekday] }
    static func long(_ d: Day) -> String { let v = d.ymd; return "\(v.month)月\(v.day)日 \(weekday(d))" }
    static func ago(_ days: Int) -> String { days == 0 ? "今天" : days == 1 ? "昨天" : "\(days) 天前" }

    static func schedule(_ c: Chore, today: Day) -> String {
        switch c.rule {
        case .daily: return "每天"
        case .weekly: return "每週" + weekOrder.filter(c.days.contains).map { weekdays[$0] }.joined(separator: "、")
        case .monthly:
            if c.every == 1 { return "每月 \(c.monthDay ?? 1) 日" }
            let next = c.isOn(today) ? today : c.nextOccurrence(today)
            return Logic.everyText(c.every) + (next.map { "・下次 " + date($0, today: today) } ?? "")
        case .once: return (c.date.map(monthDay) ?? "") + " 一次"
        }
    }

    static func status(_ i: Item, _ b: Board) -> [String] {
        [
            i.skipped ? "已跳過" : i.snoozed ? "延到明天" : nil,
            i.early ? "提前做，原定 \(monthDay(i.occurrence))" : nil,
        ].compactMap { $0 }
    }
}

struct Preset: Identifiable {
    var title: String
    var rule: Repeat
    var days: [Int] = []
    var id: String { title }

    static let all = [
        Preset(title: "洗碗", rule: .daily), Preset(title: "倒垃圾", rule: .daily),
        Preset(title: "煮晚餐", rule: .daily), Preset(title: "擦餐桌", rule: .daily),
        Preset(title: "洗衣服", rule: .weekly, days: [3, 6]), Preset(title: "晾衣服、摺衣服", rule: .weekly, days: [3, 6]),
        Preset(title: "吸地拖地", rule: .weekly, days: [6]), Preset(title: "刷浴室", rule: .weekly, days: [0]),
        Preset(title: "澆花", rule: .weekly, days: [1, 4]), Preset(title: "採買", rule: .weekly, days: [6]),
    ]

    var chore: Chore { var c = Chore(id: Logic.newCode(), title: title, rule: rule); c.days = days; return c }
}
