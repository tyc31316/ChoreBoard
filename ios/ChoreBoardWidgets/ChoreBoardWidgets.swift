import SwiftUI
import WidgetKit

@main struct ChoreBoardWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        LockScreenWidget()
        RemainingWidget()
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> ChoreEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (ChoreEntry) -> Void) {
        Task {
            let entry = await WidgetData.load()
            completion(context.isPreview && entry.board == nil ? .sample : entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChoreEntry>) -> Void) {
        Task {
            let now = await WidgetData.load()
            var entries = [now]
            if now.failure != nil { // 提示過一會兒就收起來
                var later = now
                later.failure = nil; later.date = now.date.addingTimeInterval(10)
                entries.append(later)
            }
            // 過了半夜換成新的一天，不用等下次更新
            var tomorrow = now
            tomorrow.failure = nil; tomorrow.date = Calendar.current.startOfDay(for: now.date.addingTimeInterval(86_400))
            if tomorrow.date > entries.last!.date { entries.append(tomorrow) }
            completion(Timeline(entries: entries, policy: .after(now.date.addingTimeInterval(30 * 60))))
        }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { entry in
            TodayView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("今天的家事")
        .description("看今天還有什麼家事，直接認領或完成。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }

    private struct TodayView: View {
        @Environment(\.widgetFamily) private var family
        var entry: ChoreEntry
        // iOS 27 按過按鈕後會停在上一個畫面，每次更新都整塊換掉才會重畫
        var body: some View { ZStack { TodayWidgetView(entry: entry, large: family == .systemLarge).id(entry.date).transition(.identity) } }
    }
}

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lock", provider: Provider()) { entry in
            LockView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("今天的進度")
        .description("圓形顯示做完幾件，長方形顯示下一件家事。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }

    private struct LockView: View {
        @Environment(\.widgetFamily) private var family
        var entry: ChoreEntry
        var body: some View { LockWidgetView(entry: entry, shape: .init(family)) }
    }
}

struct RemainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "remaining", provider: Provider()) { entry in
            RemainingView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("還剩幾件")
        .description("今天還有幾件家事沒做。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }

    private struct RemainingView: View {
        @Environment(\.widgetFamily) private var family
        var entry: ChoreEntry
        var body: some View { RemainingWidgetView(entry: entry, shape: .init(family)) }
    }
}

private extension LockWidgetView.Shape {
    init(_ family: WidgetFamily) { self = family == .accessoryCircular ? .circular : family == .accessoryInline ? .inline : .rectangular }
}

private extension ChoreEntry {
    /// 挑選 widget 時的示範內容
    static var sample: ChoreEntry {
        var b = Board()
        b.members = ["1": Member(id: "1", name: "媽媽", color: Palette.stored[0]), "2": Member(id: "2", name: "爸爸", color: Palette.stored[1])]
        for (i, (title, who)) in [("洗碗", []), ("倒垃圾", ["2"]), ("洗衣服", ["1"]), ("澆花", ["1"])].enumerated() {
            var c = Chore(id: "\(i)", title: title, rule: .daily)
            c.assignees = who; c.createdAt = Double(i + 1)
            b.chores[c.id] = c
        }
        var e = Entry(b.chores["3"]!, id: b.chores["3"]!.entryID(.today), date: .today)
        e.finish(by: ["1"])
        b.entries[e.id] = e
        return ChoreEntry(date: .now, board: b, me: "1")
    }
}
