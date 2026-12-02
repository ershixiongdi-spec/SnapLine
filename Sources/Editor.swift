import AppKit
import CoreImage

enum EditTool: Int, CaseIterable {
    case rect
    case arrow
    case pen
    case text
    case mosaic
    case crop

    var symbol: String {
        switch self {
        case .rect: return "rectangle"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .text: return "textformat"
        case .mosaic: return "square.grid.3x3.fill"
        case .crop: return "crop"
        }
    }

    var title: String {
        switch self {
        case .rect: return "矩形"
        case .arrow: return "箭头"
        case .pen: return "画笔"
        case .text: return "文字"
        case .mosaic: return "马赛克"
        case .crop: return "裁剪"
        }
    }
}

struct EditShape {
    var kind: EditTool
    var start: NSPoint = .zero
    var end: NSPoint = .zero
    var points: [NSPoint] = []
    var color: NSColor = .systemRed
    var lineWidth: CGFloat = 0.004     // 相对图片高度
    var text: String = ""
    var fontSize: CGFloat = 0.045      // 相对图片高度
}

struct EditSnapshot {
    let image: NSImage
    let shapes: [EditShape]
}

final class EditorCanvas: NSView {
    private(set) var image: NSImage
    private(set) var shapes: [EditShape] = []
    private var redoShapes: [EditShape] = []
    private var undoStack: [EditSnapshot] = []
    private var redoStack: [EditSnapshot] = []

    var tool: EditTool = .rect
    var color: NSColor = .systemRed
    var lineWidth: CGFloat = 0.004

    private var drawing: EditShape?
    private var sourceRep: NSBitmapImageRep?

    var onChanged: (() -> Void)?
    var onToolChange: (() -> Void)?

    init(image: NSImage) {
        self.image = image
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func keyDown(with event: NSEvent) {
        guard let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty else {
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.command) {
            switch chars {
            case "z":
                if event.modifierFlags.contains(.shift) { redo() } else { undo() }
            default:
                super.keyDown(with: event)
            }
            return
        }
        switch chars {
        case "r": tool = .rect
        case "a": tool = .arrow
        case "p": tool = .pen
        case "t": tool = .text
        case "m": tool = .mosaic
        case "c": tool = .crop
        default:
            super.keyDown(with: event)
            return
        }
        onToolChange?()
    }

    // MARK: 布局

    var imageRect: NSRect {
        guard image.size.width > 0, image.size.height > 0 else { return bounds }
        let inset = bounds.insetBy(dx: 12, dy: 12)
        let ratio = min(inset.width / image.size.width, inset.height / image.size.height)
        let w = image.size.width * ratio
        let h = image.size.height * ratio
        return NSRect(x: inset.midX - w / 2, y: inset.midY - h / 2, width: w, height: h)
    }

    func viewToNorm(_ p: NSPoint) -> NSPoint {
        let r = imageRect
        guard r.width > 0, r.height > 0 else { return .zero }
        return NSPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height)
    }

