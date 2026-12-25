import UIKit

final class WaveformView: UIView {

    var mode: ScopeDisplayMode = .lumaWaveform { didSet { setNeedsDisplay() } }
    var lumaColumns: [[Float]] = [] { didSet { setNeedsDisplay() } }
    var redColumns: [[Float]] = []
    var greenColumns: [[Float]] = []
    var blueColumns: [[Float]] = []
    var maxIRE: Int = 0
    var avgIRE: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 0.94)
        layer.cornerRadius = 8
        layer.borderWidth = 1
        layer.borderColor = MonitorPalette.border.cgColor
        clipsToBounds = true
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let inset = UIEdgeInsets(top: 16, left: 26, bottom: 8, right: 8)
        let plot = rect.inset(by: inset)
        guard plot.width > 12, plot.height > 12 else { return }

        let title = mode == .lumaWaveform
            ? "WAVEFORM  MAX \(maxIRE)%  AVG \(avgIRE)%"
            : "RGB PARADE  MAX \(maxIRE)%"
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: MonitorPalette.monoFont(size: 8.5, weight: .bold),
            .foregroundColor: MonitorPalette.textMuted
        ]
        (title as NSString).draw(at: CGPoint(x: 8, y: 3), withAttributes: titleAttrs)

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: MonitorPalette.monoFont(size: 7.5, weight: .medium),
            .foregroundColor: MonitorPalette.textMuted.withAlphaComponent(0.75)
        ]

        ctx.setLineWidth(0.6)
        for level in [0, 25, 50, 75, 100] {
            let y = plot.maxY - (CGFloat(level) / 100.0) * plot.height
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: level == 100 || level == 0 ? 0.24 : 0.10).cgColor)
            ctx.move(to: CGPoint(x: plot.minX, y: y))
            ctx.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.strokePath()
            ("\(level)" as NSString).draw(at: CGPoint(x: 4, y: y - 4), withAttributes: labelAttrs)
        }

        if mode == .lumaWaveform {
            drawGrid(lumaColumns, in: plot, ctx: ctx, color: MonitorPalette.accentGreen, clipRed: true)
        } else {
            let segW = (plot.width - 8) / 3.0
            let rRect = CGRect(x: plot.minX, y: plot.minY, width: segW, height: plot.height)
            let gRect = CGRect(x: plot.minX + segW + 4, y: plot.minY, width: segW, height: plot.height)
            let bRect = CGRect(x: plot.minX + (segW + 4) * 2, y: plot.minY, width: segW, height: plot.height)
            drawGrid(redColumns, in: rRect, ctx: ctx, color: UIColor(red: 1.0, green: 0.28, blue: 0.28, alpha: 1.0), clipRed: false)
            drawGrid(greenColumns, in: gRect, ctx: ctx, color: UIColor(red: 0.26, green: 0.94, blue: 0.44, alpha: 1.0), clipRed: false)
            drawGrid(blueColumns, in: bRect, ctx: ctx, color: UIColor(red: 0.30, green: 0.62, blue: 1.0, alpha: 1.0), clipRed: false)
        }
    }

    private func drawGrid(_ grid: [[Float]], in plot: CGRect, ctx: CGContext, color: UIColor, clipRed: Bool) {
        guard !grid.isEmpty else { return }
        let cols = grid.count
        let rows = grid[0].count
        let cellW = max(1.2, plot.width / CGFloat(cols))
        let cellH = max(1.2, plot.height / CGFloat(rows))

        for c in 0..<cols {
            let x = plot.minX + (CGFloat(c) / CGFloat(cols)) * plot.width
            for r in 0..<rows {
                let val = grid[c][r]
                guard val > 0.05 else { continue }
                let y = plot.maxY - (CGFloat(r + 1) / CGFloat(rows)) * plot.height
                let alpha = CGFloat(min(0.95, 0.22 + val * 0.72))
                if clipRed && r >= Int(Float(rows) * 0.94) {
                    ctx.setFillColor(MonitorPalette.accentRed.withAlphaComponent(alpha).cgColor)
                } else {
                    ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
                }
                ctx.fill(CGRect(x: x, y: y, width: cellW, height: cellH))
            }
        }
    }
}

