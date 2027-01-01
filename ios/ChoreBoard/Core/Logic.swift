import Foundation

// 排程與統計規則，逐條對應網頁版的 public/logic.js。
// LogicParityTests 會拿同一批資料同時跑兩邊，結果必須一樣。

extension Sequence {
    /// 同分時維持原本的順序，和 JavaScript 的 sort 一樣
    func stableSorted(_ before: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            if before(a.element, b.element) { return true }
            if before(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }
}

extension Chore {
    /// 一次性家事只有一筆紀錄；重複家事每個排定日一筆
    func entryID(_ occurrence: Day) -> String { rule == .once ? id : "\(id)_\(occurrence.key)" }

    func isOn(_ day: Day) -> Bool {
        switch rule {
        case .daily: return true
        case .interval: return false // 要看上次哪天做，見 Board.due
        case .weekly: return days.contains(day.weekday)
        case .once: return date == day
        case .monthly:
            // 該月沒有那一天（例如 31 日）就排在月底
            guard let monthDay, day.day == min(monthDay, day.daysInMonth) else { return false }
            guard every > 1, let start else { return true }
            let gap = day.monthIndex - start.monthIndex
            return gap >= 0 && gap % every == 0
        }
    }

    /// 從哪天起算；之前的日子不算漏做
    var startOf: Day? {
        since ?? (createdAt > 0 ? Day(Date(timeIntervalSince1970: createdAt / 1000)) : nil)
    }

    private var span: Int { rule == .monthly ? 31 * every : 31 }

    /// 最近一次排定日（含今天）。每週、每月沒做完會一直留到下一次排定日；每天的不累積
    func currentOccurrence(_ today: Day) -> Day? {
        switch rule {
        case .daily: return today
        case .interval: return nil
        case .once: return date.flatMap { $0 <= today ? $0 : nil }
        case .weekly, .monthly:
            let first = max(startOf ?? today - span, today - span)
            var k = today
            while k >= first { if isOn(k) { return k }; k = k - 1 }
            return nil
        }
    }

    func nextOccurrence(_ today: Day) -> Day? {
        switch rule {
        case .daily, .interval: return nil
        case .once: return date.flatMap { $0 > today ? $0 : nil }
        case .weekly, .monthly: return (1...span).lazy.map { today + $0 }.first(where: isOn)
        }
    }

    /// 兩件家事的排定時間是否一樣
    func samePlan(as other: Chore) -> Bool {
        if rule == .interval { return other.rule == .interval && every == other.every && start == other.start }
        return rule == other.rule && days == other.days && monthDay == other.monthDay && every == other.every
            && (every == 1 || Logic.samePhase(start, other.start, every))
    }
}

/// 家事排定的某一次
struct Slot: Equatable {
    var day: Day
    var id: String
}

extension Board {
    /// 只留某一區或某一件家事，紀錄跟著篩
    func only(area: String?, chore: String?) -> Board {
        guard area != nil || chore != nil else { return self }
        var b = self
        b.chores = chores.filter { (area == nil || ($1.area ?? Logic.noArea) == area) && (chore == nil || $0 == chore) }
        b.entries = entries.filter { e in
            if let c = chores[e.value.choreId] { return b.chores[c.id] != nil }
            return chore == nil && area == Logic.noArea // 已刪除的家事
        }
        return b
    }

    /// 上次做完或跳過是哪天，只看 before 之前的
    func last(_ c: Chore, before: Day? = nil) -> Day? {
        entries.values.lazy.filter { $0.choreId == c.id && ($0.done || $0.skipped) && (before == nil || $0.date < before!) }.map(\.date).max()
    }

    /// 做完後隔幾天的家事，下一次是哪天：從上次做完（或跳過）的那天重新算。
    /// 剛改過天數的，之前的日子不算晚
    func due(_ c: Chore, before: Day? = nil) -> Day? {
        guard let last = last(c, before: before) else { return c.start ?? c.since }
        return max(last + c.every, c.since ?? last)
    }

