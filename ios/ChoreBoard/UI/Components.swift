import SwiftUI

/// 圖示的蜂蜜黃，只拿來當底色；黃色的字在白底上看不清楚
enum Brand {
    static let honey = dynamic(light: 0xffd03f, dark: 0x3b2f14)
    /// 蜂蜜黃上面的字
    static let ink = dynamic(light: 0x2b2008, dark: 0xf6e3b4)
    /// 浮動按鈕深色時也用亮黃，才不會和黑底混在一起
    static let button = dynamic(light: 0xffd03f, dark: 0xffd03f), onButton = dynamic(light: 0x2b2008, dark: 0x2b2008)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
}

/// 歐拉的照片
struct Dog: View {
    var size: CGFloat
    var body: some View {
        Image(.logo).resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
    }
}

/// 清單左邊的頭像。不管幾個人都佔一樣寬，後面的名稱才會對齊
struct AvatarSlot: View {
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 34
    var members: [Member]

    private var size: CGFloat { min(scale, 60) }

    var body: some View {
        if members.count < 2 {
            Avatar(member: members.first, size: size)
        } else {
            let small = size * 0.66
            ZStack {
                Avatar(member: members[0], size: small).frame(width: size, height: size, alignment: .topLeading)
                Group {
                    if members.count == 2 {
                        Avatar(member: members[1], size: small)
                    } else {
                        Text("+\(members.count - 1)").font(.system(size: small * 0.46, weight: .bold))
                            .frame(width: small, height: small).background(Color(.systemGray4), in: .circle)
                    }
                }
                .frame(width: size, height: size, alignment: .bottomTrailing)
            }
            .accessibilityHidden(true)
        }
    }
}

/// 頭像、標題與說明，清單裡到處都用
struct PersonRow: View {
    var members: [Member]
    var title: String
    var detail: Text?
    var struck = false

    var body: some View {
        HStack(spacing: 12) {
            AvatarSlot(members: members)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).strikethrough(struck).foregroundStyle(struck ? .secondary : .primary)
                detail?.font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] } // 分隔線都從名稱開始
        }
        .contentShape(.rect)
    }
}

/// 「晚了 3 天・媽媽」這種用間隔點接起來的說明，晚了的部分標成紅色
func detailText(overdue: Int = 0, _ parts: [String]) -> Text? {
    let rest = parts.filter { !$0.isEmpty }.joined(separator: "・")
    if overdue == 0 { return rest.isEmpty ? nil : Text(rest) }
    let late = Text("晚了 \(overdue) 天").foregroundStyle(.red).bold()
    return rest.isEmpty ? late : Text("\(late)・\(rest)")
}

/// 可以複選的家人清單
struct PeoplePicker: View {
    var members: [Member]
    @Binding var selection: Set<String>

    var body: some View {
        ForEach(members) { m in
            let on = selection.contains(m.id)
            Button {
                if on { selection.remove(m.id) } else { selection.insert(m.id) }
            } label: {
                HStack(spacing: 12) {
                    Avatar(member: m)
                    Text(m.name).foregroundStyle(Color.primary).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    Spacer()
                    if on { Image(systemName: "checkmark").fontWeight(.semibold) }
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

extension Board {
    /// 照家人名單的順序排，結果才會固定
    func ordered(_ selection: Set<String>) -> [String] { memberList.map(\.id).filter(selection.contains) }
}

/// 彈出視窗共用的標題列
struct SheetForm<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var confirm: String?
    var canConfirm = true
    var onConfirm: () -> Void = {}
    /// 固定在最下面的按鈕。要放在清單上，清單才會留空間、滑得到最底
    var bottom: AnyView?
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            Form { content }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(confirm == nil ? "關閉" : "取消") { dismiss() } }
                    if let confirm {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(confirm) { dismiss(); onConfirm() }.disabled(!canConfirm)
                        }
                    }
                }
        }
    }
}

/// 一排可以點的小選項，再點一次就取消。allName 有給的話，最前面多一個代表不限的選項
struct ChipPicker<Value: Hashable>: View {
    /// 字放大時選項跟著變寬，一排放少一點，才不會被截斷
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 68
    var options: [Value]
    @Binding var selection: Value?
    var allName: String?
    var name: (Value) -> String

    init(options: [Value], selection: Binding<Value?>, allName: String? = nil, name: @escaping (Value) -> String) {
        self.options = options; _selection = selection; self.allName = allName; self.name = name
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 8)], spacing: 8) {
            if let allName { chip(allName, on: selection == nil) { selection = nil } }
            ForEach(options, id: \.self) { o in
                chip(name(o), on: selection == o) { selection = selection == o && allName == nil ? nil : o }
            }
        }
        .padding(.vertical, 4)
    }

    private func chip(_ title: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(on ? Color(.systemBackground) : .primary)
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Color.accentColor : Color(.systemGray5), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 每個分頁共用的蜂蜜黃頁首，固定在最上面，右上角是設定
struct HoneyHeader<Trailing: View, Below: View>: View {
    @State private var settings = false
    var title: String
    var caption: String?
    var board: Board
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var below: Below

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                // 字太長就縮小，不要斷成兩行
                Text(title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Spacer()
                trailing
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.title2).frame(width: 44, height: 44, alignment: .trailing).contentShape(.rect)
                }
                .accessibilityLabel("設定")
            }
            .frame(minHeight: 52) // 和歐拉的照片一樣高，每個分頁的標題才會在同一個位置
            if let caption { Text(caption).font(.subheadline) }
            below
        }
        .foregroundStyle(Brand.ink)
        .tint(Brand.ink)
        // 字太大會把清單擠掉
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 36).padding(.top, 8).padding(.bottom, 14)
        .background(Brand.honey, ignoresSafeAreaEdges: .top)
        // 放在最外層，設定視窗才不會跟著用頁首的顏色和字級
        .sheet(isPresented: $settings) { SettingsView(board: board) }
    }
}

/// 浮在右下角的「＋」
struct AddMenu: View {
    enum Choice: Int, Identifiable { case new, presets; var id: Int { rawValue } }
    @State private var choice: Choice?
    var board: Board

    var body: some View {
        Menu {
            Button("新增家事", systemImage: "plus") { choice = .new }
            Button("挑選常見家事", systemImage: "sparkles") { choice = .presets }
        } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(Brand.onButton)
                .frame(width: 58, height: 58).background(Brand.button, in: .circle)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
        .accessibilityLabel("加入家事")
        .sheet(item: $choice) { if $0 == .new { ChoreEditor(board: board, chore: nil) } else { PresetsSheet(board: board) } }
    }
}
