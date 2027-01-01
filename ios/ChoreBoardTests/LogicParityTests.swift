import JavaScriptCore
import XCTest
@testable import ChoreBoard

/// 用同一批隨機資料同時跑網頁版的 logic.js 和 Swift 版，結果必須完全一樣
final class LogicParityTests: XCTestCase {
    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
    }

    private func makeContext() throws -> JSContext {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../public/logic.js").standardized
        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { XCTFail("JavaScript: \($1?.toString() ?? "")") }
        js.evaluateScript(try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "export const", with: "const")
            .replacingOccurrences(of: "export function", with: "function"))
        js.evaluateScript("""
        const row = i => [i.eid, i.done, i.doneBys, i.assignees, i.overdue, i.occ ?? null, !!i.early, !!i.snoozed, !!i.skipped];
        const run = (d, today, days, months) => JSON.stringify({
          today: todayItems(d.chores, d.entries, d.members, today).map(row),
          upcoming: upcoming(d.chores, d.entries, d.members, today).map(row),
          days: days.map(k => dayItems(d.chores, d.entries, d.members, k, today).map(row)),
          counts: months.map(m => Object.entries(memberCounts(d.entries, m, addMonths(m, 1))).sort()),
          week: Object.entries(memberCounts(d.entries, weekStart(parseKey(today)))).sort(),
          chores: Object.keys(d.members).map(m => months.map(k => choreCounts(d.entries, m, k, addMonths(k, 1)))),
          stats: Object.keys(d.chores).map(c => { const s = choreStats(d.entries, c, today); return [s.last?.id ?? null, s.week, s.month]; }),
          done: Object.keys(d.chores).map(c => months.map(m => Object.entries(doneDays(d.entries, c, m)).sort())),
          freq: byFreq(Object.values(d.chores)).map(([t, l]) => [t, l.map(c => c.id)]),
          start: [1, 2, 6, 12].map(n => startMonths(31, n, today).concat(startMonths(10, n, today))),
        });
        """)
        return js
    }

    private func json(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    private func makeBoard(_ today: Day, _ r: inout Random) -> (members: [String: Fields], chores: [(String, Fields)], entries: [(String, Fields)]) {
        let members = ["m1", "m2", "m3"], ghosts = members + ["gone"]
        func some(_ r: inout Random) -> [String] { ghosts.filter { _ in Int.random(in: 0..<4, using: &r) == 0 } }
        var chores: [(String, Fields)] = [], entries: [(String, Fields)] = []
        for n in 0..<Int.random(in: 1...12, using: &r) {
            let id = String(format: "c%02d", n), rule = [Repeat.daily, .weekly, .monthly, .once].randomElement(using: &r)! // 網頁版沒有 interval
            var f: Fields = ["id": id, "title": "家事\(n)", "repeat": rule.rawValue, "createdAt": Int.random(in: 1...5, using: &r)]
            if Bool.random(using: &r) { f["assignees"] = some(&r) } else if Bool.random(using: &r) { f["assignee"] = "m1" }
            switch rule {
            case .daily, .interval: break
            case .weekly: f["days"] = (0..<7).filter { _ in Int.random(in: 0..<3, using: &r) == 0 }
            case .monthly:
                f["monthDay"] = Int.random(in: 1...31, using: &r)
                if Bool.random(using: &r) {
                    let every = Int.random(in: 1...12, using: &r)
                    f["every"] = every
                    f["start"] = every > 1 ? today.addingMonths(Int.random(in: -14...11, using: &r)).key : NSNull()
                }
            case .once: f["date"] = (today + Int.random(in: -10...10, using: &r)).key
            }
            f["since"] = Bool.random(using: &r) ? (today - Int.random(in: -3...200, using: &r)).key : NSNull()
            if f["since"] is NSNull, Bool.random(using: &r) {
                f["createdAt"] = Int((today - Int.random(in: 0...60, using: &r)).date.timeIntervalSince1970) * 1000
            }
            chores.append((id, f))
            let chore = Chore(id: id, f)
            var seen: Set<String> = []
            let near = [chore.currentOccurrence(today), chore.nextOccurrence(today)].compactMap { $0 }
            let past = (0..<8).map { _ in today - Int.random(in: 0...80, using: &r) }
            for occurrence in near + near + past where Int.random(in: 0..<3, using: &r) > 0 {
                let eid = chore.entryID(occurrence)
                guard seen.insert(eid).inserted else { continue }
                let on = [today, today, occurrence, today - 1, today - Int.random(in: 0...70, using: &r)].randomElement(using: &r)!
                var e: Fields = ["id": eid, "choreId": id, "date": min(on, today).key, "done": false, "early": occurrence > today && Bool.random(using: &r)]
                if Bool.random(using: &r) { e["assignees"] = some(&r) } else { e["assignee"] = "m2" }
                switch Int.random(in: 0..<5, using: &r) {
                case 0, 1:
                    e["done"] = true; e["doneAt"] = Int.random(in: 1...4, using: &r)
                    if Bool.random(using: &r) { e["doneBys"] = some(&r) } else { e["doneBy"] = "m3" }
                case 2: e["snoozed"] = (today - Int.random(in: 0...1, using: &r)).key
                case 3: e["skipped"] = true
                default: break
                }
                entries.append((eid, e))
            }
        }
        // 已經刪除的家事留下來的紀錄
        entries.append(("zz", ["id": "zz", "choreId": "zz", "date": (today - 1).key, "done": true, "doneBys": ["m1"], "assignees": ["m1"]]))
        entries.sort { ($0.1["date"] as! String, $0.0) < ($1.1["date"] as! String, $1.0) }
        return (Dictionary(uniqueKeysWithValues: members.map { ($0, ["id": $0, "name": $0, "color": ""]) }), chores, entries)
    }

    func testMatchesWebVersion() throws {
        let js = try makeContext()
        var r = Random(state: 20_270_101)
        for round in 0..<400 {
            let today = Day(year: 2024, month: 1, day: 1) + Int.random(in: 0...1500, using: &r)
            let raw = makeBoard(today, &r)
            let b = Board(familyName: "", members: raw.members.reduce(into: [:]) { $0[$1.key] = Member(id: $1.key, $1.value) },
                          chores: raw.chores.reduce(into: [:]) { $0[$1.0] = Chore(id: $1.0, $1.1) },
                          entries: raw.entries.reduce(into: [:]) { $0[$1.0] = Entry(id: $1.0, $1.1) })
            let days = (-40...40).map { today + $0 }, months = (-2...0).map { today.addingMonths($0) }

            func row(_ i: Item, past: Bool = false) -> [Any] {
                [i.id, i.done, i.doneBys, i.assignees, i.overdue, past ? NSNull() : i.occurrence.key as Any, i.early, i.snoozed, i.skipped]
            }
            func pairs(_ d: [String: Int]) -> [[Any]] { d.sorted { $0.key < $1.key }.map { [$0.key, $0.value] } }
            let swift: Fields = [
                "today": Logic.todayItems(b, today).map { row($0) },
                "upcoming": Logic.upcoming(b, today).map { row($0) },
                "days": days.map { d in Logic.dayItems(b, d, today).map { row($0, past: d < today) } },
                "counts": months.map { pairs(Logic.memberCounts(b, from: $0, until: $0.addingMonths(1))) },
                "week": pairs(Logic.memberCounts(b, from: today.weekStart)),
                "chores": b.memberList.map { m in months.map { k in
                    Logic.choreCounts(b, member: m.id, from: k, until: k.addingMonths(1)).map { [$0.choreId, $0.count] as [Any] }
                } },
                "stats": b.choreList.map { c -> [Any] in
                    let s = Logic.choreStats(b, c.id, today)
                    return [orNull(s.last?.id), s.week, s.month]
                },
                "done": b.choreList.map { c in months.map { m in
                    Logic.doneDays(b, c.id, month: m).sorted { $0.key < $1.key }.map { [$0.key.key, $0.value] as [Any] }
                } },
                "freq": Logic.byFrequency(b.choreList).map { [$0.title, $0.chores.map(\.id)] as [Any] },
                "start": [1, 2, 6, 12].map { n in
                    (Logic.startMonths(monthDay: 31, every: n, today: today) + Logic.startMonths(monthDay: 10, every: n, today: today)).map(\.key)
                },
            ]
            func object(_ rows: [(String, Fields)]) throws -> String {
                "{" + (try rows.map { "\"\($0.0)\":" + (try json($0.1)) }).joined(separator: ",") + "}"
            }
            // 物件的鍵要照順序放，結果才能逐項比對
            let members = try object(raw.members.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
            let call = "run({members:\(members),chores:\(try object(raw.chores)),entries:\(try object(raw.entries))},'\(today.key)',\(try json(days.map(\.key))),\(try json(months.map(\.key))))"
            let text = try XCTUnwrap(js.evaluateScript(call)?.toString())
            let web = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? Fields)
            for k in web.keys.sorted() {
                let expected = try json(web[k]!), actual = try json(swift[k]!)
                if expected != actual { return XCTFail("第 \(round) 輪，\(today.key) 的 \(k) 不同\n網頁：\(expected)\nSwift：\(actual)") }
            }
        }
    }

    func testDayMatchesSystemCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        for n in stride(from: -40_000, through: 60_000, by: 7) {
            let date = Date(timeIntervalSince1970: Double(n) * 86_400), c = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            let day = Day(number: n)
            XCTAssertEqual([day.year, day.month, day.day, day.weekday], [c.year!, c.month!, c.day!, c.weekday! - 1])
            XCTAssertEqual(Day(year: day.year, month: day.month, day: day.day), day)
            XCTAssertEqual(Day(day.key), day)
        }
    }

    func testCodes() {
        XCTAssertEqual(Logic.cleanCode("https://x.web.app/#join=ABCDEFGH2345"), "ABCDEFGH2345")
        XCTAssertEqual(Logic.cleanCode(" abcd-efgh 2345 "), "ABCDEFGH2345")
        XCTAssertEqual(Logic.showCode("ABCDEFGH2345"), "ABCD-EFGH-2345")
        XCTAssertEqual(Logic.newCode().count, 12)
    }
}
