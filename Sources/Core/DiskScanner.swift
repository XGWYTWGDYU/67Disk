import Darwin
import Foundation

struct ScanProgress {
    var files = 0
    var directories = 0
    var bytes: Int64 = 0
    var currentPath = ""
}

struct ScanResult {
    let root: FileNode
    let files: Int
    let directories: Int
    /// 因权限等原因读不了的文件夹。
    let unreadable: [String]
    let duration: TimeInterval
}

enum ScanError: LocalizedError {
    case notADirectory(String)
    case unreadable(String, Int32)

    var errorDescription: String? {
        switch self {
        case .notADirectory(let path): return "“\(path)”不是一个文件夹。"
        case .unreadable(let path, let code): return "无法读取“\(path)”：\(String(cString: strerror(code)))"
        }
    }
}

/// 用 getattrlistbulk 多线程遍历目录树。
///
/// - 不跟随符号链接；
/// - 不进入扫描根目录之外的挂载点（扫描 “/” 时 /Users 等 firmlink 照常进入，
///   而 /System/Volumes/Data 是挂载点，因此不会重复计算）；
/// - 硬链接只计一次；
/// - 不进入尚未下载的云端文件夹，避免扫描触发下载。
final class DiskScanner: @unchecked Sendable {
    private struct Job {
        let node: FileNode
        let path: String
    }

    private struct FileID: Hashable {
        let device: Int32
        let inode: UInt64
    }

    private let path: String
    private let condition = NSCondition()
    // 以下状态均由 condition 保护。
    private var stack: [Job] = []
    private var pending = 0
    private var cancelled = false
    private var progressValue = ScanProgress()
    private var unreadable: [String] = []
    private var seenHardLinks = Set<FileID>()

    private var mountPoints = Set<String>()

    init(path: String) {
        self.path = path
    }

    var progress: ScanProgress {
        condition.lock(); defer { condition.unlock() }
        return progressValue
    }

    var isCancelled: Bool {
        condition.lock(); defer { condition.unlock() }
        return cancelled
    }

    func cancel() {
        condition.lock()
        cancelled = true
        condition.broadcast()
        condition.unlock()
    }

    /// 阻塞直到扫描完成；被取消时返回 nil。请在后台线程调用。
    func run() throws -> ScanResult? {
        let started = Date()
        let rootPath = Self.canonical(path)

        var info = stat()
        guard stat(rootPath, &info) == 0 else { throw ScanError.unreadable(rootPath, errno) }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw ScanError.notADirectory(rootPath) }
        let probe = open(rootPath, O_RDONLY | O_DIRECTORY)
        guard probe >= 0 else { throw ScanError.unreadable(rootPath, errno) }
        close(probe)

        mountPoints = Self.currentMountPoints()
        let root = FileNode(name: rootPath, isDirectory: true, modified: Int64(info.st_mtimespec.tv_sec))
        stack = [Job(node: root, path: rootPath)]
        pending = 1

        // 线程数取中等值：SSD 上足够快，机械硬盘上也不至于频繁寻道。
        DispatchQueue.concurrentPerform(iterations: 4) { _ in work() }

