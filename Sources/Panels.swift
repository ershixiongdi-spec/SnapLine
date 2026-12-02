import AppKit

// MARK: - 图片篮子

final class BasketCell: NSButton {
    let item: RopeItem
    private let thumb: NSImage?
    private var hovered = false

    init(item: RopeItem, image: NSImage?) {
        self.item = item
        self.thumb = image
        super.init(frame: NSRect(x: 0, y: 0, width: 152, height: 134))
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        toolTip = "单击拷贝 · 右键更多操作"
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let card = bounds.insetBy(dx: 1, dy: 1)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 9
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.10)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10).fill()
        NSGraphicsContext.restoreGraphicsState()

        let imgRect = NSRect(x: card.minX + 6, y: card.minY + 6,
                             width: card.width - 12, height: card.height - 34)
        if let thumb {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: imgRect, xRadius: 6, yRadius: 6).addClip()
            let target = fillRect(imageSize: thumb.size, in: imgRect)
            thumb.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor(white: 0.95, alpha: 1).setFill()
            NSBezierPath(roundedRect: imgRect, xRadius: 6, yRadius: 6).fill()
        }

        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let text = "今天 " + f.string(from: item.addedAt)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor(hex: 0x8A9099)
        ]
        text.draw(at: NSPoint(x: card.minX + 9, y: card.maxY - 23), withAttributes: attrs)

        (hovered ? NSColor(hex: 0x2F6BFF) : NSColor(hex: 0xE3E8EF)).setStroke()
        let border = NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10)
        border.lineWidth = hovered ? 1.5 : 1
        border.stroke()
    }

    private func fillRect(imageSize: NSSize, in rect: NSRect) -> NSRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return rect }
        let ratio = max(rect.width / imageSize.width, rect.height / imageSize.height)
        let w = imageSize.width * ratio
        let h = imageSize.height * ratio
        return NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}

final class BasketGridView: NSView {
    private(set) var items: [RopeItem] = []
    var onCopy: ((RopeItem) -> Void)?
    var onPin: ((RopeItem) -> Void)?
    var onEdit: ((RopeItem) -> Void)?
    var onDelete: ((RopeItem) -> Void)?
    var onReveal: ((RopeItem) -> Void)?
    var onDuplicate: ((RopeItem) -> Void)?

