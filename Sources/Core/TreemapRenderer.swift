import CoreGraphics
import Foundation

/// 把布局画成位图。文件数可能有几十万，逐个像素写缓冲区比逐个走 CoreGraphics 快得多。
enum TreemapRenderer {
    static func image(for treemap: Treemap, width: Int, height: Int, mode: ColorMode) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt32](repeating: 0xFF26_2626, count: width * height)
        let now = Int64(Date().timeIntervalSince1970)

        pixels.withUnsafeMutableBufferPointer { buffer in
            for item in treemap.items where item.childCount == 0 || item.truncated {
                fill(buffer, width: width, height: height, rect: item.rect,
                     color: Palette.color(for: item, mode: mode, now: now))
            }
            // 给第一层文件夹描边，让整体结构一眼可见。
            for item in treemap.items where item.depth == 1 {
                outline(buffer, width: width, height: height, rect: item.rect)
            }
        }

        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// 相邻矩形对同一条边取整结果相同，因此不会出现缝隙。
    private static func pixelBounds(_ rect: CGRect, width: Int, height: Int)
        -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
        let x0 = max(0, Int(rect.minX.rounded()))
        let y0 = max(0, Int(rect.minY.rounded()))
        let x1 = min(width, Int(rect.maxX.rounded()))
        let y1 = min(height, Int(rect.maxY.rounded()))
        return x1 > x0 && y1 > y0 ? (x0, y0, x1, y1) : nil
    }

    private static func pack(_ color: RGB, _ shade: Double) -> UInt32 {
        let r = UInt32(min(255, color.r * shade * 255))
        let g = UInt32(min(255, color.g * shade * 255))
        let b = UInt32(min(255, color.b * shade * 255))
        return 0xFF00_0000 | r << 16 | g << 8 | b
    }

    private static func fill(_ buffer: UnsafeMutableBufferPointer<UInt32>, width: Int, height: Int,
                             rect: CGRect, color: RGB) {
        guard let (x0, y0, x1, y1) = pixelBounds(rect, width: width, height: height) else { return }
        let w = x1 - x0, h = y1 - y0
        let edged = w > 3 && h > 3

        // 左上亮、右下暗的对角渐变。预先算好色阶，内层循环只查表。
        let levels = 64
        var ramp = [UInt32](repeating: 0, count: levels)
        for i in 0..<levels {
            ramp[i] = pack(color, 1.22 - 0.62 * Double(i) / Double(levels - 1))
        }
        let half = (levels - 1) << 15 // 16.16 定点数
        let dx = half / max(1, w - 1), dy = half / max(1, h - 1)

        ramp.withUnsafeBufferPointer { ramp in
            for row in 0..<h {
                var t = row * dy
                var index = (y0 + row) * width + x0
                for _ in 0..<w {
                    buffer[index] = ramp[t >> 16]
                    t += dx
                    index += 1
                }
            }
        }
        if edged {
            let edge = pack(color, 0.42)
            for x in x0..<x1 { buffer[(y1 - 1) * width + x] = edge }
            for y in y0..<y1 { buffer[y * width + x1 - 1] = edge }
        }
    }

    private static func outline(_ buffer: UnsafeMutableBufferPointer<UInt32>, width: Int, height: Int,
                                rect: CGRect) {
        guard let (x0, y0, x1, y1) = pixelBounds(rect, width: width, height: height),
              x1 - x0 > 6, y1 - y0 > 6 else { return }
        let ink: UInt32 = 0xFF10_1010
        for x in x0..<x1 {
            buffer[y0 * width + x] = ink
            buffer[(y1 - 1) * width + x] = ink
        }
        for y in y0..<y1 {
            buffer[y * width + x0] = ink
            buffer[y * width + x1 - 1] = ink
        }
    }
}
