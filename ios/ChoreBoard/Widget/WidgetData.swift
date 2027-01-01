import AppIntents
import WidgetKit

/// 某個時間點 widget 要顯示的內容
struct ChoreEntry: TimelineEntry {
    var date: Date
    /// nil 代表還沒加入家庭
    var board: Board?
    var me: String?
    var failed = false

    var today: Day { Day(date) }
    var items: [Item] { board.map { Logic.todayItems($0, today) } ?? [] }
}

enum WidgetData {
    /// 共用模式會先向雲端拿最新資料，拿不到就用上次的
    static func load(_ space: SharedSpace = .current) async -> ChoreEntry {
        let failed = space.failedAt.map { abs($0.timeIntervalSinceNow) < 15 } ?? false
        guard let s = space.session else { return ChoreEntry(date: .now) }
        var board = space.board(s)
        if let cloud = s.cloud, board == nil || !space.isFresh,
           let latest = try? await CloudClient(config: cloud, defaults: space.defaults).board(s.code, today: .today),
           space.session == s {
            board = latest
            try? space.save(latest, s)
        }
        guard let board, let me = s.me, board.members[me] != nil else { return ChoreEntry(date: .now) }
        return ChoreEntry(date: .now, board: board, me: me, failed: failed)
    }

    enum Action { case claim, finish }

    static func perform(_ action: Action, _ id: String, _ space: SharedSpace = .current) async {
        guard let s = space.session, let me = s.me, var board = space.board(s), let item = Logic.item(id, board, .today), !item.done else { return }
        let today = Day.today
        func decide(_ now: Entry?, _ exists: (String) -> Bool) -> Entry? {
            if item.again, now == nil { return nil } // 家人剛取消「再做一次」
            var e = Entry(item.chore, id: id, date: today, assignees: [me])
            e.early = item.early
            switch action {
            case .claim:
                return Logic.canClaim(item.chore, now, by: me, exists: exists) ? e : nil
            case .finish:
                if now?.done == true { return nil } // 家人已經做完了，不要改成是我做的
                let people = Logic.currentAssignees(item.chore, now).filter(exists)
                e.finish(by: people.isEmpty ? [me] : people)
                return e
            }
        }
        do {
            if let cloud = s.cloud {
                let latest = try await CloudClient(config: cloud, defaults: space.defaults).update(s.code, item.chore, id, decide: decide)
                board.entries[id] = latest
            } else if let new = decide(board.entries[id], { board.members[$0] != nil }) {
                board.entries[id] = new
            }
            try space.save(board, s)
            space.failedAt = nil
        } catch {
            print("widget 動作失敗：\(error)")
            space.failedAt = .now
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct ClaimChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "認領家事"
    static let isDiscoverable = false
    @Parameter(title: "家事") var id: String
    init() {}
    init(_ id: String) { self.id = id }
    func perform() async throws -> some IntentResult { await WidgetData.perform(.claim, id); return .result() }
}

struct FinishChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "完成家事"
    static let isDiscoverable = false
    @Parameter(title: "家事") var id: String
    init() {}
    init(_ id: String) { self.id = id }
    func perform() async throws -> some IntentResult { await WidgetData.perform(.finish, id); return .result() }
}