final class HistogramView: UIView {

    var bins: [Float] = [] { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 0.94)
        layer.cornerRadius = 8
        layer.borderWidth = 1
        layer.borderColor = MonitorPalette.border.cgColor
        clipsToBounds = true
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: MonitorPalette.monoFont(size: 8.5, weight: .bold),
            .foregroundColor: MonitorPalette.textMuted
        ]
        ("HISTOGRAM" as NSString).draw(at: CGPoint(x: 8, y: 3), withAttributes: titleAttrs)

        let plot = rect.inset(by: UIEdgeInsets(top: 16, left: 8, bottom: 8, right: 8))
        guard plot.width > 10, plot.height > 10, !bins.isEmpty else { return }

        let barW = plot.width / CGFloat(bins.count)
        for i in 0..<bins.count {
            let v = CGFloat(max(0, min(1, bins[i])))
            let h = v * plot.height
            let x = plot.minX + CGFloat(i) * barW
            let y = plot.maxY - h
            let color: UIColor
            if i == 0 {
                color = MonitorPalette.accentCyan
            } else if i >= bins.count - 2 {
                color = MonitorPalette.accentRed
            } else {
                color = MonitorPalette.textPrimary.withAlphaComponent(0.78)
            }
            ctx.setFillColor(color.cgColor)
            ctx.fill(CGRect(x: x + 0.5, y: y, width: max(1, barW - 1), height: h))
        }
    }
}

final class AudioMeterView: UIView {

    var levelL: Float = 0.4 { didSet { setNeedsDisplay() } }
    var levelR: Float = 0.35 { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 0.80)
        layer.cornerRadius = 5
        layer.borderWidth = 1
        layer.borderColor = MonitorPalette.border.cgColor
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let pad: CGFloat = 4
        let barH = (rect.height - pad * 3) / 2
        drawBar(levelL, in: CGRect(x: pad, y: pad, width: rect.width - pad * 2, height: barH), ctx: ctx)
        drawBar(levelR, in: CGRect(x: pad, y: pad * 2 + barH, width: rect.width - pad * 2, height: barH), ctx: ctx)
    }

    private func drawBar(_ level: Float, in rect: CGRect, ctx: CGContext) {
        let clamped = max(0, min(1, level))
        let fillW = rect.width * CGFloat(clamped)
        ctx.setFillColor(UIColor(white: 1.0, alpha: 0.12).cgColor)
        ctx.fill(rect)

        let color: UIColor = clamped > 0.88 ? MonitorPalette.accentRed : (clamped > 0.72 ? MonitorPalette.accentAmber : MonitorPalette.accentGreen)
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: fillW, height: rect.height))
    }
}

final class AspectGuideOverlayView: UIView {

