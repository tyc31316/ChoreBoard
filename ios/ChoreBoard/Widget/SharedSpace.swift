import Foundation

/// app 和 widget 是兩個程式，靠 App Group 共用這個空間
struct SharedSpace {
    static let group = "group.com.tyc31316.choreboard"
    static let current = SharedSpace(
        defaults: UserDefaults(suiteName: group) ?? .standard,
        folder: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) ?? .applicationSupportDirectory)

    let defaults: UserDefaults
    let folder: URL

    /// 試用模式的資料
    var families: URL { folder.appending(path: "families") }

    struct Session: Equatable { var code: String; var me: String?; var cloud: CloudConfig? }

    var session: Session? {
        let cloud = cloudConfig, mode = cloud == nil ? "local" : "cloud"
        guard let code = defaults.string(forKey: "session.\(mode).code") else { return nil }
        return Session(code: code, me: defaults.string(forKey: "session.\(mode).me"), cloud: cloud)
    }

    /// 沒有就是試用模式
    var cloudConfig: CloudConfig? {
        get { defaults.data(forKey: "cloud.config").flatMap { try? JSONDecoder().decode(CloudConfig.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "cloud.config") }
    }

    /// 第一版把「我是誰」存在 app 自己的空間，搬過來才不用重新加入家庭
    func adoptSession(from old: UserDefaults) {
        for key in ["session.cloud.code", "session.cloud.me"] where defaults.object(forKey: key) == nil {
            if let value = old.string(forKey: key) { defaults.set(value, forKey: key) }
            old.removeObject(forKey: key)
        }
    }

    // MARK: 家庭資料的檔案。試用模式就是資料本身，共用模式是最近一次同步的複本

    private func file(_ s: Session) -> URL {
        (s.cloud == nil ? families : folder.appending(path: "synced")).appending(path: "\(s.code).json")
    }

    func board(_ s: Session) -> Board? {
        (try? Data(contentsOf: file(s))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Fields }.map(Board.init)
    }

    func save(_ board: Board, _ s: Session) throws {
        let file = file(s)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: board.fields).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        defaults.set(Date(), forKey: "synced.at")
    }

    func removeSyncedCopies() { try? FileManager.default.removeItem(at: folder.appending(path: "synced")) }

    var isFresh: Bool { (defaults.object(forKey: "synced.at") as? Date).map { abs($0.timeIntervalSinceNow) < 20 } ?? false }
    func markStale() { defaults.removeObject(forKey: "synced.at") }

    /// widget 上的動作失敗時，短暫顯示提示
    var failure: String? {
        get {
            guard let at = defaults.object(forKey: "action.failedAt") as? Date, abs(at.timeIntervalSinceNow) < 15 else { return nil }
            return defaults.string(forKey: "action.failure")
        }
        nonmutating set {
            defaults.set(newValue, forKey: "action.failure")
            defaults.set(newValue == nil ? nil : Date(), forKey: "action.failedAt")
        }
    }
}