    func normToView(_ p: NSPoint) -> NSPoint {
        let r = imageRect
        return NSPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height)
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.10, alpha: 1).setFill()
        bounds.fill()

        let r = imageRect
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let mosaicCount = shapes.filter { $0.kind == .mosaic }.count
        if let rep = sourceBitmap() {
            for shape in shapes where shape.kind == .mosaic {
                drawMosaicBlocks(shape, in: r, rep: rep)
            }
        } else {
        }
        for shape in shapes where shape.kind != .mosaic {
            drawShape(shape, in: r)
        }
        if let drawing { drawShape(drawing, in: r) }

        NSColor.white.withAlphaComponent(0.18).setStroke()
        NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5)).stroke()
    }

    private func strokeWidth(_ shape: EditShape, in rect: NSRect) -> CGFloat {
        max(1, shape.lineWidth * rect.height)
    }

    func drawShape(_ shape: EditShape, in rect: NSRect) {
        switch shape.kind {
        case .rect:
            let p1 = normToView(shape.start)
            let p2 = normToView(shape.end)
            let r = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y),
                           width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            shape.color.setStroke()
            let path = NSBezierPath(rect: r)
            path.lineWidth = strokeWidth(shape, in: rect)
            path.stroke()

        case .arrow:
            let p1 = normToView(shape.start)
            let p2 = normToView(shape.end)
            let w = strokeWidth(shape, in: rect)
            shape.color.setStroke()
            let line = NSBezierPath()
            line.move(to: p1)
            line.line(to: p2)
            line.lineWidth = w
            line.stroke()

            let angle = atan2(p2.y - p1.y, p2.x - p1.x)
            let head = max(8, w * 3.2)
            let a1 = angle + .pi * 0.85
            let a2 = angle - .pi * 0.85
            let p3 = NSPoint(x: p2.x + cos(a1) * head, y: p2.y + sin(a1) * head)
            let p4 = NSPoint(x: p2.x + cos(a2) * head, y: p2.y + sin(a2) * head)
            let headPath = NSBezierPath()
            headPath.move(to: p2)
            headPath.line(to: p3)
            headPath.line(to: p4)
            headPath.close()
            shape.color.setFill()
            headPath.fill()

        case .pen:
            guard let first = shape.points.first else { return }
            let path = NSBezierPath()
            path.move(to: normToView(first))
            for p in shape.points.dropFirst() { path.line(to: normToView(p)) }
            shape.color.setStroke()
            path.lineWidth = strokeWidth(shape, in: rect)
            path.lineJoinStyle = .round
            path.stroke()

        case .text:
            guard !shape.text.isEmpty else { return }
            let origin = normToView(shape.start)
            let size = max(8, shape.fontSize * rect.height)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: shape.color
            ]
            let str = NSAttributedString(string: shape.text, attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: origin.x, y: origin.y - sz.height))

        case .mosaic:
            break

        case .crop:
            let p1 = normToView(shape.start)
            let p2 = normToView(shape.end)
            let r = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y),
                           width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            NSColor.systemYellow.setStroke()
            let path = NSBezierPath(rect: r)
            path.lineWidth = 1.5
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()
        }
    }

    private func sourceBitmap() -> NSBitmapImageRep? {
        if let rep = sourceRep { return rep }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        sourceRep = rep
        return rep
    }

    /// 在 frame（图片完整显示区域的矩形）内，把 shape 覆盖的区域按色块填成马赛克
    private func drawMosaicBlocks(_ shape: EditShape, in frame: NSRect, rep: NSBitmapImageRep) {
        let nx = min(shape.start.x, shape.end.x)
        let ny = min(shape.start.y, shape.end.y)
        let nw = abs(shape.end.x - shape.start.x)
        let nh = abs(shape.end.y - shape.start.y)
        guard nw > 0.001, nh > 0.001, frame.width > 2, frame.height > 2 else { return }

        let area = NSRect(x: frame.minX + nx * frame.width,
                          y: frame.minY + ny * frame.height,
                          width: nw * frame.width,
                          height: nh * frame.height)
        guard area.width > 1, area.height > 1 else { return }

        let cell = max(3, frame.height / 72)
        let cols = max(1, min(160, Int(area.width / cell)))
        let rows = max(1, min(160, Int(area.height / cell)))
        let cw = area.width / CGFloat(cols)
        let ch = area.height / CGFloat(rows)
        let pxW = rep.pixelsWide
        let pxH = rep.pixelsHigh


        for i in 0..<cols {
            for j in 0..<rows {
                let cx = nx + (CGFloat(i) + 0.5) / CGFloat(cols) * nw
                let cyTop = 1 - (ny + (CGFloat(j) + 0.5) / CGFloat(rows) * nh)
                let px = min(pxW - 1, max(0, Int(cx * CGFloat(pxW))))
                let py = min(pxH - 1, max(0, Int(cyTop * CGFloat(pxH))))
                guard let c = rep.colorAt(x: px, y: py) else { continue }
                c.setFill()
                NSRect(x: area.minX + CGFloat(i) * cw,
                       y: area.maxY - CGFloat(j + 1) * ch,
                       width: cw + 0.7,
                       height: ch + 0.7).fill()
            }
        }
    }

    // MARK: 鼠标

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard imageRect.contains(p) else { return }

        if tool == .text {
            addTextShape(at: viewToNorm(p))
            return
        }

        var shape = EditShape(kind: tool)
        shape.start = viewToNorm(p)
        shape.end = shape.start
        shape.color = color
        shape.lineWidth = lineWidth
        if tool == .pen { shape.points = [shape.start] }
        drawing = shape
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard var shape = drawing else { return }
        let p = viewToNorm(convert(event.locationInWindow, from: nil))
        shape.end = p
        if shape.kind == .pen { shape.points.append(p) }
        drawing = shape
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let shape = drawing else { return }
        drawing = nil

        let dx = abs(shape.end.x - shape.start.x)
        let dy = abs(shape.end.y - shape.start.y)

        if shape.kind == .crop {
            if dx > 0.02 && dy > 0.02 {
                pushUndo()
                applyCrop(shape)
            }
            needsDisplay = true
            return
        }
        if dx < 0.005 && dy < 0.005 && shape.kind != .pen {
            needsDisplay = true
            return
        }

        pushUndo()
        shapes.append(shape)
        needsDisplay = true
        onChanged?()
    }

    // MARK: 文字

    private func addTextShape(at norm: NSPoint) {
        let alert = NSAlert()
        alert.messageText = "添加文字标注"
        alert.informativeText = "输入要显示的文字"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = "文字内容"
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        pushUndo()
        var shape = EditShape(kind: .text)
        shape.start = norm
        shape.color = color
        shape.fontSize = 0.045
        shape.text = text
        shapes.append(shape)
        needsDisplay = true
        onChanged?()
    }

    // MARK: 裁剪与旋转

    private func applyCrop(_ shape: EditShape) {
        let x = min(shape.start.x, shape.end.x)
        let y = min(shape.start.y, shape.end.y)
        let w = abs(shape.end.x - shape.start.x)
        let h = abs(shape.end.y - shape.start.y)

        let flat = renderFinal()
        guard let cg = flat.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let pw = CGFloat(cg.width)
        let ph = CGFloat(cg.height)
        let cropRect = CGRect(x: x * pw, y: (1 - y - h) * ph, width: w * pw, height: h * ph)
        guard let cropped = cg.cropping(to: cropRect) else { return }
        image = NSImage(cgImage: cropped, size: NSSize(width: cropRect.width, height: cropRect.height))
        shapes.removeAll()
        redoShapes.removeAll()
        sourceRep = nil
    }

    func rotate90() {
        let flat = renderFinal()
        guard let cg = flat.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let w = cg.width
        let h = cg.height
        let ctx = CGContext(data: nil, width: h, height: w, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let ctx else { return }
        ctx.translateBy(x: CGFloat(h) / 2, y: CGFloat(w) / 2)
        ctx.rotate(by: .pi / 2)
        ctx.draw(cg, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h)))
        guard let out = ctx.makeImage() else { return }
        image = NSImage(cgImage: out, size: NSSize(width: h, height: w))
        shapes.removeAll()
        redoShapes.removeAll()
        sourceRep = nil
        needsDisplay = true
        onChanged?()
    }

    // MARK: 撤销

    func pushUndo() {
        undoStack.append(EditSnapshot(image: image, shapes: shapes))
        if undoStack.count > 30 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    var canUndo: Bool { !undoStack.isEmpty }

    func undo() {
        guard let snap = undoStack.popLast() else { return }
        redoStack.append(EditSnapshot(image: image, shapes: shapes))
        image = snap.image
        shapes = snap.shapes
        sourceRep = nil
        needsDisplay = true
        onChanged?()
    }

    func redo() {
        guard let snap = redoStack.popLast() else { return }
        undoStack.append(EditSnapshot(image: image, shapes: shapes))
        image = snap.image
        shapes = snap.shapes
        sourceRep = nil
        needsDisplay = true
        onChanged?()
    }

    // MARK: 渲染

    func renderFinal() -> NSImage {
        let base = image
        // 按原始像素渲染，避免锐度损失
        var pixelW = Int(base.size.width)
        var pixelH = Int(base.size.height)
        if let rep = base.representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }) {
            pixelW = max(pixelW, rep.pixelsWide)
            pixelH = max(pixelH, rep.pixelsHigh)
        }
        let size = NSSize(width: pixelW, height: pixelH)

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: pixelW,
                                         pixelsHigh: pixelH,
                                         bitsPerSample: 8,
                                         samplesPerPixel: 4,
                                         hasAlpha: true,
                                         isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0,
                                         bitsPerPixel: 0) else { return base }
        rep.size = size
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return base }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let full = NSRect(origin: .zero, size: size)
        base.draw(in: full, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)

        if let mrep = sourceBitmap() {
            for shape in shapes where shape.kind == .mosaic {
                drawMosaicBlocks(shape, in: full, rep: mrep)
            }
        }

        for shape in shapes where shape.kind != .mosaic {
            drawImageSpace(shape, size: size)
        }

        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: size)
        out.addRepresentation(rep)
        return out
    }

    private func drawImageSpace(_ shape: EditShape, size: NSSize) {
        func pt(_ p: NSPoint) -> NSPoint { NSPoint(x: p.x * size.width, y: p.y * size.height) }
        let w = max(1, shape.lineWidth * size.height)

        switch shape.kind {
        case .rect:
            let a = pt(shape.start)
            let b = pt(shape.end)
            let r = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            shape.color.setStroke()
            let path = NSBezierPath(rect: r)
            path.lineWidth = w
            path.stroke()
        case .arrow:
            let a = pt(shape.start)
            let b = pt(shape.end)
            shape.color.setStroke()
            let line = NSBezierPath()
            line.move(to: a)
            line.line(to: b)
            line.lineWidth = w
            line.stroke()
            let angle = atan2(b.y - a.y, b.x - a.x)
            let head = max(8, w * 3.2)
            let p1 = NSPoint(x: b.x + cos(angle + .pi * 0.85) * head, y: b.y + sin(angle + .pi * 0.85) * head)
            let p2 = NSPoint(x: b.x + cos(angle - .pi * 0.85) * head, y: b.y + sin(angle - .pi * 0.85) * head)
            shape.color.setFill()
            let tri = NSBezierPath()
            tri.move(to: b)
            tri.line(to: p1)
            tri.line(to: p2)
            tri.close()
            tri.fill()
        case .pen:
            guard let first = shape.points.first else { return }
            let path = NSBezierPath()
            path.move(to: pt(first))
            for p in shape.points.dropFirst() { path.line(to: pt(p)) }
            path.lineWidth = w
            path.lineJoinStyle = .round
            shape.color.setStroke()
            path.stroke()
        case .text:
            let origin = pt(shape.start)
            let fontSize = max(8, shape.fontSize * size.height)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: shape.color
            ]
            let str = NSAttributedString(string: shape.text, attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: origin.x, y: origin.y - sz.height))
        case .mosaic, .crop:
            break
        }
    }
}

