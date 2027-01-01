import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch model.phase {
            case .starting: ProgressView("載入中…")
            case .unreachable:
                ContentUnavailableView {
                    Label("連不上「歐拉做家事」", systemImage: "wifi.slash")
                } description: {
                    Text("請檢查網路後再試一次。")
                } actions: {
                    Button("重新連線") { Task { await model.start() } }.buttonStyle(.borderedProminent)
                }
            case .ready:
                if model.code == nil { WelcomeView() }
                else if let board = model.board {
                    if model.myself == nil { WhoAmIView(board: board) } else { MainView(board: board) }
                } else {
                    VStack(spacing: 24) {
                        ProgressView("載入中…")
                        LeaveButton(title: "換一個家庭")
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { ToastView(toast: model.toast) }
        .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
        .task { if model.phase == .starting { await model.start() } }
        .onChange(of: scenePhase) { if scenePhase == .active { model.refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.refreshDay() }
    }
}

private struct ToastView: View {
    var toast: AppModel.Toast?

    var body: some View {
        ZStack {
            if let toast {
                Text(toast.text).font(.subheadline.weight(.medium))
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.regularMaterial, in: .capsule)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .padding(.horizontal).padding(.bottom, 72)
        .animation(.snappy, value: toast)
        .allowsHitTesting(false)
        .onChange(of: toast) { if let toast { AccessibilityNotification.Announcement(toast.text).post() } }
    }
}

struct LeaveButton: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false
    var title: String

    var body: some View {
        Button(title, role: .destructive) { asking = true }
            .confirmationDialog("要離開這個家庭看板嗎？", isPresented: $asking, titleVisibility: .visible) {
                Button("離開", role: .destructive) { model.leave() }
            } message: {
                Text("家事資料不會刪除，之後輸入家庭代碼就能再加入。")
            }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(.logo).resizable().frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 22)).accessibilityHidden(true)
                    Text("歐拉做家事").font(.largeTitle.bold())
                    Text("看看今天還有什麼家事，各自認領。").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if !model.store.isShared {
                Section { Label("目前是試用模式，資料只存在這台裝置。", systemImage: "iphone").font(.subheadline) }
            }
            Section("建立新家庭") {
                TextField("家庭名稱，例如：陳家", text: $name).onChange(of: name) { name = String(name.prefix(20)) }
                Button("建立家庭看板") { run { await model.createFamily(trimmed) } }.disabled(trimmed.isEmpty)
            }
            Section {
                TextField("家人給你的代碼或連結", text: $code)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("加入家庭") { run { error = await model.join(code) } }.disabled(code.isEmpty)
            } header: { Text("加入家人的家庭") } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .disabled(busy)
    }

    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task { await work(); busy = false }
    }
}

struct WhoAmIView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false
    var board: Board

    var body: some View {
        NavigationStack {
            List {
                if !board.members.isEmpty {
                    Section("你是哪一位？") {
                        ForEach(board.memberList) { m in
                            Button { model.become(m.id) } label: { PersonRow(members: [m], title: m.name) }.tint(.primary)
                        }
                    }
                }
                Section {
                    Button(board.members.isEmpty ? "新增我自己" : "我不在名單上", systemImage: "person.badge.plus") { adding = true }
                } header: { if board.members.isEmpty { Text("先把自己加進來。") } }
                Section { LeaveButton(title: "換一個家庭") }
            }
            .navigationTitle(board.familyName)
            .sheet(isPresented: $adding) { MemberEditor(board: board, member: nil, asMe: true) }
        }
    }
}

struct MainView: View {
    enum Tab { case today, calendar, records, settings }
    @State private var tab = Tab.today
    var board: Board

    var body: some View {
        TabView(selection: $tab) {
            TodayView(board: board).tabItem { Label("今天", systemImage: "checklist") }.tag(Tab.today)
            CalendarView(board: board).tabItem { Label("日曆", systemImage: "calendar") }.tag(Tab.calendar)
            RecordsView(board: board).tabItem { Label("紀錄", systemImage: "trophy") }.tag(Tab.records)
            SettingsView(board: board).tabItem { Label("設定", systemImage: "gearshape") }.tag(Tab.settings)
        }
    }
}
