import AppKit
import CoreGraphics

// 画 1024 的主图，再缩成各尺寸
func draw(_ size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else { return img }
    let s = size
    // macOS 图标：四周留 ~10% 透明边，圆角约 22.5%
    let inset = s * 0.10
    let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 阴影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(path); ctx.setFillColor(CGColor(gray: 0.1, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()

    // 底色：Linear 风的深靛蓝渐变
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let colors = [CGColor(red: 0.16, green: 0.17, blue: 0.27, alpha: 1), CGColor(red: 0.09, green: 0.09, blue: 0.15, alpha: 1)] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    // 顶部一点高光
    let hl = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(gray: 1, alpha: 0.10), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(hl, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.midY), options: [])
    ctx.restoreGState()

    // 内容：三行“条目”，每行一个状态点 + 一条圆角横杠
    let rowH = rect.height * 0.085
    let gap = rect.height * 0.075
    let totalH = rowH * 3 + gap * 2
    var y = rect.midY + totalH / 2 - rowH
    let dotD = rowH * 0.78
    let x0 = rect.minX + rect.width * 0.20
    let barX = x0 + dotD + rect.width * 0.07
    let barWs: [CGFloat] = [0.42, 0.30, 0.36]
    let dotColors = [
        CGColor(red: 0.30, green: 0.82, blue: 0.50, alpha: 1),  // 绿：已打开
        CGColor(gray: 1, alpha: 0.28),
        CGColor(gray: 1, alpha: 0.28),
    ]
    for i in 0..<3 {
        let dotRect = CGRect(x: x0, y: y + (rowH - dotD) / 2, width: dotD, height: dotD)
        if i == 0 {
            ctx.setFillColor(dotColors[0]); ctx.fillEllipse(in: dotRect)
            ctx.setFillColor(CGColor(red: 0.30, green: 0.82, blue: 0.50, alpha: 0.25))
            ctx.fillEllipse(in: dotRect.insetBy(dx: -dotD * 0.28, dy: -dotD * 0.28))
            ctx.setFillColor(dotColors[0]); ctx.fillEllipse(in: dotRect)
        } else {
            ctx.setStrokeColor(dotColors[i]); ctx.setLineWidth(dotD * 0.16)
            ctx.strokeEllipse(in: dotRect.insetBy(dx: dotD * 0.08, dy: dotD * 0.08))
        }
        let bar = CGRect(x: barX, y: y + rowH * 0.22, width: rect.width * barWs[i], height: rowH * 0.56)
        ctx.setFillColor(CGColor(gray: 1, alpha: i == 0 ? 0.92 : 0.45))
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: bar.height / 2, cornerHeight: bar.height / 2, transform: nil)); ctx.fillPath()
        y -= rowH + gap
    }
    img.unlockFocus()
    return img
}

func savePNG(_ img: NSImage, _ path: String, _ px: Int) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments[1]
let master = draw(1024)
for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64), ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    savePNG(master, "\(out)/\(name).png", px)
}
print("pngs written")
