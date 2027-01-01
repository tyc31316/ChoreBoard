import PhotosUI
import SwiftUI

struct MemberEditor: View {
    private struct Picked: Identifiable { var id = UUID(); var image: UIImage }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Member
    @State private var pick: PhotosPickerItem?
    @State private var cropping: Picked?
    @State private var photoError = false
    @State private var deleting = false
    var board: Board
    var isNew: Bool
    var asMe: Bool

    init(board: Board, member: Member?, asMe: Bool = false) {
        self.board = board; self.asMe = asMe; isNew = member == nil
        let used = Set(board.members.values.map(\.color))
        _draft = State(initialValue: member ?? Member(id: Logic.newCode(), name: "", color: Palette.stored.first { !used.contains($0) } ?? Palette.stored[0]))
    }

    private var trimmed: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SheetForm(title: isNew ? (asMe ? "新增我自己" : "新增家人") : "編輯家人", confirm: "儲存", canConfirm: !trimmed.isEmpty, onConfirm: save) {
            Section {
                VStack(spacing: 12) {
                    Avatar(member: draft, size: 96)
                    PhotosPicker(Photo.image(draft.photo) == nil ? "上傳大頭貼" : "換一張照片", selection: $pick, matching: .images)
                        .buttonStyle(.bordered)
                    if draft.photo != nil { Button("移除照片", role: .destructive) { draft.photo = nil }.buttonStyle(.borderless) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } footer: { if photoError { Text("這張照片打不開，請換一張").foregroundStyle(.red) } }
            Section("名字") {
                TextField("例如：媽媽", text: $draft.name).onChange(of: draft.name) { draft.name = String(draft.name.prefix(12)) }
            }
            Section("顏色") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 12) {
                    ForEach(Array(Palette.stored.enumerated()), id: \.element) { i, c in
                        Button { draft.color = c } label: {
                            Circle().fill(Palette.color(c)).frame(width: 40, height: 40)
                                .overlay { if c == draft.color { Image(systemName: "checkmark").bold().foregroundStyle(.white) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Palette.names[i])
                        .accessibilityAddTraits(c == draft.color ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            if !isNew, draft.id != model.me {
                Button("移除家人", role: .destructive) { deleting = true }
                    .confirmationDialog("要移除\(draft.name)嗎？", isPresented: $deleting, titleVisibility: .visible) {
                        Button("移除", role: .destructive) { dismiss(); model.delete(draft) }
                    }
            }
        }
        .onChange(of: pick) { if let pick { load(pick) } }
        .fullScreenCover(item: $cropping) { p in PhotoCropper(image: p.image) { draft.photo = Photo.dataURL($0) } }
    }

    private func load(_ item: PhotosPickerItem) {
        pick = nil
        Task {
            let image = (try? await item.loadTransferable(type: Data.self)).flatMap { UIImage(data: $0) }
            photoError = image == nil
            cropping = image.map { Picked(image: Crop.prepare($0)) }
        }
    }

    private func save() {
        var m = draft
        m.name = trimmed
        model.save(m, asMe: asMe)
    }
}

/// 裁切範圍：center 是照片座標，zoom 1 是剛好填滿
struct Crop: Equatable {
    static let output: CGFloat = 192, maxZoom: CGFloat = 4
    var size: CGSize
    var center: CGPoint
    var zoom: CGFloat = 1

    init(size: CGSize) { self.size = size; center = CGPoint(x: size.width / 2, y: size.height / 2) }

    var side: CGFloat { min(size.width, size.height) / zoom }
    var rect: CGRect { CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side) }

    /// 不能拖出照片外
    mutating func move(to p: CGPoint, zoom z: CGFloat) {
        zoom = min(Self.maxZoom, max(1, z))
        let h = side / 2
        center = CGPoint(x: min(size.width - h, max(h, p.x)), y: min(size.height - h, max(h, p.y)))
    }

    /// 轉正、把透明處補成白色，並先縮小，拖曳才順
    static func prepare(_ image: UIImage) -> UIImage {
        let k = min(1, 1600 / max(image.size.width * image.scale, image.size.height * image.scale)) * image.scale
        return draw(CGSize(width: max(1, (image.size.width * k).rounded()), height: max(1, (image.size.height * k).rounded()))) { image.draw(in: $0) }
    }

    func render(_ image: UIImage) -> UIImage {
        let k = Self.output / side
        return Self.draw(CGSize(width: Self.output, height: Self.output)) { _ in
            image.draw(in: CGRect(x: -rect.minX * k, y: -rect.minY * k, width: size.width * k, height: size.height * k))
        }
    }

    private static func draw(_ size: CGSize, _ content: (CGRect) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            UIColor.white.setFill()
            ctx.fill(rect)
            content(rect)
        }
    }
}

struct PhotoCropper: View {
    @Environment(\.dismiss) private var dismiss
    @State private var crop: Crop
    @State private var begin: Crop?
    var image: UIImage
    var onDone: (UIImage) -> Void

    init(image: UIImage, onDone: @escaping (UIImage) -> Void) {
        self.image = image; self.onDone = onDone
        _crop = State(initialValue: Crop(size: image.size))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                GeometryReader { g in stage(min(g.size.width, g.size.height)).position(x: g.size.width / 2, y: g.size.height / 2) }
                HStack(spacing: 12) {
                    Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
                    Slider(value: Binding { crop.zoom } set: { crop.move(to: crop.center, zoom: $0) }, in: 1...Crop.maxZoom) { Text("縮放") }
                    Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
                }
                Text("拖曳照片調整位置，用雙指或拉桿放大。").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("調整大頭貼")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { onDone(crop.render(image)); dismiss() } }
            }
        }
    }

    private func stage(_ width: CGFloat) -> some View {
        let k = width / crop.side
        return Image(uiImage: image).resizable()
            .frame(width: crop.size.width * k, height: crop.size.height * k)
            .offset(x: (crop.size.width / 2 - crop.center.x) * k, y: (crop.size.height / 2 - crop.center.y) * k)
            .frame(width: width, height: width)
            .clipShape(.circle)
            .overlay(Circle().strokeBorder(.secondary, lineWidth: 2))
            .contentShape(.circle)
            .gesture(DragGesture().simultaneously(with: MagnifyGesture())
                .onChanged { v in
                    let b = begin ?? crop
                    begin = b
                    let t = v.first?.translation ?? .zero, z = b.zoom * (v.second?.magnification ?? 1)
                    let s = min(b.size.width, b.size.height) / min(Crop.maxZoom, max(1, z)) / width
                    crop.move(to: CGPoint(x: b.center.x - t.width * s, y: b.center.y - t.height * s), zoom: z)
                }
                .onEnded { _ in begin = nil })
            .accessibilityLabel("裁切範圍")
    }
}
