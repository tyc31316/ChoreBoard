import AppIntents
import SwiftUI
import WidgetKit

/// 主畫面的「今天的家事」
struct TodayWidgetView: View {
    var entry: ChoreEntry
    var large: Bool

    var body: some View {
        if entry.board == nil {
            Label("打開 app 加入家庭，就會看到今天的家事", systemImage: "house").font(.subheadline).foregroundStyle(.secondary)
        } else {
            // 手機大小不同，放得下幾件就列幾件
            ViewThatFits(in: .vertical) {
                ForEach((1...(large ? 7 : 3)).reversed(), id: \.self, content: content)
            }
        }
    }

    private func content(_ limit: Int) -> some View {
        let items = entry.items, active = items.filter { !$0.off }, open = Logic.openItems(items, me: entry.me)
        return VStack(alignment: .leading, spacing: large ? 8 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Logic.headline(items)).font(.headline).widgetAccentable()
                Spacer()
                Text(entry.failed ? "沒有成功，請再試一次" : "\(Wording.monthDay(entry.today)) \(Wording.weekday(entry.today))")
                    .font(.caption).foregroundStyle(entry.failed ? .red : .secondary)
            }
            if !active.isEmpty { ProgressBar(items: active, height: 6) }
            if open.isEmpty {
                Spacer(minLength: 0)
                Label(items.isEmpty ? "好好休息" : "辛苦了！", systemImage: items.isEmpty ? "sun.max" : "checkmark.circle")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            VStack(spacing: large ? 10 : 6) { ForEach(open.prefix(limit), content: row) }
            Spacer(minLength: 0)
            if open.count > limit { Text("還有 \(open.count - limit) 件").font(.caption).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
    }

    private func row(_ i: Item) -> some View {
        let people = entry.board?.known(i.assignees) ?? [], who = people.map(\.name).joined(separator: "、")
        let nth = i.again ? Text("第 \(i.nth) 次").foregroundStyle(.secondary) : nil
        let late = i.overdue > 0 ? Text("晚了 \(i.overdue) 天").foregroundStyle(.red) : nil
        return HStack(spacing: 8) {
            Avatars(members: people, size: large ? 32 : 26)
            if large {
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.chore.title).font(.subheadline.weight(.medium))
                    HStack(spacing: 6) { nth; late; Text(who.isEmpty ? "還沒人做" : who).foregroundStyle(.secondary) }.font(.caption)
                }
            } else {
                Text(i.chore.title).font(.subheadline.weight(.medium)).layoutPriority(1)
                HStack(spacing: 6) { nth; late; Text(who).foregroundStyle(.secondary) }.font(.caption)
            }
            Spacer(minLength: 0)
            if i.assignees.isEmpty, !i.early {
                WidgetButton(title: "我來做", chore: i.chore.title, filled: false, intent: ClaimChoreIntent(i.id))
            } else {
                WidgetButton(title: "完成", chore: i.chore.title, filled: entry.me.map(i.assignees.contains) ?? false, intent: FinishChoreIntent(i.id))
            }
        }
    }
}

private struct WidgetButton<Intent: AppIntent>: View {
    @Environment(\.widgetRenderingMode) private var mode
    var title: String, chore: String, filled: Bool, intent: Intent

    var body: some View {
        let button = Button(intent: intent) { Text(title).font(.caption.weight(.semibold)) }
            // 主畫面上的 widget 不會自動套用主色，要明確指定
            .tint(Color("AccentColor"))
            .controlSize(.small).fixedSize().accessibilityLabel("\(title)：\(chore)")
        // 主畫面設成單色時，實心按鈕上的字會看不見
        if filled, mode == .fullColor { button.prominent() } else { button.buttonStyle(.bordered) }
    }
}

/// 鎖定畫面：圓形是今天的進度，長方形和單行是下一件家事
struct LockWidgetView: View {
    enum Shape { case circular, rectangular, inline }
    var entry: ChoreEntry
    var shape: Shape

    var body: some View {
        let items = entry.items, active = items.filter { !$0.off }, done = active.filter(\.done).count, left = active.count - done
        let open = Logic.openItems(items, me: entry.me)
        // 下一件不列別人認領的
        let next = open.first { i in i.assignees.isEmpty || entry.me.map(i.assignees.contains) == true }
        let quiet = entry.board == nil ? "打開 app 加入家庭" : open.isEmpty ? Logic.headline(items) : "剩下的都有人認領了"
        switch shape {
        case .circular:
            Gauge(value: Double(done), in: 0...Double(max(active.count, 1))) { Image(systemName: "checklist") } currentValueLabel: {
                if active.isEmpty { Image(systemName: entry.board == nil ? "house" : "sun.max") } else { Text("\(done)/\(active.count)") }
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel(active.isEmpty ? quiet : "今天 \(active.count) 件家事，做完了 \(done) 件")
        case .rectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let next {
                    Text("今天還剩 \(left) 件").font(.caption).foregroundStyle(.secondary)
                    Text(next.chore.title).font(.headline).widgetAccentable()
                    Text([next.overdue > 0 ? "晚了 \(next.overdue) 天" : nil, next.assignees.isEmpty ? "還沒人做" : entry.board?.names(next.assignees)]
                        .compactMap { $0 }.joined(separator: "・")).font(.caption)
                } else {
                    Text(quiet).font(.headline).lineLimit(2)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .inline:
            Text(next.map { "剩 \(left) 件・\($0.chore.title)" } ?? quiet)
        }
    }
}

/// 鎖定畫面：只有今天還剩幾件，和首頁上方的數字相同
struct RemainingWidgetView: View {
    var entry: ChoreEntry
    var shape: LockWidgetView.Shape

    var body: some View {
        let items = entry.items, left = items.filter { !$0.done && !$0.off }.count
        let text = entry.board == nil ? "打開 app 加入家庭" : Logic.headline(items)
        switch shape {
        case .circular:
            ZStack {
                AccessoryWidgetBackground()
                if left > 0 {
                    VStack(spacing: -2) {
                        Text("\(left)").font(.title.bold()).minimumScaleFactor(0.6).widgetAccentable()
                        Text("件未做").font(.caption2)
                    }
                } else {
                    Image(systemName: entry.board == nil ? "house" : "checkmark").font(.title2.bold())
                }
            }
            .accessibilityElement().accessibilityLabel(text)
        case .rectangular:
            HStack(spacing: 8) {
                if left > 0 {
                    Text("\(left)").font(.largeTitle.bold()).widgetAccentable()
                    Text("件家事未做").font(.headline)
                } else {
                    Text(text).font(.headline).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement().accessibilityLabel(text)
        case .inline:
            Label(left > 0 ? "\(left) 件家事未做" : text, systemImage: "checklist")
        }
    }
}
