import Foundation

struct CloudConfig: Codable, Equatable {
    var projectID: String
    var apiKey: String
    var bundleID: String
    /// 只給測試用
    var emulatorHost: String?
}

/// widget 專用的精簡 Firestore 連線。widget 能用的記憶體很少，放不下整套 Firebase，所以直接呼叫 REST API。
/// 讀寫的路徑、欄位和安全規則都和 app 相同；登入用的是 widget 自己的匿名帳號。
struct CloudClient {
    struct Failure: Error { var status: Int; var body: String }
    /// 給畫面看的簡短原因，例如「沒有成功（403）」，回報問題時才知道卡在哪裡
    static func reason(_ error: Error) -> String {
        switch error {
        case let f as Failure: "沒有成功（\(f.status)）"
        case is URLError: "連不上網路，請再試一次"
        default: "沒有成功，請再試一次"
        }
    }

    private struct Login: Codable { var project: String; var refresh: String; var token: String; var expires: Date }

    let config: CloudConfig
    let defaults: UserDefaults

    private func host(_ name: String, _ port: Int) -> String {
        config.emulatorHost.map { port == 8080 ? "http://\($0):8080" : "http://\($0):\(port)/\(name)" } ?? "https://\(name)"
    }
    private var root: String { "projects/\(config.projectID)/databases/(default)/documents" }
    private var documents: String { host("firestore.googleapis.com", 8080) + "/v1/" + root }