    private let cellSize = NSSize(width: 152, height: 134)
    private let gap: CGFloat = 12
    private let padding: CGFloat = 22

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(hex: 0xF5F7FA).setFill()
        dirtyRect.fill()
    }

    func reload(_ newItems: [RopeItem]) {
        items = newItems
        subviews.forEach { $0.removeFromSuperview() }

        for item in items {
            let cell = BasketCell(item: item, image: Store.shared.image(for: item))
            cell.target = self
            cell.action = #selector(cellClicked(_:))
            addSubview(cell)
        }
        needsLayout = true
        updateFrame()
    }

    private func columns(for width: CGFloat) -> Int {
        max(1, Int((width - padding * 2 + gap) / (cellSize.width + gap)))
    }

    private func updateFrame() {
        let width = enclosingScrollView?.contentSize.width ?? superview?.bounds.width ?? 900
        let cols = columns(for: width)
        let rows = Int(ceil(Double(items.count) / Double(cols)))
        let height = max(240, padding * 2 + CGFloat(rows) * (cellSize.height + gap))
        if frame.size.height != height || frame.size.width != width {
            setFrameSize(NSSize(width: width, height: height))
        }
    }

    override func layout() {
        super.layout()
        let cols = columns(for: bounds.width)
        for (i, cell) in subviews.enumerated() {
            let row = i / cols
            let col = i % cols
            let x = padding + CGFloat(col) * (cellSize.width + gap)
            let y = padding + CGFloat(row) * (cellSize.height + gap)
            cell.frame = NSRect(x: x, y: y, width: cellSize.width, height: cellSize.height)
        }
    }

    @objc private func cellClicked(_ sender: BasketCell) {
        onCopy?(sender.item)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let cell = subviews.first(where: { $0.frame.contains(p) }) as? BasketCell else { return }
        let menu = NSMenu()
        let copy = NSMenuItem(title: "拷贝到剪贴板", action: #selector(copyMenu(_:)), keyEquivalent: "c")
        copy.keyEquivalentModifierMask = [.command]
        copy.representedObject = cell.item
        copy.target = self
        menu.addItem(copy)

        let dup = NSMenuItem(title: "复制一份到桌面", action: #selector(duplicateMenu(_:)), keyEquivalent: "d")
        dup.keyEquivalentModifierMask = [.command]
        dup.representedObject = cell.item
        dup.target = self
        menu.addItem(dup)

        let pin = NSMenuItem(title: "钉在桌面", action: #selector(pinMenu(_:)), keyEquivalent: "")
        pin.representedObject = cell.item
        pin.target = self
        menu.addItem(pin)

        menu.addItem(.separator())

        let edit = NSMenuItem(title: "编辑标注…", action: #selector(editMenu(_:)), keyEquivalent: "")
        edit.representedObject = cell.item
        edit.target = self
        menu.addItem(edit)

        menu.addItem(.separator())

        let del = NSMenuItem(title: "删除", action: #selector(deleteMenu(_:)), keyEquivalent: "")
        del.representedObject = cell.item
        del.target = self
        menu.addItem(del)

        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func copyMenu(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? RopeItem { onCopy?(item) }
    }
    @objc private func duplicateMenu(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? RopeItem { onDuplicate?(item) }
    }
    @objc private func pinMenu(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? RopeItem { onPin?(item) }
    }
    @objc private func editMenu(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? RopeItem { onEdit?(item) }
    }
    @objc private func deleteMenu(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? RopeItem { onDelete?(item) }
    }
}

final class BasketWindowController {
    static let shared = BasketWindowController()
    private var window: NSWindow?
    private var grid: BasketGridView?
    private var countLabel: NSTextField?

    func show() {
        if window == nil { build() }
        grid?.reload(Store.shared.imageItems)
        countLabel?.stringValue = "共 \(Store.shared.imageItems.count) 张"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 580),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "图片篮子"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 520, height: 320)

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 580))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.white.cgColor
        window.contentView = content

        let header = NSView(frame: NSRect(x: 0, y: 522, width: 900, height: 58))
        header.autoresizingMask = [.width, .minYMargin]
        content.addSubview(header)

        let title = NSTextField(labelWithString: "图片篮子")
        title.font = .systemFont(ofSize: 19, weight: .bold)
        title.textColor = NSColor(hex: 0x1F2329)
        title.frame = NSRect(x: 88, y: 22, width: 220, height: 24)
        header.addSubview(title)

        let countTitle = NSTextField(labelWithString: "共 0 张")
        countTitle.font = .systemFont(ofSize: 12)
        countTitle.textColor = NSColor(hex: 0x8A9099)
        countTitle.frame = NSRect(x: 88, y: 6, width: 220, height: 16)
        header.addSubview(countTitle)
        countLabel = countTitle

        let clearBtn = NSButton(title: "清空", target: self, action: #selector(clearAll))
        clearBtn.bezelStyle = .rounded
        clearBtn.frame = NSRect(x: 900 - 104, y: 24, width: 84, height: 26)
        clearBtn.autoresizingMask = [.minXMargin, .minYMargin]
        header.addSubview(clearBtn)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 522))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        content.addSubview(scroll)

        let grid = BasketGridView(frame: NSRect(x: 0, y: 0, width: 900, height: 540))
        grid.onCopy = { item in AppActions.shared.copy(item) }
        grid.onDuplicate = { item in AppActions.shared.duplicate(item) }
        grid.onPin = { item in AppActions.shared.pin(item) }
        grid.onEdit = { item in EditorWindowController.shared.open(item: item) }
        scroll.documentView = grid
        self.grid = grid

        window.center()
        self.window = window
    }

    @objc private func clearAll() {
        let alert = NSAlert()
        alert.messageText = "清空图片篮子？"
        alert.informativeText = "会删除晾图收集的图片副本，操作不可撤销。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            Store.shared.removeAllImages()
            grid?.reload(Store.shared.imageItems)
            countLabel?.stringValue = "共 0 张"
        }
    }
}

// MARK: - 文字信封

final class EnvelopeRow: NSView {
    let item: RopeItem
    var onOpen: ((RopeItem) -> Void)?
    var onDelete: ((RopeItem) -> Void)?
    private var hovered = false
    private let textLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")

    override var isFlipped: Bool { true }

