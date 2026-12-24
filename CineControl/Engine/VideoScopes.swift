import UIKit
import CoreGraphics

struct ScopeAnalysisResult {
    let lumaWaveform: [[Float]]   // columns x rows
    let redParade: [[Float]]      // columns x rows
    let greenParade: [[Float]]    // columns x rows
    let blueParade: [[Float]]     // columns x rows
    let histogramBins: [Float]    // 32 normalized bins
    let zebraOverlay: UIImage?
    let falseColorOverlay: UIImage?
    let peakingOverlay: UIImage?
    let maxLumaIRE: Int
    let avgLumaIRE: Int
}

/// Real-time video scopes engine tuned for Apple A7 (iPad mini 2, iOS 12.5.8) through A15+ (iPhone 13, iOS 26).
final class VideoScopesEngine {

    private let processingQueue = DispatchQueue(label: "com.cinecontrol.scopes", qos: .userInteractive)
    private let sampleWidth = 160
    private let sampleHeight = 90
    private let waveCols = 48
    private let waveRows = 28
    private let histBins = 32

    func analyze(
        image: UIImage,
        showZebra: Bool,
        zebraThresholdIRE: Float,
        showFalseColor: Bool,
        showPeaking: Bool,
        peakingColor: PeakingColor,
        completion: @escaping (ScopeAnalysisResult) -> Void
    ) {
        guard let cgImage = image.cgImage else { return }

        processingQueue.async { [weak self] in
            guard let self = self else { return }
            let w = self.sampleWidth
            let h = self.sampleHeight
            let bpp = 4
            let bpr = w * bpp
            var pixels = [UInt8](repeating: 0, count: h * bpr)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &pixels,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: bpr,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }

            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

            var lumaGrid = [[Float]](repeating: [Float](repeating: 0, count: self.waveRows), count: self.waveCols)
            var rGrid = [[Float]](repeating: [Float](repeating: 0, count: self.waveRows), count: self.waveCols)
            var gGrid = [[Float]](repeating: [Float](repeating: 0, count: self.waveRows), count: self.waveCols)
            var bGrid = [[Float]](repeating: [Float](repeating: 0, count: self.waveRows), count: self.waveCols)
            var hist = [Float](repeating: 0, count: self.histBins)

            var zebraBuf = showZebra ? [UInt8](repeating: 0, count: h * bpr) : []
            var falseBuf = showFalseColor ? [UInt8](repeating: 0, count: h * bpr) : []
            var peakBuf = showPeaking ? [UInt8](repeating: 0, count: h * bpr) : []
            var lumaBuf = [Float](repeating: 0, count: w * h)

            let zebraThresh = max(0.5, min(1.0, zebraThresholdIRE / 100.0))
            var maxLuma: Float = 0
            var sumLuma: Float = 0
            let peakRGB = peakingColor.rgb

            for y in 0..<h {
                let rowOff = y * bpr
                for x in 0..<w {
                    let i = rowOff + x * 4
                    let r = Float(pixels[i]) / 255.0
                    let g = Float(pixels[i + 1]) / 255.0
                    let b = Float(pixels[i + 2]) / 255.0

                    let yVal = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    lumaBuf[y * w + x] = yVal
                    if yVal > maxLuma { maxLuma = yVal }
                    sumLuma += yVal

                    let col = min(self.waveCols - 1, (x * self.waveCols) / w)
                    let maxRow = Float(self.waveRows - 1)
                    lumaGrid[col][min(self.waveRows - 1, Int(yVal * maxRow))] += 1.0
                    rGrid[col][min(self.waveRows - 1, Int(r * maxRow))] += 1.0
                    gGrid[col][min(self.waveRows - 1, Int(g * maxRow))] += 1.0
                    bGrid[col][min(self.waveRows - 1, Int(b * maxRow))] += 1.0

                    let bin = min(self.histBins - 1, Int(yVal * Float(self.histBins - 1)))
                    hist[bin] += 1.0

                    if showZebra && yVal >= zebraThresh && ((x + y) % 6 < 2) {
                        zebraBuf[i] = 255
                        zebraBuf[i + 1] = 210
                        zebraBuf[i + 2] = 40
                        zebraBuf[i + 3] = 205
                    }

                    if showFalseColor {
                        let fc = self.falseColorRGB(for: yVal)
                        falseBuf[i] = fc.0
                        falseBuf[i + 1] = fc.1
                        falseBuf[i + 2] = fc.2
                        falseBuf[i + 3] = 245
                    }
                }
            }

            if showPeaking {
                for y in 1..<(h - 1) {
                    let rowOff = y * bpr
                    for x in 1..<(w - 1) {
                        let c = lumaBuf[y * w + x]
                        let gx = abs(lumaBuf[y * w + (x + 1)] - lumaBuf[y * w + (x - 1)])
                        let gy = abs(lumaBuf[(y + 1) * w + x] - lumaBuf[(y - 1) * w + x])
                        if (gx + gy) > 0.21 && c > 0.06 {
                            let i = rowOff + x * 4
                            peakBuf[i] = peakRGB.0
                            peakBuf[i + 1] = peakRGB.1
                            peakBuf[i + 2] = peakRGB.2
                            peakBuf[i + 3] = 235
                        }
                    }
                }
            }

            self.normalize(&lumaGrid)
            self.normalize(&rGrid)
            self.normalize(&gGrid)
            self.normalize(&bGrid)

            let maxHist = max(1.0, hist.max() ?? 1.0)
            for idx in 0..<hist.count { hist[idx] /= maxHist }

            let result = ScopeAnalysisResult(
                lumaWaveform: lumaGrid,
                redParade: rGrid,
                greenParade: gGrid,
                blueParade: bGrid,
                histogramBins: hist,
                zebraOverlay: showZebra ? self.makeImage(from: &zebraBuf, w: w, h: h) : nil,
                falseColorOverlay: showFalseColor ? self.makeImage(from: &falseBuf, w: w, h: h) : nil,
                peakingOverlay: showPeaking ? self.makeImage(from: &peakBuf, w: w, h: h) : nil,
                maxLumaIRE: Int(round(maxLuma * 100.0)),
                avgLumaIRE: Int(round((sumLuma / Float(w * h)) * 100.0))
            )

            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    private func normalize(_ grid: inout [[Float]]) {
        var maxVal: Float = 1.0
        for c in 0..<grid.count {
            for r in 0..<grid[c].count {
                if grid[c][r] > maxVal { maxVal = grid[c][r] }
            }
        }
        for c in 0..<grid.count {
            for r in 0..<grid[c].count {
                grid[c][r] = min(1.0, (grid[c][r] / maxVal) * 2.3)
            }
        }
    }

    /// Standard cinema IRE False Color mapping (ARRI/SmallHD inspired).
    private func falseColorRGB(for luma: Float) -> (UInt8, UInt8, UInt8) {
        let ire = luma * 100.0
        if ire < 5 { return (118, 22, 168) }         // Crushed blacks (purple)
        if ire < 15 { return (32, 74, 232) }         // Deep shadows (blue)
        if ire < 38 {
            let v = UInt8(ire * 2.1)
            return (v, v, v)
        }
        if ire < 46 { return (40, 214, 96) }         // Middle grey / 18% (green)
        if ire < 55 {
            let v = UInt8(min(255, ire * 2.1))
            return (v, v, v)
        }
        if ire < 66 { return (246, 128, 178) }       // Skin tone exposure (pink)
        if ire < 82 {
            let v = UInt8(min(255, ire * 2.2))
            return (v, v, v)
        }
        if ire < 94 { return (252, 212, 42) }        // Near highlight clip (yellow)
        return (245, 42, 42)                         // Clipped highlights (red)
    }

    private func makeImage(from buf: inout [UInt8], w: Int, h: Int) -> UIImage? {
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG)
    }

