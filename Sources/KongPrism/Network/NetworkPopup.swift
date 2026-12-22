import AppKit

/// Keep the tip aligned to the status image even if the speed label changes width.
@MainActor
final class NetworkPopup: NSObject {
    static var iconFrame: (() -> NSRect?)?
    static var openOverview: (() -> Void)?
    private var window: NSPanel?
    private var dismissal: Task<Void, Never>?

    static func placement(area: NSRect, icon: NSRect?) -> (frame: NSRect, tip: CGFloat?) {
        let width = min(382, area.width - 24)
        let height: CGFloat = 171
        let x = min(area.maxX - width - 12, max(area.minX + 12, (icon?.midX ?? area.maxX) - width / 2))
        let top = min(area.maxY, icon?.minY ?? area.maxY) - 1
        let tip = icon.map { min(width - 20, max(20, $0.midX - x)) }
        return (NSRect(x: x, y: top - height, width: width, height: height), tip)
    }

    func show(title: String, detail: String, offline: Bool, status: String = "代理未开启") {
        dismiss()
        let icon = Self.iconFrame?()
        let host = icon.flatMap { rect in NSScreen.screens.first { $0.frame.intersects(rect) } }
        guard let screen = host ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let location = Self.placement(area: screen.visibleFrame, icon: host == nil ? nil : icon)
        let panel = NSPanel(contentRect: location.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let view = PrismPlate(frame: NSRect(origin: .zero, size: location.frame.size))
        view.tip = location.tip
        view.offline = offline
        panel.contentView = view
        let w = view.bounds.width
        func label(_ text: String, _ rect: NSRect, _ font: NSFont, _ color: NSColor) {
            let field = NSTextField(labelWithString: text)
            field.font = font
            field.textColor = color
            field.lineBreakMode = .byTruncatingMiddle
            field.maximumNumberOfLines = 1
            field.frame = rect
            view.addSubview(field)
        }
        let accent = offline ? PrismPlate.rust : PrismPlate.jade
        label("KongPrism", NSRect(x: 21, y: 23, width: 100, height: 21),
              NSFont(name: "Baskerville-SemiBold", size: 17) ?? .systemFont(ofSize: 16, weight: .medium), accent)
        label(Date().formatted(date: .omitted, time: .standard), NSRect(x: 119, y: 26, width: 115, height: 17),
              .monospacedDigitSystemFont(ofSize: 11, weight: .regular), .secondaryLabelColor)
        label(title, NSRect(x: 20, y: 51, width: w - 151, height: 34),
              NSFont(name: "SongtiSC-Bold", size: 23) ?? .systemFont(ofSize: 22, weight: .semibold), .labelColor)
        label(detail, NSRect(x: 21, y: 89, width: w - 145, height: 22),
              .systemFont(ofSize: 13), .secondaryLabelColor)
        label(status, NSRect(x: 21, y: 135, width: w - 108, height: 20),
              .systemFont(ofSize: 12, weight: .medium), .labelColor)
        let button = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")!,
                              target: self, action: #selector(dismiss))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = "关闭网络提醒"
        button.setAccessibilityLabel("关闭网络提醒")
        button.frame = NSRect(x: w - 36, y: 19, width: 24, height: 24)
        view.addSubview(button)
        let overview = NSButton(title: "概览  ›", target: self, action: #selector(open))
        overview.isBordered = false
        overview.attributedTitle = NSAttributedString(string: "概览  ›", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: accent])
        overview.frame = NSRect(x: w - 76, y: 130, width: 66, height: 27)
        overview.setAccessibilityLabel("打开 KongPrism 概览")
        view.addSubview(overview)
        window = panel
        panel.orderFrontRegardless()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 7_000_000_000) } catch { return }
            self?.dismiss()
        }
    }

    @objc private func open() {
        dismiss()
        Self.openOverview?()
    }

    @objc func dismiss() {
        dismissal?.cancel()
        dismissal = nil
        window?.orderOut(nil)
        window = nil
    }
}

/// An optical plate drawn at screen resolution. The three ray endpoints follow
/// the same triangle and beam proportions as the menu bar glyph.
private final class PrismPlate: NSView {
    override var isFlipped: Bool { true }
    var tip: CGFloat?
    var offline = false
    static let jade = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.48, green: 0.84, blue: 0.78, alpha: 1)
            : NSColor(calibratedRed: 0.07, green: 0.35, blue: 0.35, alpha: 1)
    }
    static let rust = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 1, green: 0.66, blue: 0.48, alpha: 1)
            : NSColor(calibratedRed: 0.65, green: 0.23, blue: 0.12, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let paper = dark ? NSColor(calibratedRed: 0.105, green: 0.145, blue: 0.16, alpha: 1)
                         : NSColor(calibratedRed: 0.987, green: 0.98, blue: 0.953, alpha: 1)
        let ink = offline ? Self.rust : Self.jade
        let shape = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 10, width: w - 1, height: bounds.height - 11), xRadius: 15, yRadius: 15)
        paper.setFill()
        shape.fill()
        ink.withAlphaComponent(0.28).setStroke()
        shape.stroke()
        func line(_ x: CGFloat, _ y: CGFloat, _ xx: CGFloat, _ yy: CGFloat, _ color: NSColor, _ weight: CGFloat = 1) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: y))
            path.line(to: NSPoint(x: xx, y: yy))
            path.lineWidth = weight
            color.setStroke()
            path.stroke()
        }
        if let x = tip {
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: x - 10, y: 11))
            arrow.line(to: NSPoint(x: x, y: 1))
            arrow.line(to: NSPoint(x: x + 10, y: 11))
            paper.setFill()
            arrow.fill()
            ink.withAlphaComponent(0.5).setStroke()
            arrow.stroke()
        }
        line(21, 121, w - 21, 121, ink.withAlphaComponent(0.25))
        line(21, 121, 51, 121, ink, 1.8)
        let cx = w - 79, cy: CGFloat = 75
        let guide = ink.withAlphaComponent(0.22)
        let ring = NSBezierPath(ovalIn: NSRect(x: cx - 36, y: cy - 36, width: 72, height: 72))
        guide.setStroke()
        ring.lineWidth = 0.7
        ring.stroke()
        for i in 0..<48 {
            let a = CGFloat(i) * .pi / 24
            let r: CGFloat = i % 4 == 0 ? 41 : 38
            line(cx + cos(a)*35, cy + sin(a)*35, cx + cos(a)*r, cy + sin(a)*r, guide, 0.8)
        }
        let prism = NSBezierPath()
        prism.move(to: NSPoint(x: cx - 4, y: cy - 27))
        prism.line(to: NSPoint(x: cx + 17, y: cy + 19))
        prism.line(to: NSPoint(x: cx - 25, y: cy + 19))
        prism.close()
        ink.withAlphaComponent(0.09).setFill()
        prism.fill()
        ink.setStroke()
        prism.lineWidth = 1.7
        prism.stroke()
        line(cx - 51, cy - 4, cx - 16, cy - 1, ink, 1.5)
        line(cx - 16, cy - 1, cx + 9, cy + 1, ink.withAlphaComponent(0.6), 1)
        let colors: [NSColor] = [Self.rust, NSColor(calibratedRed: 0.78, green: 0.58, blue: 0.21, alpha: 1), Self.jade]
        for (i, color) in colors.enumerated() {
            line(cx + 9, cy + 1, cx + 54, cy + CGFloat(i - 1)*17, color, 1.7)
        }
    }
}
