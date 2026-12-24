import SwiftUI

struct WelcomeView: View {
    let model: AppModel
    @State private var volumes = Volume.mounted()

    var body: some View {
        VStack(spacing: 20) {
            Text("67Disk").font(.system(size: 34, weight: .bold))
            Text("看看是什么占满了磁盘。选择一个卷或文件夹，也可以把文件夹拖进窗口。")
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(volumes) { volume in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: volume.url.path))
                                .resizable().frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(volume.name).font(.headline)
                                ProgressView(value: Double(volume.used), total: Double(volume.total))
                                Text("已用 \(volume.used.byteString)，共 \(volume.total.byteString)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button("扫描") { model.scan(volume.url.path) }
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .frame(maxWidth: 520, maxHeight: 320)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("选择文件夹…") { model.chooseFolder() }
                    .buttonStyle(.borderedProminent)
                Button("扫描个人文件夹") { model.scan(NSHomeDirectory()) }
            }
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            volumes = Volume.mounted()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            volumes = Volume.mounted()
        }
    }
}

struct ScanningView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Text("正在扫描 \(model.scanningPath)").font(.headline).lineLimit(1).truncationMode(.middle)
            if let used = model.volumeUsed, used > 0 {
                ProgressView(value: min(1, Double(model.progress.bytes) / Double(used)))
            } else {
                ProgressView().progressViewStyle(.linear)
            }
            Text("\(model.progress.files) 个文件 · \(model.progress.directories) 个文件夹 · \(model.progress.bytes.byteString)")
                .monospacedDigit()
            Text(model.progress.currentPath)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Button("取消") { model.cancelScan() }
                .keyboardShortcut(.cancelAction)
        }
        .frame(maxWidth: 480)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
