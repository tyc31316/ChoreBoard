import XCTest
@testable import ChoreBoard

/// 從使用者的動作一路走到存檔，再讀回來檢查
@MainActor final class AppModelTests: XCTestCase {
    private var model: AppModel!
    private var defaults: UserDefaults!
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var me: String { model.me! }
    private var today: Day { model.today }

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "test")!
        defaults.removePersistentDomain(forName: "test")
        model = AppModel(store: LocalStore(folder: folder), defaults: defaults)
        await model.start()
        await model.createFamily("陳家")
        model.save(Member(id: "me", name: "媽媽", color: Palette.stored[0]), asMe: true)
        model.save(Member(id: "dad", name: "爸爸", color: Palette.stored[1]), asMe: false)
    }

    private func add(_ rule: Repeat, _ edit: (inout Chore) -> Void = { _ in }) -> Chore {
        var c = Chore(id: Logic.newCode(), title: "洗碗", rule: rule)
        edit(&c)
        model.save(c)
        return model.board!.chores[c.id]!
    }

    private func entry(_ id: String) -> Entry? { model.board?.entries[id] }

    func testClaimFinishUndo() async {
        let id = add(.daily).entryID(today)
        await model.claim(id)
        XCTAssertEqual(entry(id)?.assignees, [me])
        model.finish(id)
        XCTAssertEqual(entry(id)?.done, true)
        XCTAssertEqual(entry(id)?.doneBys, [me])
        model.setDoers(id, ["dad", "me"])
        XCTAssertEqual(entry(id)?.doneBys, ["dad", "me"])
        XCTAssertNotNil(entry(id)?.doneAt)
        model.undo(id)
        XCTAssertEqual(entry(id)?.done, false)
        XCTAssertEqual(entry(id)?.assignees, [me])
    }

    func testDoAgain() async {
        let c = add(.daily), id = c.entryID(today)
        model.doAgain(id, by: [me])
        XCTAssertEqual(model.board?.entries.count, 0) // 還沒做完不能再做一次
        model.finish(id, by: ["dad"])
        func items() -> [Item] { Logic.todayItems(model.board!, today) }
        func times() -> [[String]] { Logic.finished(model.board!, on: today).first?.times.map(\.doneBys) ?? [] }

        // 加入、換人、取消
        model.doAgain(id, by: [me])
        var extra = items()[1]
        XCTAssertEqual([extra.nth, items().count], [2, 2])
        XCTAssertEqual(Logic.openItems(items(), me: me).map(\.id), [extra.id])
        XCTAssertEqual(Logic.headline(items()), "今天還剩 1 件")
        XCTAssertEqual(times(), [["dad"]]) // 還沒做完不算
        model.assign(extra.id, to: [])
        XCTAssertEqual(items()[1].assignees, [])
        await model.claim(extra.id)
        XCTAssertEqual(items()[1].assignees, [me])
        model.cancelAgain(extra.id)
        XCTAssertEqual(items().map(\.id), [id])

        // 做完後合成一列，競賽和次數都算
        model.doAgain(id, by: [me])
        extra = items()[1]
        model.finish(extra.id)
        XCTAssertEqual(entry(extra.id)?.again, true)
        XCTAssertEqual(Logic.finished(model.board!, on: today).count, 1)
        XCTAssertEqual(times(), [["dad"], [me]])
        XCTAssertEqual(Logic.memberCounts(model.board!, from: today), ["dad": 1, me: 1])
        XCTAssertEqual(Logic.choreStats(model.board!, c.id, today).week, 2)

        // 刪掉第一次，由第二次補上，家事不會變回還沒做
        model.removeTime(id)
        XCTAssertEqual(times(), [[me]])
        XCTAssertEqual(items().map(\.id), [id])
        model.removeTime(id) // 只剩一次時只能復原
        XCTAssertEqual(entry(id)?.done, true)

        // 一次性家事也可以；沒做的隔天就不見
        let once = add(.once) { $0.date = .today }
        model.finish(once.id)
        model.doAgain(once.id, by: [])
        XCTAssertEqual(items().filter { $0.chore.id == once.id }.map(\.nth), [1, 2])
        XCTAssertTrue(Logic.todayItems(model.board!, today + 1).allSatisfy { !$0.again })
    }

    func testCannotClaimWhatSomeoneElseHas() async {
        let id = add(.daily).entryID(today)
        model.assign(id, to: ["dad"])
        await model.claim(id)
        XCTAssertEqual(entry(id)?.assignees, ["dad"])
        XCTAssertEqual(model.toast?.text, "這件剛剛被別人認領了")
        // 對方被移除後就能認領
        model.delete(model.board!.members["dad"]!)
        await model.claim(id)
        XCTAssertEqual(entry(id)?.assignees, [me])
    }

    func testSnoozeSkipRestore() {
        let c = add(.once) { $0.date = .today }, id = c.id
        model.snooze(id)
        XCTAssertEqual(model.item(id)?.snoozed, true)
        XCTAssertEqual(Logic.dayItems(model.board!, today + 1, today).map(\.id), [id])
        model.restore(id)
        XCTAssertEqual(model.item(id)?.off, false)
        model.skip(id)
        XCTAssertEqual(model.item(id)?.skipped, true)
    }

    func testPullInEarly() async {
        let c = add(.weekly) { $0.days = [(self.today + 2).weekday]; $0.assignees = ["dad"] }
        let id = c.entryID(today + 2)
        XCTAssertEqual(Logic.upcoming(model.board!, today).map(\.id), [id])
        await model.take([id])
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.id), [id])
        XCTAssertEqual(entry(id)?.assignees, [me])
        model.cancelEarly(id)
        XCTAssertNil(entry(id))
    }

    func testChangingScheduleRestartsIt() {
        var c = add(.weekly) { $0.days = [1]; $0.createdAt = 1 }
        XCTAssertEqual(c.since, today)
        // 只改名字不影響起算日
        c.since = today - 30
        model.delete(c)
        let store = model.store
        store.apply(.save(c), in: model.code!) { XCTFail("\($0)") }
        var renamed = c
        renamed.title = "掃地"; renamed.since = nil
        model.save(renamed)
        XCTAssertEqual(model.board!.chores[c.id]?.since, today - 30)
        renamed.days = [2]
        model.save(renamed)
        XCTAssertEqual(model.board!.chores[c.id]?.since, today)
    }

    func testRemembersFamilyAfterRelaunch() async {
        _ = add(.daily)
        let again = AppModel(store: LocalStore(folder: folder), defaults: defaults)
        await again.start()
        XCTAssertEqual(again.myself?.name, "媽媽")
        XCTAssertEqual(again.board, model.board)
        again.leave()
        XCTAssertNil(again.code)
        let wrong = await again.join("ABCDEFGH2345")
        XCTAssertEqual(wrong, "找不到這個家庭，請確認代碼")
        let ok = await again.join("x/#join=" + model.code!)
        XCTAssertNil(ok)
        XCTAssertEqual(again.board?.familyName, "陳家")
    }

    func testCropStaysInsideThePhoto() {
        var crop = Crop(size: CGSize(width: 400, height: 200))
        crop.move(to: CGPoint(x: -50, y: 900), zoom: 1)
        XCTAssertEqual(crop.rect, CGRect(x: 0, y: 0, width: 200, height: 200))
        crop.move(to: CGPoint(x: 390, y: 10), zoom: 9)
        XCTAssertEqual(crop.rect, CGRect(x: 350, y: 0, width: 50, height: 50))
        // 右半邊是藍色：裁到右邊就只剩藍色
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).image {
            UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            UIColor.blue.setFill(); $0.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        }
        let ready = Crop.prepare(image)
        var right = Crop(size: ready.size)
        right.move(to: CGPoint(x: ready.size.width, y: 0), zoom: 1)
        let out = right.render(ready)
        XCTAssertEqual(out.size, CGSize(width: 192, height: 192))
        XCTAssertNotNil(Photo.image(Photo.dataURL(out)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(out.cgImage!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertLessThan(pixel[0], 30)
        XCTAssertGreaterThan(pixel[2], 200)
    }

    func testTakeSeveral() async {
        let now = add(.daily), later = add(.once) { $0.date = .today + 3 }
        XCTAssertEqual(Logic.pickable(model.board!, today).map(\.chore.id), [now.id, later.id])
        await model.take([now.entryID(today), later.id])
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.assignees), [[me], [me]])
        XCTAssertEqual(entry(later.id)?.early, true)
        XCTAssertTrue(Logic.pickable(model.board!, today).isEmpty)
    }

    func testIntervalCountsFromTheDayItWasDone() async {
        let c = add(.interval) { $0.every = 10; $0.start = .today }, store = model.store
        func chore() -> Chore { model.board!.chores[c.id]! }
        func open(_ day: Day) -> Item? { Logic.todayItems(model.board!, day).first { !$0.done } }
        XCTAssertEqual(chore().date, today)
        let first = open(today)!.id
        // 晚三天才做：從做的那天重新算，不是從到期那天
        XCTAssertEqual(open(today + 3)?.overdue, 3)
        await model.claim(first)
        model.finish(first)
        XCTAssertEqual(entry(first)?.once, true)
        XCTAssertEqual(Logic.nextDay(model.board!, chore(), today), today + 10)
        XCTAssertEqual(chore().date, today + 10) // 網頁版看的
        XCTAssertEqual(model.toast?.text, "「洗碗」完成了，下次 \(Wording.date(today + 10, today: today))")
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.id), [first]) // 還能復原
        XCTAssertTrue(Logic.upcoming(model.board!, today).isEmpty)
        XCTAssertEqual(Logic.dayItems(model.board!, today + 10, today).count, 1)
        XCTAssertTrue(Logic.todayItems(model.board!, today + 9).isEmpty)
        XCTAssertEqual(open(today + 12)?.overdue, 2)

        // 再做一次不影響下次的日期
        model.doAgain(first, by: [me])
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.nth), [1, 2])
        model.cancelAgain(open(today)!.id)

        model.undo(first)
        XCTAssertEqual(open(today)?.id, first)
        XCTAssertEqual(chore().date, today)
        model.skip(first)
        XCTAssertEqual(Logic.nextDay(model.board!, chore(), today), today + 10)
        model.restore(first)
        XCTAssertEqual(open(today)?.id, first)

        // 上次是四天前：可以提前做，做完從今天算；復原就回到原本的日期
        var e = Entry(c, id: first, date: today - 4)
        e.finish(by: ["dad"])
        store.apply(.save(e), in: model.code!) { XCTFail("\($0)") }
        let next = Logic.upcoming(model.board!, today)[0]
        XCTAssertEqual(next.occurrence, today + 6)
        await model.take([next.id])
        XCTAssertEqual(open(today)?.early, true)
        model.finish(next.id)
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.occurrence), [today + 6])
        XCTAssertEqual(chore().date, today + 10)
        model.undo(next.id)
        XCTAssertEqual(chore().date, today + 6)

        // 改天數：認領的人還在；改短了不會一下子變成晚很多天
        var shorter = chore()
        shorter.every = 2
        model.save(shorter)
        XCTAssertEqual(open(today)?.id, next.id)
        XCTAssertEqual(open(today)?.overdue, 0)
        XCTAssertEqual(open(today)?.assignees, [me])
        // 只改名字不重算
        var renamed = chore()
        renamed.title = "澆花"; renamed.since = nil
        model.save(renamed)
        XCTAssertEqual(chore().since, today)
        XCTAssertEqual(chore().every, 2)
    }

    func testFinishedOnceCanBeDoneAgainAnyDay() {
        let c = add(.once) { $0.date = .today - 9; $0.assignees = ["dad"] }, skipped = add(.once) { $0.date = .today }
        func chore() -> Chore { model.board!.chores[c.id]! }
        func listed() -> [String] { Logic.listedChores(model.board!, today).map(\.id) }
        model.skip(skipped.id)
        XCTAssertEqual(listed(), [c.id]) // 從沒做過就跳過的不留
        model.doAgain(chore(), by: [me])
        XCTAssertNil(entry(c.id)) // 還沒做完不能再做一次

        // 五天前做完
        var e = Entry(c, id: c.id, date: today - 5)
        e.finish(by: ["dad"])
        model.store.apply(.save(e), in: model.code!) { XCTFail("\($0)") }
        XCTAssertEqual(listed(), [c.id])
        XCTAssertTrue(Logic.isResting(model.board!, chore(), today))
        model.doAgain(chore(), by: [me])
        XCTAssertFalse(Logic.isResting(model.board!, chore(), today))
        XCTAssertEqual(chore().date, today)
        XCTAssertEqual(model.item(c.id)?.assignees, [me])
        XCTAssertEqual(model.item(c.id)?.overdue, 0)
        XCTAssertEqual(Logic.finished(model.board!, on: today - 5).map(\.people), [["dad"]]) // 以前的紀錄還在
        model.finish(c.id)
        XCTAssertEqual(Logic.memberCounts(model.board!, from: today - 9), ["dad": 1, me: 1])

        // 今天才做完的，照原本的「再做一次」
        model.doAgain(chore(), by: [])
        XCTAssertEqual(Logic.todayItems(model.board!, today).filter { $0.chore.id == c.id }.map(\.nth), [1, 2])
        model.cancelAgain(Logic.todayItems(model.board!, today).first { $0.again }!.id)

        // 改日期也算再做一次；跳過了還是留著
        var moved = chore()
        moved.date = today + 3
        model.save(moved)
        XCTAssertEqual(Logic.nextDay(model.board!, chore(), today), today + 3)
        XCTAssertEqual(Logic.memberCounts(model.board!, from: today - 9), ["dad": 1, me: 1])
        moved.date = today
        model.save(moved)
        model.skip(c.id)
        XCTAssertTrue(Logic.isResting(model.board!, chore(), today))
        XCTAssertEqual(listed(), [c.id])
    }

    func testSwitchingToInterval() {
        // 原本每天做、今天做完了，改成每 5 天：從今天算
        var c = add(.daily)
        model.finish(c.entryID(today))
        c.rule = .interval; c.every = 5; c.start = today
        model.save(c)
        XCTAssertEqual(Logic.nextDay(model.board!, model.board!.chores[c.id]!, today), today + 5)
        XCTAssertEqual(Logic.todayItems(model.board!, today).map(\.done), [true])
        let later = Logic.todayItems(model.board!, today + 5)
        XCTAssertEqual(later.map(\.done), [false])
        XCTAssertEqual(later.map(\.overdue), [0])
    }

    func testClassifyKeepsPlan() {
        var c = add(.weekly) { $0.days = [1]; $0.since = .today - 9 }
        let since = c.since
        c.area = "廚房"; c.minutes = 15
        model.classify([c])
        XCTAssertEqual(model.board?.chores[c.id]?.area, "廚房")
        XCTAssertEqual(model.board?.chores[c.id]?.minutes, 15)
        XCTAssertEqual(model.board?.chores[c.id]?.since, since)
    }

    func testNeglected() {
        func board(_ rule: Repeat, days: [Int] = [], every: Int = 1, last: Int?) -> Board {
            var b = Board(), c = Chore(id: "c", title: "x", rule: rule)
            c.days = days; c.every = every; c.since = today - 200
            b.chores["c"] = c
            if let last { var e = Entry(c, id: "e", date: today - last); e.finish(by: []); b.entries["e"] = e }
            return b
        }
        XCTAssertEqual(Logic.neglected(board(.weekly, days: [1], last: 7), today).count, 0)
        XCTAssertEqual(Logic.neglected(board(.weekly, days: [1], last: 8), today).first?.daysAgo, 8)
        XCTAssertEqual(Logic.neglected(board(.weekly, days: [1, 4], last: 5), today).count, 1)
        XCTAssertEqual(Logic.neglected(board(.daily, last: 2), today).count, 0)
        XCTAssertEqual(Logic.neglected(board(.interval, every: 10, last: 10), today).count, 0)
        XCTAssertEqual(Logic.neglected(board(.interval, every: 10, last: 11), today).count, 1)
        XCTAssertEqual(Logic.neglected(board(.monthly, every: 2, last: 62), today).count, 0)
        XCTAssertEqual(Logic.neglected(board(.monthly, every: 2, last: 73), today).count, 1)
        XCTAssertNil(Logic.neglected(board(.monthly, last: nil), today).first?.daysAgo)
    }

    func testMemberMinutes() {
        let long = add(.daily) { $0.minutes = 60 }, short = add(.daily) { $0.minutes = 5 }, untimed = add(.daily)
        model.finish(long.entryID(today), by: ["dad"])
        model.finish(short.entryID(today), by: ["dad", me])
        model.finish(untimed.entryID(today), by: [me])
        let r = Logic.memberMinutes(model.board!, from: today)
        XCTAssertEqual(r.minutes, ["dad": 65, me: 5])
        XCTAssertEqual(r.untimed, 1)
        XCTAssertEqual([0, 45, 60, 80].map(Wording.duration), ["0 分", "45 分", "1 小時", "1 小時 20 分"])
    }

    func testCompletion() {
        func chore(_ id: String, _ rule: Repeat, _ edit: (inout Chore) -> Void = { _ in }) -> Chore {
            var c = Chore(id: id, title: id, rule: rule)
            c.since = today - 5
            edit(&c)
            return c
        }
        func rates(_ chores: [Chore], _ edit: (inout Board) -> Void = { _ in }) -> [String] {
            var b = Board()
            for c in chores { b.chores[c.id] = c }
            edit(&b)
            return Logic.completion(b, from: today - 3, until: today + 7, today: today).map { "\(today - $0.day):\($0.done)/\($0.total)" }
        }
        func entry(_ c: Chore, _ id: String, _ ago: Int, done: Bool = true) -> Entry {
            var e = Entry(c, id: id, date: today - ago); e.done = done
            return e
        }
        let daily = chore("d", .daily)
        // 做完、再做一次只算一件、跳過、漏掉
        XCTAssertEqual(rates([daily]) { b in
            b.entries["a"] = entry(daily, daily.entryID(today - 3), 3)
            b.entries["a2"] = entry(daily, "d_\((self.today - 3).key)_x", 3)
            var skip = entry(daily, daily.entryID(self.today - 2), 2, done: false); skip.skipped = true
            b.entries[skip.id] = skip
            b.entries = Dictionary(uniqueKeysWithValues: b.entries.values.map { ($0.id, $0) })
        }, ["3:1/1", "1:0/1", "0:0/1"])
        // 新增之前的日子不算
        XCTAssertEqual(rates([chore("n", .daily) { $0.since = self.today - 1 }]), ["1:0/1", "0:0/1"])
        // 晚做的算在做完的那天
        let once = chore("o", .once) { $0.date = self.today - 3 }
        XCTAssertEqual(rates([once]) { $0.entries["o"] = entry(once, "o", 1) }, ["1:1/1"])
        // 延後了還是沒做，算在延到的那天；今天的清單也還有它
        XCTAssertEqual(rates([once]) { b in
            var e = entry(once, "o", 3, done: false); e.snoozed = self.today - 3
            b.entries["o"] = e
        }, ["2:0/1", "0:0/1"])
        // 每幾天的家事，到期沒做
        let interval = chore("i", .interval) { $0.every = 2; $0.start = self.today - 2 }
        XCTAssertEqual(rates([interval]), ["2:0/1", "0:0/1"])
        XCTAssertEqual(Logic.percent(199, 200), 99)
    }

    func testRecordFilters() {
        let kitchen = add(.daily) { $0.area = "廚房"; $0.minutes = 20 }, other = add(.daily)
        model.finish(kitchen.entryID(today), by: ["dad", me])
        model.finish(other.entryID(today), by: [me])
        let b = model.board!
        func list(_ b: Board, _ member: String? = nil) -> [Entry] { Logic.records(b, from: today - 6, until: today + 1, member: member) }
        XCTAssertEqual(list(b).count, 2)
        XCTAssertEqual(list(b, "dad").count, 1)
        // 一起做的平分，加起來等於總數；只看一個人時算全部
        XCTAssertEqual(Logic.breakdown(b, list(b), .count, member: nil) { $0.date }, [today: ["dad": 0.5, me: 1.5]])
        XCTAssertEqual(Logic.breakdown(b, list(b, "dad"), .minutes, member: "dad") { $0.choreId }, [kitchen.id: ["dad": 20]])
        XCTAssertEqual(Logic.minutes(b, list(b)).total, 20)
        XCTAssertEqual(Logic.minutes(b, list(b)).untimed, 1)
        XCTAssertEqual(list(b.only(area: "廚房", chore: nil)).map(\.choreId), [kitchen.id])
        XCTAssertEqual(list(b.only(area: Logic.noArea, chore: nil)).map(\.choreId), [other.id])
        XCTAssertEqual(list(b.only(area: nil, chore: other.id)).map(\.choreId), [other.id])
    }

    func testRecordPeriods() {
        typealias P = RecordsView.Period
        func day(_ m: Int, _ d: Int) -> Day { Day(year: 2027, month: m, day: d) }
        XCTAssertEqual(P.days(7).range(day(3, 10)).from, day(3, 4))
        XCTAssertEqual(P.days(7).previous(day(3, 10))?.from, day(2, 25))
        XCTAssertEqual(P.days(7).previous(day(3, 10))?.until, day(3, 4))
        // 3/1 往前兩個 30 天，剛好還在已載入的範圍
        XCTAssertEqual(P.days(30).previous(day(3, 1))?.from, day(1, 1))
        XCTAssertEqual(P.month(0).previous(day(3, 10))?.until, day(2, 11))
        XCTAssertEqual(P.month(0).previous(day(3, 31))?.until, day(3, 1))
        XCTAssertNil(P.month(-2).previous(day(3, 10)))
    }

    func testFindings() {
        var b = Board()
        for id in ["a", "b"] { b.members[id] = Member(id: id, name: id, color: "") }
        let c = Chore(id: "c", title: "x", rule: .daily)
        b.chores["c"] = c
        for n in 0..<14 {
            var e = Entry(c, id: "e\(n)", date: today - n)
            e.finish(by: [n < 2 ? "b" : "a"])
            b.entries[e.id] = e
        }
        var extra = Entry(c, id: "x", date: today); extra.finish(by: ["a"]); b.entries["x"] = extra
        let list = Logic.records(b, from: today - 13, until: today + 1)
        XCTAssertEqual(Logic.busiestWeekday(list, from: today - 13, until: today + 1)?.weekday, today.weekday)
        XCTAssertNil(Logic.busiestWeekday(list, from: today - 6, until: today + 1))
        XCTAssertEqual(Logic.soloChore(b, list)?.member.id, "a")
        XCTAssertEqual(Logic.soloChore(b, list)?.percent, 86)
        b.chores["c"]!.assignees = ["a"]
        XCTAssertNil(Logic.soloChore(b, list))
    }
}
