import Foundation

/// 試用模式：資料只存在這台裝置
final class LocalStore: Store {
    let isShared = false
    private let folder: URL
    private var onChange: [String: (Board) -> Void] = [:]

    init(folder: URL = .applicationSupportDirectory.appending(path: "families")) { self.folder = folder }

    func prepare() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ code: String) -> URL { folder.appending(path: "\(code).json") }

    private func load(_ code: String) -> Fields? {
        (try? Data(contentsOf: file(code))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Fields }
    }

    private func save(_ data: Fields, _ code: String) throws {
        try JSONSerialization.data(withJSONObject: data).write(to: file(code), options: .atomic)
        onChange[code]?(Board(data))
    }

    func createFamily(name: String) async throws -> String {
        let code = Logic.newCode()
        try save(["family": ["name": name]], code)
        return code
    }

    func familyExists(_ code: String) async throws -> Bool { load(code) != nil }

    func subscribe(_ code: String, onChange: @escaping (Board) -> Void, onError: @escaping (Error) -> Void) -> () -> Void {
        self.onChange[code] = onChange
        if let data = load(code) { onChange(Board(data)) } else { onError(CocoaError(.fileNoSuchFile)) }
        return { [weak self] in self?.onChange[code] = nil }
    }

    func apply(_ change: Change, in code: String, onError: @escaping (Error) -> Void) {
        do {
            guard var data = load(code) else { throw CocoaError(.fileNoSuchFile) }
            var rows = data[change.collection.rawValue] as? [String: Fields] ?? [:]
            rows[change.id] = change.fields
            data[change.collection.rawValue] = rows
            try save(data, code)
        } catch { onError(error) }
    }

    func claim(_ chore: Chore, entryID: String, by member: String, on day: Day, in code: String) async throws -> Bool {
        guard let data = load(code) else { throw CocoaError(.fileNoSuchFile) }
        let b = Board(data)
        guard Logic.canClaim(chore, b.entries[entryID], by: member, exists: { b.members[$0] != nil }) else { return false }
        var failure: Error?
        apply(.save(Entry(chore, id: entryID, date: day, assignees: [member])), in: code) { failure = $0 }
        if let failure { throw failure }
        return true
    }
}