    private func call(_ url: String, _ body: Fields? = nil, token: String? = nil) async throws -> Any {
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 10)
        request.setValue(config.bundleID, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(status: status, body: String(decoding: data.prefix(500), as: UTF8.self)) }
        return try JSONSerialization.jsonObject(with: data)
    }

    // MARK: 登入

    private func token() async throws -> String {
        let key = "cloud.login"
        let old = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Login.self, from: $0) }
        if let old, old.project == config.projectID {
            if old.expires > Date().addingTimeInterval(60) { return old.token }
            do {
                let r = try await call(host("securetoken.googleapis.com", 9099) + "/v1/token?key=\(config.apiKey)",
                                       ["grant_type": "refresh_token", "refresh_token": old.refresh]) as? Fields
                if let login = login(r, "refresh_token", "id_token", "expires_in") { return save(login, key) }
            } catch let f as Failure where f.status == 400 {} // 帳號失效就重新登入
        }
        let r = try await call(host("identitytoolkit.googleapis.com", 9099) + "/v1/accounts:signUp?key=\(config.apiKey)", ["returnSecureToken": true]) as? Fields
        guard let login = login(r, "refreshToken", "idToken", "expiresIn") else { throw Failure(status: 0, body: "登入沒有回傳憑證") }
        return save(login, key)
    }

    private func login(_ r: Fields?, _ refresh: String, _ token: String, _ expires: String) -> Login? {
        guard let a = r?[refresh] as? String, let b = r?[token] as? String else { return nil }
        let seconds = (r?[expires] as? String).flatMap(Double.init) ?? 3600
        return Login(project: config.projectID, refresh: a, token: b, expires: Date().addingTimeInterval(seconds))
    }

    private func save(_ login: Login, _ key: String) -> String {
        defaults.set(try? JSONEncoder().encode(login), forKey: key)
        return login.token
    }

    // MARK: 讀取

    func board(_ code: String, today: Day) async throws -> Board {
        let token = try await token(), family = "\(documents)/families/\(code)"
        async let name = call(family, token: token)
        async let members = list("\(family)/members", token)
        async let chores = list("\(family)/chores", token)
        // 範圍和 app 一樣，見 FirebaseStore.subscribe
        async let recent = query(family, "date", "GREATER_THAN_OR_EQUAL", today.addingMonths(-2).key, token)
        async let once = query(family, "once", "EQUAL", true, token)
        let title = Self.decode(try await name as? Fields)?.fields["name"] as? String
        func rows<T>(_ docs: [(id: String, fields: Fields)], _ make: (String, Fields) -> T?) -> [String: T] {
            docs.reduce(into: [:]) { $0[$1.id] = make($1.id, $1.fields) }
        }
        return Board(familyName: title ?? "我們家", members: rows(try await members, Member.init), chores: rows(try await chores, Chore.init),
                     entries: rows(try await recent + once, Entry.init))
    }

    private func list(_ url: String, _ token: String) async throws -> [(id: String, fields: Fields)] {
        var out: [(id: String, fields: Fields)] = [], page = ""
        repeat {
            let r = try await call("\(url)?pageSize=300" + (page.isEmpty ? "" : "&pageToken=\(Self.escape(page))"), token: token) as? Fields
            out += (r?["documents"] as? [Fields] ?? []).compactMap(Self.decode)
            page = r?["nextPageToken"] as? String ?? ""
        } while !page.isEmpty
        return out
    }

    private func query(_ family: String, _ field: String, _ op: String, _ value: Any, _ token: String) async throws -> [(id: String, fields: Fields)] {
        let filter: Fields = ["field": ["fieldPath": field], "op": op, "value": Self.encode(value)]
        let r = try await call("\(family):runQuery", ["structuredQuery": ["from": [["collectionId": "entries"]], "where": ["fieldFilter": filter]]], token: token)
        return (r as? [Fields] ?? []).compactMap { Self.decode($0["document"] as? Fields) }
    }

    // MARK: 寫入

    /// 改一筆紀錄：先讀最新狀態，再決定要不要寫，寫的時候要求這筆沒有被別人改過，這樣不會蓋掉家人剛做的事。
    /// 和 Firebase SDK 的交易是同一種做法。不用 REST 的 beginTransaction：那是給伺服器的，App 的登入身分可能沒有權限，而模擬器不會擋。
    /// decide 回傳 nil 表示不寫。回傳值是改完之後雲端上的紀錄。
    func update(_ code: String, _ chore: Chore, _ entryID: String,
                decide: (_ now: Entry?, _ exists: (String) -> Bool) -> Entry?) async throws -> Entry? {
        let token = try await token(), family = "\(root)/families/\(code)", name = "\(family)/entries/\(entryID)"
        func get(_ names: [String]) async throws -> [Fields] {
            if names.isEmpty { return [] }
            let r = try await call("\(documents):batchGet", ["documents": names], token: token)
            return (r as? [Fields] ?? []).compactMap { $0["found"] as? Fields }
        }
        for attempt in 0... {
            let found = try await get([name]).first
            let now = Self.decode(found).flatMap { Entry(id: entryID, $0.fields) }
            let present = Set(try await get(Logic.currentAssignees(chore, now).map { "\(family)/members/\($0)" }).compactMap { Self.decode($0)?.id })
            guard let new = decide(now, present.contains) else { return now }
            let fields = new.fields.merging(["id": entryID]) { $1 }.mapValues(Self.encode)
            let unchanged: Fields = found?["updateTime"].map { ["updateTime": $0] } ?? ["exists": false]
            do {
                _ = try await call("\(documents):commit", ["writes": [["update": ["name": name, "fields": fields] as Fields, "currentDocument": unchanged] as Fields]], token: token)
                return new
            } catch let f as Failure where attempt < 4 && (f.status == 409 || f.status == 404 || f.body.contains("FAILED_PRECONDITION")) {
                // 有人同時在改同一筆，等一下再讀一次
                try await Task.sleep(for: .milliseconds(150 * (attempt + 1)))
            }
        }
        return nil
    }

    // MARK: Firestore 的 JSON 格式

    private static func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }

    private static func encode(_ value: Any) -> Any {
        switch value {
        case let v as String: ["stringValue": v]
        case let v as Bool: ["booleanValue": v]
        case let v as Int: ["integerValue": String(v)]
        case let v as [Any]: ["arrayValue": ["values": v.map(encode)]]
        default: ["nullValue": NSNull()]
        }
    }

    private static func decode(_ document: Fields?) -> (id: String, fields: Fields)? {
        guard let name = document?["name"] as? String, let id = name.split(separator: "/").last else { return nil }
        return (String(id), (document?["fields"] as? [String: Fields] ?? [:]).mapValues(value))
    }

    private static func value(_ f: Fields) -> Any {
        guard let (kind, v) = f.first else { return NSNull() }
        switch kind {
        case "integerValue": return (v as? String).flatMap { Int($0) } ?? v
        case "arrayValue": return ((v as? Fields)?["values"] as? [Fields] ?? []).map(value)
        default: return v
        }
    }
}