    var guide: AspectGuide = .ratio16x9 { didSet { setNeedsDisplay() } }
    var showSafeAreas: Bool = false { didSet { setNeedsDisplay() } }
    var showLevel: Bool = false { didSet { setNeedsDisplay() } }
    var rollAngleRadians: CGFloat = 0 { didSet { if showLevel { setNeedsDisplay() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        if guide != .off {
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.50).cgColor)
            ctx.setLineWidth(1.0)
            switch guide {
            case .off:
                break
            case .thirds:
                for i in [1, 2] {
                    let x = rect.width * CGFloat(i) / 3.0
                    let y = rect.height * CGFloat(i) / 3.0
                    ctx.move(to: CGPoint(x: x, y: 0))
                    ctx.addLine(to: CGPoint(x: x, y: rect.height))
                    ctx.move(to: CGPoint(x: 0, y: y))
                    ctx.addLine(to: CGPoint(x: rect.width, y: y))
                }
                ctx.strokePath()
            case .ratio16x9, .ratio239, .ratio4x3, .ratio9x16:
                let targetRatio: CGFloat
                switch guide {
                case .ratio16x9: targetRatio = 16.0 / 9.0
                case .ratio239: targetRatio = 2.39
                case .ratio4x3: targetRatio = 4.0 / 3.0
                case .ratio9x16: targetRatio = 9.0 / 16.0
                default: targetRatio = 16.0 / 9.0
                }
                let currentRatio = rect.width / max(1, rect.height)
                var frameRect = rect
                if currentRatio < targetRatio {
                    let h = rect.width / targetRatio
                    frameRect = CGRect(x: 0, y: (rect.height - h) / 2.0, width: rect.width, height: h)
                } else {
                    let w = rect.height * targetRatio
                    frameRect = CGRect(x: (rect.width - w) / 2.0, y: 0, width: w, height: rect.height)
                }
                ctx.setFillColor(UIColor(white: 0.0, alpha: 0.52).cgColor)
                if frameRect.minY > 0 {
                    ctx.fill(CGRect(x: 0, y: 0, width: rect.width, height: frameRect.minY))
                    ctx.fill(CGRect(x: 0, y: frameRect.maxY, width: rect.width, height: rect.height - frameRect.maxY))
                }
                if frameRect.minX > 0 {
                    ctx.fill(CGRect(x: 0, y: 0, width: frameRect.minX, height: rect.height))
                    ctx.fill(CGRect(x: frameRect.maxX, y: 0, width: rect.width - frameRect.maxX, height: rect.height))
                }
                ctx.stroke(frameRect.insetBy(dx: 0.5, dy: 0.5))
            }
        }

        if showSafeAreas {
            // Center crosshair + 90% action safe + 80% title safe
            let cx = rect.midX
            let cy = rect.midY
            ctx.setStrokeColor(MonitorPalette.accentAmber.withAlphaComponent(0.65).cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: cx - 10, y: cy))
            ctx.addLine(to: CGPoint(x: cx + 10, y: cy))
            ctx.move(to: CGPoint(x: cx, y: cy - 10))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 10))
            ctx.strokePath()

            ctx.setLineDash(phase: 0, lengths: [4, 4])
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.35).cgColor)
            ctx.stroke(rect.insetBy(dx: rect.width * 0.05, dy: rect.height * 0.05))
            ctx.stroke(rect.insetBy(dx: rect.width * 0.10, dy: rect.height * 0.10))
            ctx.setLineDash(phase: 0, lengths: [])
        }

        if showLevel {
            let cx = rect.midX
            let cy = rect.midY
            let halfLen: CGFloat = min(90, rect.width * 0.18)
            let deg = rollAngleRadians * 180.0 / CGFloat.pi
            let isLevel = abs(deg) <= 1.2
            let color = isLevel ? MonitorPalette.accentGreen : MonitorPalette.accentAmber

            // Static outer reference ticks
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.45).cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: cx - halfLen - 16, y: cy))
            ctx.addLine(to: CGPoint(x: cx - halfLen - 4, y: cy))
            ctx.move(to: CGPoint(x: cx + halfLen + 4, y: cy))
            ctx.addLine(to: CGPoint(x: cx + halfLen + 16, y: cy))
            ctx.strokePath()

            // Rotating horizon line
            ctx.saveGState()
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: -rollAngleRadians)
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(isLevel ? 2.5 : 1.8)
            ctx.move(to: CGPoint(x: -halfLen, y: 0))
            ctx.addLine(to: CGPoint(x: -18, y: 0))
            ctx.move(to: CGPoint(x: 18, y: 0))
            ctx.addLine(to: CGPoint(x: halfLen, y: 0))
            ctx.strokePath()
            ctx.restoreGState()

            let text = String(format: "%+.1f°", deg) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: MonitorPalette.monoFont(size: 10, weight: .bold),
                .foregroundColor: color
            ]
            let sz = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: cx - sz.width / 2.0, y: cy + 16), withAttributes: attrs)
        }
    }
}
