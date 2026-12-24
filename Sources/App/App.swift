import AppKit
import SwiftUI

@main
struct SixtySevenDiskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        let model = AppModel.shared
        Window("67Disk", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 800, minHeight: 500)
        }
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("扫描文件夹…") { model.chooseFolder() }
                    .keyboardShortcut("o")
                Button("重新扫描") { model.rescan() }
                    .keyboardShortcut("r")
                    .disabled(model.root == nil || model.isScanning)
                Button("返回起始页") { model.close() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .disabled(model.root == nil || model.isScanning)
            }
            CommandMenu("浏览") {
                Button("进入下一层") { model.zoomIn() }
                    .keyboardShortcut(.downArrow)
                    .disabled(!model.canZoomIn)
                Button("返回上一层") { model.zoomOut() }
                    .keyboardShortcut(.upArrow)
                    .disabled(!model.canZoomOut)
                Picker("配色", selection: Bindable(model).colorMode) {
                    ForEach(ColorMode.allCases) { Text($0.title).tag($0) }
                }
                Divider()
                Button("打开") { model.openSelection() }
                    .disabled(model.selection == nil)
                Button("在访达中显示") { model.revealSelection() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.selection == nil)
                Button("拷贝路径") { model.copyPath() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                    .disabled(model.selection == nil)
                Divider()
                Button("移到废纸篓…") { model.requestTrash() }
                    .keyboardShortcut(.delete)
                    .disabled(!model.canTrash)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 支持 `open -a 67Disk <文件夹>` 以及拖到程序坞图标上。
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        AppModel.shared.scan(url.path)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
