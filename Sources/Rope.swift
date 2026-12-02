import AppKit

// MARK: - 尺寸与挂点

enum RopeMetrics {
    /// 面板高度（展开时）
    static let panelHeight: CGFloat = 132
    /// 绳子在面板内的 y（屏幕 y = visibleFrame.maxY - 23）
    static let ropeY: CGFloat = 109
    /// 绳子距 visibleFrame.maxY 的距离
    static let ropeScreenOffset: CGFloat = 23
    /// 卡片本体
    static let cardW: CGFloat = 76
    static let cardH: CGFloat = 84
    /// 卡片视图（含夹子与阴影留白）
    static let cardViewW: CGFloat = 92
    static let cardViewH: CGFloat = 120
    static let cardViewY: CGFloat = 11
    /// 卡片在视图内的 rect
    static var cardRect: NSRect { NSRect(x: 8, y: 12, width: cardW, height: cardH) }
    /// 夹子中心在视图内的 y（正好落在绳子上，且下半截压住卡片顶 96）
    static let clipCenterInCard: CGFloat = 98
    /// 挂件（信封 / 篮子）
    static let accW: CGFloat = 68
    static let accH: CGFloat = 108
    static let accY: CGFloat = 26
    static let accClipCenter: CGFloat = 83
    /// 卡片步进（含间距）
    static var step: CGFloat { cardW + 16 }
}

// MARK: - 面板

final class RopePanel: NSPanel {
    weak var ropeView: RopeBarView?
    weak var lineWindow: RopeLineWindow?
    let targetScreen: NSScreen

    init(screen: NSScreen) {
        self.targetScreen = screen
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: RopeMetrics.panelHeight),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - 绳子装饰窗（横贯屏幕，点击穿透）

final class RopeLineView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let skin = RopeSkin.current
        let ropeY: CGFloat = 20
        let lineH = max(skin.ropeWidth, 1.6)
        let w = bounds.width
        let fade: CGFloat = 0.085

        // 用水平渐变让绳子两端自然渐隐
        func gradientLine(y: CGFloat, height: CGFloat, color: NSColor) {
            let rect = CGRect(x: 0, y: y, width: w, height: height)
            ctx.saveGState()
            ctx.clip(to: rect)
            guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                       colors: [color.withAlphaComponent(0).cgColor,
                                                color.cgColor,
                                                color.cgColor,
                                                color.withAlphaComponent(0).cgColor] as CFArray,
                                       locations: [0, fade, 1 - fade, 1]) else {
                ctx.restoreGState()
                return
            }
            ctx.drawLinearGradient(grad,
                                   start: CGPoint(x: rect.minX, y: rect.midY),
                                   end: CGPoint(x: rect.maxX, y: rect.midY),
                                   options: [])
            ctx.restoreGState()
        }

        // 主绳
        gradientLine(y: ropeY, height: lineH, color: skin.rope)
        // 暗边（白底上也有轮廓）
        gradientLine(y: ropeY - 1.2, height: 1.0, color: NSColor.black.withAlphaComponent(0.22))
        // 顶部高光
        gradientLine(y: ropeY + lineH - 1.0, height: 0.9, color: skin.highlight.withAlphaComponent(0.55))

        if skin.isFabric {
            // 织物斜纹，两端同步淡出
            let step: CGFloat = skin.id == "porcelain" ? 4 : 5
            let fadeW = w * fade
            var x: CGFloat = 0
            while x < w {
                let t = max(0, min(1, min(x / max(fadeW, 1), (w - x) / max(fadeW, 1))))
                if t > 0.01 {
                    let thread = NSBezierPath()
                    thread.move(to: NSPoint(x: x, y: ropeY - 1.0))
                    thread.line(to: NSPoint(x: x + step * 0.9, y: ropeY + lineH + 1.0))
                    skin.highlight.withAlphaComponent(0.5 * t).setStroke()
                    thread.lineWidth = 0.7
                    thread.stroke()
                }
                x += step
            }
        }
    }
}

final class RopeLineWindow: NSPanel {
    init(screen: NSScreen) {
        let width = screen.frame.width
        let frame = NSRect(x: screen.frame.minX,
                           y: screen.visibleFrame.maxY - RopeMetrics.ropeScreenOffset - 20,
                           width: width,
                           height: 26)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        alphaValue = 0
        contentView = RopeLineView(frame: NSRect(origin: .zero, size: frame.size))
    }

    private(set) var chromeVisible = false

