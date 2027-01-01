import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

/// 共用模式：和網頁版讀寫同一個 Firestore，路徑與欄位都相同
final class FirebaseStore: Store {
    let isShared = true
    private let app: FirebaseApp
    private let db: Firestore

    /// emulatorHost 只給測試用
    init(options: FirebaseOptions, name: String? = nil, emulatorHost: String? = nil) {
        if let name {
            FirebaseApp.configure(name: name, options: options)
            app = FirebaseApp.app(name: name)!
        } else {
            FirebaseApp.configure(options: options)
            app = FirebaseApp.app()!
        }
        db = Firestore.firestore(app: app)
        if let emulatorHost {
            let settings = db.settings
            settings.host = "\(emulatorHost):8080"
            settings.isSSLEnabled = false
            settings.cacheSettings = MemoryCacheSettings()
            db.settings = settings
            Auth.auth(app: app).useEmulator(withHost: emulatorHost, port: 9099)
        }
    }

    private func family(_ code: String) -> DocumentReference { db.collection("families").document(code) }
    private func rows(_ code: String, _ c: Change.Collection) -> CollectionReference { family(code).collection(c.rawValue) }

    func prepare() async throws {
        let auth = Auth.auth(app: app)
        if auth.currentUser == nil { try await auth.signInAnonymously() }
    }

    func createFamily(name: String) async throws -> String {
        let code = Logic.newCode()
        try await family(code).setData(["name": name, "createdAt": Int(Date().timeIntervalSince1970 * 1000)])
        return code
    }

    func familyExists(_ code: String) async throws -> Bool { try await family(code).getDocument().exists }

    func subscribe(_ code: String, onChange: @escaping (Board) -> Void, onError: @escaping (Error) -> Void) -> () -> Void {
        var name: String?
        var members: [String: Member]?, chores: [String: Chore]?, recent: [String: Entry]?, once: [String: Entry]?
        func emit() {
            guard let members, let chores, let recent, let once else { return }
            onChange(Board(familyName: name ?? "我們家", members: members, chores: chores,
                           entries: recent.merging(once) { $1 }))
        }
        func listen<T>(_ query: Query, _ make: @escaping (String, Fields) -> T?, _ set: @escaping ([String: T]) -> Void) -> ListenerRegistration {
            query.addSnapshotListener { snapshot, error in
                if let error { return onError(error) }
                guard let snapshot else { return }
                set(snapshot.documents.reduce(into: [:]) { $0[$1.documentID] = make($1.documentID, $1.data()) })
                emit()
            }
        }
        let entries = rows(code, .entries)
        // 每月家事可能在上次排定日之後就提前做完，最早會落在前兩個月
        let since = Day.today.addingMonths(-2).key
        let registrations = [
            family(code).addSnapshotListener { snapshot, error in
                if let error { return onError(error) }
                if let n = snapshot?.data()?["name"] as? String { name = n; emit() }
            },
            listen(rows(code, .members), Member.init) { members = $0 },
            listen(rows(code, .chores), Chore.init) { chores = $0 },
            listen(entries.whereField("date", isGreaterThanOrEqualTo: since), Entry.init) { recent = $0 },
            listen(entries.whereField("once", isEqualTo: true), Entry.init) { once = $0 },
        ]
        return { registrations.forEach { $0.remove() } }
    }

    func apply(_ change: Change, in code: String, onError: @escaping (Error) -> Void) {
        let ref = rows(code, change.collection).document(change.id)
        let finish: (Error?) -> Void = { if let error = $0 { onError(error) } }
        if let fields = change.fields {
            ref.setData(fields.merging(["id": change.id]) { $1 }, completion: finish)
        } else {
            ref.delete(completion: finish)
        }
    }

    func claim(_ chore: Chore, entryID: String, by member: String, on day: Day, in code: String) async throws -> Bool {
        let ref = rows(code, .entries).document(entryID), members = rows(code, .members)
        let fields = Entry(chore, id: entryID, date: day, assignees: [member]).fields.merging(["id": entryID]) { $1 }
        let claimed = try await db.runTransaction { transaction, errorPointer -> Any? in
            do {
                let now = try transaction.getDocument(ref).data().flatMap { Entry(id: entryID, $0) }
                var present: Set<String> = []
                for id in Logic.currentAssignees(chore, now) where try transaction.getDocument(members.document(id)).exists {
                    present.insert(id)
                }
                guard Logic.canClaim(chore, now, by: member, exists: present.contains) else { return false }
                transaction.setData(fields, forDocument: ref)
                return true
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        return claimed as? Bool ?? false
    }
}