    init(item: RopeItem, width: CGFloat) {
        self.item = item
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 64))
        wantsLayer = true

        textLabel.font = .systemFont(ofSize: 13)
        textLabel.textColor = NSColor(hex: 0x1F2329)
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.maximumNumberOfLines = 2
        textLabel.frame = NSRect(x: 16, y: 10, width: max(10, width - 96), height: 32)
        textLabel.autoresizingMask = [.width]
        addSubview(textLabel)

        timeLabel.font = .systemFont(ofSize: 10)
        timeLabel.textColor = NSColor(hex: 0x98A0AB)
        timeLabel.frame = NSRect(x: 16, y: 44, width: 220, height: 14)
        addSubview(timeLabel)

        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        timeLabel.stringValue = f.string(from: item.addedAt)
        textLabel.stringValue = item.text ?? ""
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

    override func draw(_ dirtyRect: NSRect) {
        if hovered {
            NSColor(hex: 0xF2F5FA).setFill()
            bounds.fill()
        }
        NSColor(hex: 0xEDF0F4).setFill()
        NSRect(x: 16, y: bounds.maxY - 0.5, width: bounds.width - 32, height: 0.5).fill()

        let iconSize: CGFloat = 16
        let copyRect = NSRect(x: bounds.width - 62, y: bounds.midY - iconSize / 2, width: iconSize, height: iconSize)
        drawCopyIcon(in: copyRect, active: hovered)
        let trashRect = NSRect(x: bounds.width - 34, y: bounds.midY - iconSize / 2, width: iconSize, height: iconSize)
        drawTrashIcon(in: trashRect, active: hovered)
    }

    private func drawCopyIcon(in rect: NSRect, active: Bool) {
        let color = NSColor(hex: active ? 0x2F6BFF : 0xB9C0C9)
        color.setStroke()
        let back = NSBezierPath(roundedRect: NSRect(x: rect.minX + 2, y: rect.minY, width: 11, height: 12),
                                xRadius: 2, yRadius: 2)
        back.lineWidth = 1.2
        back.stroke()
        let front = NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.minY + 3, width: 11, height: 12),
                                 xRadius: 2, yRadius: 2)
        front.lineWidth = 1.2
        front.stroke()
    }

    private func drawTrashIcon(in rect: NSRect, active: Bool) {
        let color = NSColor(hex: active ? 0xE5484D : 0xB9C0C9)
        color.setStroke()
        let top = NSBezierPath()
        top.move(to: NSPoint(x: rect.minX + 1, y: rect.maxY - 3))
        top.line(to: NSPoint(x: rect.maxX - 1, y: rect.maxY - 3))
        top.lineWidth = 1.2
        top.stroke()
        let body = NSBezierPath()
        body.move(to: NSPoint(x: rect.minX + 2.5, y: rect.maxY - 3))
        body.line(to: NSPoint(x: rect.minX + 4, y: rect.minY + 1))
        body.line(to: NSPoint(x: rect.maxX - 4, y: rect.minY + 1))
        body.line(to: NSPoint(x: rect.maxX - 2.5, y: rect.maxY - 3))
        body.lineWidth = 1.1
        body.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.x > bounds.width - 78 {
            if p.x > bounds.width - 46 { onDelete?(item) } else { onOpen?(item) }
        } else {
            onOpen?(item)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let copy = NSMenuItem(title: "拷贝文字", action: #selector(copyMe), keyEquivalent: "")
        copy.target = self
        menu.addItem(copy)
        let del = NSMenuItem(title: "删除", action: #selector(deleteMe), keyEquivalent: "")
        del.target = self
        menu.addItem(del)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func copyMe() { onOpen?(item) }
    @objc private func deleteMe() { onDelete?(item) }
}

final class EnvelopeListView: NSView {
    var onOpen: ((RopeItem) -> Void)?
    var onDelete: ((RopeItem) -> Void)?
    private(set) var items: [RopeItem] = []

    override var isFlipped: Bool { true }

    func reload(_ newItems: [RopeItem], width: CGFloat) {
        items = newItems
        subviews.forEach { $0.removeFromSuperview() }

        var y: CGFloat = 0
        for item in items {
            let row = EnvelopeRow(item: item, width: width)
            row.frame = NSRect(x: 0, y: y, width: width, height: 64)
            row.autoresizingMask = [.width]
            row.onOpen = { [weak self] it in self?.onOpen?(it) }
            row.onDelete = { [weak self] it in self?.onDelete?(it) }
            addSubview(row)
            y += 64
        }

        if items.isEmpty {
            let l = NSTextField(labelWithString: "还没有收集到文字。\n在托盘菜单打开「收集文字」，之后拷进剪贴板的内容会出现在这里，点一下即可拷回去。")
            l.font = .systemFont(ofSize: 12)
            l.textColor = NSColor(hex: 0x8A9099)
            l.alignment = .center
            l.maximumNumberOfLines = 4
            l.frame = NSRect(x: 20, y: 80, width: max(100, width - 40), height: 70)
            addSubview(l)
            y = 150
        }
        setFrameSize(NSSize(width: width, height: max(y, 150)))
    }
}

final class EnvelopeWindowController: NSObject {
    static let shared = EnvelopeWindowController()

    private var window: NSWindow?
    private var list: EnvelopeListView?
    private var search: NSSearchField?
    private var titleLabel: NSTextField?

    func show() {
        if window == nil { build() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        reload()
    }

    private func build() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "文字信封"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 300)

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 680, height: 520))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.white.cgColor
        window.contentView = content

        let headTitle = NSTextField(labelWithString: "文字")
        headTitle.font = .systemFont(ofSize: 17, weight: .bold)
        headTitle.textColor = NSColor(hex: 0x1F2329)
        headTitle.frame = NSRect(x: 88, y: 464, width: 200, height: 22)
        headTitle.autoresizingMask = [.minYMargin]
        content.addSubview(headTitle)
        titleLabel = headTitle

        let s = NSSearchField(frame: NSRect(x: 88, y: 424, width: 680 - 112, height: 28))
        s.autoresizingMask = [.width, .minYMargin]
        s.placeholderString = "搜索文字"
        s.target = self
        s.action = #selector(searchChanged)
        content.addSubview(s)
        search = s

        let divider = NSView(frame: NSRect(x: 0, y: 412, width: 680, height: 1))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(hex: 0xEDF0F4).cgColor
        divider.autoresizingMask = [.width, .minYMargin]
        content.addSubview(divider)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 680, height: 412))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        content.addSubview(scroll)

        let list = EnvelopeListView(frame: NSRect(x: 0, y: 0, width: 680, height: 412))
        scroll.documentView = list
        list.onOpen = { item in AppActions.shared.copyText(item) }
        list.onDelete = { item in
            Store.shared.remove(item)
            self.reload()
        }
        self.list = list

        window.center()
        self.window = window
    }

    @objc private func searchChanged() { reload() }

    private func reload() {
        guard let list, let scroll = list.enclosingScrollView ?? (window?.contentView?.subviews.compactMap { $0 as? NSScrollView }.first) else { return }
        let all = Store.shared.textItems
        let key = search?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = key.isEmpty ? all : all.filter { ($0.text ?? "").localizedCaseInsensitiveContains(key) }
        list.reload(filtered, width: scroll.contentSize.width)
        titleLabel?.stringValue = key.isEmpty ? "文字 \(all.count)" : "文字 \(filtered.count) / \(all.count)"
    }
}

