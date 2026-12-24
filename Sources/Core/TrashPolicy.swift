import Darwin
import Foundation

/// 决定一个扫描结果节点能否移到废纸篓。只做检查，从不改动磁盘。
enum TrashPolicy {
    /// 只允许当前视图里面的项目：扫描根目录、正在查看的文件夹本身、
    /// 旧扫描树上的节点、以及没有扫描内容的文件夹都不行。
    static func allows(_ node: FileNode, root: FileNode, focus: FileNode) -> Bool {
        node !== root && node !== focus && !node.isSkipped
            && focus.isDescendant(of: root) && node.isDescendant(of: focus)
    }

    /// 动手前确认磁盘上的东西仍是扫描时看到的那个：
    /// 类型没有变，路径中间也没有被换成指向别处的符号链接。
    static func stillMatchesDisk(_ node: FileNode) -> Bool {
        guard let parent = node.parent else { return false }
        let parentPath = parent.path
        guard DiskScanner.canonical(parentPath) == parentPath else { return false }
        var info = stat()
        guard lstat(node.path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT == S_IFDIR) == node.isDirectory
    }
}