    /// 绳子本体随鼠标出现 / 淡出
    func setChromeVisible(_ visible: Bool, animated: Bool = true) {
        guard chromeVisible != visible else { return }
        chromeVisible = visible

        if visible {
            alphaValue = animated ? 0 : 1
            orderFrontRegardless()
            guard animated else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
            }
        } else {
            guard animated else {
                alphaValue = 0
                orderOut(nil)
                return
            }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, !self.chromeVisible else { return }
                self.alphaValue = 0
                self.orderOut(nil)
            })
        }
    }
}

// MARK: - 卡片

final class RopeCardView: NSView, NSDraggingSource {
    let item: RopeItem
    private let image: NSImage?
    private let tilt: CGFloat
    private var hovered = false
    private var mouseDownPoint: NSPoint = .zero
    private var didDrag = false
    private var pillView: NSView?
    private var flashTimer: Timer?

    var onClick: ((RopeItem) -> Void)?
    var onRightClick: ((RopeItem, NSPoint) -> Void)?
    var onDragEnded: ((RopeItem) -> Void)?
    var onDragStart: (() -> Void)?
    var onDelete: ((RopeItem) -> Void)?

    init(item: RopeItem, image: NSImage?) {
        self.item = item
        self.image = image
        let h = abs(item.id.hashValue)
        self.tilt = CGFloat((h % 8)) * 0.7 - 2.45
        super.init(frame: NSRect(x: 0, y: 0, width: RopeMetrics.cardViewW, height: RopeMetrics.cardViewH))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: RopeMetrics.cardViewW, height: RopeMetrics.cardViewH) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
        if let image, let window {
            let screenRect = window.convertToScreen(convert(bounds, to: nil))
            HoverPreview.shared.show(image: image, near: screenRect)
        }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
        HoverPreview.shared.hide()
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        let skin = RopeSkin.current

        NSGraphicsContext.saveGraphicsState()
        let pivot = NSPoint(x: bounds.midX, y: RopeMetrics.clipCenterInCard)
        let t = NSAffineTransform()
        t.translateX(by: pivot.x, yBy: pivot.y)
        t.rotate(byDegrees: tilt)
        t.translateX(by: -pivot.x, yBy: -pivot.y)
        t.concat()

        drawCard()
        drawClip(skin: skin, index: abs(item.id.hashValue) % max(skin.clips.count, 1))

        if hovered {
            drawCloseButton()
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCard() {
        let rect = RopeMetrics.cardRect
        let radius: CGFloat = 10

        // 阴影 + 白卡
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.shadowBlurRadius = 14
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
        shadow.set()
        NSColor(white: 1.0, alpha: 0.97).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()

        // 图片
        if let image {
            let inner = rect.insetBy(dx: 6, dy: 6)
            let clipPath = NSBezierPath(roundedRect: inner, xRadius: 7, yRadius: 7)
            NSGraphicsContext.saveGraphicsState()
            clipPath.addClip()
            let target = aspectFillRect(imageSize: image.size, in: inner)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let inner = rect.insetBy(dx: 6, dy: 6)
            NSColor(white: 0.94, alpha: 1).setFill()
            NSBezierPath(roundedRect: inner, xRadius: 7, yRadius: 7).fill()
        }

        // 边框
        NSColor(hex: 0xDCE1E9).withAlphaComponent(0.95).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        border.lineWidth = 1
        border.stroke()

        // 悬停提亮
        if hovered {
            NSColor.white.withAlphaComponent(0.20).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius).fill()
            NSColor(hex: 0x9AA6B6).withAlphaComponent(0.85).setStroke()
            let hl = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
            hl.lineWidth = 1.2
            hl.stroke()
        }
    }

