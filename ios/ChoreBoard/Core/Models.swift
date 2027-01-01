import Foundation

typealias Fields = [String: Any]

/// 讀寫欄位的小工具。欄位名稱與型別必須和網頁版相同，兩邊共用同一份資料。
private extension Dictionary where Key == String, Value == Any {
    func string(_ k: String) -> String? { self[k] as? String }
    func int(_ k: String) -> Int? { (self[k] as? NSNumber)?.intValue }
    func double(_ k: String) -> Double? { (self[k] as? NSNumber)?.doubleValue }
    func bool(_ k: String) -> Bool { (self[k] as? NSNumber)?.boolValue ?? false }
    /// 可以有好幾位的欄位；舊資料只有單一的 assignee／doneBy
    func people(_ many: String, _ one: String) -> [String] {
        self[many] as? [String] ?? string(one).flatMap { $0.isEmpty ? nil : [$0] } ?? []
    }
}

func orNull(_ value: Any?) -> Any { value ?? NSNull() }

enum Repeat: String, CaseIterable, Identifiable {
    /// interval 是做完後隔幾天再做。網頁版不認得，會當成 once，只看 date
    case daily, weekly, monthly, interval, once
    var id: String { rawValue }
}

struct Member: Identifiable, Equatable {
    var id: String
    var name: String
    var color: String
    /// 大頭貼是小張的 data URL，跟家人資料放一起
    var photo: String?

    init(id: String, name: String, color: String, photo: String? = nil) {
        self.id = id; self.name = name; self.color = color; self.photo = photo
    }

    init(id: String, _ f: Fields) {
        self.init(id: id, name: f.string("name") ?? "", color: f.string("color") ?? "", photo: f.string("photo"))
    }

    var fields: Fields { ["name": name, "color": color, "photo": orNull(photo)] }
}

struct Chore: Identifiable, Equatable {
    var id: String
    var title: String
    var rule: Repeat
    /// 每週家事的星期，0 是星期日
    var days: [Int] = []
    var monthDay: Int?
    /// 每隔幾個月，或做完後隔幾天；舊資料沒有，等於 1
    var every = 1
    /// 隔好幾個月的家事，第一次那個月的 1 號；做完後隔幾天的，第一次要做的那天
    var start: Day?
    /// 一次性家事的日期。做完後隔幾天的家事也存下次的日期，但只給網頁版看，app 用 Board.due 算
    var date: Day?
    /// 新增或改過時間的家事從那天起算，之前的日子不算漏做
    var since: Day?
    var assignees: [String] = []
    /// 區域和大概幾分鐘，都可以不填。網頁版不認得，在網頁版編輯家事時會被清掉
    var area: String?
    var minutes: Int?
    /// 毫秒
    var createdAt: Double = 0

    init(id: String, title: String, rule: Repeat) { self.id = id; self.title = title; self.rule = rule }

    init(id: String, _ f: Fields) {
        self.init(id: id, title: f.string("title") ?? "", rule: f.string("repeat").flatMap(Repeat.init) ?? .once)
        days = (f["days"] as? [NSNumber])?.map(\.intValue) ?? []
        monthDay = f.int("monthDay")
        every = max(1, f.int("every") ?? 1)
        start = Day(f.string("start"))
        date = Day(f.string("date"))
        since = Day(f.string("since"))
        assignees = f.people("assignees", "assignee")
        createdAt = f.double("createdAt") ?? 0
        area = f.string("area"); minutes = f.int("minutes")
    }

    var fields: Fields {
        [
            "since": orNull(since?.key), "title": title, "repeat": rule.rawValue,
            "days": rule == .weekly ? days : [Int](), "monthDay": orNull(monthDay), "every": every,
            "start": orNull(start?.key), "date": orNull(date?.key),
            "assignees": assignees, "assignee": orNull(assignees.first), "createdAt": Int(createdAt),
            "area": orNull(area), "minutes": orNull(minutes),
        ]
    }
}

