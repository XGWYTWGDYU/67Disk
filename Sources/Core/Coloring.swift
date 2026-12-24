import Foundation

struct RGB: Equatable {
    let r, g, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }
}

enum ColorMode: String, CaseIterable, Identifiable {
    case folder, kind, age

    var id: Self { self }

    var title: String {
        switch self {
        case .folder: return "按文件夹"
        case .kind: return "按类型"
        case .age: return "按修改时间"
        }
    }
}

enum FileKind: Int, CaseIterable {
    case video, image, audio, document, archive, code, application, other

    var title: String {
        ["视频", "图片", "音频", "文档", "压缩包与镜像", "代码与数据", "程序与库", "其他"][rawValue]
    }

    var color: RGB {
        RGB([0xE5534B, 0x3FA66B, 0xD98BD0, 0x4C8DF6, 0xE8A33D, 0x3BB8C4, 0x8E77E0, 0x8C939D][rawValue])
    }

    private static let table: [String: FileKind] = {
        let groups: [(FileKind, String)] = [
            (.video, "mp4 m4v mov mkv avi wmv flv webm mpg mpeg ts m2ts rmvb"),
            (.image, "jpg jpeg png gif heic heif tif tiff bmp webp raw cr2 cr3 nef arw dng psd svg icns"),
            (.audio, "mp3 m4a aac wav flac aif aiff ogg opus caf wma"),
            (.document, "pdf doc docx xls xlsx ppt pptx pages numbers key txt md rtf epub mobi csv"),
            (.archive, "zip gz tgz bz2 xz zst 7z rar tar dmg iso img pkg ipa apk jar vmdk qcow2 sparseimage"),
            (.code, "swift c h cpp hpp m mm rs go java kt py js jsx tsx rb php sh json xml yaml yml toml "
                + "html css sql db sqlite parquet bin dat safetensors gguf pt onnx"),
            (.application, "app dylib so a o framework exe dll node wasm class pyc nib car"),
        ]
        var table: [String: FileKind] = [:]
        for (kind, extensions) in groups {
            for name in extensions.split(separator: " ") { table[String(name)] = kind }
        }
        return table
    }()

    static func of(_ name: String) -> FileKind {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return .other }
        return table[name[name.index(after: dot)...].lowercased()] ?? .other
    }
}

enum FileAge: Int, CaseIterable {
    case week, month, halfYear, year, threeYears, older

    var title: String {
        ["一周内", "一个月内", "半年内", "一年内", "三年内", "三年以上"][rawValue]
    }

    var color: RGB {
        RGB([0xE5484D, 0xF0883E, 0xE5C04B, 0x57AB5A, 0x4C8DF6, 0x7D7A9E][rawValue])
    }

    static func of(_ modified: Int64, now: Int64) -> FileAge {
        switch (now - modified) / 86_400 {
        case ..<7: return .week
        case ..<30: return .month
        case ..<182: return .halfYear
        case ..<365: return .year
        case ..<1095: return .threeYears
        default: return .older
        }
    }
}

enum Palette {
    private static let folders: [RGB] = [
        0x4C8DF6, 0xE8823D, 0x45A86B, 0xD9534F, 0x8E77E0, 0xC9A227,
        0x34AFC0, 0xD6699F, 0x7FA83A, 0x6B7FD7, 0xB5805A, 0x5FA39A,
    ].map { RGB($0) }

    static func folder(_ index: Int) -> RGB { folders[index % folders.count] }

    static func color(for item: Treemap.Item, mode: ColorMode, now: Int64) -> RGB {
        switch mode {
        case .folder: return folder(item.group)
        case .kind: return item.node.isDirectory ? FileKind.other.color : FileKind.of(item.node.name).color
        case .age: return FileAge.of(item.node.modified, now: now).color
        }
    }
}