    /// 還沒做的那一次。id 用上次做完的日子，不用到期日，這樣改天數時認領的人還在，也不會和別次重複
    private func open(_ c: Chore) -> Slot? {
        due(c).map { Slot(day: $0, id: "\(c.id)_" + (last(c).map { "after-\($0.key)" } ?? "first")) }
    }

    /// 最近一次排定的（含今天）
    func current(_ c: Chore, _ today: Day) -> Slot? {
        if c.rule == .interval { return open(c).flatMap { $0.day <= today ? $0 : nil } }
        return c.currentOccurrence(today).map { Slot(day: $0, id: c.entryID($0)) }
    }

    func next(_ c: Chore, _ today: Day) -> Slot? {
        if c.rule == .interval { return open(c).flatMap { $0.day > today ? $0 : nil } }
        return c.nextOccurrence(today).map { Slot(day: $0, id: c.entryID($0)) }
    }

    /// 那天有沒有排；過去的不準，只用來看今天以後
    func planned(_ c: Chore, _ day: Day) -> Slot? {
        if c.rule == .interval { return open(c).flatMap { $0.day == day ? $0 : nil } }
        return c.isOn(day) ? Slot(day: day, id: c.entryID(day)) : nil
    }
}

/// 某件家事在某一天的樣子
struct Item: Identifiable, Equatable {
    var chore: Chore
    var occurrence: Day
    var id: String
    var done = false
    var doneBys: [String] = []
    var assignees: [String] = []
    var early = false
    var snoozed = false
    var skipped = false
    /// 「再做一次」多排的那筆
    var again = false
    /// 「再做一次」是當天的第幾次
    var nth = 1
    /// 晚了幾天
    var overdue = 0
    /// 今天不用做
    var off: Bool { snoozed || skipped }

    init(_ chore: Chore, _ slot: Slot, _ entry: Entry?, _ members: [String: Member], _ today: Day) {
        let occurrence = slot.day
        self.chore = chore
        self.occurrence = occurrence
        id = slot.id
        done = entry?.done ?? false
        doneBys = entry?.doneBys ?? []
        // 成員被移除後，家事回到待認領
        assignees = Logic.currentAssignees(chore, entry).filter { members[$0] != nil }
        early = occurrence > today
        snoozed = !done && entry?.snoozed == today
        skipped = !done && (entry?.skipped ?? false)
        overdue = done ? 0 : max(0, today - occurrence)
    }

    /// 過去某天完成的紀錄
    init(finished entry: Entry, _ chore: Chore?) {
        self.chore = chore ?? Chore(id: entry.choreId, title: Logic.deletedTitle, rule: .once)
        occurrence = entry.date
        id = entry.id
        done = true
        doneBys = entry.doneBys
        assignees = entry.assignees
        again = entry.again
    }

    /// 今天的「再做一次」
    init(again entry: Entry, _ chore: Chore, nth: Int, _ members: [String: Member], _ today: Day) {
        self.init(chore, Slot(day: today, id: entry.id), entry, members, today)
        again = true
        self.nth = nth
    }
}

/// 某件家事某一天做完的紀錄，做幾次都合成一列
struct Finished: Identifiable, Equatable {
    var chore: Chore
    var day: Day
    /// 先做的在前
    var times: [Item]
    var id: String { "\(chore.id)_\(day.key)" }
    /// 每次做的人合起來，不重複
    var people: [String] { times.flatMap(\.doneBys).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
}

struct ChoreStats: Equatable {
    var last: Entry?
    var week = 0
    var month = 0
}

enum Logic {
    static let deletedTitle = "已刪除的家事"

    static func currentAssignees(_ chore: Chore, _ entry: Entry?) -> [String] { entry?.assignees ?? chore.assignees }

