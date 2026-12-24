import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.isScanning {
                ScanningView(model: model)
            } else if let focus = model.focus {
                BrowserView(model: model, focus: focus)
            } else {
                WelcomeView(model: model)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.hasDirectoryPath else { return false }
            model.scan(url.path)
            return true
        }
        .alert("出错了", isPresented: Binding(get: { model.errorMessage != nil },
                                           set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("移到废纸篓？",
               isPresented: Binding(get: { model.pendingTrash != nil },
                                    set: { if !$0 { model.pendingTrash = nil } }),
               presenting: model.pendingTrash) { node in
            Button("移到废纸篓", role: .destructive) { model.trash(node) }
            // 回车等于取消，避免顺手一按就删掉。
            Button("取消", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: { node in
            Text(trashMessage(node))
        }
    }

    private func trashMessage(_ node: FileNode) -> String {
        guard node.isDirectory else { return "“\(node.name)”（\(node.size.byteString)）\n\(node.path)" }
        var text = "整个文件夹“\(node.name)”（\(node.fileCount) 个文件，\(node.size.byteString)）\n\(node.path)"
        if node.containsSkipped {
            text += "\n\n注意：其中有未扫描的内容，实际删掉的会比上面显示的多。"
        }
        return text
    }
}