    /// 晾衣夹：两瓣，中间留缝（后面就是绳子，能透出来）
    private func drawClip(skin: RopeSkin, index: Int) {
        let color = skin.clips[index % max(skin.clips.count, 1)]
        let cx = bounds.midX
        let centerY = RopeMetrics.clipCenterInCard
        let clipW: CGFloat = 17
        let clipH: CGFloat = 27
        let wood = skin.isWood
        let metal = skin.isMetal
        let edge = wood ? NSColor(hex: 0xAD8E69)
            : (skin.id == "graphite" ? NSColor(hex: 0x424950)
                : (skin.id == "classic" ? NSColor(hex: 0x8A98AA)
                    : (skin.id == "porcelain" ? NSColor(hex: 0xC2BFB5) : NSColor(hex: 0xB4B3A9))))

        NSGraphicsContext.saveGraphicsState()
        let shift = NSAffineTransform()
        shift.translateX(by: cx, yBy: 0)
        shift.concat()

        let lowerRect = NSRect(x: -clipW / 2, y: centerY - clipH / 2, width: clipW, height: 15)
        let upperRect = NSRect(x: -clipW / 2, y: centerY + 2, width: clipW, height: 11.5)

        for rect in [lowerRect, upperRect] {
            let path = NSBezierPath(roundedRect: rect, xRadius: wood ? 3.5 : 4, yRadius: wood ? 3.5 : 4)
            NSGradient(starting: color.shade(metal ? 0.34 : 0.16), ending: color.shade(-0.12))?
                .draw(in: path, angle: -90)
            edge.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 0.55
            path.stroke()
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSRect(x: rect.minX + 1.6, y: rect.minY + 2.5, width: 1.4, height: rect.height - 5).fill()
        }

        // 弹簧缝
        NSColor(hex: 0x8C8478).withAlphaComponent(0.9).setFill()
        NSRect(x: -clipW / 2 + 1, y: centerY + 0.6, width: clipW - 2, height: 1.6).fill()
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSRect(x: -clipW / 2 + 1, y: centerY + 2.1, width: clipW - 2, height: 0.7).fill()

        if wood {
            for i in 0..<2 {
                let gx = -clipW / 2 + 4 + CGFloat(i) * 4.5
                NSColor(hex: 0xC5A87F).withAlphaComponent(0.55).setStroke()
                let grain = NSBezierPath()
                grain.move(to: NSPoint(x: gx, y: lowerRect.minY + 3))
                grain.line(to: NSPoint(x: gx + 0.5, y: lowerRect.maxY - 2))
                grain.lineWidth = 0.4
                grain.stroke()
            }
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCloseButton() {
        let r = RopeMetrics.cardRect
        let d: CGFloat = 17
        let center = NSPoint(x: r.minX + 12, y: r.maxY - 12)
        NSColor.black.withAlphaComponent(0.42).setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)).fill()
        NSColor.white.setStroke()
        let cross = NSBezierPath()
        let k: CGFloat = 3.4
        cross.move(to: NSPoint(x: center.x - k, y: center.y - k))
        cross.line(to: NSPoint(x: center.x + k, y: center.y + k))
        cross.move(to: NSPoint(x: center.x - k, y: center.y + k))
        cross.line(to: NSPoint(x: center.x + k, y: center.y - k))
        cross.lineWidth = 1.4
        cross.stroke()
    }

    private func aspectFillRect(imageSize: NSSize, in rect: NSRect) -> NSRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return rect }
        let ratio = max(rect.width / imageSize.width, rect.height / imageSize.height)
        let w = imageSize.width * ratio
        let h = imageSize.height * ratio
        return NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    // MARK: 交互

    private func hitClose(_ p: NSPoint) -> Bool {
        let r = RopeMetrics.cardRect
        let center = NSPoint(x: r.minX + 12, y: r.maxY - 12)
        return hypot(p.x - center.x, p.y - center.y) <= 9
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didDrag = false
        HoverPreview.shared.hide()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didDrag else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard hypot(p.x - mouseDownPoint.x, p.y - mouseDownPoint.y) > 4 else { return }
        didDrag = true
        onDragStart?()

        let draggingItem = NSDraggingItem(pasteboardWriter: makePasteboardItem())
        let img = image ?? NSImage(size: NSSize(width: 76, height: 84))
        draggingItem.setDraggingFrame(RopeMetrics.cardRect, contents: img)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard !didDrag else { return }
        let p = convert(event.locationInWindow, from: nil)
        if hovered && hitClose(p) {
            onDelete?(item)
            return
        }
        onClick?(item)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        onRightClick?(item, p)
    }

    func flashCopied() {
        pillView?.removeFromSuperview()

        let w: CGFloat = 68
        let h: CGFloat = 20
        let container = NSView(frame: NSRect(x: bounds.midX - w / 2,
                                             y: RopeMetrics.cardRect.midY - h / 2,
                                             width: w, height: h))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.cornerRadius = 10
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor(hex: 0xDCE1E9).cgColor
        container.layer?.shadowColor = NSColor.black.cgColor
        container.layer?.shadowOpacity = 0.18
        container.layer?.shadowRadius = 5
        container.layer?.shadowOffset = CGSize(width: 0, height: -1)

        let label = NSTextField(labelWithString: "✓ 已拷贝")
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = NSColor(hex: 0x20408E)
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 2, width: w, height: 16)
        container.addSubview(label)

        addSubview(container)
        pillView = container

        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak container] _ in
            container?.removeFromSuperview()
        }
    }

    private func makePasteboardItem() -> NSPasteboardItem {
        let pbi = NSPasteboardItem()
        if let url = Store.shared.url(for: item) {
            pbi.setString(url.absoluteString, forType: .fileURL)
        }
        if let png = image.flatMap({ Store.pngData($0) }) {
            pbi.setData(png, forType: .png)
        }
        if let tiff = image?.tiffRepresentation {
            pbi.setData(tiff, forType: .tiff)
        }
        return pbi
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDragEnded?(item)
    }
}

