import AppKit

/// One non-activating window for all network changes, including full-screen spaces.
@MainActor
final class NetworkPopup {
    private var window: NSPanel?
    private var dismissal: Task<Void, Never>?

    func show(title: String, detail: String, offline: Bool) {
        dismiss()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let width = min(348, area.width - 32)
        let frame = NSRect(x: area.maxX - width - 16, y: area.maxY - 100, width: width, height: 84)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        view.material = .popover
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.masksToBounds = true
        panel.contentView = view
        let icon = NSImageView(frame: NSRect(x: 16, y: 26, width: 32, height: 32))
        icon.image = NSImage(systemSymbolName: offline ? "network.slash" : "network", accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "wifi.slash", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 24, weight: .medium)
        icon.contentTintColor = offline ? .systemOrange : .systemTeal
        view.addSubview(icon)
        let heading = NSTextField(labelWithString: "KongPrism · " + title)
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        heading.frame = NSRect(x: 60, y: 44, width: width - 96, height: 20)
        view.addSubview(heading)
        let line = NSTextField(labelWithString: detail)
        line.textColor = .secondaryLabelColor
        line.lineBreakMode = .byTruncatingTail
        line.frame = NSRect(x: 60, y: 19, width: width - 76, height: 19)
        view.addSubview(line)
        let button = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")!,
                              target: self, action: #selector(dismiss))
        button.isBordered = false
        button.toolTip = "关闭网络提醒"
        button.setAccessibilityLabel("关闭网络提醒")
        button.frame = NSRect(x: width - 34, y: 43, width: 24, height: 24)
        view.addSubview(button)
        window = panel
        panel.orderFrontRegardless()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            self?.dismiss()
        }
    }

    @objc func dismiss() {
        dismissal?.cancel()
        dismissal = nil
        window?.orderOut(nil)
        window = nil
    }
}