    static func samePhase(_ a: Day?, _ b: Day?, _ every: Int) -> Bool {
        guard let a, let b else { return false }
        return (a.monthIndex - b.monthIndex) % every == 0
    }

    /// 可以選的起始月：從日期還沒過的那個月開始，共 every 個（再往後就重複了）
    static func startMonths(monthDay: Int, every: Int, today: Day) -> [Day] {
        let first = min(monthDay, today.daysInMonth) >= today.day ? 0 : 1
        return (0..<every).map { today.addingMonths(first + $0) }
    }

    /// 做完或跳過的留到當天結束，才能復原
    static func todayItems(_ b: Board, _ today: Day) -> [Item] {
        let again = Dictionary(grouping: b.entries.values.filter { $0.date == today && $0.again }, by: \.choreId)
        return b.choreList.flatMap { chore -> [Item] in
            var out: [Item] = []
            func add(_ slot: Slot, _ e: Entry?) {
                if let e, e.skipped || e.done, e.date != today { return }
                out.append(Item(chore, slot, e, b.members, today))
            }
            if chore.rule == .interval {
                // 做完就會排到下一次，所以今天做完的要從紀錄找回來
                let closed = b.entryList.filter { $0.choreId == chore.id && $0.date == today && ($0.done || $0.skipped) && !$0.again }
                for e in closed { add(Slot(day: b.due(chore, before: today) ?? today, id: e.id), e) }
            }
            if out.isEmpty {
                if let current = b.current(chore, today) { add(current, b.entries[current.id]) }
                if let next = b.next(chore, today), let e = b.entries[next.id], e.early { add(next, e) }
            }
            // 做完的照時間排，還沒做的在後面
            let extra = (again[chore.id] ?? []).sorted { ($0.doneAt ?? .infinity, $0.id) < ($1.doneAt ?? .infinity, $1.id) }
            for e in extra { out.append(Item(again: e, chore, nth: out.count + 1, b.members, today)) }
            return out
        }.stableSorted { $0.overdue != $1.overdue ? $0.overdue > $1.overdue : $0.chore.createdAt < $1.chore.createdAt }
    }

    /// 可以提前做的家事：下一次排定日還沒到，而且這一次已經做完或跳過
    static func upcoming(_ b: Board, _ today: Day) -> [Item] {
        b.choreList.compactMap { chore -> Item? in
            guard let next = b.next(chore, today) else { return nil }
            // 今天剛做完，要再做就用「再做一次」
            if chore.rule == .interval, b.last(chore) == today { return nil }
            if let current = b.current(chore, today) {
                let e = b.entries[current.id]
                if !(e?.done ?? false), !(e?.skipped ?? false) { return nil }
            }
            let e = b.entries[next.id]
            return e?.done == true || e?.early == true ? nil : Item(chore, next, e, b.members, today)
        }.stableSorted { $0.occurrence < $1.occurrence }
    }

    static func item(_ id: String, _ b: Board, _ today: Day) -> Item? {
        todayItems(b, today).first { $0.id == id } ?? upcoming(b, today).first { $0.id == id }
    }

    static func headline(_ items: [Item]) -> String {
        let active = items.filter { !$0.off }, left = active.filter { !$0.done }.count
        return items.isEmpty ? "今天沒有排家事" : left > 0 ? "今天還剩 \(left) 件" : active.isEmpty ? "今天先休息" : "今天的家事都做完了"
    }

    /// widget 放不下全部，所以先列我的，再列還沒人做的，最後才是別人的
    static func openItems(_ items: [Item], me: String?) -> [Item] {
        func rank(_ i: Item) -> Int { me.map(i.assignees.contains) == true ? 0 : i.assignees.isEmpty ? 1 : 2 }
        return items.filter { !$0.done && !$0.off }.stableSorted { rank($0) < rank($1) }
    }

