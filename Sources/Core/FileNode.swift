import Foundation

/// 扫描结果树中的一个文件或文件夹。
final class FileNode {
    /// 根节点保存完整路径，其余节点只保存文件名。
    let name: String
    let isDirectory: Bool
    /// 实际占用的磁盘空间（字节）。
    var size: Int64
    /// 子树中的文件数；文件自身计 1。
    var fileCount: Int
    /// 修改时间（Unix 秒）；文件夹取子树中最新的。
    var modified: Int64
    /// 按 size 从大到小排列。
    var children: [FileNode] = []
    weak var parent: FileNode?
    /// 文件夹内容没有读取（挂载点、云端未下载或无权限），大小不代表实际占用。
    var isSkipped = false

    init(name: String, isDirectory: Bool, size: Int64 = 0, modified: Int64 = 0, parent: FileNode? = nil) {
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.fileCount = isDirectory ? 0 : 1
        self.modified = modified
        self.parent = parent
    }

    var path: String {
        guard let parent else { return name }
        let base = parent.path
        return base.hasSuffix("/") ? base + name : base + "/" + name
    }

    var displayName: String {
        guard parent == nil else { return name }
        return name == "/" ? "/" : (name as NSString).lastPathComponent
    }

    /// 从根节点到自身。
    var lineage: [FileNode] {
        var chain = [self]
        while let up = chain[chain.count - 1].parent { chain.append(up) }
        return chain.reversed()
    }

    func isDescendant(of other: FileNode) -> Bool {
        var node: FileNode? = self
        while let current = node {
            if current === other { return true }
            node = current.parent
        }
        return false
    }

    /// 子树里是否有没读取内容的文件夹（这时显示的大小和文件数偏小）。
    var containsSkipped: Bool {
        isSkipped || children.contains { $0.isDirectory && $0.containsSkipped }
    }

    static func bySize(_ a: FileNode, _ b: FileNode) -> Bool {
        a.size != b.size ? a.size > b.size : a.name < b.name
    }

    /// 自底向上汇总大小并排序。
    func finalize() {
        guard isDirectory else { return }
        var total: Int64 = 0
        var count = 0
        var newest = modified
        for child in children {
            child.finalize()
            total += child.size
            count += child.fileCount
            newest = max(newest, child.modified)
        }
        size = total
        fileCount = count
        modified = newest
        children.sort(by: FileNode.bySize)
    }

    /// 从树中摘除（文件已移到废纸篓后调用），并更新所有祖先。
    func removeFromParent() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var node: FileNode? = parent
        while let current = node {
            current.size -= size
            current.fileCount -= fileCount
            current.parent?.children.sort(by: FileNode.bySize)
            node = current.parent
        }
    }
}