// MARK: - 挂件（信封 / 篮子）

final class RopeAccessoryView: NSView {
    enum Kind { case basket, envelope }
    let kind: Kind
    var count: Int = 0 { didSet { needsDisplay = true } }
    var thumbnails: [NSImage] = [] { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?

    private var hovered = false

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: NSRect(x: 0, y: 0, width: RopeMetrics.accW, height: RopeMetrics.accH))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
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

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let skin = RopeSkin.current
        let tint = skin.clips[0]
        let cx = bounds.midX
        let clipCenter = RopeMetrics.accClipCenter

        NSGraphicsContext.saveGraphicsState()
        let lift: CGFloat = hovered ? 2 : 0
        let t = NSAffineTransform()
        t.translateX(by: 0, yBy: lift)
        t.concat()

        switch kind {
        case .envelope:
            drawEnvelope(tint: tint)
        case .basket:
            drawBasket(tint: tint)
        }

        NSGraphicsContext.restoreGraphicsState()

        drawClip(tint: tint, cx: cx, centerY: clipCenter)

        if count > 0 {
            drawBadge(count)
        }

        if hovered {
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 10), xRadius: 10, yRadius: 10).fill()
        }
    }

    private func drawEnvelope(tint: NSColor) {
        let bodyW: CGFloat = 44
        let bodyH: CGFloat = 46
        let body = NSRect(x: (bounds.width - bodyW) / 2, y: 30, width: bodyW, height: bodyH)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 9
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.set()

        // 信封底色
        tint.setFill()
        NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4).fill()
        NSGraphicsContext.restoreGraphicsState()

        // 里面露出的白纸
        let paper = NSRect(x: body.minX + 4, y: body.maxY - 14, width: body.width - 8, height: 18)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: paper, xRadius: 2, yRadius: 2).fill()

        // 信件内容线条
        NSColor.black.withAlphaComponent(0.28).setFill()
        for i in 0..<3 {
            NSRect(x: paper.minX + 4, y: paper.maxY - 6 - CGFloat(i) * 4, width: paper.width - 12, height: 1.4).fill()
        }

        // 信封折线
        let flap = NSBezierPath()
        flap.move(to: NSPoint(x: body.minX, y: body.maxY - 22))
        flap.line(to: NSPoint(x: body.midX, y: body.minY + 8))
        flap.line(to: NSPoint(x: body.maxX, y: body.maxY - 22))
        tint.shade(-0.12).setStroke()
        flap.lineWidth = 1.1
        flap.stroke()

        // 信封轮廓
        tint.shade(-0.30).withAlphaComponent(0.9).setStroke()
        let outline = NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4)
        outline.lineWidth = 1
        outline.stroke()

        // 白纸描边
        NSColor(hex: 0xC9CFD8).setStroke()
        let paperEdge = NSBezierPath(roundedRect: paper, xRadius: 2, yRadius: 2)
        paperEdge.lineWidth = 0.7
        paperEdge.stroke()

        // 高光
        NSColor.white.withAlphaComponent(0.32).setFill()
        NSRect(x: body.minX + 1, y: body.minY + body.height * 0.55, width: body.width - 2, height: 1.2).fill()
    }

    private func drawBasket(tint: NSColor) {
        let w: CGFloat = 48
        let h: CGFloat = 38
        let rect = NSRect(x: (bounds.width - w) / 2, y: 38, width: w, height: h)

        // 里面的图片
        if !thumbnails.isEmpty {
            let paper = NSRect(x: rect.minX + 5, y: rect.maxY - 12, width: 16, height: 16)
            thumbnails[0].draw(in: paper, from: .zero, operation: .sourceOver, fraction: 1)
            NSColor.white.withAlphaComponent(0.9).setStroke()
            let p1 = NSBezierPath(roundedRect: paper, xRadius: 1.5, yRadius: 1.5)
            p1.lineWidth = 1
            p1.stroke()
            if thumbnails.count > 1 {
                let paper2 = NSRect(x: rect.minX + 22, y: rect.maxY - 10, width: 16, height: 14)
                thumbnails[1].draw(in: paper2, from: .zero, operation: .sourceOver, fraction: 1)
                let p2 = NSBezierPath(roundedRect: paper2, xRadius: 1.5, yRadius: 1.5)
                p2.lineWidth = 1
                p2.stroke()
            }
        }

        // 篮子：上宽下窄的梯形，带网格
        let path = NSBezierPath()
        let topInset: CGFloat = 0
        let bottomInset: CGFloat = 7
        path.move(to: NSPoint(x: rect.minX + topInset, y: rect.maxY))
        path.line(to: NSPoint(x: rect.maxX - topInset, y: rect.maxY))
        path.line(to: NSPoint(x: rect.maxX - bottomInset, y: rect.minY))
        path.line(to: NSPoint(x: rect.minX + bottomInset, y: rect.minY))
        path.close()

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 9
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
        shadow.set()
        tint.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        // 网格线
        tint.shade(-0.30).withAlphaComponent(0.65).setStroke()
        var y = rect.minY + 6
        while y < rect.maxY {
            let lw = rect.width - bottomInset * 2 - (y - rect.minY) * 0.05
            let line = NSBezierPath()
            line.move(to: NSPoint(x: rect.midX - lw / 2, y: y))
            line.line(to: NSPoint(x: rect.midX + lw / 2, y: y))
            line.lineWidth = 1
            line.stroke()
            y += 6
        }
        var vx = rect.minX + bottomInset + 2
        while vx < rect.maxX - bottomInset {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: vx, y: rect.minY + 2))
            line.line(to: NSPoint(x: vx + 2, y: rect.maxY - 2))
            line.lineWidth = 0.9
            line.stroke()
            vx += 6
        }

        // 提手：半圆弧
        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: rect.midX - 10, y: rect.maxY - 2))
        handle.curve(to: NSPoint(x: rect.midX + 10, y: rect.maxY - 2),
                    controlPoint1: NSPoint(x: rect.midX - 10, y: rect.maxY + 12),
                    controlPoint2: NSPoint(x: rect.midX + 10, y: rect.maxY + 12))
        tint.shade(0.05).setStroke()
        handle.lineWidth = 3
        handle.stroke()

        // 外轮廓
        tint.shade(-0.34).withAlphaComponent(0.9).setStroke()
        let outline = NSBezierPath()
        outline.move(to: NSPoint(x: rect.minX, y: rect.maxY))
        outline.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        outline.line(to: NSPoint(x: rect.maxX - bottomInset, y: rect.minY))
        outline.line(to: NSPoint(x: rect.minX + bottomInset, y: rect.minY))
        outline.close()
        outline.lineWidth = 1
        outline.stroke()

        // 篮口
        NSColor.white.withAlphaComponent(0.45).setFill()
        NSRect(x: rect.minX + 1, y: rect.maxY - 1.2, width: rect.width - 1, height: 1.2).fill()
    }

    private func drawClip(tint: NSColor, cx: CGFloat, centerY: CGFloat) {
        let skin = RopeSkin.current
        let color = tint
        let clipW: CGFloat = 17
        let clipH: CGFloat = 26
        let wood = skin.isWood
        let metal = skin.isMetal
        let edge = wood ? NSColor(hex: 0xAD8E69) : color.shade(-0.35)

        NSGraphicsContext.saveGraphicsState()
        let shift = NSAffineTransform()
        shift.translateX(by: cx, yBy: 0)
        shift.concat()

        let lowerRect = NSRect(x: -clipW / 2, y: centerY - clipH / 2, width: clipW, height: 14.5)
        let upperRect = NSRect(x: -clipW / 2, y: centerY + 2, width: clipW, height: 11)

        for rect in [lowerRect, upperRect] {
            let path = NSBezierPath(roundedRect: rect, xRadius: wood ? 3.5 : 4, yRadius: wood ? 3.5 : 4)
            NSGradient(starting: color.shade(metal ? 0.34 : 0.16), ending: color.shade(-0.12))?
                .draw(in: path, angle: -90)
            edge.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 0.55
            path.stroke()
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSRect(x: rect.minX + 1.6, y: rect.minY + 2.5, width: 1.4, height: rect.height - 5).fill()
        }

        NSColor(hex: 0x8C8478).withAlphaComponent(skin.id == "graphite" ? 0.75 : 0.9).setFill()
        NSRect(x: -clipW / 2 + 1, y: centerY + 0.6, width: clipW - 2, height: 1.6).fill()
        NSColor.white.withAlphaComponent(0.32).setFill()
        NSRect(x: -clipW / 2 + 1, y: centerY + 2.1, width: clipW - 2, height: 0.7).fill()

        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawBadge(_ count: Int) {
        let text = "\(count)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attrs)
        let w = max(size.width + 14, 22)
        let h: CGFloat = 17
        let rect = NSRect(x: bounds.midX - w / 2, y: 0, width: w, height: h)

        NSColor(white: 0.13, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: rect, xRadius: h / 2, yRadius: h / 2).fill()

        text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                  withAttributes: attrs)
    }
}

