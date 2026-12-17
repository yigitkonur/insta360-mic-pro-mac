import AppKit

struct WallpaperRenderOptions {
    enum Fit: Int { case contain, cover }
    enum LabelPosition: String { case bottom, top }
    var fit: Fit = .contain
    var background = 1
    var dither = false
    var saturation: Double = 1
    var x: Double = 0
    var y: Double = 0
    var label: String? = nil
    var labelPosition: LabelPosition = .bottom
    var labelColorIndex = 1 // white
    var labelBgIndex = 0    // black
}
let wallpaperRGB = [[30,30,30],[160,160,160],[160,160,0],[130,20,20],[0,80,150],[50,100,70]]
func wallpaperImageRect(size: NSSize, options: WallpaperRenderOptions) -> NSRect {
    let scale: CGFloat = options.fit == .contain ? min(240 / size.width, 208 / size.height) : max(240 / size.width, 208 / size.height)
    let w: CGFloat = size.width * scale
    let h: CGFloat = size.height * scale
    let dx: CGFloat = CGFloat(max(-1.0, min(1.0, options.x)))
    let dy: CGFloat = CGFloat(max(-1.0, min(1.0, options.y)))
    return NSRect(x: (240 - w) / 2 + max(0, w - 240) / 2 * dx, y: 32 + (208 - h) / 2 + max(0, h - 208) / 2 * dy, width: w, height: h)
}
func renderedWallpaper(image: NSImage,options: WallpaperRenderOptions) throws -> Data {
    guard image.size.width>0,image.size.height>0,image.size.width<=8192,image.size.height<=8192,
          options.saturation.isFinite,(0...2).contains(options.saturation),options.x.isFinite,options.y.isFinite,
          wallpaperRGB.indices.contains(options.background),
          wallpaperRGB.indices.contains(options.labelColorIndex),
          wallpaperRGB.indices.contains(options.labelBgIndex),
          let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:240,pixelsHigh:240,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:960,bitsPerPixel:32),
          let context=NSGraphicsContext(bitmapImageRep:rep) else { throw ProtocolError.invalidSettings }
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=context
    let bg=wallpaperRGB[options.background]
    NSColor(deviceRed:Double(bg[0])/255,green:Double(bg[1])/255,blue:Double(bg[2])/255,alpha:1).setFill();NSRect(x:0,y:0,width:240,height:240).fill()
    NSRect(x:0,y:32,width:240,height:208).clip()
    image.draw(in:wallpaperImageRect(size:image.size,options:options),from:.zero,operation:.sourceOver,fraction:1)
    let trimmedLabel = options.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let hasLabel = !trimmedLabel.isEmpty
    let barHeight: CGFloat = 34
    if hasLabel {
        let barY: CGFloat = options.labelPosition == .bottom ? 32 : 240 - barHeight
        let lbg = wallpaperRGB[options.labelBgIndex]
        NSColor(deviceRed: Double(lbg[0])/255, green: Double(lbg[1])/255, blue: Double(lbg[2])/255, alpha: 1).setFill()
        NSRect(x: 0, y: barY, width: 240, height: barHeight).fill()
        let lfg = wallpaperRGB[options.labelColorIndex]
        let textColor = NSColor(deviceRed: Double(lfg[0])/255, green: Double(lfg[1])/255, blue: Double(lfg[2])/255, alpha: 1)
        var fontSize: CGFloat = 18
        var attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: fontSize), .foregroundColor: textColor]
        var size = (trimmedLabel as NSString).size(withAttributes: attrs)
        if size.width > 224 {
            fontSize = 14
            attrs[.font] = NSFont.boldSystemFont(ofSize: fontSize)
            size = (trimmedLabel as NSString).size(withAttributes: attrs)
        }
        let tx = max(6, (240 - size.width) / 2)
        let ty = barY + (barHeight - size.height) / 2
        (trimmedLabel as NSString).draw(at: NSPoint(x: tx, y: ty), withAttributes: attrs)
    }
    NSGraphicsContext.restoreGraphicsState()
    let bannerTopY = hasLabel ? (options.labelPosition == .top ? 0 : 208 - Int(barHeight)) : -1
    let bannerBottomY = hasLabel ? (options.labelPosition == .top ? Int(barHeight) : 208) : -1
    guard let rawPixels = rep.bitmapData else { throw ProtocolError.invalidSettings }
    let bytesPerRow = rep.bytesPerRow
    // Flat RGB error diffusion buffer (zero per-pixel heap allocations).
    var errors = [Double](repeating: 0, count: 240 * 240 * 3)
    let palR = wallpaperRGB.map { Double($0[0]) }
    let palG = wallpaperRGB.map { Double($0[1]) }
    let palB = wallpaperRGB.map { Double($0[2]) }
    let palU8R = wallpaperRGB.map { UInt8($0[0]) }
    let palU8G = wallpaperRGB.map { UInt8($0[1]) }
    let palU8B = wallpaperRGB.map { UInt8($0[2]) }
    let satGlobal = options.saturation
    let ditherEnabled = options.dither

    for y in 0..<240 {
        let rowBase = y * bytesPerRow
        let inBanner = hasLabel && y >= bannerTopY && y < bannerBottomY
        let applyDither = ditherEnabled && y < 208 && !inBanner
        let sat = inBanner ? 1.0 : satGlobal
        let rowErrOffset = y * 240 * 3

        for x in 0..<240 {
            let px = rowBase + x * 4
            let pR = Double(rawPixels[px])
            let pG = Double(rawPixels[px + 1])
            let pB = Double(rawPixels[px + 2])
            let luma = 0.2126 * pR + 0.7152 * pG + 0.0722 * pB
            let errIdx = rowErrOffset + x * 3

            let r = max(0.0, min(255.0, luma + (pR - luma) * sat + (applyDither ? errors[errIdx] : 0.0)))
            let g = max(0.0, min(255.0, luma + (pG - luma) * sat + (applyDither ? errors[errIdx + 1] : 0.0)))
            let b = max(0.0, min(255.0, luma + (pB - luma) * sat + (applyDither ? errors[errIdx + 2] : 0.0)))

            var bestIdx = 0
            var bestDist = Double.greatestFiniteMagnitude
            for i in 0..<6 {
                let dr = palR[i] - r
                let dg = palG[i] - g
                let db = palB[i] - b
                let d = dr * dr + dg * dg + db * db
                if d < bestDist {
                    bestDist = d
                    bestIdx = i
                }
            }

            rawPixels[px] = palU8R[bestIdx]
            rawPixels[px + 1] = palU8G[bestIdx]
            rawPixels[px + 2] = palU8B[bestIdx]
            rawPixels[px + 3] = 255

            if applyDither {
                let eR = r - palR[bestIdx]
                let eG = g - palG[bestIdx]
                let eB = b - palB[bestIdx]
                if x + 1 < 240 {
                    let i1 = errIdx + 3
                    errors[i1] += eR * (7.0 / 16.0)
                    errors[i1 + 1] += eG * (7.0 / 16.0)
                    errors[i1 + 2] += eB * (7.0 / 16.0)
                }
                if y + 1 < 208 {
                    let nextRow = rowErrOffset + 240 * 3
                    if x > 0 {
                        let i2 = nextRow + (x - 1) * 3
                        errors[i2] += eR * (3.0 / 16.0)
                        errors[i2 + 1] += eG * (3.0 / 16.0)
                        errors[i2 + 2] += eB * (3.0 / 16.0)
                    }
                    let i3 = nextRow + x * 3
                    errors[i3] += eR * (5.0 / 16.0)
                    errors[i3 + 1] += eG * (5.0 / 16.0)
                    errors[i3 + 2] += eB * (5.0 / 16.0)
                    if x + 1 < 240 {
                        let i4 = nextRow + (x + 1) * 3
                        errors[i4] += eR * (1.0 / 16.0)
                        errors[i4 + 1] += eG * (1.0 / 16.0)
                        errors[i4 + 2] += eB * (1.0 / 16.0)
                    }
                }
            }
        }
    }
    guard let data=rep.representation(using:.png,properties:[:]) else { throw ProtocolError.invalidSettings }
    _=try decodedWallpaperPanel(data);return data
}
func loadWallpaperSource(_ url: URL) throws -> NSImage {
    guard ["png","jpg","jpeg"].contains(url.pathExtension.lowercased()),let size=(try url.resourceValues(forKeys:[.fileSizeKey])).fileSize,size<=20_000_000,
          let image=NSImage(contentsOf:url) else {throw ProtocolError.invalidSettings};return image
}