// MARK: - 统一动作

final class AppActions {
    static let shared = AppActions()
    var clipboard: ClipboardWatcher?

    func copy(_ item: RopeItem) {
        guard let image = Store.shared.image(for: item) else { return }
        clipboard?.withPause {
            Store.copyToPasteboard(image, fileURL: Store.shared.url(for: item))
        }
        Toast.shared.show("已拷贝图片")
    }

    /// 与访达的「复制」一致：生成一个新的图片文件，不写剪贴板
    func duplicate(_ item: RopeItem) {
        guard let url = Store.shared.duplicate(item) else {
            Toast.shared.show("复制失败：桌面、下载、图片文件夹都没有写入权限")
            return
        }
        let folder = url.deletingLastPathComponent().lastPathComponent
        Toast.shared.show("已复制一份到「\(folder)」：\(url.lastPathComponent)")
    }

    func copyText(_ item: RopeItem) {
        guard let text = item.text else { return }
        clipboard?.withPause {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        }
        Toast.shared.show("已拷贝文字")
    }

    func pin(_ item: RopeItem) { PinManager.shared.pin(item) }

    func edit(_ item: RopeItem) {
        EditorWindowController.shared.open(item: item)
    }

    func reveal(_ item: RopeItem) {
        guard let url = Store.shared.url(for: item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