// MARK: - 编辑器窗口

final class EditorWindowController: NSObject {
    static let shared = EditorWindowController()

    private var window: NSWindow?
    private var canvas: EditorCanvas?
    private var currentItem: RopeItem?
    private var toolButtons: [NSButton] = []
    private var colorWell: NSColorWell?
    private var undoButton: NSButton?
    private var redoButton: NSButton?
    private var titleLabel: NSTextField?

    func open(item: RopeItem) {
        guard let image = Store.shared.image(for: item) else {
            Toast.shared.show("这张图读不出来")
            return
        }
        currentItem = item
        if window == nil { build() }

        canvas?.removeFromSuperview()
        let canvas = EditorCanvas(image: image)
        canvas.tool = .rect
        canvas.color = colorWell?.color ?? .systemRed
        canvas.onChanged = { [weak self] in
            self?.refreshButtons()
            self?.updateTitle()
        }
        canvas.onToolChange = { [weak self] in self?.updateToolSelection() }
        window?.contentView?.addSubview(canvas)
        canvas.frame = canvasFrame()
        canvas.autoresizingMask = [.width, .height]
        self.canvas = canvas
        window?.title = "编辑图片"
        updateTitle()
        updateToolSelection()
        refreshButtons()

        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeFirstResponder(canvas)
    }

