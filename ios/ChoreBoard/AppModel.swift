import Foundation
import Network
import Observation

/// 這台裝置的狀態，以及所有會改資料的動作
@MainActor @Observable final class AppModel {
    enum Phase: Equatable { case starting, unreachable, ready }

    private(set) var phase = Phase.starting
    private(set) var code: String?
    private(set) var me: String?
    /// 還沒載入時是 nil
    private(set) var board: Board?
    private(set) var today = Day.today
    private(set) var toast: Toast?

    struct Toast: Equatable { var id = UUID(); var text: String }

    let store: Store
    private let defaults: UserDefaults
    /// 有變動時通知 widget；離開家庭時是 nil
    @ObservationIgnored private let publish: (Board?) -> Void
    @ObservationIgnored private var unsubscribe: (() -> Void)?
    @ObservationIgnored private let network = NWPathMonitor()
    private var isOnline = true

    init(store: Store, defaults: UserDefaults = .standard, publish: @escaping (Board?) -> Void = { _ in }) {
        self.publish = publish
        self.store = store
        self.defaults = defaults
        code = defaults.string(forKey: key("code"))
        me = defaults.string(forKey: key("me"))
        network.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        network.start(queue: .main)
    }

    // 試用與共用模式分開記，避免拿試用的代碼去連雲端
    private func key(_ name: String) -> String { "session.\(store.isShared ? "cloud" : "local").\(name)" }
    private func persist() {
        defaults.set(code, forKey: key("code"))
        defaults.set(me, forKey: key("me"))
    }

    var myself: Member? { me.flatMap { board?.members[$0] } }

    // MARK: 啟動與換日

    func start() async {
        phase = .starting
        do {
            try await store.prepare()
            phase = .ready
            if let code { enter(code) }
        } catch {
            print("無法啟動：\(error)")
            phase = .unreachable
        }
    }

    /// 過了半夜就用新的一天重算，並重新訂閱（載入範圍跟著月份變）
    func refreshDay() {
        guard today != .today else { return }
        today = .today
        if phase == .ready, let code { subscribe(code) }
    }

    /// 回到 app 時呼叫。試用模式的資料可能剛被 widget 改過，要重新讀檔；共用模式會自己同步
    func becameActive() {
        refreshDay()
        if phase == .ready, !store.isShared, let code { subscribe(code) }
    }

    // MARK: 家庭

    private func enter(_ newCode: String) {
        code = newCode
        board = nil
        persist()
        subscribe(newCode)
    }

    private func subscribe(_ code: String) {
        unsubscribe?()
        unsubscribe = store.subscribe(code, onChange: { [weak self] in self?.board = $0; self?.publish($0) }, onError: { [weak self] in self?.fail($0) })
    }

    func createFamily(_ name: String) async {
        do {
            try requireNetwork()
            enter(try await store.createFamily(name: name))
        } catch { fail(error) }
    }

    /// 回傳要顯示在表單上的錯誤
    func join(_ text: String) async -> String? {
        let c = Logic.cleanCode(text)
        guard c.count == 12 else { return "代碼應該是 12 個字，請再檢查一次" }
        do {
            try requireNetwork()
            guard try await store.familyExists(c) else { return "找不到這個家庭，請確認代碼" }
            enter(c)
            return nil
        } catch { return message(for: error) }
    }

    func leave() {
        unsubscribe?()
        unsubscribe = nil
        code = nil; me = nil; board = nil
        persist()
        publish(nil)
    }

    func become(_ id: String) { me = id; persist(); publish(board) }

    // MARK: 家事的動作
    // 一律以 id（哪件家事的哪一次）重新查一次；畫面過期、已經不在今天清單時就不動作

    func item(_ id: String) -> Item? {
        board.flatMap { Logic.item(id, $0, today) }
    }