// MARK: - 悬停大图预览

final class HoverPreview {
    static let shared = HoverPreview()
    private var window: NSWindow?

    func show(image: NSImage, near thumbRect: NSRect) {
        hide()
        let maxW: CGFloat = 300
        let maxH: CGFloat = 300
        var size = image.size
        if size.width <= 0 || size.height <= 0 { return }
        let ratio = min(maxW / size.width, maxH / size.height, 1.0)
        size = NSSize(width: floor(size.width * ratio) + 14, height: floor(size.height * ratio) + 14)
        if size.width < 40 || size.height < 40 { return }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = .statusBar
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        w.ignoresMouseEvents = true

        let container = NSView(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor(hex: 0xDCE1E9).cgColor
        container.layer?.shadowColor = NSColor.black.cgColor
        container.layer?.shadowOpacity = 0.25
        container.layer?.shadowRadius = 14
        container.layer?.shadowOffset = CGSize(width: 0, height: -4)
        w.contentView = container

        let iv = NSImageView(frame: container.bounds.insetBy(dx: 7, dy: 7))
        iv.image = image
        iv.imageScaling = .scaleProportionallyUpOrDown
        container.addSubview(iv)

        var origin = NSPoint(x: thumbRect.midX - size.width / 2, y: thumbRect.minY - size.height + 22)
        if let screen = NSScreen.main {
            if origin.x + size.width > screen.visibleFrame.maxX { origin.x = screen.visibleFrame.maxX - size.width - 8 }
            if origin.x < screen.visibleFrame.minX + 8 { origin.x = screen.visibleFrame.minX + 8 }
            if origin.y < screen.visibleFrame.minY + 8 { origin.y = thumbRect.maxY - 20 }
        }
        w.setFrame(NSRect(x: origin.x, y: origin.y, width: size.width, height: size.height), display: false)
        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            w.animator().alphaValue = 1
        }
        window = w
    }

