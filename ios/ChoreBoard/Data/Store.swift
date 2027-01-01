import Foundation

/// 一筆要存的資料；fields 是 nil 代表刪除
struct Change {
    enum Collection: String, CaseIterable { case members, chores, entries }
    var collection: Collection
    var id: String
    var fields: Fields?

    static func save(_ m: Member) -> Change { .init(collection: .members, id: m.id, fields: m.fields) }
    static func save(_ c: Chore) -> Change { .init(collection: .chores, id: c.id, fields: c.fields) }
    static func save(_ e: Entry) -> Change { .init(collection: .entries, id: e.id, fields: e.fields) }
    static func delete(_ collection: Collection, _ id: String) -> Change { .init(collection: collection, id: id, fields: nil) }
}

@MainActor protocol Store: AnyObject {
    /// 共用模式才會和家人同步
    var isShared: Bool { get }
    /// 連線前的準備（例如登入）
    func prepare() async throws
    func createFamily(name: String) async throws -> String
    func familyExists(_ code: String) async throws -> Bool
    /// 有任何變動就用完整的資料呼叫 onChange；回傳值用來停止訂閱
    func subscribe(_ code: String, onChange: @escaping (Board) -> Void, onError: @escaping (Error) -> Void) -> () -> Void
    /// 立刻反映在畫面上；離線時會先排隊，連線後才送出
    func apply(_ change: Change, in code: String, onError: @escaping (Error) -> Void)
    /// 認領。兩個人同時按時，只有先到的人成功
    func claim(_ chore: Chore, entryID: String, by member: String, on day: Day, in code: String) async throws -> Bool
}

extension Logic {
    /// 家事已經做完，或已經是別人的，就不能認領
    static func canClaim(_ chore: Chore, _ entry: Entry?, by member: String, exists: (String) -> Bool) -> Bool {
        if entry?.done == true { return false }
        let current = currentAssignees(chore, entry)
        return current.contains(member) || !current.contains(where: exists)
    }
}
