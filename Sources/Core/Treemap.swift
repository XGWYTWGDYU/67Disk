import CoreGraphics

/// 一个文件夹子树的 squarified treemap 布局。坐标单位由调用者决定（应用里用像素）。
struct Treemap {
    struct Item {
        let node: FileNode
        let rect: CGRect
        /// 根（当前聚焦的文件夹）的第几个子项，用于按分组着色。
        let group: Int
        let depth: Int
        var firstChild = 0
        var childCount = 0
        /// 有子项因太小而省略，需要先给自身铺底色。
        var truncated = false
    }

    /// 广度优先排列：父项一定在子项之前，同一父项的子项连续。
    private(set) var items: [Item] = []

    init(root: FileNode, bounds: CGRect, minimumSide: CGFloat = 2) {
        items.append(Item(node: root, rect: bounds, group: 0, depth: 0))
        var index = 0
        while index < items.count {
            let item = items[index]
            if item.node.isDirectory, item.node.size > 0,
               item.rect.width >= minimumSide, item.rect.height >= minimumSide {
                subdivide(index)
            }
            index += 1
        }
    }

    private mutating func subdivide(_ parentIndex: Int) {
        let parent = items[parentIndex]
        let children = parent.node.children
        let scale = Double(parent.rect.width) * Double(parent.rect.height) / Double(parent.node.size)
        let first = items.count
        var free = parent.rect
        var start = 0

        while start < children.count {
            // 面积不足 1/4 像素的项（以及之后更小的项）不再排布。
            if Double(children[start].size) * scale < 0.25 { break }
            let side = Double(min(free.width, free.height))
            if side <= 0 { break }

            // 向当前行追加子项，直到最差长宽比开始变坏。
            var end = start
            var sum = 0.0
            var worst = Double.infinity
            let largest = Double(children[start].size) * scale
            while end < children.count {
                let area = Double(children[end].size) * scale
                if area <= 0 { break }
                let newSum = sum + area
                let ratio = max(side * side * largest / (newSum * newSum),
                                newSum * newSum / (side * side * area))
                if ratio > worst { break }
                worst = ratio
                sum = newSum
                end += 1
            }

            let thickness = CGFloat(sum / side)
            let horizontal = free.width >= free.height // 行沿短边放置
            var offset = horizontal ? free.minY : free.minX
            for i in start..<end {
                let length = CGFloat(Double(children[i].size) * scale / Double(thickness))
                let rect = horizontal
                    ? CGRect(x: free.minX, y: offset, width: thickness, height: length)
                    : CGRect(x: offset, y: free.minY, width: length, height: thickness)
                offset += length
                items.append(Item(node: children[i], rect: rect,
                                  group: parent.depth == 0 ? i : parent.group,
                                  depth: parent.depth + 1))
            }
            if horizontal {
                free = CGRect(x: free.minX + thickness, y: free.minY,
                              width: max(0, free.width - thickness), height: free.height)
            } else {
                free = CGRect(x: free.minX, y: free.minY + thickness,
                              width: free.width, height: max(0, free.height - thickness))
            }
            start = end
        }

        items[parentIndex].firstChild = first
        items[parentIndex].childCount = items.count - first
        items[parentIndex].truncated = start < children.count && children[start].size > 0
    }

    /// 包含该点的最深一层节点。
    func node(at point: CGPoint) -> FileNode? {
        guard let root = items.first, root.rect.contains(point) else { return nil }
        var current = root
        descend: while current.childCount > 0 {
            for child in items[current.firstChild..<current.firstChild + current.childCount]
            where child.rect.contains(point) {
                current = child
                continue descend
            }
            break
        }
        return current.node
    }

    /// 节点的矩形；节点太小没有排布时返回最近的祖先。
    func rect(for node: FileNode) -> CGRect? {
        guard let root = items.first, node.isDescendant(of: root.node) else { return nil }
        var current = root
        for step in node.lineage.drop(while: { $0 !== root.node }).dropFirst() {
            let range = current.firstChild..<current.firstChild + current.childCount
            guard let next = items[range].first(where: { $0.node === step }) else { break }
            current = next
        }
        return current.rect
    }
}
