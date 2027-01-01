import SwiftUI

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