    private func setEntry(_ id: String, _ message: String, _ edit: (inout Entry, Item) -> Void) {
        refreshDay()
        guard let i = item(id) else { return }
        var e = Entry(i.chore, id: id, date: today)
        e.early = i.early
        edit(&e, i)
        var list = [Change.save(e)], note = ""
        // 做完、跳過或復原都會改變下次的日期，網頁版要靠 date 才知道
        if i.chore.rule == .interval, var b = board, var c = b.chores[i.chore.id] {
            b.entries[id] = e
            let due = b.due(c)
            if let due, e.done || e.skipped { note = "，下次 \(Wording.date(due, today: today))" }
            if c.date != due { c.date = due; list.append(.save(c)) }
        }
        change("「\(i.chore.title)」\(message)\(note)", list)
    }

    func claim(_ id: String) async {
        refreshDay()
        guard let i = item(id), let me, let code else { return }
        do {
            try requireNetwork()
            let ok = try await store.claim(i.chore, entryID: id, by: me, on: today, in: code)
            show(ok ? "「\(i.chore.title)」由你來做" : "這件剛剛被別人認領了")
        } catch { fail(error) }
    }

    /// people 是空的就算負責的人做的，沒有人負責就算我做的
    func finish(_ id: String, by people: [String] = []) {
        guard let me else { return }
        setEntry(id, "完成了") { e, i in
            e.finish(by: !people.isEmpty ? people : i.assignees.isEmpty ? [me] : i.assignees)
        }
    }

    /// 今天做完的家事可以再排一次
    func canRepeat(_ id: String) -> Bool {
        guard let e = board?.entries[id] else { return false }
        return e.done && e.date == today && board?.chores[e.choreId] != nil
    }

    /// people 是空的就開放認領
    func doAgain(_ id: String, by people: [String]) {
        refreshDay()
        guard canRepeat(id), let e = board?.entries[id], let c = board?.chores[e.choreId] else { return }
        change("「\(c.title)」再做一次", [.save(Entry(again: c, on: today, assignees: people))])
    }

    /// 做完的一次性家事再做一次，不限當天。今天才做完的照「再做一次」排；之前做完的重新排到今天，原本的紀錄留著
    func doAgain(_ chore: Chore, by people: [String]) {
        refreshDay()
        guard let b = board, let c = b.chores[chore.id], Logic.isResting(b, c, today) else { return }
        if canRepeat(c.id) { return doAgain(c.id, by: people) }
        change("「\(c.title)」再做一次", reopen(c, on: today, by: people))
    }

    private func reopen(_ chore: Chore, on day: Day, by people: [String]) -> [Change] {
        var c = chore
        c.date = day
        let old = board?.entries[c.id].flatMap { $0.done ? [Change.save($0.archived())] : nil } ?? []
        return old + [.save(Entry(c, id: c.id, date: today, assignees: people)), .save(c)]
    }

    /// 還沒做的「再做一次」不做了
    func cancelAgain(_ id: String) {
        guard let e = board?.entries[id], e.again, !e.done else { return }
        change("取消再做一次了", [.delete(.entries, id)])
    }

    /// 刪掉同一天做好幾次裡的一次。排定的那次不能直接刪，不然家事會變回還沒做，所以由下一次補上
    func removeTime(_ id: String) {
        guard var e = board?.entries[id], e.done else { return }
        var list = [Change.delete(.entries, id)]
        if !e.again {
            guard let next = board?.entryList.filter({ $0.again && $0.done && $0.choreId == e.choreId && $0.date == e.date })
                .min(by: { ($0.doneAt ?? 0) < ($1.doneAt ?? 0) }) else { return }
            e.assignees = next.assignees; e.doneBys = next.doneBys; e.doneAt = next.doneAt
            list = [.save(e), .delete(.entries, next.id)]
        }
        change("刪掉一次了", list)
    }

