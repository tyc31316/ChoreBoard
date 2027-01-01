import SwiftUI
import WidgetKit

// app 和 widget 都會用到的小元件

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
    @Environment(\.widgetRenderingMode) private var mode
    var member: Member?
    var size: CGFloat = 34

    var body: some View {
        Group {
            if let member {
                if let photo = Photo.image(member.photo) {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .clipShape(.circle).padding(size / 17)
                        .background(Palette.color(member.color), in: .circle)
                } else if mode != .fullColor {
                    // 單色的主畫面和鎖定畫面沒有底色，改成外框才看得到字
                    Text(String(member.name.prefix(1))).font(.system(size: size * 0.46, weight: .semibold))
                        .frame(width: size, height: size)
                        .overlay(Circle().strokeBorder(lineWidth: 1.5))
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
    var size: CGFloat = 34

    var body: some View {
        if members.count < 2 {
            Avatar(member: members.first, size: size)
        } else {
            let small = size * 0.82
            HStack(spacing: -7) {
                ForEach(members.prefix(members.count > 3 ? 2 : 3)) { Avatar(member: $0, size: small) }
                if members.count > 3 {
                    Text("+\(members.count - 2)").font(.caption.bold())
                        .frame(width: small, height: small).background(Color(.systemGray4), in: .circle)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

/// 今天的進度，一件一格：綠色做完了，金色有人認領，灰色還沒人做
struct ProgressBar: View {
    @Environment(\.widgetRenderingMode) private var mode
    var items: [Item]
    var height: CGFloat = 8

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { i in
                Capsule().fill(color(i)).frame(height: height)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(items.count) 件裡做完了 \(items.filter(\.done).count) 件")
    }

    private func color(_ i: Item) -> Color {
        // 單色時只能用深淺區分
        if mode != .fullColor { return .primary.opacity(i.done ? 1 : i.assignees.isEmpty ? 0.2 : 0.5) }
        return i.done ? .green : i.assignees.isEmpty ? Color(.systemGray4) : .yellow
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