    /// 日曆某一天的家事。過去只列完成的（家事可能事後才新增或改過，不能回推當天沒做什麼）；未來列預定的
    static func dayItems(_ b: Board, _ day: Day, _ today: Day) -> [Item] {
        if day < today {
            return b.entryList.filter { $0.done && $0.date == day }
                .stableSorted { ($0.doneAt ?? 0) < ($1.doneAt ?? 0) }
                .map { Item(finished: $0, b.chores[$0.choreId]) }
        }
        if day == today { return todayItems(b, today) }
        // 今天延後的家事，明天會再出現（明天本來就有排的不重複列）
        let moved = day != today + 1 ? [] : todayItems(b, today)
            .filter { $0.snoozed && !$0.skipped && b.planned($0.chore, day) == nil }
            .map { Item($0.chore, Slot(day: $0.occurrence, id: $0.id), b.entries[$0.id], b.members, day) }
        let planned = b.choreList.compactMap { c -> Item? in
            guard let slot = b.planned(c, day) else { return nil }
            let e = b.entries[slot.id]
            if let e, e.done || e.early || e.skipped { return nil }
            return Item(c, slot, e, b.members, day)
        }
        return (planned + moved).stableSorted { $0.chore.createdAt < $1.chore.createdAt }
    }

    // MARK: 紀錄

    /// 完成的紀錄，日期從 from（含）到 until（不含）
    private static func done(_ b: Board, _ from: Day, _ until: Day?) -> [Entry] {
        b.entryList.filter { $0.done && $0.date >= from && (until == nil || $0.date < until!) }
    }

