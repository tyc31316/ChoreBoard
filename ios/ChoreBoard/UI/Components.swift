import SwiftUI

/// 圖示的蜂蜜黃，只拿來當底色；黃色的字在白底上看不清楚
enum Brand {
    static let honey = dynamic(light: 0xffd03f, dark: 0x3b2f14)
    /// 蜂蜜黃上面的字
    static let ink = dynamic(light: 0x2b2008, dark: 0xf6e3b4)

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
                    Text(m.name).foregroundStyle(Color.primary)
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
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            Form { content }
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