    func hide() {
        guard let w = window else { return }
        window = nil
        w.orderOut(nil)
    }
}

// MARK: - 卡片排布

final class RopeStrip: NSView {
    static let itemW = RopeMetrics.cardViewW
    static let itemH = RopeMetrics.cardViewH
    private let gap: CGFloat = 6

    var contentWidth: CGFloat {
        max(CGFloat(subviews.count) * (RopeStrip.itemW + gap) + 8, 1)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func setCards(_ views: [RopeCardView]) {
        subviews.forEach { $0.removeFromSuperview() }
        for v in views { addSubview(v) }
        setFrameSize(NSSize(width: contentWidth, height: RopeStrip.itemH))
        needsLayout = true
    }

    override func layout() {
        super.layout()
        for (i, v) in subviews.enumerated() {
            v.frame = NSRect(x: 4 + CGFloat(i) * (RopeStrip.itemW + gap), y: 0,
                             width: RopeStrip.itemW, height: RopeStrip.itemH)
        }
    }
}

// MARK: - 绳条容器

final class RopeBarView: NSView {
    private let scroll = NSScrollView()
    private let strip = RopeStrip()
    private let basket = RopeAccessoryView(kind: .basket)
    private let envelope = RopeAccessoryView(kind: .envelope)
    private var cards: [RopeCardView] = []

    var isExpanded = false
    weak var panel: RopePanel?

    var onCopy: ((RopeItem) -> Void)?
    var onMenu: ((RopeItem, NSPoint) -> Void)?
    var onBasket: (() -> Void)?
    var onEnvelope: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onDragEnded: ((RopeItem) -> Void)?
    var onDelete: ((RopeItem) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.horizontalScrollElasticity = .automatic
        scroll.verticalScrollElasticity = .none
        scroll.documentView = strip
        addSubview(scroll)

        basket.onClick = { [weak self] in self?.onBasket?() }
        envelope.onClick = { [weak self] in self?.onEnvelope?() }
        addSubview(basket)
        addSubview(envelope)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        basket.frame = NSRect(x: bounds.width - RopeMetrics.accW - 10, y: RopeMetrics.accY,
                              width: RopeMetrics.accW, height: RopeMetrics.accH)
        envelope.frame = NSRect(x: bounds.width - RopeMetrics.accW * 2 - 4, y: RopeMetrics.accY,
                                width: RopeMetrics.accW, height: RopeMetrics.accH)

        let scrollW = bounds.width - RopeMetrics.accW * 2 - 24
        scroll.frame = NSRect(x: 6, y: RopeMetrics.cardViewY, width: max(scrollW, 1),
                              height: RopeMetrics.cardViewH)
        strip.frame = NSRect(x: 0, y: 0, width: max(strip.contentWidth, 1), height: RopeMetrics.cardViewH)
        strip.needsLayout = true
    }

