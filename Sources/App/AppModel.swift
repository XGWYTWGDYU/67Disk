import AppKit
import Observation

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var root: FileNode?
    /// 当前 treemap 显示的文件夹。
    private(set) var focus: FileNode?
    var selection: FileNode?
    var hovered: FileNode?
    var colorMode = ColorMode(rawValue: UserDefaults.standard.string(forKey: "colorMode") ?? "") ?? .folder {
        didSet { UserDefaults.standard.set(colorMode.rawValue, forKey: "colorMode") }
    }
    /// 树内容变化（删除）时递增，让视图重新布局。
    private(set) var revision = 0

    private(set) var isScanning = false
    private(set) var scanningPath = ""
    private(set) var progress = ScanProgress()
    /// 扫描整个卷时卷的已用空间，用来估算进度。
    private(set) var volumeUsed: Int64?
    private(set) var unreadableCount = 0
    private(set) var duration: TimeInterval = 0

    var errorMessage: String?
    var pendingTrash: FileNode?

    @ObservationIgnored private var scanner: DiskScanner?

    // MARK: - 扫描

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "扫描"
        if panel.runModal() == .OK, let url = panel.url {
            scan(url.path)
        }
    }

    func scan(_ path: String, restoring relative: [String] = []) {
        scanner?.cancel()
        let scanner = DiskScanner(path: path)
        self.scanner = scanner
        isScanning = true
        scanningPath = path
        progress = ScanProgress()
        volumeUsed = Volume.used(atMountPoint: DiskScanner.canonical(path))
        hovered = nil
        pendingTrash = nil

        Task {
            while self.scanner === scanner {
                progress = scanner.progress
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try scanner.run() }
            DispatchQueue.main.async {
                self.finish(scanner, outcome, restoring: relative)
            }
        }
    }

    private func finish(_ finished: DiskScanner, _ outcome: Result<ScanResult?, Error>,
                        restoring relative: [String]) {
        // 已被新的扫描取代时丢弃结果。
        guard scanner === finished else { return }
        scanner = nil
        isScanning = false

        switch outcome {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(nil):
            break // 取消：保留原来的结果
        case .success(let result?):
            root = result.root
            unreadableCount = result.unreadable.count
            duration = result.duration
            selection = nil
            var node = result.root
            for name in relative {
                guard let next = node.children.first(where: { $0.name == name && $0.isDirectory }) else { break }
                node = next
            }
            focus = node
            revision += 1
        }
    }

    func cancelScan() {
        scanner?.cancel()
        scanner = nil
        isScanning = false
    }

    func rescan() {
        guard let root, let focus else { return }
        scan(root.name, restoring: focus.lineage.dropFirst().map(\.name))
    }

    func close() {
        root = nil
        focus = nil
        selection = nil
        hovered = nil
        pendingTrash = nil
    }

    // MARK: - 浏览

    /// 选中项在当前聚焦文件夹下的那一层祖先（仅当它是文件夹时）。
    private var zoomTarget: FileNode? {
        guard let focus, let selection, selection !== focus else { return nil }
        let chain = selection.lineage
        guard let index = chain.firstIndex(where: { $0 === focus }), index + 1 < chain.count else { return nil }
        let next = chain[index + 1]
        return next.isDirectory && !next.children.isEmpty ? next : nil
    }

    var canZoomIn: Bool { zoomTarget != nil }
    var canZoomOut: Bool { focus?.parent != nil }

    func zoomIn() {
        if let target = zoomTarget { show(target) }
    }

    func zoomOut() {
        if let parent = focus?.parent { show(parent) }
    }

    func show(_ folder: FileNode) {
        guard folder.isDirectory else { return }
        focus = folder
        hovered = nil
        if let selection, selection === folder || !selection.isDescendant(of: folder) {
            self.selection = nil
        }
    }

    /// 在 “文件 → 所在文件夹 → … ” 之间移动选中层级。
    func selectParent() {
        guard let focus, let parent = selection?.parent, parent !== focus else { return }
        selection = parent
    }

    // MARK: - 对选中项的操作

    private var selectionURL: URL? {
        selection.map { URL(fileURLWithPath: $0.path) }
    }

    func revealSelection() {
        if let url = selectionURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func openSelection() {
        if let url = selectionURL, !NSWorkspace.shared.open(url) {
            errorMessage = "无法打开“\(url.lastPathComponent)”。"
        }
    }

    func copyPath() {
        guard let path = selection?.path else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    var canTrash: Bool {
        guard !isScanning, let selection, let root, let focus else { return false }
        return TrashPolicy.allows(selection, root: root, focus: focus)
    }

    func requestTrash() {
        guard canTrash else { return }
        pendingTrash = selection
    }

    func trash(_ node: FileNode) {
        // 确认框弹出期间状态可能已经变了（例如换了扫描目录），动手前重新检查一遍。
        guard !isScanning, let root, let focus,
              TrashPolicy.allows(node, root: root, focus: focus) else { return }
        guard TrashPolicy.stillMatchesDisk(node) else {
            errorMessage = "“\(node.name)”在扫描之后发生了变化，没有删除任何内容。请重新扫描。"
            return
        }
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: node.path), resultingItemURL: nil)
        } catch {
            errorMessage = "移到废纸篓失败：\(error.localizedDescription)"
            return
        }
        selection = nil
        hovered = nil
        node.removeFromParent()
        revision += 1
    }
}

struct Volume: Identifiable {
    let url: URL
    let name: String
    let total: Int64
    let free: Int64

    var id: URL { url }
    var used: Int64 { total - free }

    static func mounted() -> [Volume] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  let total = values.volumeTotalCapacity, total > 0 else { return nil }
            return Volume(url: url, name: values.volumeName ?? url.lastPathComponent,
                          total: Int64(total), free: Int64(values.volumeAvailableCapacity ?? 0))
        }
    }

    static func used(atMountPoint path: String) -> Int64? {
        mounted().first { $0.url.path == path }?.used
    }
}

extension Int64 {
    var byteString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