    func undo(_ id: String) { setEntry(id, "改回還沒做") { $0.assignees = $1.assignees } }
    func snooze(_ id: String) { setEntry(id, "延到明天") { $0.assignees = $1.assignees; $0.snoozed = today } }
    func skip(_ id: String) { setEntry(id, "跳過了") { $0.assignees = $1.assignees; $0.skipped = true } }
    func restore(_ id: String) { setEntry(id, "改回今天做") { $0.assignees = $1.assignees } }
    func assign(_ id: String, to people: [String]) {
        setEntry(id, people.isEmpty ? "開放認領" : "指派好了") { e, _ in e.assignees = people }
    }

    /// 一次認領好幾件；之後才到期的就排進今天
    func take(_ ids: [String]) async {
        refreshDay()
        guard let me, let code else { return }
        do {
            try requireNetwork()
            var n = 0
            for i in ids.compactMap(item) {
                if i.early {
                    var e = Entry(i.chore, id: i.id, date: today, assignees: [me])
                    e.early = true
                    change(nil, [.save(e)])
                    n += 1
                } else if try await store.claim(i.chore, entryID: i.id, by: me, on: today, in: code) { n += 1 }
            }
            show(n == ids.count ? "\(n) 件由你來做" : "\(n) 件由你來做，其他的剛剛被認領或做完了")
        } catch { fail(error) }
    }

    func cancelEarly(_ id: String) { change("不提前做了", [.delete(.entries, id)]) }

    func setDoers(_ id: String, _ people: [String]) {
        guard var e = board?.entries[id], e.done else { return show("這件已經改回還沒做") }
        e.doneBys = people
        change("已更新是誰做的", [.save(e)])
    }

    // MARK: 設定

    func save(_ chore: Chore) {
        var c = chore
        if let old = board?.chores[c.id], old.samePlan(as: c) {
            c.since = old.since; c.start = old.start
        } else {
            c.since = .today // 改了時間就從今天重新起算
        }
        if c.rule == .interval { c.date = board?.due(c) }
        if c.createdAt == 0 { c.createdAt = Date().timeIntervalSince1970 * 1000 }
        // 做完的一次性家事改了日期，就是要再做一次
        if let b = board, let old = b.chores[c.id], let day = c.date, day != old.date, old.rule == .once, Logic.isClosed(b, c) {
            return change("已儲存「\(c.title)」", reopen(c, on: day, by: c.assignees))
        }
        change("已儲存「\(c.title)」", [.save(c)])
    }

    func add(_ presets: [Preset]) {
        let now = Date().timeIntervalSince1970 * 1000
        change("已加入 \(presets.count) 件家事", presets.enumerated().map { k, p in
            var c = p.chore
            c.createdAt = now + Double(k)
            return .save(c)
        })
    }

    /// 只改區域和時間，排程不重新起算
    func classify(_ chores: [Chore]) {
        change("分類好了", chores.compactMap { c in
            guard var now = board?.chores[c.id], now.area != c.area || now.minutes != c.minutes else { return nil }
            now.area = c.area; now.minutes = c.minutes
            return .save(now)
        })
    }

    func delete(_ chore: Chore) { change("已刪除「\(chore.title)」", [.delete(.chores, chore.id)]) }

    func save(_ member: Member, asMe: Bool) {
        change(asMe ? nil : "已儲存\(member.name)", [.save(member)])
        if asMe { become(member.id) }
    }

    func delete(_ member: Member) { change("已移除\(member.name)", [.delete(.members, member.id)]) }

    // MARK: 存檔與提示

    private func change(_ message: String?, _ list: [Change]) {
        guard let code else { return }
        if let message { show(message) }
        for c in list { store.apply(c, in: code) { [weak self] in self?.fail($0) } }
    }

    private struct Offline: Error {}
    private func requireNetwork() throws { if store.isShared && !isOnline { throw Offline() } }

    private func message(for error: Error) -> String {
        print("操作失敗：\(error)")
        return isOnline ? "沒有成功，請再試一次" : "目前離線，連線後再試一次"
    }

    private func fail(_ error: Error) { show(message(for: error)) }

    private func show(_ text: String) {
        let new = Toast(text: text)
        toast = new
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            if toast == new { toast = nil }
        }
    }
}