    func reload(items: [RopeItem], imageProvider: (RopeItem) -> NSImage?) {
        cards.forEach { $0.removeFromSuperview() }
        cards.removeAll()

        var newCards: [RopeCardView] = []
        for item in items.prefix(60) {
            let card = RopeCardView(item: item, image: imageProvider(item))
            card.onClick = { [weak self, weak card] it in
                card?.flashCopied()
                self?.onCopy?(it)
            }
            card.onRightClick = { [weak self] it, p in
                guard let self, let window = self.window else { return }
                let screenPoint = window.convertPoint(toScreen: self.convert(p, to: nil))
                self.onMenu?(it, screenPoint)
            }
            card.onDragStart = { [weak self] in self?.onDragStart?() }
            card.onDragEnded = { [weak self] item in self?.onDragEnded?(item) }
            card.onDelete = { [weak self] item in self?.onDelete?(item) }
            newCards.append(card)
        }
        cards = newCards
        strip.setCards(newCards)

        basket.count = Store.shared.imageItems.count
        basket.thumbnails = Array(Store.shared.imageItems.prefix(3).compactMap { imageProvider($0) })
        envelope.count = Store.shared.textItems.count

        needsLayout = true
        layoutSubtreeIfNeeded()
        strip.needsLayout = true
        strip.layoutSubtreeIfNeeded()
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        scroll.isHidden = !expanded
        basket.isHidden = !expanded
        envelope.isHidden = !expanded
        if !expanded {
            HoverPreview.shared.hide()
        }
    }

    /// 展开时卡片依次"落下"
    func playEntry() {
        let visible = cards.prefix(12)
        for (i, card) in visible.enumerated() {
            card.layer?.removeAllAnimations()
            let delay = Double(i) * 0.022

            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [NSNumber(value: 0.72), NSNumber(value: 0.98),
                            NSNumber(value: 1.035), NSNumber(value: 1.0)]
            scale.keyTimes = [NSNumber(value: 0), NSNumber(value: 0.55),
                              NSNumber(value: 0.8), NSNumber(value: 1)]
            scale.duration = 0.42
            scale.beginTime = CACurrentMediaTime() + delay
            scale.fillMode = .backwards
            scale.isRemovedOnCompletion = true
            card.layer?.add(scale, forKey: "entryScale")

            let alpha = CAKeyframeAnimation(keyPath: "opacity")
            alpha.values = [NSNumber(value: 0.0), NSNumber(value: 0.55), NSNumber(value: 1.0)]
            alpha.keyTimes = [NSNumber(value: 0), NSNumber(value: 0.4), NSNumber(value: 1)]
            alpha.duration = 0.3
            alpha.beginTime = CACurrentMediaTime() + delay
            alpha.fillMode = .backwards
            card.layer?.add(alpha, forKey: "entryAlpha")
        }
        for acc in [basket, envelope] {
            acc.layer?.removeAllAnimations()
            let alpha = CAKeyframeAnimation(keyPath: "opacity")
            alpha.values = [NSNumber(value: 0.0), NSNumber(value: 1.0)]
            alpha.duration = 0.25
            alpha.beginTime = CACurrentMediaTime() + 0.05
            alpha.fillMode = .backwards
            acc.layer?.add(alpha, forKey: "entryAlpha")
        }
    }

    /// 悬停时卡片轻微"被拨动"的回弹
    func playSwing() {
        guard let first = cards.first else { return }
        let rot = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rot.values = [NSNumber(value: 0), NSNumber(value: 0.03), NSNumber(value: -0.02),
                      NSNumber(value: 0.008), NSNumber(value: 0)] as [NSNumber]
        rot.duration = 0.75
        first.layer?.add(rot, forKey: "swing")
    }
}

// MARK: - 控制器

final class RopeController {
    private(set) var panels: [RopePanel] = []
    private var lineWindows: [RopeLineWindow] = []
    private var collapseWork: DispatchWorkItem?
    private var expandWork: DispatchWorkItem?

    var isDragging = false

    var onCopy: ((RopeItem) -> Void)?
    var onMenu: ((RopeItem, NSPoint) -> Void)?
    var onBasket: (() -> Void)?
    var onEnvelope: (() -> Void)?
    var onDelete: ((RopeItem) -> Void)?

    func build() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        lineWindows.forEach { $0.orderOut(nil) }
        lineWindows.removeAll()
        insideState.removeAll()