/// 某件家事某一次的紀錄
struct Entry: Identifiable, Equatable {
    var id: String
    var choreId: String
    var date: Day
    var assignees: [String] = []
    var doneBys: [String] = []
    var done = false
    var doneAt: Double?
    var early = false
    /// 延後只管當天，隔天自動回來
    var snoozed: Day?
    var skipped = false
    /// once 的紀錄不管多久以前都會載入；隔好幾個月或隔幾天的家事也要，不然會忘記上次做過
    var once = false

    init(_ chore: Chore, id: String, date: Day, assignees: [String] = []) {
        self.id = id; choreId = chore.id; self.date = date; self.assignees = assignees
        once = chore.rule == .once || chore.rule == .interval || (chore.rule == .monthly && chore.every > 1)
    }

    init?(id: String, _ f: Fields) {
        guard let choreId = f.string("choreId"), let date = Day(f.string("date")) else { return nil }
        self.id = id; self.choreId = choreId; self.date = date
        assignees = f.people("assignees", "assignee")
        doneBys = f.people("doneBys", "doneBy")
        done = f.bool("done"); doneAt = f.double("doneAt"); early = f.bool("early")
        snoozed = Day(f.string("snoozed")); skipped = f.bool("skipped"); once = f.bool("once")
    }

    mutating func finish(by people: [String]) {
        assignees = people
        doneBys = people
        done = true
        doneAt = Date().timeIntervalSince1970 * 1000
    }

    /// 做完後「再做一次」多排的那筆，只管當天。id 是「家事_日期_亂數」，不會和排定的那次重複；
    /// 網頁版的今天清單不會列出它，但競賽和次數照樣會算進去
    var again: Bool { id.hasPrefix("\(choreId)_\(date.key)_") }

    init(again chore: Chore, on day: Day, assignees: [String]) {
        self.init(chore, id: "\(chore.id)_\(day.key)_\(Logic.newCode())", date: day, assignees: assignees)
    }

    /// 一次性家事的紀錄只有一個 id，改天要再做時，先把做完的這筆改存成別的 id 才不會被蓋掉。
    /// id 是固定算出來的，兩支手機同時按也只會留下一筆
    func archived() -> Entry {
        var e = self
        e.id = "\(choreId)_\(date.key)_\(Int(doneAt ?? 0))"
        return e
    }

    /// assignee／doneBy 只放第一位，給還沒更新的網頁版看
    var fields: Fields {
        [
            "choreId": choreId, "once": once, "date": date.key,
            "assignees": assignees, "assignee": orNull(assignees.first),
            "doneBys": doneBys, "doneBy": orNull(doneBys.first),
            "done": done, "doneAt": orNull(doneAt.map { Int($0) }), "early": early,
            "snoozed": orNull(snoozed?.key), "skipped": skipped,
        ]
    }
}

/// 一個家庭目前的全部資料
struct Board: Equatable {
    var familyName = "我們家"
    var members: [String: Member] = [:]
    var chores: [String: Chore] = [:]
    var entries: [String: Entry] = [:]

    // 字典沒有順序，統一用 id 排，同分時的先後才會固定
    var memberList: [Member] { members.values.sorted { $0.id < $1.id } }
    var choreList: [Chore] { chores.values.sorted { $0.id < $1.id } }
    var entryList: [Entry] { entries.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }

    func known(_ ids: [String]) -> [Member] { ids.compactMap { members[$0] } }
    func names(_ ids: [String]) -> String { known(ids).map(\.name).joined(separator: "、") }
}

extension Board {
    /// 存成檔案時的格式
    init(_ data: Fields) {
        func rows<T>(_ key: String, _ make: (String, Fields) -> T?) -> [String: T] {
            (data[key] as? [String: Fields] ?? [:]).reduce(into: [:]) { $0[$1.key] = make($1.key, $1.value) }
        }
        self.init(familyName: (data["family"] as? Fields)?["name"] as? String ?? "我們家",
                  members: rows("members", Member.init), chores: rows("chores", Chore.init), entries: rows("entries", Entry.init))
    }

    var fields: Fields {
        ["family": ["name": familyName], "members": members.mapValues(\.fields),
         "chores": chores.mapValues(\.fields), "entries": entries.mapValues(\.fields)]
    }
}
