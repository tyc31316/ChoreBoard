#if DEBUG
import SwiftUI

/// 給畫面測試用的示範資料，不會編進正式版
enum Demo {
    @MainActor static func modelForUITests() -> AppModel? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-uitest") else { return nil }
        // widget 是另一個程式，要放在共用空間它才讀得到
        if arguments.contains("-group") {
            let space = SharedSpace.current
            space.cloudConfig = nil
            try! FileManager.default.createDirectory(at: space.families, withIntermediateDirectories: true)
            try! JSONSerialization.data(withJSONObject: data(today: .today)).write(to: space.families.appending(path: "DEMODEMODEMO.json"))
            space.defaults.set("DEMODEMODEMO", forKey: "session.local.code")
            space.defaults.set("m1", forKey: "session.local.me")
            return AppModel(store: LocalStore(folder: space.families), defaults: space.defaults) { WidgetPublisher.publish($0) }
        }
        let folder = URL.temporaryDirectory.appending(path: "uitest-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "uitest")!
        defaults.removePersistentDomain(forName: "uitest")
        if arguments.contains("-demo") {
            try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try! JSONSerialization.data(withJSONObject: data(today: .today)).write(to: folder.appending(path: "DEMODEMODEMO.json"))
            defaults.set("DEMODEMODEMO", forKey: "session.local.code")
            defaults.set("m1", forKey: "session.local.me")
        }
        return AppModel(store: LocalStore(folder: folder), defaults: defaults)
    }

    static func data(today: Day) -> Fields {
        let members = [
            Member(id: "m1", name: "媽媽", color: Palette.stored[0]),
            Member(id: "m2", name: "爸爸", color: Palette.stored[1]),
            Member(id: "m3", name: "小歐", color: Palette.stored[2]),
        ]
        var chores: [Chore] = []
        func add(_ id: String, _ title: String, _ rule: Repeat, _ edit: (inout Chore) -> Void = { _ in }) {
            var c = Chore(id: id, title: title, rule: rule)
            c.since = today.addingMonths(-3)
            c.createdAt = Double(chores.count + 1)
            // 清冷氣濾網留著不分類
            if id != "c6" { c = Category.guess(c); c.minutes = c.minutes ?? 15 }
            edit(&c)
            chores.append(c)
        }
        add("c1", "洗碗", .daily)
        add("c2", "倒垃圾", .daily) { $0.assignees = ["m2"] }
        add("c3", "吸地拖地", .weekly) { $0.days = [(today - 2).weekday] }
        add("c4", "洗衣服", .weekly) { $0.days = [today.weekday]; $0.assignees = ["m1", "m3"] }
        add("c5", "澆花", .daily)
        add("c6", "清冷氣濾網", .monthly) { $0.monthDay = (today + 3).day; $0.every = 2; $0.start = (today + 3).monthStart }
        add("c7", "倒廚餘", .daily)
        add("c8", "換床單", .weekly) { $0.days = [(today + 2).weekday] }

        var entries: [Entry] = []
        func finished(_ i: Int, _ day: Day, _ by: [String]) {
            var e = Entry(chores[i], id: chores[i].entryID(day), date: day, assignees: by)
            e.doneBys = by; e.done = true; e.doneAt = 1
            entries.append(e)
        }
        finished(4, today, ["m3"])
        finished(7, today - 5, ["m2"])
        finished(5, today - 73, ["m2"])
        finished(2, today - 9, ["m1"])
        finished(3, today - 7, ["m1", "m3"])
        finished(6, today - 1, ["m3"])
        for n in 1...40 {
            finished(0, today - n, [["m1"], ["m2"], ["m1", "m3"]][n % 3])
            if n % 2 == 0 { finished(1, today - n, ["m2"]) }
        }
        var skipped = Entry(chores[6], id: chores[6].entryID(today), date: today)
        skipped.skipped = true
        entries.append(skipped)

        return [
            "family": ["name": "陳家"],
            "members": Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.fields) }),
            "chores": Dictionary(uniqueKeysWithValues: chores.map { ($0.id, $0.fields) }),
            "entries": Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.fields) }),
        ]
    }
}

/// 在 app 裡照實際大小排出每一種 widget，按鈕也能真的按
struct WidgetGallery: View {
    @State private var entry = ChoreEntry(date: .now)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                TodayWidgetView(entry: entry, large: false).padding(16).frame(width: 364, height: 170).background(.background, in: .rect(cornerRadius: 24))
                TodayWidgetView(entry: entry, large: true).padding(16).frame(width: 364, height: 382).background(.background, in: .rect(cornerRadius: 24))
                HStack(spacing: 16) {
                    LockWidgetView(entry: entry, shape: .circular).frame(width: 76, height: 76)
                    LockWidgetView(entry: entry, shape: .rectangular).frame(width: 172, height: 76)
                }
                LockWidgetView(entry: entry, shape: .inline)
                HStack(spacing: 16) {
                    RemainingWidgetView(entry: entry, shape: .circular).frame(width: 76, height: 76)
                    RemainingWidgetView(entry: entry, shape: .rectangular).frame(width: 172, height: 76)
                }
                RemainingWidgetView(entry: entry, shape: .inline)
                TodayWidgetView(entry: ChoreEntry(date: .now), large: false).padding(16).frame(width: 364, height: 170).background(.background, in: .rect(cornerRadius: 24))
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGray5))
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
        .task {
            while !Task.isCancelled {
                entry = await WidgetData.load()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
#endif