    /// 每位家人做了幾件；一起做的每人各算一件
    static func memberCounts(_ b: Board, from: Day, until: Day? = nil) -> [String: Int] {
        done(b, from, until).flatMap(\.doneBys).reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    /// 每位家人花了幾分鐘，用家事的「大概多久」加總；一起做的每人都算全部的時間。
    /// 沒填時間（或已刪除）的家事不算，untimed 是有幾次
    static func memberMinutes(_ b: Board, from: Day, until: Day? = nil) -> (minutes: [String: Int], untimed: Int) {
        done(b, from, until).reduce(into: (minutes: [:], untimed: 0)) { out, e in
            guard let m = b.chores[e.choreId]?.minutes else { out.untimed += 1; return }
            for id in e.doneBys { out.minutes[id, default: 0] += m }
        }
    }

    struct DayRate: Identifiable, Equatable {
        var day: Day
        var done: Int
        var total: Int
        var id: Day { day }
    }

    /// 沒有全部做完就不會顯示 100
    static func percent(_ done: Int, _ total: Int) -> Int { total == 0 ? 0 : done * 100 / total }

    /// 全家每天該做幾件、做完幾件，只列有排家事的日子，到今天為止。
    /// 沒做的事沒有存下來，所以用現在的排程往回推：
    /// - 做完的算在做完的那天，提前、延後或晚做都一樣；同一天做好幾次只算一件
    /// - 沒做的算在排定的那天，延後過就算在延到的那天；跳過的不算
    /// - 新增或改時間之前、已刪除的家事，只知道做完的，漏掉的不會算進去
    static func completion(_ b: Board, from: Day, until: Day, today: Day) -> [DayRate] {
        var finished: [Day: Set<String>] = [:], missed: [Day: Set<String>] = [:]
        for e in b.entries.values where e.done && e.date >= from && e.date < min(until, today) { finished[e.date, default: []].insert(e.choreId) }
        func miss(_ c: Chore, _ slot: Slot) {
            let e = b.entries[slot.id]
            if let e, e.done || e.skipped { return }
            let day = e?.snoozed.map { max(slot.day, $0 + 1) } ?? slot.day
            // 延到的那天本來就有排的話，那天自己會算
            if day != slot.day, c.isOn(day) { return }
            if day >= from, day < min(until, today) { missed[day, default: []].insert(c.id) }
        }
        for c in b.chores.values {
            switch c.rule {
            case .interval:
                // 只有還沒做的這一次知道到期日
                if let slot = b.current(c, today) { miss(c, slot) }
            case .once:
                if let day = c.date { miss(c, Slot(day: day, id: c.id)) }
            case .daily, .weekly, .monthly:
                // 往前多看一天，才找得到前一天延後過來的
                let first = max(c.startOf ?? from, from - 1)
                for n in first.number..<max(first.number, min(until, today).number) where c.isOn(Day(number: n)) {
                    miss(c, Slot(day: Day(number: n), id: c.entryID(Day(number: n))))
                }
            }
        }
        var out = Set(finished.keys).union(missed.keys).map { day in
            let done = finished[day] ?? []
            return DayRate(day: day, done: done.count, total: done.union(missed[day] ?? []).count)
        }
        if today >= from, today < until {
            let items = todayItems(b, today).filter { !$0.off && !$0.again }
            if !items.isEmpty { out.append(DayRate(day: today, done: items.filter(\.done).count, total: items.count)) }
        }
        return out.sorted { $0.day < $1.day }
    }

    enum Measure { case count, minutes }

    /// 家事沒有選區域時顯示的名稱
    static let noArea = "沒分區"

    /// 某段期間做完的紀錄，member 有給就只看那個人做的
    static func records(_ b: Board, from: Day, until: Day, member: String? = nil) -> [Entry] {
        done(b, from, until).filter { member == nil || $0.doneBys.contains(member!) }
    }

    /// 加總「大概多久」；一起做的只算一次。untimed 是沒填時間的有幾次
    static func minutes(_ b: Board, _ list: [Entry]) -> (total: Int, untimed: Int) {
        let known = list.compactMap { b.chores[$0.choreId]?.minutes }
        return (known.reduce(0, +), list.count - known.count)
    }

    /// 依日期、區域或家事加總，再分成每位家人的份；一起做的平分，加起來才會等於總數。
    /// 不知道是誰做的放在空字串。只看一個人時，那個人算全部
    static func breakdown<K: Hashable>(_ b: Board, _ list: [Entry], _ measure: Measure, member: String?, by key: (Entry) -> K) -> [K: [String: Double]] {
        list.reduce(into: [:]) { out, e in
            let n = measure == .count ? 1 : Double(b.chores[e.choreId]?.minutes ?? 0)
            let known = e.doneBys.filter { b.members[$0] != nil }
            let people = member.map { [$0] } ?? (known.isEmpty ? [""] : known)
            for p in people { out[key(e), default: [:]][p, default: 0] += n / Double(people.count) }
        }
    }

    /// 平均最多件的星期幾。少於兩週、紀錄太少或有兩天一樣多就不說
    static func busiestWeekday(_ list: [Entry], from: Day, until: Day) -> (weekday: Int, mean: Double)? {
        guard until - from >= 14, list.count >= 10 else { return nil }
        var days: [Int: Int] = [:], n: [Int: Int] = [:]
        for d in from.number..<until.number { days[Day(number: d).weekday, default: 0] += 1 }
        for e in list { n[e.date.weekday, default: 0] += 1 }
        let means = days.map { (weekday: $0, mean: Double(n[$0, default: 0]) / Double($1)) }.sorted { $0.mean > $1.mean }
        guard means.count > 1, means[0].mean > means[1].mean else { return nil }
        return means[0]
    }

    /// 幾乎都由同一個人做的家事（至少 4 次、75% 以上），挑次數最多的。本來就指定由那個人負責的不算
    static func soloChore(_ b: Board, _ list: [Entry]) -> (chore: Chore, member: Member, percent: Int)? {
        guard b.members.count > 1 else { return nil }
        var best: (chore: Chore, member: Member, percent: Int)?, most = 3
        for c in b.choreList {
            let times = list.filter { $0.choreId == c.id }
            guard times.count > most else { continue }
            for m in b.memberList where c.assignees != [m.id] {
                let p = percent(times.filter { $0.doneBys.contains(m.id) }.count, times.count)
                if p >= 75, most < times.count { best = (c, m, p); most = times.count }
            }
        }
        return best
    }

    /// 某位家人每項家事各做了幾次，多的在前
    static func choreCounts(_ b: Board, member: String, from: Day, until: Day? = nil) -> [(choreId: String, count: Int)] {
        var order: [String] = [], n: [String: Int] = [:]
        for e in done(b, from, until) where e.doneBys.contains(member) {
            if n[e.choreId] == nil { order.append(e.choreId) }
            n[e.choreId, default: 0] += 1
        }
        return order.map { (choreId: $0, count: n[$0]!) }.stableSorted { $0.count > $1.count }
    }

    /// 某項家事：上次完成的紀錄、這週和這個月各做了幾次（一起做算一次）
    static func choreStats(_ b: Board, _ choreId: String, _ today: Day) -> ChoreStats {
        let list = b.entryList.filter { $0.done && $0.choreId == choreId }
            .stableSorted { $0.date != $1.date ? $0.date > $1.date : ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
        return ChoreStats(last: list.first, week: list.filter { $0.date >= today.weekStart }.count,
                          month: list.filter { $0.date >= today.monthStart }.count)
    }

    /// 某項家事在某個月裡哪幾天做過、各是誰做的
    static func doneDays(_ b: Board, _ choreId: String, month: Day) -> [Day: [String]] {
        var out: [Day: [String]] = [:]
        for e in done(b, month, month.addingMonths(1)) where e.choreId == choreId {
            var ids = out[e.date] ?? []
            for id in e.doneBys where !ids.contains(id) { ids.append(id) }
            out[e.date] = ids
        }
        return out
    }

    /// 按頻率分區：每天、每週、每月、每 2 個月…每一年、每幾天、只有一次
    static func byFrequency(_ chores: [Chore]) -> [(title: String, chores: [Chore])] {
        func rank(_ c: Chore) -> Int {
            switch c.rule { case .daily: 0; case .weekly: 1; case .monthly: 1 + c.every; case .interval: 50; case .once: 99 }
        }
        return Dictionary(grouping: chores, by: rank).sorted { $0.key < $1.key }.map { k, list in
            (title: k == 0 ? "每天" : k == 1 ? "每週" : k == 50 ? "每幾天" : k == 99 ? "只有一次" : everyText(k - 1), chores: list)
        }
    }

    static func everyText(_ n: Int) -> String { n == 1 ? "每月" : n == 6 ? "每半年" : n == 12 ? "每一年" : "每 \(n) 個月" }

    // MARK: 家事分頁

    /// 要列出來的家事。做完的一次性家事留著，隨時可以再做一次，排在還要做的後面；從沒做過就跳過的不用再管
    static func listedChores(_ b: Board, _ today: Day) -> [Chore] {
        let all = b.choreList.filter { c in
            c.rule != .once || b.entries[c.id]?.skipped != true || b.entries.values.contains { $0.choreId == c.id && $0.done }
        }.stableSorted { $0.createdAt < $1.createdAt }
        let resting = Set(all.filter { isResting(b, $0, today) }.map(\.id))
        return all.filter { !resting.contains($0.id) } + all.filter { resting.contains($0.id) }
    }

    /// 一次性家事已經做完或跳過
    static func isClosed(_ b: Board, _ c: Chore) -> Bool {
        guard c.rule == .once, let e = b.entries[c.id] else { return false }
        return e.done || e.skipped
    }

    /// 一次性家事做完了，今天也沒有再排
    static func isResting(_ b: Board, _ c: Chore, _ today: Day) -> Bool {
        isClosed(b, c) && !b.entries.values.contains { $0.choreId == c.id && $0.again && $0.date == today && !$0.done }
    }

    /// 下一次要做是哪天；今天還沒做完的就是今天
    static func nextDay(_ b: Board, _ c: Chore, _ today: Day) -> Day? {
        if let i = todayItems(b, today).first(where: { $0.chore.id == c.id && !$0.done && !$0.skipped }) { return i.snoozed ? today + 1 : today }
        return c.rule == .daily ? today + 1 : b.next(c, today)?.day
    }

    /// 可以挑來做的：今天還沒人認領的（晚了的在前），再來是之後才到期的
    static func pickable(_ b: Board, _ today: Day) -> [Item] {
        todayItems(b, today).filter { !$0.done && !$0.off && !$0.early && $0.assignees.isEmpty } + upcoming(b, today)
    }

    struct Neglected: Identifiable {
        var chore: Chore
        /// 沒有做過的紀錄時是 nil
        var daysAgo: Int?
        var id: String { chore.id }
    }

    /// 排定的兩次之間最多隔幾天
    static func usualGap(_ c: Chore) -> Int? {
        switch c.rule {
        case .daily: return 1
        case .interval: return c.every
        case .weekly:
            let d = c.days.sorted()
            guard let first = d.first else { return nil }
            return zip(d, d.dropFirst() + [first + 7]).map { $1 - $0 }.max()
        case .monthly: return 31 * c.every
        case .once: return nil
        }
    }

    /// 超過平常間隔還沒做的，拖得愈久（和平常比）愈前面。從沒做過的從設定那天起算
    static func neglected(_ b: Board, _ today: Day, limit: Int = 3) -> [Neglected] {
        let last = Dictionary(b.entryList.filter(\.done).map { ($0.choreId, $0.date) }, uniquingKeysWith: max)
        return b.choreList.compactMap { c -> (Neglected, Double)? in
            guard let gap = usualGap(c), let from = last[c.id] ?? (c.rule == .interval ? c.start : nil) ?? c.since else { return nil }
            let days = today - from
            // 每天的家事漏一天很平常，不用提醒
            guard days > max(gap, 2) else { return nil }
            return (Neglected(chore: c, daysAgo: last[c.id].map { today - $0 }), Double(days) / Double(gap))
        }.stableSorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    /// 某段期間做完的家事，一天一組，新的在前。同一天做好幾次的合成一列
    static func finishedDays(_ b: Board, from: Day, until: Day?) -> [(day: Day, chores: [Finished])] {
        Dictionary(grouping: done(b, from, until), by: \.date).sorted { $0.key > $1.key }.map { day, list in
            let latest = list.stableSorted { ($0.doneAt ?? 0) > ($1.doneAt ?? 0) }
            var order: [String] = []
            for e in latest where !order.contains(e.choreId) { order.append(e.choreId) }
            return (day: day, chores: order.map { id in
                let times = list.filter { $0.choreId == id }.stableSorted { ($0.doneAt ?? 0) < ($1.doneAt ?? 0) }.map { Item(finished: $0, b.chores[id]) }
                return Finished(chore: times[0].chore, day: day, times: times)
            })
        }
    }

    static func finished(_ b: Board, on day: Day) -> [Finished] { finishedDays(b, from: day, until: day + 1).first?.chores ?? [] }

    // MARK: 家庭代碼

    private static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    /// 12 碼，用系統的安全亂數產生，也拿來當資料的 id
    static func newCode() -> String { String((0..<12).map { _ in alphabet.randomElement()! }) }

    /// 接受代碼或整條邀請連結
    static func cleanCode(_ text: String) -> String {
        let code = text.components(separatedBy: "#join=")
        return String((code.count > 1 ? code[1] : text).uppercased().unicodeScalars
            .filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
    }

    static func showCode(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }
}

extension Logic {
    /// 家事已經做完，或已經是別人的，就不能認領
    static func canClaim(_ chore: Chore, _ entry: Entry?, by member: String, exists: (String) -> Bool) -> Bool {
        if entry?.done == true { return false }
        let current = currentAssignees(chore, entry)
        return current.contains(member) || !current.contains(where: exists)
    }
}
