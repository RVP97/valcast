import AppKit
import Foundation

/// Renders crisp, Retina-aligned menu bar widgets for System Stats status items.
@MainActor
enum SystemStatsMenuBarGlyph {
    private static let barHeight: CGFloat = 18

    static func image(
        for module: SystemStatsModule,
        style: SystemStatsDisplayStyle,
        monitor: SystemStatsMonitor
    ) -> NSImage {
        let size = itemSize(for: module, style: style)
        let appearance = NSApp.effectiveAppearance
        let image = NSImage(size: size, flipped: false) { rect in
            appearance.performAsCurrentDrawingAppearance {
                drawModule(module, style: style, in: rect, monitor: monitor)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    static func combinedImage(
        entries: [(module: SystemStatsModule, style: SystemStatsDisplayStyle)],
        monitor: SystemStatsMonitor
    ) -> NSImage {
        guard !entries.isEmpty else {
            return fallbackIconImage()
        }
        let spacing: CGFloat = 8
        let widths = entries.map { itemSize(for: $0.module, style: $0.style).width }
        let totalWidth = widths.reduce(0, +) + spacing * CGFloat(max(0, entries.count - 1)) + 4
        let size = NSSize(width: ceil(totalWidth), height: barHeight)

        let appearance = NSApp.effectiveAppearance
        let image = NSImage(size: size, flipped: false) { _ in
            appearance.performAsCurrentDrawingAppearance {
            var cursorX: CGFloat = 2
            for (index, entry) in entries.enumerated() {
                if index > 0 {
                    let dividerX = floor(cursorX - spacing / 2) + 0.5
                    NSColor.labelColor.withAlphaComponent(0.22).setFill()
                    NSRect(x: dividerX, y: 3, width: 1, height: barHeight - 6).fill()
                }
                let width = widths[index]
                let frame = NSRect(x: cursorX, y: 0, width: width, height: barHeight)
                drawModule(entry.module, style: entry.style, in: frame, monitor: monitor)
                cursorX += width + spacing
            }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func fallbackIconImage() -> NSImage {
        let size = NSSize(width: 18, height: barHeight)
        let image = NSImage(size: size, flipped: false) { rect in
            if let symbol = NSImage(
                systemSymbolName: "waveform.path.ecg", accessibilityDescription: nil)
            {
                let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                let styled = symbol.withSymbolConfiguration(config) ?? symbol
                let target = NSRect(
                    x: (rect.width - 14) / 2, y: (rect.height - 14) / 2, width: 14, height: 14)
                styled.draw(in: target)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func itemSize(
        for module: SystemStatsModule,
        style: SystemStatsDisplayStyle
    ) -> NSSize {
        let width: CGFloat
        switch (module, style) {
        case (_, .sparkline):
            width = 30
        case (.battery, .bar):
            width = 26
        case (_, .bar):
            width = 24
        case (.network, .numeric), (.disk, .numeric):
            width = 42
        case (.battery, .numeric):
            width = 34
        case (_, .numeric):
            width = 30
        case (.network, .combined), (.disk, .combined):
            width = 68
        case (.battery, .combined):
            width = 58
        case (_, .combined):
            width = 58
        }
        return NSSize(width: width, height: barHeight)
    }

    private static func drawModule(
        _ module: SystemStatsModule,
        style: SystemStatsDisplayStyle,
        in rect: NSRect,
        monitor: SystemStatsMonitor
    ) {
        switch style {
        case .sparkline:
            drawSparkline(for: module, in: rect.insetBy(dx: 1, dy: 2), monitor: monitor)
        case .bar:
            drawBar(for: module, in: rect.insetBy(dx: 1, dy: 2), monitor: monitor)
        case .numeric:
            drawNumeric(for: module, in: rect, monitor: monitor)
        case .combined:
            let visualWidth: CGFloat = module == .battery ? 22 : 24
            let visualRect = NSRect(
                x: rect.minX + 1, y: rect.minY + 2, width: visualWidth, height: rect.height - 4)
            let textRect = NSRect(
                x: visualRect.maxX + 3, y: rect.minY,
                width: max(0, rect.maxX - visualRect.maxX - 3), height: rect.height)
            if module == .battery {
                drawBatteryBar(in: visualRect, monitor: monitor)
            } else {
                drawSparkline(for: module, in: visualRect, monitor: monitor)
            }
            drawNumeric(for: module, in: textRect, monitor: monitor)
        }
    }

    // MARK: - Sparkline

    private static func drawSparkline(
        for module: SystemStatsModule,
        in rect: NSRect,
        monitor: SystemStatsMonitor
    ) {
        let framePath = NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        framePath.fill()

        NSGraphicsContext.saveGraphicsState()
        framePath.addClip()

        let inner = rect.insetBy(dx: 1, dy: 1)
        switch module {
        case .cpu:
            let total = Array(monitor.cpuHistory.values.suffix(24))
            let sys = Array(monitor.cpuSystemHistory.values.suffix(24))
            drawAreaSeries(total, maxVal: 100, in: inner, color: .labelColor, fillAlpha: 0.28)
            drawAreaSeries(sys, maxVal: 100, in: inner, color: .systemOrange, fillAlpha: 0.45)
        case .memory:
            let values = Array(monitor.memoryHistory.values.suffix(24))
            let color = pressureColor(monitor.memory?.pressure ?? .normal)
            drawAreaSeries(values, maxVal: 100, in: inner, color: color, fillAlpha: 0.32)
        case .network:
            let down = Array(monitor.networkDownloadHistory.values.suffix(24))
            let up = Array(monitor.networkUploadHistory.values.suffix(24))
            let peak = max(
                monitor.networkDownloadHistory.peakValue(minimumFloor: 1024),
                monitor.networkUploadHistory.peakValue(minimumFloor: 1024))
            drawAreaSeries(down, maxVal: peak, in: inner, color: .systemCyan, fillAlpha: 0.35)
            drawLineSeries(up, maxVal: peak, in: inner, color: .systemPurple)
        case .disk:
            let read = Array(monitor.diskReadHistory.values.suffix(24))
            let write = Array(monitor.diskWriteHistory.values.suffix(24))
            let peak = max(
                monitor.diskReadHistory.peakValue(minimumFloor: 65_536),
                monitor.diskWriteHistory.peakValue(minimumFloor: 65_536))
            drawAreaSeries(read, maxVal: peak, in: inner, color: .systemBlue, fillAlpha: 0.35)
            drawLineSeries(write, maxVal: peak, in: inner, color: .systemOrange)
        case .battery:
            let values = Array(monitor.batteryHistory.values.suffix(24))
            let color: NSColor = monitor.battery?.powerState == .charging ? .systemGreen : .labelColor
            drawAreaSeries(values, maxVal: 100, in: inner, color: color, fillAlpha: 0.30)
        }

        NSGraphicsContext.restoreGraphicsState()
        NSColor.labelColor.withAlphaComponent(0.38).setStroke()
        framePath.lineWidth = 0.8
        framePath.stroke()
    }

    private static func drawAreaSeries(
        _ values: [Double],
        maxVal: Double,
        in rect: NSRect,
        color: NSColor,
        fillAlpha: CGFloat
    ) {
        guard !values.isEmpty, maxVal > 0 else { return }
        let points = normalizedPoints(values, maxVal: maxVal, in: rect)
        guard let first = points.first, let last = points.last else { return }

        let fillPath = NSBezierPath()
        fillPath.move(to: NSPoint(x: first.x, y: rect.minY))
        for pt in points { fillPath.line(to: pt) }
        fillPath.line(to: NSPoint(x: last.x, y: rect.minY))
        fillPath.close()
        color.withAlphaComponent(fillAlpha).setFill()
        fillPath.fill()

        let strokePath = NSBezierPath()
        strokePath.move(to: first)
        for pt in points.dropFirst() { strokePath.line(to: pt) }
        color.withAlphaComponent(0.92).setStroke()
        strokePath.lineWidth = 1.1
        strokePath.lineJoinStyle = .round
        strokePath.stroke()
    }

    private static func drawLineSeries(
        _ values: [Double],
        maxVal: Double,
        in rect: NSRect,
        color: NSColor
    ) {
        guard values.count >= 2, maxVal > 0 else { return }
        let points = normalizedPoints(values, maxVal: maxVal, in: rect)
        let path = NSBezierPath()
        path.move(to: points[0])
        for pt in points.dropFirst() { path.line(to: pt) }
        color.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.0
        path.lineJoinStyle = .round
        path.stroke()
    }

    private static func normalizedPoints(
        _ values: [Double],
        maxVal: Double,
        in rect: NSRect
    ) -> [NSPoint] {
        let count = max(values.count, 2)
        let stepX = rect.width / CGFloat(count - 1)
        let startX = rect.maxX - CGFloat(values.count - 1) * stepX
        return values.enumerated().map { index, value in
            let fraction = CGFloat(min(max(value / maxVal, 0), 1))
            let x = values.count == 1 ? rect.maxX : startX + CGFloat(index) * stepX
            let y = rect.minY + fraction * rect.height
            return NSPoint(x: x, y: y)
        }
    }

    // MARK: - Bar

    private static func drawBar(
        for module: SystemStatsModule,
        in rect: NSRect,
        monitor: SystemStatsMonitor
    ) {
        if module == .battery {
            drawBatteryBar(in: rect, monitor: monitor)
            return
        }

        let labelRect = NSRect(x: rect.minX, y: rect.maxY - 6, width: rect.width, height: 6)
        drawMicroText(module.shortLabel, in: labelRect, alignment: .center, opacity: 0.72)

        let trackRect = NSRect(x: rect.minX + 1, y: rect.minY + 1, width: rect.width - 2, height: 5)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2)
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        trackPath.fill()

        NSGraphicsContext.saveGraphicsState()
        trackPath.addClip()

        switch module {
        case .cpu:
            let total = CGFloat((monitor.cpu?.totalPercent ?? 0) / 100)
            let sys = CGFloat((monitor.cpu?.systemPercent ?? 0) / 100)
            let sysW = trackRect.width * min(sys, 1)
            let userW = trackRect.width * max(0, min(total, 1) - min(sys, 1))
            NSColor.systemOrange.setFill()
            NSRect(x: trackRect.minX, y: trackRect.minY, width: sysW, height: trackRect.height).fill()
            NSColor.labelColor.setFill()
            NSRect(x: trackRect.minX + sysW, y: trackRect.minY, width: userW, height: trackRect.height).fill()
        case .memory:
            let frac = CGFloat((monitor.memory?.usedPercent ?? 0) / 100)
            pressureColor(monitor.memory?.pressure ?? .normal).setFill()
            NSRect(
                x: trackRect.minX, y: trackRect.minY,
                width: trackRect.width * min(frac, 1), height: trackRect.height
            ).fill()
        case .network:
            let peak = max(
                monitor.networkDownloadHistory.peakValue(minimumFloor: 1024),
                monitor.networkUploadHistory.peakValue(minimumFloor: 1024))
            let downFrac = CGFloat((monitor.network?.downloadBytesPerSec ?? 0) / peak)
            let upFrac = CGFloat((monitor.network?.uploadBytesPerSec ?? 0) / peak)
            let halfH = trackRect.height / 2
            NSColor.systemCyan.setFill()
            NSRect(
                x: trackRect.minX, y: trackRect.minY + halfH,
                width: trackRect.width * min(downFrac, 1), height: halfH
            ).fill()
            NSColor.systemPurple.setFill()
            NSRect(
                x: trackRect.minX, y: trackRect.minY,
                width: trackRect.width * min(upFrac, 1), height: halfH
            ).fill()
        case .disk:
            let peak = max(
                monitor.diskReadHistory.peakValue(minimumFloor: 65_536),
                monitor.diskWriteHistory.peakValue(minimumFloor: 65_536))
            let readFrac = CGFloat((monitor.disk?.readBytesPerSec ?? 0) / peak)
            let writeFrac = CGFloat((monitor.disk?.writeBytesPerSec ?? 0) / peak)
            let halfH = trackRect.height / 2
            NSColor.systemBlue.setFill()
            NSRect(
                x: trackRect.minX, y: trackRect.minY + halfH,
                width: trackRect.width * min(readFrac, 1), height: halfH
            ).fill()
            NSColor.systemOrange.setFill()
            NSRect(
                x: trackRect.minX, y: trackRect.minY,
                width: trackRect.width * min(writeFrac, 1), height: halfH
            ).fill()
        case .battery:
            break
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawBatteryBar(in rect: NSRect, monitor: SystemStatsMonitor) {
        let bodyRect = NSRect(
            x: rect.minX, y: rect.midY - 5, width: max(10, rect.width - 3), height: 10)
        let capRect = NSRect(x: bodyRect.maxX + 0.8, y: rect.midY - 2, width: 1.8, height: 4)
        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 2.2, yRadius: 2.2)

        NSColor.labelColor.withAlphaComponent(0.55).setStroke()
        bodyPath.lineWidth = 1.0
        bodyPath.stroke()
        NSColor.labelColor.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: capRect, xRadius: 0.8, yRadius: 0.8).fill()

        let charge = CGFloat(monitor.battery?.chargePercent ?? 100) / 100
        let fillInset = bodyRect.insetBy(dx: 1.8, dy: 1.8)
        let fillRect = NSRect(
            x: fillInset.minX, y: fillInset.minY,
            width: fillInset.width * min(max(charge, 0), 1), height: fillInset.height)
        let fillColor: NSColor
        if monitor.battery?.powerState == .charging {
            fillColor = .systemGreen
        } else if charge <= 0.15 {
            fillColor = .systemRed
        } else {
            fillColor = .labelColor
        }
        fillColor.setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: 1.0, yRadius: 1.0).fill()
    }

    // MARK: - Numeric

    private static func drawNumeric(
        for module: SystemStatsModule,
        in rect: NSRect,
        monitor: SystemStatsMonitor
    ) {
        switch module {
        case .cpu:
            let pct = SystemStatsFormatting.wholePercent(monitor.cpu?.totalPercent ?? 0)
            drawStackedLabelValue(label: module.shortLabel, value: pct, in: rect)
        case .memory:
            let pct = SystemStatsFormatting.wholePercent(monitor.memory?.usedPercent ?? 0)
            let color = pressureColor(monitor.memory?.pressure ?? .normal)
            drawStackedLabelValue(label: module.shortLabel, value: pct, valueColor: color, in: rect)
        case .network:
            let down = "↓" + SystemStatsFormatting.menuBarRate(monitor.network?.downloadBytesPerSec ?? 0)
            let up = "↑" + SystemStatsFormatting.menuBarRate(monitor.network?.uploadBytesPerSec ?? 0)
            drawDualRates(top: down, bottom: up, in: rect)
        case .disk:
            let read = "R " + SystemStatsFormatting.menuBarRate(monitor.disk?.readBytesPerSec ?? 0)
            let write = "W " + SystemStatsFormatting.menuBarRate(monitor.disk?.writeBytesPerSec ?? 0)
            drawDualRates(top: read, bottom: write, in: rect)
        case .battery:
            if let battery = monitor.battery, !battery.hasBattery {
                drawStackedLabelValue(label: "PWR", value: "AC", in: rect)
            } else {
                let charge = "\(monitor.battery?.chargePercent ?? 0)%"
                let topLabel: String
                if let watts = monitor.battery?.watts, abs(watts) >= 0.5 {
                    let sign = watts > 0 ? "+" : "−"
                    topLabel = "\(sign)\(Int(abs(watts).rounded()))W"
                } else {
                    topLabel = module.shortLabel
                }
                let color: NSColor =
                    monitor.battery?.powerState == .charging ? .systemGreen : .labelColor
                drawStackedLabelValue(label: topLabel, value: charge, valueColor: color, in: rect)
            }
        }
    }

    private static func drawStackedLabelValue(
        label: String,
        value: String,
        valueColor: NSColor = .labelColor,
        in rect: NSRect
    ) {
        let topRect = NSRect(x: rect.minX, y: rect.minY + 10.5, width: rect.width, height: 7)
        drawMicroText(label, in: topRect, alignment: .right, opacity: 0.65)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: valueColor,
            .paragraphStyle: paragraph
        ]
        let bottomRect = NSRect(x: rect.minX, y: rect.minY + 0.5, width: rect.width, height: 10.5)
        (value as NSString).draw(in: bottomRect, withAttributes: attrs)
    }

    private static func drawDualRates(top: String, bottom: String, in rect: NSRect) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let font = NSFont.monospacedDigitSystemFont(ofSize: 8.2, weight: .medium)
        let topAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.95),
            .paragraphStyle: paragraph
        ]
        let bottomAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.68),
            .paragraphStyle: paragraph
        ]
        (top as NSString).draw(
            in: NSRect(x: rect.minX, y: rect.minY + 9, width: rect.width, height: 9),
            withAttributes: topAttrs)
        (bottom as NSString).draw(
            in: NSRect(x: rect.minX, y: rect.minY + 0.5, width: rect.width, height: 9),
            withAttributes: bottomAttrs)
    }

    private static func drawMicroText(
        _ text: String,
        in rect: NSRect,
        alignment: NSTextAlignment,
        opacity: CGFloat
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 6.2, weight: .bold),
            .foregroundColor: NSColor.labelColor.withAlphaComponent(opacity),
            .paragraphStyle: paragraph
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }

    private static func pressureColor(_ pressure: SystemStatsMemoryPressure) -> NSColor {
        switch pressure {
        case .normal: .labelColor
        case .warning: .systemOrange
        case .critical: .systemRed
        }
    }
}