        if isCancelled { return nil }
        root.finalize()
        return ScanResult(root: root,
                          files: progressValue.files,
                          directories: progressValue.directories,
                          unreadable: unreadable.sorted(),
                          duration: Date().timeIntervalSince(started))
    }

    private func work() {
        let capacity = 256 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 8)
        defer { buffer.deallocate() }

        while true {
            condition.lock()
            while stack.isEmpty && pending > 0 && !cancelled { condition.wait() }
            if cancelled || pending == 0 {
                condition.broadcast()
                condition.unlock()
                return
            }
            let job = stack.removeLast()
            progressValue.currentPath = job.path
            condition.unlock()

            read(job, buffer: buffer, capacity: capacity)
        }
    }

    private func read(_ job: Job, buffer: UnsafeMutableRawPointer, capacity: Int) {
        var children: [FileNode] = []
        var subdirectories: [Job] = []
        var files = 0
        var bytes: Int64 = 0
        var failed = false

        let fd = open(job.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        if fd < 0 {
            failed = true
        } else {
            defer { close(fd) }

            var request = attrlist()
            request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            request.commonattr = attrgroup_t(truncatingIfNeeded: ATTR_CMN_RETURNED_ATTRS)
                | attrgroup_t(ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE)
                | attrgroup_t(ATTR_CMN_MODTIME | ATTR_CMN_FLAGS | ATTR_CMN_FILEID)
                | attrgroup_t(ATTR_CMN_ERROR)
            request.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT | ATTR_FILE_ALLOCSIZE)

            while !isCancelled {
                let count = getattrlistbulk(fd, &request, buffer, capacity, 0)
                if count == 0 { break }
                if count < 0 { failed = true; break }

                var entry = UnsafeRawPointer(buffer)
                for _ in 0..<count {
                    let length = Int(entry.loadUnaligned(as: UInt32.self))
                    defer { entry += length }

                    // 各属性按位值从小到大紧密排列；RETURNED_ATTRS、ERROR 固定在最前。
                    var cursor = entry + MemoryLayout<UInt32>.size
                    func take<T>(_ type: T.Type) -> T {
                        let value = cursor.loadUnaligned(as: T.self)
                        cursor += MemoryLayout<T>.size
                        return value
                    }

                    let returned = take(attribute_set_t.self)
                    func has(_ bit: Int32) -> Bool { returned.commonattr & attrgroup_t(bit) != 0 }

                    if has(ATTR_CMN_ERROR) { _ = take(UInt32.self) }
                    guard has(ATTR_CMN_NAME) else { continue }
                    let nameStart = cursor
                    let reference = take(attrreference_t.self)
                    let name = String(cString: (nameStart + Int(reference.attr_dataoffset))
                        .assumingMemoryBound(to: CChar.self))

                    let device = has(ATTR_CMN_DEVID) ? take(Int32.self) : 0
                    let type = has(ATTR_CMN_OBJTYPE) ? take(UInt32.self) : 0
                    let modified = has(ATTR_CMN_MODTIME) ? Int64(take(timespec.self).tv_sec) : 0
                    let flags = has(ATTR_CMN_FLAGS) ? take(UInt32.self) : 0
                    let inode = has(ATTR_CMN_FILEID) ? take(UInt64.self) : 0

                    if type == VDIR.rawValue {
                        let node = FileNode(name: name, isDirectory: true, modified: modified, parent: job.node)
                        children.append(node)
                        let childPath = job.path.hasSuffix("/") ? job.path + name : job.path + "/" + name
                        let dataless = flags & UInt32(SF_DATALESS) != 0
                        if dataless || mountPoints.contains(childPath) {
                            node.isSkipped = true
                        } else {
                            subdirectories.append(Job(node: node, path: childPath))
                        }
                    } else {
                        var links: UInt32 = 1
                        var size: Int64 = 0
                        if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 { links = take(UInt32.self) }
                        if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 { size = take(Int64.self) }
                        if links > 1 && !claim(FileID(device: device, inode: inode)) { size = 0 }
                        children.append(FileNode(name: name, isDirectory: false, size: size,
                                                 modified: modified, parent: job.node))
                        files += 1
                        bytes += size
                    }
                }
            }
        }

        // 每个文件夹节点只会被一个线程处理，这里赋值无需加锁。
        job.node.children = children
        if failed { job.node.isSkipped = true }

        condition.lock()
        stack.append(contentsOf: subdirectories)
        pending += subdirectories.count - 1
        progressValue.files += files
        progressValue.bytes += bytes
        progressValue.directories += 1
        if failed { unreadable.append(job.path) }
        condition.broadcast()
        condition.unlock()
    }

    private func claim(_ id: FileID) -> Bool {
        condition.lock(); defer { condition.unlock() }
        return seenHardLinks.insert(id).inserted
    }

    static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func currentMountPoints() -> Set<String> {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return [] }
        defer { free(list) }
        var result = Set<String>()
        for index in 0..<Int(count) {
            var entry = list[index]
            let mountPoint = withUnsafeBytes(of: &entry.f_mntonname) {
                String(cString: $0.baseAddress!.assumingMemoryBound(to: CChar.self))
            }
            result.insert(mountPoint)
        }
        return result
    }
}
