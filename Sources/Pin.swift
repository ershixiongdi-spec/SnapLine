import AppKit

// MARK: - 桌面贴图窗口

final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PinImageView: NSView {
    let item: RopeItem
    let image: NSImage
    private var hovered = false

    var onClose: (() -> Void)?
    var onCopy: (() -> Void)?

    init(item: RopeItem, image: NSImage) {
        self.item = item
        self.image = image
        super.init(frame: NSRect(x: 0, y: 0, width: max(1, image.size.width), height: max(1, image.size.height)))
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        addTrackingArea(NSTrackingArea(rect: NSRect(x: bounds.maxX - 30, y: bounds.maxY - 30, width: 30, height: 30),
                                       options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)

        let pinRect = NSRect(x: bounds.maxX - 26, y: bounds.maxY - 26, width: 20, height: 20)
        let circle = NSBezierPath(ovalIn: pinRect)
        if hovered {
            NSColor.black.withAlphaComponent(0.55).setFill()
            circle.fill()
            if let sym = NSImage(systemSymbolName: "pin.slash", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                let tinted = sym.withSymbolConfiguration(cfg)
                tinted?.isTemplate = true
                NSColor.white.set()
                tinted?.draw(in: pinRect.insetBy(dx: 4, dy: 4))
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.x > bounds.maxX - 30 && p.y > bounds.maxY - 30 {
            onClose?()
            return
        }
        window?.performDrag(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let window else { return }
        let delta = event.scrollingDeltaY
        let step: CGFloat = event.hasPreciseScrollingDeltas ? delta * 0.01 : delta * 0.05
        let newW = max(80, min(window.frame.width * (1 + step), 3000))
        let ratio = newW / window.frame.width
        let newH = window.frame.height * ratio
        var frame = window.frame
        // 以鼠标为中心缩放
        let mouse = NSEvent.mouseLocation
        let relX = (mouse.x - frame.minX) / frame.width
        let relY = (mouse.y - frame.minY) / frame.height
        frame.size = NSSize(width: newW, height: newH)
        frame.origin.x = mouse.x - relX * newW
        frame.origin.y = mouse.y - relY * newH
        window.setFrame(frame, display: true)
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = NSMenu.makePinMenu(pin: self) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

// MARK: - 贴图管理器

final class PinManager {
    static let shared = PinManager()
    private var pins: [UUID: (PinPanel, PinImageView)] = [:]

    func toggle(item: RopeItem) {
        if let existing = pins[item.id] {
            existing.0.orderOut(nil)
            pins.removeValue(forKey: item.id)
            Store.shared.setPinned(item, false)
            return
        }
        pin(item)
    }

    func pin(_ item: RopeItem) {
        guard let image = Store.shared.image(for: item) else { return }
        let maxW = (NSScreen.main?.visibleFrame.width ?? 1200) * 0.4
        var size = image.size
        if size.width <= 0 || size.height <= 0 { size = NSSize(width: 240, height: 180) }
        let ratio = min(maxW / size.width, 1.0)
        size = NSSize(width: floor(size.width * ratio), height: floor(size.height * ratio))
        size = NSSize(width: max(80, size.width), height: max(60, size.height))

        let panel = PinPanel(contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0

        let view = PinImageView(item: item, image: image)
        view.frame = NSRect(origin: .zero, size: size)
        view.autoresizingMask = [.width, .height]
        view.onClose = { [weak self] in
            panel.orderOut(nil)
            self?.pins.removeValue(forKey: item.id)
            Store.shared.setPinned(item, false)
            Toast.shared.show("已挂回绳子")
        }
        view.onCopy = { [weak self] in
            _ = self
            Store.copyToPasteboard(image, fileURL: Store.shared.url(for: item))
            Toast.shared.show("已拷贝到剪贴板")
        }
        panel.contentView = view

        if let screen = NSScreen.main {
            let origin = NSPoint(x: screen.visibleFrame.midX - size.width / 2 + CGFloat(pins.count) * 28,
                                 y: screen.visibleFrame.midY - size.height / 2 + CGFloat(pins.count) * 28)
            panel.setFrameOrigin(origin)
        }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 1
        }
        pins[item.id] = (panel, view)
        Store.shared.setPinned(item, true)
    }

    func closeAll() {
        for (id, pair) in pins {
            pair.0.orderOut(nil)
            if let item = Store.shared.items.first(where: { $0.id == id }) {
                Store.shared.setPinned(item, false)
            }
        }
        pins.removeAll()
    }
}

extension NSMenu {
    static func makePinMenu(pin: PinImageView) -> NSMenu? {
        let menu = NSMenu()
        let copy = NSMenuItem(title: "拷贝到剪贴板", action: #selector(PinImageView.menuCopy), keyEquivalent: "")
        copy.target = pin
        menu.addItem(copy)

        let close = NSMenuItem(title: "挂回绳子", action: #selector(PinImageView.menuClose), keyEquivalent: "")
        close.target = pin
        menu.addItem(close)
        return menu
    }
}

extension PinImageView {
    @objc func menuCopy() { onCopy?() }
    @objc func menuClose() { onClose?() }
}
