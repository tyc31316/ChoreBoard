import XCTest
@testable import ChoreBoard

@MainActor final class WidgetTests: XCTestCase {
    private func makeSpace() -> SharedSpace {
        let name = "widget-" + UUID().uuidString
        return SharedSpace(defaults: UserDefaults(suiteName: name)!, folder: .temporaryDirectory.appending(path: name))
    }

    private func makeBoard() -> Board {
        var b = Board(familyName: "陳家")
        b.members = ["m1": Member(id: "m1", name: "媽媽", color: Palette.stored[0]), "m2": Member(id: "m2", name: "爸爸", color: Palette.stored[1], photo: "data:image/png;base64,AA==")]
        for (i, who) in [[], ["m2"], ["m1"]].enumerated() {
            var c = Chore(id: "c\(i)", title: "家事\(i)", rule: .daily)
            c.assignees = who; c.createdAt = Double(i + 1); c.since = .today - 9
            b.chores[c.id] = c
        }
        return b
    }

    func testTrialModeActions() async throws {
        let space = makeSpace()
        let nobody = await WidgetData.load(space)
        XCTAssertNil(nobody.board)
        space.defaults.set("LOCALLOCALLO", forKey: "session.local.code")
        space.defaults.set("m1", forKey: "session.local.me")
        let b = makeBoard(), s = space.session!
        try space.save(b, s)
        XCTAssertEqual(space.board(s), b)

        var now = await WidgetData.load(space)
        XCTAssertEqual(Logic.openItems(now.items, me: "m1").map(\.chore.id), ["c2", "c0", "c1"])
        let free = b.chores["c0"]!.entryID(.today), dads = b.chores["c1"]!.entryID(.today)
        await WidgetData.perform(.claim, free, space)
        await WidgetData.perform(.claim, dads, space) // 爸爸的不能認領
        now = await WidgetData.load(space)
        XCTAssertEqual(now.board?.entries[free]?.assignees, ["m1"])
        XCTAssertNil(now.board?.entries[dads])
        await WidgetData.perform(.finish, free, space)
        await WidgetData.perform(.finish, dads, space)
        now = await WidgetData.load(space)
        XCTAssertEqual(now.board?.entries[free]?.doneBys, ["m1"])
        XCTAssertEqual(now.board?.entries[dads]?.doneBys, ["m2"])
        XCTAssertEqual(Logic.headline(now.items), "今天還剩 1 件")
    }

    func testKeepsSessionFromFirstVersion() {
        let space = makeSpace(), old = UserDefaults(suiteName: "old-" + UUID().uuidString)!
        old.set("ABCDEFGH2345", forKey: "session.cloud.code")
        old.set("m1", forKey: "session.cloud.me")
        space.cloudConfig = CloudConfig(projectID: "p", apiKey: "k", bundleID: "b")
        space.adoptSession(from: old)
        XCTAssertEqual(space.session, .init(code: "ABCDEFGH2345", me: "m1", cloud: space.cloudConfig))
        XCTAssertNil(old.string(forKey: "session.cloud.code"))
    }

    /// 對 Firebase 模擬器：widget 走 REST，app 走 Firebase SDK，兩邊看到的必須一樣
    func testSharedModeMatchesTheApp() async throws {
        let phone = try await FirebaseStoreTests.makePhones()[1]
        let code = try await phone.createFamily(name: "陳家"), fail: (Error) -> Void = { XCTFail("\($0)") }
        var seen: Board?
        let stop = phone.subscribe(code, onChange: { seen = $0 }, onError: fail)
        defer { stop() }
        var b = makeBoard()
        var old = Entry(b.chores["c2"]!, id: b.chores["c2"]!.entryID(.today - 1), date: .today - 1)
        old.finish(by: ["m1", "m2"]); old.doneAt = 1_798_700_000_000
        b.entries[old.id] = old
        var changes: [Change] = [.save(old)]
        changes += b.memberList.map { Change.save($0) }
        changes += b.choreList.map { Change.save($0) }
        for c in changes { phone.apply(c, in: code, onError: fail) }
        try await FirebaseStoreTests.wait("寫入") { seen == b }

        let space = makeSpace()
        space.cloudConfig = CloudConfig(projectID: "demo-choreboard", apiKey: "AIzaSyA0000000000000000000000000000000000", bundleID: "com.tyc31316.choreboard", emulatorHost: "127.0.0.1")
        space.defaults.set(code, forKey: "session.cloud.code")
        space.defaults.set("m1", forKey: "session.cloud.me")
        // SDK 的寫入會先反映在本機，等伺服器收到
        let client = CloudClient(config: space.cloudConfig!, defaults: space.defaults)
        var server = Board()
        for _ in 0..<50 where server != b { server = try await client.board(code, today: .today); try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(server, b)
        let loaded = await WidgetData.load(space)
        XCTAssertEqual(loaded.board, b)

        // 在 widget 認領，app 會看到
        let free = b.chores["c0"]!.entryID(.today), mine = b.chores["c2"]!.entryID(.today)
        await WidgetData.perform(.claim, free, space)
        try await FirebaseStoreTests.wait("app 看到認領") { seen?.entries[free]?.assignees == ["m1"] }
        XCTAssertNil(space.failure)

        // 爸爸剛做完，widget 還沒更新就按完成：不能改成我做的
        var dad = Entry(b.chores["c2"]!, id: mine, date: .today)
        dad.finish(by: ["m2"])
        phone.apply(.save(dad), in: code, onError: fail)
        for _ in 0..<50 { if try await client.board(code, today: .today).entries[mine] != nil { break }; try await Task.sleep(for: .milliseconds(100)) }
        await WidgetData.perform(.finish, mine, space)
        XCTAssertEqual(seen?.entries[mine]?.doneBys, ["m2"])
        XCTAssertEqual(space.board(space.session!)?.entries[mine]?.doneBys, ["m2"])

        // widget 和 app 同時認領，只有一個人成功
        let c = b.chores["c0"]!, again = Entry(c, id: free, date: .today)
        phone.apply(.save(again), in: code, onError: fail)
        for _ in 0..<50 { if try await client.board(code, today: .today).entries[free]?.assignees == [] { break }; try await Task.sleep(for: .milliseconds(100)) }
        async let app = phone.claim(c, entryID: free, by: "m2", on: .today, in: code)
        async let widget: Void = WidgetData.perform(.claim, free, space)
        let won = try await app
        await widget
        let final = try await client.board(code, today: .today).entries[free]?.assignees
        XCTAssertEqual(final, [won ? "m2" : "m1"])

        // 連不上時保留原本的資料並記下失敗
        space.cloudConfig = CloudConfig(projectID: "demo-choreboard", apiKey: "k", bundleID: "b", emulatorHost: "127.0.0.2")
        space.markStale()
        await WidgetData.perform(.finish, free, space)
        let offline = await WidgetData.load(space)
        XCTAssertNotNil(offline.failure)
        XCTAssertNotNil(offline.board)
    }
}
