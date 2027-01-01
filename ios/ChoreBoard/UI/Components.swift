import SwiftUI

/// stored 是存在資料庫的值，不能改；畫面上顯示對應的柔和色
enum Palette {
    static let stored = ["#c2412d", "#2563a8", "#2e7d4f", "#8a4fa3", "#b0670a", "#0f7a80", "#b83a72", "#5b6670"]
    private static let soft: [UInt32] = [0xad5a48, 0x55769a, 0x5c7d52, 0x836695, 0x97692c, 0x47797a, 0xa95c78, 0x74695d]
    static let names = ["紅", "藍", "綠", "紫", "棕", "青", "粉紅", "灰"]

    static func uiColor(_ value: String) -> UIColor {
        let v = soft[stored.firstIndex(of: value) ?? 7]
        return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static func color(_ value: String) -> Color { Color(uiColor: uiColor(value)) }
}

enum Photo {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ dataURL: String?) -> UIImage? {
        guard let dataURL, dataURL.hasPrefix("data:image/"), let comma = dataURL.firstIndex(of: ",") else { return nil }
        if let hit = cache.object(forKey: dataURL as NSString) { return hit }
        guard let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: dataURL as NSString)
        return image
    }

    static func dataURL(_ image: UIImage) -> String? {
        image.jpegData(compressionQuality: 0.82).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
    }
}

/// 一位家人的頭像；沒有照片就用名字的第一個字，沒有人就是虛線圓圈
struct Avatar: View {
    var member: Member?
    var size: CGFloat = 34

    var body: some View {
        Group {
            if let member {
                if let photo = Photo.image(member.photo) {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .clipShape(.circle).padding(size / 17)
                        .background(Palette.color(member.color), in: .circle)
                } else {
                    Text(String(member.name.prefix(1))).font(.system(size: size * 0.46, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .background(Palette.color(member.color), in: .circle)
                }
            } else {
                Circle().strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 一群人的頭像疊在一起
struct Avatars: View {
    var members: [Member]

    var body: some View {
        if members.count < 2 {
            Avatar(member: members.first)
        } else {
            HStack(spacing: -7) {
                ForEach(members.prefix(members.count > 3 ? 2 : 3)) { Avatar(member: $0, size: 28) }
                if members.count > 3 {
                    Text("+\(members.count - 2)").font(.caption.bold())
                        .frame(width: 28, height: 28).background(Color(.systemGray4), in: .circle)
                }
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
            Avatars(members: members)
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

extension View {
    /// 主要按鈕。深色模式的主色是淺金色，上面要用深色字才看得清楚
    func prominent() -> some View { modifier(Prominent()) }
}

private struct Prominent: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.buttonStyle(.borderedProminent)
            .foregroundStyle(scheme == .dark ? Color(red: 0.2, green: 0.15, blue: 0.06) : .white)
    }
}