    private func canvasFrame() -> NSRect {
        guard let content = window?.contentView else { return .zero }
        return NSRect(x: 0, y: 44, width: content.bounds.width, height: content.bounds.height - 44 - 44)
    }

    private func build() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "编辑图片"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 420)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 640))

        let content = window.contentView!

        // 顶部工具栏
        let toolbar = NSView(frame: NSRect(x: 0, y: 596, width: 900, height: 44))
        toolbar.autoresizingMask = [.width, .minYMargin]
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        content.addSubview(toolbar)

        var x: CGFloat = 12
        for tool in EditTool.allCases {
            let b = NSButton()
            b.bezelStyle = .regularSquare
            b.isBordered = false
            b.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.title)
            b.imagePosition = .imageOnly
            b.contentTintColor = .secondaryLabelColor
            b.toolTip = tool.title
            b.tag = tool.rawValue
            b.target = self
            b.action = #selector(selectTool(_:))
            b.frame = NSRect(x: x, y: 8, width: 30, height: 28)
            b.wantsLayer = true
            b.layer?.cornerRadius = 6
            toolbar.addSubview(b)
            toolButtons.append(b)
            x += 32
        }

        let rotate = NSButton()
        rotate.bezelStyle = .regularSquare
        rotate.isBordered = false
        rotate.image = NSImage(systemSymbolName: "rotate.right", accessibilityDescription: "旋转")
        rotate.contentTintColor = .secondaryLabelColor
        rotate.toolTip = "顺时针旋转 90°"
        rotate.target = self
        rotate.action = #selector(rotateAction)
        rotate.frame = NSRect(x: x + 10, y: 8, width: 30, height: 28)
        toolbar.addSubview(rotate)

        let divider = NSBox(frame: NSRect(x: x + 48, y: 10, width: 1, height: 24))
        divider.boxType = .separator
        toolbar.addSubview(divider)

        let well = NSColorWell(frame: NSRect(x: x + 58, y: 8, width: 40, height: 26))
        well.color = .systemRed
        toolbar.addSubview(well)
        colorWell = well

        let widthLabel = NSTextField(labelWithString: "粗细")
        widthLabel.font = .systemFont(ofSize: 11)
        widthLabel.textColor = .secondaryLabelColor
        widthLabel.frame = NSRect(x: x + 108, y: 14, width: 30, height: 16)
        toolbar.addSubview(widthLabel)

        let slider = NSSlider(value: 3, minValue: 1, maxValue: 10, target: self, action: #selector(widthChanged(_:)))
        slider.frame = NSRect(x: x + 140, y: 10, width: 100, height: 24)
        toolbar.addSubview(slider)

        let undo = iconButton("arrow.uturn.backward", "撤销", #selector(undoAction), at: NSRect(x: 900 - 96, y: 8, width: 30, height: 28))
        undo.autoresizingMask = [.minXMargin]
        toolbar.addSubview(undo)
        undoButton = undo

        let redo = iconButton("arrow.uturn.forward", "重做", #selector(redoAction), at: NSRect(x: 900 - 62, y: 8, width: 30, height: 28))
        redo.autoresizingMask = [.minXMargin]
        toolbar.addSubview(redo)
        redoButton = redo

        // 底部操作条
        let footer = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 44))
        footer.autoresizingMask = [.width, .maxYMargin]
        footer.wantsLayer = true
        footer.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        content.addSubview(footer)

        let info = NSTextField(labelWithString: "")
        info.font = .systemFont(ofSize: 11)
        info.textColor = .secondaryLabelColor
        info.frame = NSRect(x: 14, y: 14, width: 520, height: 16)
        footer.addSubview(info)
        titleLabel = info

        let copy = NSButton(title: "拷贝", target: self, action: #selector(copyAction))
        copy.bezelStyle = .rounded
        copy.keyEquivalent = ""
        copy.frame = NSRect(x: 900 - 330, y: 8, width: 90, height: 28)
        copy.autoresizingMask = [.minXMargin]
        footer.addSubview(copy)

        let save = NSButton(title: "保存副本", target: self, action: #selector(saveAction))
        save.bezelStyle = .rounded
        save.keyEquivalent = "\r"
        save.frame = NSRect(x: 900 - 230, y: 8, width: 110, height: 28)
        save.autoresizingMask = [.minXMargin]
        footer.addSubview(save)

        let done = NSButton(title: "完成", target: self, action: #selector(closeAction))
        done.bezelStyle = .rounded
        done.frame = NSRect(x: 900 - 110, y: 8, width: 94, height: 28)
        done.autoresizingMask = [.minXMargin]
        footer.addSubview(done)

        window.center()
        self.window = window
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector, at frame: NSRect) -> NSButton {
        let b = NSButton()
        b.bezelStyle = .regularSquare
        b.isBordered = false
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.imagePosition = .imageOnly
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = tip
        b.target = self
        b.action = action
        b.frame = frame
        return b
    }

    private func updateTitle() {
        guard let canvas else { return }
        let w = Int(canvas.image.size.width)
        let h = Int(canvas.image.size.height)
        titleLabel?.stringValue = "\(w) × \(h)　　R 矩形 · A 箭头 · P 画笔 · T 文字 · M 马赛克 · C 裁剪 · ⌘Z 撤销"
    }

    private func refreshButtons() {
        undoButton?.isEnabled = canvas?.canUndo ?? false
    }

    private func updateToolSelection() {
        for b in toolButtons {
            let selected = b.tag == (canvas?.tool.rawValue ?? 0)
            b.layer?.backgroundColor = selected ? Theme.accent.withAlphaComponent(0.18).cgColor : NSColor.clear.cgColor
            b.contentTintColor = selected ? Theme.accent : .secondaryLabelColor
        }
    }

    @objc private func selectTool(_ sender: NSButton) {
        guard let tool = EditTool(rawValue: sender.tag) else { return }
        canvas?.tool = tool
        updateToolSelection()
    }

    @objc private func widthChanged(_ sender: NSSlider) {
        canvas?.lineWidth = CGFloat(sender.doubleValue) / 700.0
    }

    @objc private func rotateAction() {
        canvas?.rotate90()
    }

    @objc private func undoAction() {
        canvas?.undo()
        refreshButtons()
    }

    @objc private func redoAction() {
        canvas?.redo()
        refreshButtons()
    }

    @objc private func copyAction() {
        guard let canvas else { return }
        let img = canvas.renderFinal()
        AppActions.shared.clipboard?.withPause {
            Store.copyToPasteboard(img)
        }
        Toast.shared.show("已拷贝编辑结果")
    }

    @objc private func saveAction() {
        guard let canvas else { return }
        let img = canvas.renderFinal()
        _ = Store.shared.addImage(img)
        Toast.shared.show("已保存副本并上绳")
    }

    @objc private func closeAction() {
        window?.orderOut(nil)
    }
}
