import FirebaseCore
import XCTest
@testable import ChoreBoard

/// 對 Firebase 模擬器跑真正的同步，用的是網頁版同一份 firestore.rules。
/// 沒有啟動模擬器時會略過；啟動方式見 ios/README.md。
@MainActor final class FirebaseStoreTests: XCTestCase {
    private static var phones: [FirebaseStore] = []

    /// 兩支各自登入的手機
    static func makePhones() async throws -> [FirebaseStore] {
        do { _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8080/")!) } catch { throw XCTSkip("Firebase 模擬器沒有啟動") }
        if phones.isEmpty {
            for n in 1...2 {
                let options = FirebaseOptions(googleAppID: "1:123456789012:ios:0123456789abcdef", gcmSenderID: "123456789012")
                options.projectID = "demo-choreboard"
                options.apiKey = "AIzaSyA0000000000000000000000000000000000"
                let store = FirebaseStore(options: options, name: "phone\(n)", emulatorHost: "127.0.0.1")
                try await store.prepare()
                phones.append(store)
            }
        }
        return phones
    }

    // XCTestCase 的成員預設會開放給 Objective-C，async 搭配 closure 參數會編不過
    @nonobjc static func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<100 { if done() { return }; try await Task.sleep(for: .milliseconds(100)) }
        XCTFail("等不到：\(what)")
    }

    func testTwoPhonesShareOneFamily() async throws {
        let phones = try await Self.makePhones(), a = phones[0], b = phones[1]
        let code = try await a.createFamily(name: "陳家")
        let exists = try await b.familyExists(code), missing = try await b.familyExists("AAAAAAAAAAAA")
        XCTAssertTrue(exists); XCTAssertFalse(missing)

        var seen: Board?
        let stop = b.subscribe(code, onChange: { seen = $0 }, onError: { XCTFail("\($0)") })
        defer { stop() }
        let fail: (Error) -> Void = { XCTFail("\($0)") }
        let mom = Member(id: "m1", name: "媽媽", color: Palette.stored[0]), dad = Member(id: "m2", name: "爸爸", color: Palette.stored[1])
        var chore = Chore(id: "c1", title: "清濾網", rule: .monthly)
        chore.monthDay = 5; chore.every = 3; chore.start = Day.today.monthStart; chore.since = .today; chore.createdAt = 1_767_225_600_000
        var old = Entry(chore, id: "c1_2020-01-05", date: Day(year: 2020, month: 1, day: 5), assignees: ["m1"])
        old.done = true; old.doneBys = ["m1", "m2"]; old.doneAt = 1_578_182_400_000
        for change in [Change.save(mom), .save(dad), .save(chore), .save(old)] { a.apply(change, in: code, onError: fail) }
        try await Self.wait("資料同步到另一支手機") { seen?.entries.count == 1 && seen?.members.count == 2 && seen?.chores.count == 1 }
        XCTAssertEqual(seen, Board(familyName: "陳家", members: ["m1": mom, "m2": dad], chores: ["c1": chore], entries: [old.id: old]))

        // 同時認領，只有一個人成功
        let id = chore.entryID(.today)
        async let first = a.claim(chore, entryID: id, by: "m1", on: .today, in: code)
        async let second = b.claim(chore, entryID: id, by: "m2", on: .today, in: code)
        let results = try await [first, second]
        XCTAssertEqual(results.filter { $0 }.count, 1)
        let winner = results[0] ? "m1" : "m2"
        try await Self.wait("認領結果") { seen?.entries[id]?.assignees == [winner] }

        a.apply(.delete(.chores, "c1"), in: code, onError: fail)
        try await Self.wait("刪除") { seen?.chores.isEmpty == true }
    }
}