    /// Animated brand-tagged cinema test frame for Demo Mode.
    static func makeDemoFrame(phase: CGFloat, brand: CameraBrand) -> UIImage {
        let size = CGSize(width: 640, height: 360)
        UIGraphicsBeginImageContextWithOptions(size, true, 1.0)
        guard let ctx = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return UIImage()
        }

        // Studio gradient tuned subtly per brand
        let topCol = brand.accentColor.withAlphaComponent(0.24).cgColor
        let bgColors = [
            topCol,
            UIColor(red: 0.14, green: 0.22, blue: 0.30, alpha: 1.0).cgColor,
            UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 0.52, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }

        // Moving key light orb (triggers zebras, false color yellow/red, waveform motion)
        let orbX = size.width * (0.24 + 0.52 * (0.5 + 0.5 * sin(phase)))
        let orbY = size.height * 0.30
        let orbColors = [
            UIColor(white: 1.0, alpha: 1.0).cgColor,
            UIColor(red: 1.0, green: 0.86, blue: 0.62, alpha: 0.86).cgColor,
            UIColor(red: 1.0, green: 0.66, blue: 0.26, alpha: 0.0).cgColor
        ] as CFArray
        if let orbGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: orbColors, locations: [0, 0.45, 1]) {
            ctx.drawRadialGradient(
                orbGrad,
                startCenter: CGPoint(x: orbX, y: orbY),
                startRadius: 8,
                endCenter: CGPoint(x: orbX, y: orbY),
                endRadius: 86,
                options: []
            )
        }

        // Color/exposure bar chart for RGB Parade + Peaking testing
        let barColors: [UIColor] = [
            .white,
            UIColor(red: 0.95, green: 0.82, blue: 0.15, alpha: 1.0),
            UIColor(red: 0.18, green: 0.86, blue: 0.92, alpha: 1.0),
            UIColor(red: 0.22, green: 0.88, blue: 0.46, alpha: 1.0),
            UIColor(red: 0.92, green: 0.26, blue: 0.72, alpha: 1.0),
            UIColor(red: 0.94, green: 0.22, blue: 0.22, alpha: 1.0),
            UIColor(red: 0.16, green: 0.42, blue: 0.96, alpha: 1.0),
            UIColor(white: 0.10, alpha: 1.0)
        ]
        for i in 0..<barColors.count {
            ctx.setFillColor(barColors[i].cgColor)
            ctx.fill(CGRect(x: 92 + CGFloat(i) * 57, y: 184, width: 52, height: 64))
        }

        // Skin tone test patch (approx ~60% IRE -> shows pink in False Color)
        ctx.setFillColor(UIColor(red: 0.74, green: 0.56, blue: 0.46, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 92, y: 264, width: 120, height: 28))

        // Mid grey 18% patch (shows green in False Color)
        ctx.setFillColor(UIColor(white: 0.42, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 224, y: 264, width: 120, height: 28))

        // Shadow ramp
        ctx.setFillColor(UIColor(white: 0.08, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 356, y: 264, width: 192, height: 28))

        // Brand tag watermark inside demo feed
        let label = "\(brand.name.uppercased())  \(brand.defaultModel)  •  DEMO" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: MonitorPalette.monoFont(size: 13, weight: .bold),
            .foregroundColor: UIColor(white: 1.0, alpha: 0.65)
        ]
        label.draw(at: CGPoint(x: 18, y: 14), withAttributes: attrs)

        let img = UIGraphicsGetImageFromCurrentImageContext() ?? UIImage()
        UIGraphicsEndImageContext()
        return img
    }
}
