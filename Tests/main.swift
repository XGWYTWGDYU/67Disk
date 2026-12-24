import CoreGraphics
import Foundation

// 用法：core-tests <可写的临时目录>
var failures = 0
func check(_ condition: Bool, _ message: String) {
    print((condition ? "  通过  " : "  失败  ") + message)
    if !condition { failures += 1 }
}

let fm = FileManager.default
// 每次新建一个独有名字的目录，结束时只删它。
let base = DiskScanner.canonical(CommandLine.arguments[1]) + "/fixture-" + UUID().uuidString
try fm.createDirectory(atPath: base + "/a/deep", withIntermediateDirectories: true)
try fm.createDirectory(atPath: base + "/b", withIntermediateDirectories: true)
try fm.createDirectory(atPath: base + "/locked", withIntermediateDirectories: true)

func write(_ path: String, _ bytes: Int) throws {
    var data = Data(count: bytes)
    data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, bytes) }
    try data.write(to: URL(fileURLWithPath: base + "/" + path))
}
try write("a/big.mov", 3_000_000)
try write("a/deep/中文 文件.txt", 500_000)
try write("b/small.bin", 10_000)
try write("locked/secret", 10_000)
link(base + "/a/big.mov", base + "/b/hardlink.mov")
symlink(base + "/a", base + "/b/link-to-a")
for i in 0..<3000 { try write("b/many-\(String(repeating: "x", count: 100))-\(i)", 1) }
chmod(base + "/locked", 0)

func du(_ path: String) -> Int64 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/du")
    process.arguments = ["-sk", path]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()
    try! process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return Int64(output.split(separator: "\t")[0])! * 1024
}

print("扫描")
let result = try DiskScanner(path: base).run()!
let root = result.root
func child(_ node: FileNode, _ name: String) -> FileNode? { node.children.first { $0.name == name } }

check(root.size == du(base), "总大小与 du 一致（\(root.size)）")
check(result.files == 3005, "文件数正确，超过一次 getattrlistbulk 的缓冲区（\(result.files)）")
check(result.unreadable == [base + "/locked"], "无权限的文件夹被记录")
check(root.children.first { $0.name == "locked" }!.isSkipped, "读不了的文件夹标记为未扫描")
let a = child(root, "a")!, b = child(root, "b")!
let links = [child(a, "big.mov")!.size, child(b, "hardlink.mov")!.size].sorted()
check(links[0] == 0 && links[1] >= 3_000_000, "硬链接只计一次")
check(child(b, "link-to-a")!.isDirectory == false, "不跟随符号链接")
check(child(child(a, "deep")!, "中文 文件.txt")!.path == base + "/a/deep/中文 文件.txt", "路径拼接正确")
check(zip(root.children, root.children.dropFirst()).allSatisfy { $0.size >= $1.size }, "子项按大小降序")
check((try? DiskScanner(path: base + "/a/big.mov").run()) == nil, "扫描文件时报错")

let cancelled = DiskScanner(path: base)
cancelled.cancel()
let afterCancel = try cancelled.run()
check(afterCancel.map { _ in false } ?? true, "取消后返回 nil")

print("布局与渲染")
let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
let map = Treemap(root: root, bounds: bounds)
check(map.items.allSatisfy { bounds.insetBy(dx: -0.01, dy: -0.01).contains($0.rect) }, "矩形都在画布内")
let areaPerByte = Double(bounds.width * bounds.height) / Double(root.size)
check(map.items.allSatisfy {
    abs(Double($0.rect.width * $0.rect.height) - Double($0.node.size) * areaPerByte) < 1
}, "面积与大小成正比")
let leaves = map.items.filter { $0.childCount == 0 && $0.rect.width > 2 && $0.rect.height > 2 }
check(leaves.allSatisfy {
    map.node(at: CGPoint(x: $0.rect.midX, y: $0.rect.midY)) === $0.node
}, "点击测试命中对应文件")
check(map.rect(for: a) == map.items.first { $0.node === a }?.rect, "能按节点查到矩形")
check(TreemapRenderer.image(for: map, width: 800, height: 600, mode: .kind)?.width == 800, "渲染出图像")

print("废纸篓保护（只做检查，不删任何东西）")
let folderA = child(root, "a")!, deep = child(folderA, "deep")!
let file = child(deep, "中文 文件.txt")!
func allows(_ node: FileNode, _ focus: FileNode) -> Bool { TrashPolicy.allows(node, root: root, focus: focus) }
check(!allows(root, root), "不能删扫描根目录")
check(!allows(folderA, folderA), "不能删正在查看的文件夹本身")
check(!allows(folderA, deep) && !allows(child(root, "b")!, folderA), "不能删当前视图之外的项目")
check(!allows(child(root, "locked")!, root), "不能删没扫描内容的文件夹")
let otherTree = try DiskScanner(path: base).run()!.root
check(!allows(child(otherTree, "a")!, root), "不能删旧扫描树上的节点")
check(allows(file, root) && allows(deep, folderA), "视图内的项目可以删")
check(root.containsSkipped && !folderA.containsSkipped, "能发现子树里有未扫描内容")
check(TrashPolicy.stillMatchesDisk(file), "磁盘未变化时通过复核")
try fm.moveItem(atPath: deep.path, toPath: base + "/moved")
symlink(base + "/moved", base + "/a/deep")
check(!TrashPolicy.stillMatchesDisk(file), "父目录被换成符号链接后拒绝")
check(!TrashPolicy.stillMatchesDisk(deep), "文件夹被换成其他类型后拒绝")

print("删除节点")
let before = (root.size, root.fileCount, a.size)
a.removeFromParent()
check(root.size == before.0 - before.2 && root.fileCount < before.1, "祖先大小与文件数同步更新")
check(!root.children.contains { $0 === a }, "节点已移除")

print("分类")
check(FileKind.of("x.MP4") == .video && FileKind.of(".zip") == .other && FileKind.of("noext") == .other,
      "按扩展名分类")

chmod(base + "/locked", 0o755)
try? fm.removeItem(atPath: base)
print(failures == 0 ? "全部通过" : "\(failures) 项失败")
exit(failures == 0 ? 0 : 1)
