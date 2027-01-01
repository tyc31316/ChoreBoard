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

    /// 加總後的時間，例如「1 小時 20 分」
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m) 分" : m == 0 ? "\(h) 小時" : "\(h) 小時 \(m) 分"
    }

    static func schedule(_ c: Chore, today: Day) -> String {
        switch c.rule {
        case .daily: return "每天"
        case .interval: return "每 \(c.every) 天"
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
            i.again ? "第 \(i.nth) 次" : nil,
            i.skipped ? "已跳過" : i.snoozed ? "延到明天" : nil,
            i.early ? "提前做，原定 \(monthDay(i.occurrence))" : nil,
        ].compactMap { $0 }
    }
}

struct Preset: Identifiable {
    var title: String
    var rule: Repeat
    var days: [Int] = []
    var area: String
    var minutes: Int
    var id: String { title }

    static let all = [
        Preset(title: "洗碗", rule: .daily, area: "廚房", minutes: 15), Preset(title: "倒垃圾", rule: .daily, area: "全家", minutes: 5),
        Preset(title: "煮晚餐", rule: .daily, area: "廚房", minutes: 60), Preset(title: "擦餐桌", rule: .daily, area: "廚房", minutes: 5),
        Preset(title: "洗衣服", rule: .weekly, days: [3, 6], area: "全家", minutes: 15), Preset(title: "晾衣服、摺衣服", rule: .weekly, days: [3, 6], area: "全家", minutes: 15),
        Preset(title: "吸地拖地", rule: .weekly, days: [6], area: "客廳", minutes: 30), Preset(title: "刷浴室", rule: .weekly, days: [0], area: "浴室", minutes: 30),
        Preset(title: "澆花", rule: .weekly, days: [1, 4], area: "院子", minutes: 5), Preset(title: "採買", rule: .weekly, days: [6], area: "外出", minutes: 60),
    ]

    var chore: Chore { var c = Chore(id: Logic.newCode(), title: title, rule: rule); c.days = days; c.area = area; c.minutes = minutes; return c }
}

/// 家事的區域和時間有哪些選項
enum Category {
    static let areas = ["廚房", "客廳", "浴室", "臥室", "院子", "外出", "全家"]
    static let minutes = [5, 15, 30, 60]
    static func time(_ m: Int) -> String { m == 60 ? "1 小時" : "\(m) 分" }

    private static let hints: [(String, [String])] = [
        ("浴室", ["浴", "廁", "馬桶"]), ("臥室", ["床", "被", "臥"]), ("院子", ["花", "草", "植物", "院子"]),
        ("廚房", ["碗", "廚", "煮", "餐", "冰箱", "飯"]), ("客廳", ["地", "沙發", "冷氣", "客廳"]), ("全家", ["垃圾", "回收", "衣"]), ("外出", ["買"]),
    ]

    /// 從名稱猜區域和時間，只當作預設的選擇，由使用者確認後才存
    static func guess(_ chore: Chore) -> Chore {
        var c = chore
        let same = Preset.all.first { $0.title == c.title }
        c.area = c.area ?? same?.area ?? hints.first { $0.1.contains { c.title.contains($0) } }?.0
        c.minutes = c.minutes ?? same?.minutes
        return c
    }
}