        for screen in NSScreen.screens {
            let lineWindow = RopeLineWindow(screen: screen)
            lineWindow.orderOut(nil)
            lineWindows.append(lineWindow)

            let panel = RopePanel(screen: screen)
            panel.lineWindow = lineWindow
            let view = RopeBarView(frame: NSRect(origin: .zero, size: panel.frame.size))
            view.autoresizingMask = [.width, .height]
            view.panel = panel
            view.onCopy = { [weak self] item in self?.onCopy?(item) }
            view.onMenu = { [weak self] item, point in self?.onMenu?(item, point) }
            view.onBasket = { [weak self] in self?.onBasket?() }
            view.onEnvelope = { [weak self] in self?.onEnvelope?() }
            view.onDragStart = { [weak self] in self?.handleDragStart() }
            view.onDragEnded = { [weak self] _ in self?.handleDragEnd() }
            view.onDelete = { [weak self] item in self?.onDelete?(item) }
            panel.ropeView = view
            panel.contentView = view
            applyFrame(panel, expanded: false)
            panels.append(panel)
        }
        reload()
        startMonitor()
    }

    private var monitor: Timer?
    private var insideState: [ObjectIdentifier: Bool] = [:]

    func startMonitor() {
        guard monitor == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        monitor = t
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation

        for panel in panels {
            let screen = panel.targetScreen
            guard screen.frame.contains(mouse) else {
                if panel.ropeView?.isExpanded == true { collapse(panel) }
                continue
            }

            let hotLine = screen.frame.maxY - 8
            let inHotZone = mouse.y >= hotLine
            let inBar = panel.ropeView?.isExpanded == true
                && panel.frame.insetBy(dx: -2, dy: -2).contains(mouse)
            let inside = inHotZone || inBar

            let key = ObjectIdentifier(panel)
            let was = insideState[key] ?? false
            insideState[key] = inside

            if inside {
                collapseWork?.cancel()
                collapseWork = nil
                expand(panel)
            } else if was, !isDragging {
                scheduleCollapse(panel)
            }
        }
    }

    func reload() {
        let items = Store.shared.imageItems
        for panel in panels {
            panel.ropeView?.reload(items: items, imageProvider: { Store.shared.image(for: $0) })
        }
    }

    private func panelWidth(for screen: NSScreen, itemCount: Int) -> CGFloat {
        let content = 24 + CGFloat(min(itemCount, 12)) * (RopeMetrics.cardViewW + 6)
            + RopeMetrics.accW * 2 + 20
        return min(max(content, 460), screen.frame.width - 60)
    }

    private func applyFrame(_ panel: RopePanel, expanded: Bool) {
        let screen = panel.targetScreen
        let width = expanded ? panelWidth(for: screen, itemCount: Store.shared.imageItems.count) : 400
        let height = RopeMetrics.panelHeight
        let frame = NSRect(x: screen.frame.minX + (screen.frame.width - width) / 2,
                           y: screen.visibleFrame.maxY - height,
                           width: width,
                           height: height)
        panel.setFrame(frame, display: true)
    }

    private func scheduleCollapse(_ panel: RopePanel) {
        expandWork?.cancel()
        collapseWork?.cancel()
        guard !isDragging else { return }
        let work = DispatchWorkItem { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.collapse(panel)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
    }

    func expand(_ panel: RopePanel) {
        guard panel.ropeView?.isExpanded != true else { return }
        for p in panels where p !== panel {
            collapse(p)
        }
        applyFrame(panel, expanded: true)
        panel.ropeView?.setExpanded(true)
        panel.lineWindow?.setChromeVisible(true)
        panel.orderFrontRegardless()
        panel.ropeView?.playEntry()
    }

    func collapse(_ panel: RopePanel, animate: Bool = true) {
        guard panel.ropeView?.isExpanded == true else { return }
        panel.ropeView?.setExpanded(false)
        panel.orderOut(nil)
        panel.lineWindow?.setChromeVisible(false, animated: animate)
    }

    func collapseAll() {
        for panel in panels { collapse(panel) }
    }

    func toggle() {
        guard let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }),
              let panel = panels.first(where: { $0.screen === mouseScreen }) ?? panels.first else { return }
        if panel.ropeView?.isExpanded == true {
            collapse(panel)
        } else {
            expand(panel)
        }
    }

    func updateLayout() {
        build()
    }

    func reloadSkin() {
        lineWindows.forEach { $0.contentView?.needsDisplay = true }
        reload()
        for p in panels { p.ropeView?.needsDisplay = true }
    }

    func handleDragStart() {
        isDragging = true
        collapseWork?.cancel()
    }

    func handleDragEnd() {
        isDragging = false
    }
}
