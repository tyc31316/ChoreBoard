import Foundation

/// 一個日子，不含時間與時區。存進資料庫的格式是 "2026-12-05"，和網頁版相同。
/// 內部用整數天數計算，一律是西元，不受手機曆法設定影響。
struct Day: Hashable, Comparable, Identifiable {
    /// 從 1970-01-01 起算的天數
    let number: Int

    var id: Int { number }

    init(number: Int) { self.number = number }

    /// 月份可以超出 1...12，會自動進位；日期同理。
    init(year: Int, month: Int, day: Int) {
        let m0 = year * 12 + month - 1
        let y = Day.floorDiv(m0, 12), m = m0 - y * 12 + 1
        // Howard Hinnant 的 days_from_civil
        let yy = m <= 2 ? y - 1 : y
        let era = Day.floorDiv(yy, 400), yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        number = era * 146_097 + doe - 719_468 + day - 1
    }

    init?(_ key: String?) {
        guard let parts = key?.split(separator: "-").map({ Int($0) }), parts.count == 3,
              let y = parts[0], let m = parts[1], let d = parts[2] else { return nil }
        self.init(year: y, month: m, day: d)
    }

    init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    static var today: Day { Day(Date()) }

    var ymd: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = Day.floorDiv(z, 146_097), doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    var year: Int { ymd.year }
    var month: Int { ymd.month }
    var day: Int { ymd.day }
    /// 0 是星期日，和 JavaScript 的 getDay() 相同
    var weekday: Int { let r = (number + 4) % 7; return r < 0 ? r + 7 : r }

    var key: String { let v = ymd; return String(format: "%04d-%02d-%02d", v.year, v.month, v.day) }

    /// 星期一是一週的第一天
    var weekStart: Day { self - (weekday + 6) % 7 }
    var monthStart: Day { let v = ymd; return Day(year: v.year, month: v.month, day: 1) }
    /// n 個月後那個月的 1 號
    func addingMonths(_ n: Int) -> Day { let v = ymd; return Day(year: v.year, month: v.month + n, day: 1) }
    var monthIndex: Int { let v = ymd; return v.year * 12 + v.month }
    var daysInMonth: Int { addingMonths(1).number - monthStart.number }

    /// 當地時間的中午，只給日期選擇器使用（避開日光節約時間的邊界）
    var date: Date {
        let v = ymd
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: v.year, month: v.month, day: v.day, hour: 12))!
    }

    static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    static func + (a: Day, n: Int) -> Day { Day(number: a.number + n) }
    static func - (a: Day, n: Int) -> Day { Day(number: a.number - n) }
    static func - (a: Day, b: Day) -> Int { a.number - b.number }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
}
