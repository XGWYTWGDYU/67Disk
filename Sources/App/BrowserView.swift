import SwiftUI

struct BrowserView: View {
    @Bindable var model: AppModel
    let focus: FileNode

    var body: some View {
        VStack(spacing: 0) {
            Breadcrumb(model: model, focus: focus)
            Divider()
            HSplitView {
                TreemapView(model: model, focus: focus, selection: model.selection,
                            colorMode: model.colorMode, revision: model.revision)
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                Sidebar(model: model, focus: focus)
                    .frame(minWidth: 240, idealWidth: 290, maxWidth: 460, maxHeight: .infinity)
            }
            Divider()
            StatusBar(model: model)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { model.zoomOut() } label: { Label("返回上一层", systemImage: "arrow.up") }
                    .disabled(!model.canZoomOut)
                Button { model.zoomIn() } label: { Label("进入下一层", systemImage: "plus.magnifyingglass") }
                    .disabled(!model.canZoomIn)
                Button { model.rescan() } label: { Label("重新扫描", systemImage: "arrow.clockwise") }
                Button { model.chooseFolder() } label: { Label("扫描文件夹", systemImage: "folder") }
                Button { model.revealSelection() } label: { Label("在访达中显示", systemImage: "eye") }
                    .disabled(model.selection == nil)
                Button { model.requestTrash() } label: { Label("移到废纸篓", systemImage: "trash") }
                    .disabled(!model.canTrash)
                Picker("配色", selection: $model.colorMode) {
                    ForEach(ColorMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
    }
}

private struct Breadcrumb: View {
    let model: AppModel
    let focus: FileNode

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                trail
            }
            // 路径太长时让当前文件夹保持可见。
            .onChange(of: ObjectIdentifier(focus), initial: true) {
                proxy.scrollTo(focus.id, anchor: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var trail: some View {
            HStack(spacing: 4) {
                Button { model.close() } label: { Image(systemName: "house") }
                    .buttonStyle(.borderless)
                    .help("返回起始页")
                ForEach(Array(focus.lineage.enumerated()), id: \.offset) { index, node in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Button(index == 0 ? node.name : node.displayName) { model.show(node) }
                        .buttonStyle(.borderless)
                        .fontWeight(node === focus ? .semibold : .regular)
                        .id(node.id)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}

private struct Sidebar: View {
    let model: AppModel
    let focus: FileNode

    private let limit = 300

    var body: some View {
        // 读取 revision，使删除后列表跟着刷新。
        let _ = model.revision
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(focus.displayName).font(.headline).lineLimit(1).truncationMode(.middle)
                Text("\(focus.size.byteString) · \(focus.fileCount) 个文件")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(10)

            if model.colorMode != .folder { Legend(mode: model.colorMode) }
            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(focus.children.prefix(limit).enumerated()), id: \.element.id) { index, node in
                        row(node, index: index)
                    }
                    if focus.children.count > limit {
                        Text("另有 \(focus.children.count - limit) 项较小的内容")
                            .font(.caption).foregroundStyle(.secondary).padding(8)
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func row(_ node: FileNode, index: Int) -> some View {
        let share = focus.size > 0 ? Double(node.size) / Double(focus.size) : 0
        let selected = model.selection.map { $0.isDescendant(of: node) } ?? false
        return HStack(spacing: 8) {
            if model.colorMode == .folder {
                RoundedRectangle(cornerRadius: 3).fill(Color(Palette.folder(index)))
                    .frame(width: 10, height: 10)
            }
            Image(systemName: node.isDirectory ? "folder.fill" : "doc")
                .foregroundStyle(.secondary).frame(width: 16)
            Text(node.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 0) {
                if node.isSkipped {
                    Text("未扫描").foregroundStyle(.secondary)
                        .help("挂载的其他磁盘、尚未下载的云端文件夹，或无权读取")
                } else {
                    Text(node.size.byteString).monospacedDigit()
                    Text(share, format: .percent.precision(.fractionLength(1)))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(selected ? Color.accentColor.opacity(0.25) : .clear)
        .contentShape(Rectangle())
        .help(node.name)
        // 不用 onTapGesture(count: 2)，它会让单击延迟响应。
        .onTapGesture {
            if NSApp.currentEvent?.clickCount == 2 {
                model.show(node)
            } else {
                model.selection = node
            }
        }
    }
}

private struct Legend: View {
    let mode: ColorMode

    var body: some View {
        let entries: [(String, RGB)] = mode == .kind
            ? FileKind.allCases.map { ($0.title, $0.color) }
            : FileAge.allCases.map { ($0.title, $0.color) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)],
                  alignment: .leading, spacing: 4) {
            ForEach(entries, id: \.0) { title, color in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(color)).frame(width: 10, height: 10)
                    Text(title).font(.caption)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

private struct StatusBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            if let node = model.hovered ?? model.selection {
                Text(node.path).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(node.size.byteString).monospacedDigit().fontWeight(.medium)
            } else {
                Text(summary).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
            }
            if model.unreadableCount > 0 {
                Button("\(model.unreadableCount) 个文件夹无权读取…") {
                    let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
                    NSWorkspace.shared.open(URL(string: pane)!)
                }
                .buttonStyle(.link)
                .help("在“系统设置 → 隐私与安全性 → 完全磁盘访问权限”中允许 67Disk，然后重新扫描")
            }
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .frame(height: 28)
    }

    private var summary: String {
        var text = "扫描用时 \(model.duration.formatted(.number.precision(.fractionLength(1)))) 秒"
        if let used = model.volumeUsed, let root = model.root {
            text += " · 卷已用 \(used.byteString)，其中扫描到 \(root.size.byteString)"
        }
        return text
    }
}

extension FileNode: Identifiable {}

extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
