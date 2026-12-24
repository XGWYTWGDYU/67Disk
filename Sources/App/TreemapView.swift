import AppKit
import SwiftUI

struct TreemapView: NSViewRepresentable {
    let model: AppModel
    let focus: FileNode
    let selection: FileNode?
    let colorMode: ColorMode
    let revision: Int

    func makeNSView(context: Context) -> TreemapNSView {
        TreemapNSView(model: model)
    }

    func updateNSView(_ view: TreemapNSView, context: Context) {
        view.update(focus: focus, selection: selection, colorMode: colorMode, revision: revision)
    }
}

final class TreemapNSView: NSView {
    private struct Key: Equatable {
        let focus: ObjectIdentifier
        let mode: ColorMode
        let revision: Int
        let width: Int
        let height: Int
    }

    private let model: AppModel
    private var focus: FileNode?
    private var selection: FileNode?
    private var colorMode = ColorMode.folder
    private var revision = 0

    private var treemap: Treemap?
    private var image: NSImage?
    private var renderedKey: Key?
    private var hovered: FileNode?

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow,
                                                 .inVisibleRect],
                                       owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(focus: FileNode, selection: FileNode?, colorMode: ColorMode, revision: Int) {
        if focus !== self.focus || revision != self.revision { hovered = nil }
        self.focus = focus
        self.selection = selection
        self.colorMode = colorMode
        self.revision = revision
        needsDisplay = true
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// 布局与位图按像素计算；拖动改变窗口大小时只拉伸旧图，松手后再重画。
    private func renderIfNeeded() {
        guard let focus else { return }
        let pixels = convertToBacking(bounds.size)
        let key = Key(focus: ObjectIdentifier(focus), mode: colorMode, revision: revision,
                      width: Int(pixels.width), height: Int(pixels.height))
        if key == renderedKey { return }
        if inLiveResize, let old = renderedKey,
           old.focus == key.focus, old.mode == key.mode, old.revision == key.revision { return }

        let map = Treemap(root: focus, bounds: CGRect(x: 0, y: 0, width: key.width, height: key.height),
                          minimumSide: 3)
        treemap = map
        image = TreemapRenderer.image(for: map, width: key.width, height: key.height, mode: colorMode)
            .map { NSImage(cgImage: $0, size: bounds.size) }
        renderedKey = key
    }

    private func viewRect(for node: FileNode) -> NSRect? {
        guard let treemap, let key = renderedKey, key.width > 0, key.height > 0,
              let rect = treemap.rect(for: node) else { return nil }
        let sx = bounds.width / CGFloat(key.width), sy = bounds.height / CGFloat(key.height)
        return NSRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy)
    }

    private func node(at event: NSEvent) -> FileNode? {
        guard let treemap, let key = renderedKey, bounds.width > 0, bounds.height > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        return treemap.node(at: CGPoint(x: point.x * CGFloat(key.width) / bounds.width,
                                        y: point.y * CGFloat(key.height) / bounds.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        renderIfNeeded()
        NSColor(white: 0.15, alpha: 1).setFill()
        bounds.fill()
        image?.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)

        if let hovered, hovered !== selection, let rect = viewRect(for: hovered) {
            NSColor.white.withAlphaComponent(0.8).setStroke()
            NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        if let selection, selection !== focus, let rect = viewRect(for: selection) {
            // 黑白双线，在任何底色上都看得清。
            let outer = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
            outer.lineWidth = 4
            NSColor.black.setStroke()
            outer.stroke()
            outer.lineWidth = 2
            NSColor.white.setStroke()
            outer.stroke()
        }
    }

    // MARK: - 鼠标与键盘

    override func mouseMoved(with event: NSEvent) { hover(node(at: event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }

    private func hover(_ node: FileNode?) {
        guard node !== hovered else { return }
        hovered = node
        model.hovered = node
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 {
            model.zoomIn()
        } else {
            // 点在空隙处会命中当前文件夹本身，不能让它在看不出来的情况下被选中。
            let clicked = node(at: event)
            model.selection = clicked === focus ? nil : clicked
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let clicked = node(at: event), clicked !== focus else { return nil }
        // 菜单只针对实际右键点中的那一项。
        model.selection = clicked
        selection = clicked
        needsDisplay = true

        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
        }
        add("进入下一层", #selector(menuZoomIn), enabled: model.canZoomIn)
        add("返回上一层", #selector(menuZoomOut), enabled: model.canZoomOut)
        add("选中所在文件夹", #selector(menuSelectParent), enabled: model.selection?.parent !== focus)
        menu.addItem(.separator())
        add("打开", #selector(menuOpen))
        add("在访达中显示", #selector(menuReveal))
        add("拷贝路径", #selector(menuCopyPath))
        menu.addItem(.separator())
        add("将“\(clicked.name)”移到废纸篓…", #selector(menuTrash), enabled: model.canTrash)
        return menu
    }

    @objc private func menuZoomIn() { model.zoomIn() }
    @objc private func menuZoomOut() { model.zoomOut() }
    @objc private func menuSelectParent() { model.selectParent() }
    @objc private func menuOpen() { model.openSelection() }
    @objc private func menuReveal() { model.revealSelection() }
    @objc private func menuCopyPath() { model.copyPath() }
    @objc private func menuTrash() { model.requestTrash() }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: model.zoomOut()       // esc
        case 36: model.zoomIn()        // return
        case 126: model.selectParent() // ↑
        default: super.keyDown(with: event)
        }
    }
}
