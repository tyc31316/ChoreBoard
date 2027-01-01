import FirebaseCore
import SwiftUI

struct SettingsView: View {
    private struct Editing: Identifiable { var id = UUID(); var member: Member? }

    @Environment(AppModel.self) private var model
    @State private var editing: Editing?
    var board: Board

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ChoreListView(board: board) } label: {
                        LabeledContent { Text("\(ChoreListView.active(board).count) 件") } label: { Label("家事設定", systemImage: "checklist") }
                    }
                }
                Section("家人") {
                    ForEach(board.memberList) { m in
                        Button { editing = Editing(member: m) } label: {
                            PersonRow(members: [m], title: m.name + (m.id == model.me ? "（我）" : ""))
                        }
                        .tint(.primary)
                    }
                    Button("新增家人", systemImage: "person.badge.plus") { editing = Editing(member: nil) }
                }
                if let code = model.code { invite(code) }
                Section { LeaveButton(title: "離開這個看板") }
            }
            .navigationTitle("設定")
        }
        .sheet(item: $editing) { MemberEditor(board: board, member: $0.member) }
    }

    private func invite(_ code: String) -> some View {
        let shown = Logic.showCode(code)
        return Section {
            LabeledContent("家庭代碼") { Text(shown).font(.body.monospaced()).textSelection(.enabled) }
            if model.store.isShared {
                ShareLink(item: Self.invitation(code)) { Label("傳送邀請", systemImage: "square.and.arrow.up") }
            }
        } header: { Text("邀請家人") } footer: {
            Text(model.store.isShared ? "家人用這個 app 或網頁版，輸入同一組代碼就能加入。知道代碼的人都能查看和修改，只傳給家人就好。"
                 : "試用模式下，家人的裝置無法用這個代碼加入。")
        }
    }

    static func invitation(_ code: String) -> String {
        let text = "一起用「歐拉做家事」！家庭代碼：\(Logic.showCode(code))"
        guard let project = FirebaseApp.app()?.options.projectID else { return text }
        return text + "\n沒有裝 app 的話，打開連結後，先「加入主畫面」，再從主畫面打開，輸入代碼：\nhttps://\(project).web.app/#join=\(code)"
    }
}

struct ChoreListView: View {
    private enum Sheet: Identifiable {
        case edit(Chore), new, presets
        var id: String { switch self { case .edit(let c): c.id; case .new: "new"; case .presets: "presets" } }
    }

    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    var board: Board

    /// 做完或跳過的一次性家事不用再設定
    static func active(_ board: Board) -> [Chore] {
        board.choreList.filter { c in
            let e = board.entries[c.id]
            return !(c.rule == .once && (e?.done == true || e?.skipped == true))
        }.stableSorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        List {
            Section {
                Button("新增家事", systemImage: "plus") { sheet = .new }
                Button("挑選常見家事", systemImage: "sparkles") { sheet = .presets }
            }
            ForEach(Logic.byFrequency(Self.active(board)), id: \.title) { title, chores in
                Section("\(title)　\(chores.count)") {
                    ForEach(chores) { c in
                        Button { sheet = .edit(c) } label: {
                            let who = board.names(c.assignees)
                            PersonRow(members: board.known(c.assignees), title: c.title,
                                      detail: detailText([c.rule == .daily ? "" : Wording.schedule(c, today: model.today), who.isEmpty ? "開放認領" : "固定由\(who)做"]))
                        }
                        .tint(.primary)
                    }
                }
            }
        }
        .navigationTitle("家事設定")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) {
            switch $0 {
            case .edit(let c): ChoreEditor(board: board, chore: c)
            case .new: ChoreEditor(board: board, chore: nil)
            case .presets: PresetsSheet(board: board)
            }
        }
    }
}

struct PresetsSheet: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Set<String> = []
    var board: Board

    var body: some View {
        let have = Set(board.chores.values.map(\.title)), list = Preset.all.filter { !have.contains($0.title) }
        SheetForm(title: "常見家事", confirm: list.isEmpty ? nil : "加入", canConfirm: !picked.isEmpty,
                  onConfirm: { model.add(list.filter { picked.contains($0.id) }) }) {
            if list.isEmpty { Text("常見家事都加入了。") } else {
                Section {
                    ForEach(list) { p in
                        Toggle(isOn: Binding { picked.contains(p.id) } set: { if $0 { picked.insert(p.id) } else { picked.remove(p.id) } }) {
                            Text(p.title)
                            Text(Wording.schedule(p.chore, today: model.today))
                        }
                    }
                } footer: { Text("之後可以再改時間和負責的人。") }
            }
        }
    }
}
