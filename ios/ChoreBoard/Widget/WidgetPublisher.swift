import FirebaseCore
import WidgetKit

/// app 這一側：把最新資料交給 widget，並請系統重畫
@MainActor enum WidgetPublisher {
    private static var pending: Task<Void, Never>?

    static func publish(_ board: Board?, _ space: SharedSpace = .current) {
        if let board, let s = space.session {
            // 試用模式的檔案就是資料本身，已經存好了
            if s.cloud != nil { try? space.save(board, s) }
        } else if board == nil {
            space.removeSyncedCopies()
        }
        // 短時間內連續變動只重畫一次
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}

extension CloudConfig {
    init?(_ o: FirebaseOptions) {
        guard let project = o.projectID, let key = o.apiKey else { return nil }
        self.init(projectID: project, apiKey: key, bundleID: Bundle.main.bundleIdentifier ?? "")
    }
}
