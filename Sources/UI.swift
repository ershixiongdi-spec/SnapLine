import AppKit

enum Theme {
    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    static var barBorder: NSColor {
        isDark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.10)
    }

    static var barBackground: NSColor {
        isDark ? NSColor(white: 0.10, alpha: 0.86) : NSColor(white: 1.0, alpha: 0.92)
    }

    static var ropeLine: NSColor {
        isDark ? NSColor(white: 1.0, alpha: 0.38) : NSColor(white: 0.0, alpha: 0.30)
    }

    static var text: NSColor { NSColor.labelColor }
    static var secondary: NSColor { NSColor.secondaryLabelColor }
    static var accent: NSColor { NSColor.controlAccentColor }
}

// MARK: - 绳子外观（对齐 Windows 版五套主题）

struct RopeSkin {
    let id: String
    let name: String
    let desc: String
    let rope: NSColor
    let highlight: NSColor
    let ropeWidth: CGFloat
    let clips: [NSColor]

    static let all: [RopeSkin] = [
        RopeSkin(id: "classic", name: "经典银灰", desc: "细灰钢索 · 银灰窄夹",
                 rope: NSColor(hex: 0x8A96A7), highlight: NSColor(hex: 0xC8CFD8), ropeWidth: 1.6,
                 clips: [NSColor(hex: 0xDCE3EC)]),
        RopeSkin(id: "linen", name: "棉麻木夹", desc: "天然棉绳 · 浅榉木夹",
                 rope: NSColor(hex: 0xBAA58A), highlight: NSColor(hex: 0xEBDFC9), ropeWidth: 2.3,
                 clips: [NSColor(hex: 0xDFC5A3)]),
        RopeSkin(id: "porcelain", name: "奶白轻盈", desc: "白色编织线 · 奶白夹",
                 rope: NSColor(hex: 0xAEB1B0), highlight: NSColor(hex: 0xF3F0E8), ropeWidth: 1.9,
                 clips: [NSColor(hex: 0xF3F0E8)]),
        RopeSkin(id: "color", name: "柔彩日常", desc: "浅灰棉线 · 柔彩夹",
                 rope: NSColor(hex: 0xA8ACAA), highlight: NSColor(hex: 0xDADCD8), ropeWidth: 1.9,
                 clips: [NSColor(hex: 0xA6BBA1), NSColor(hex: 0xDCAAAA), NSColor(hex: 0xF1D490)]),
        RopeSkin(id: "graphite", name: "石墨金属", desc: "炭灰钢索 · 石墨窄夹",
                 rope: NSColor(hex: 0x565D64), highlight: NSColor(hex: 0x949BA3), ropeWidth: 1.65,
                 clips: [NSColor(hex: 0x575E66)])
    ]

    var isWood: Bool { id == "linen" }
    var isMetal: Bool { id == "classic" || id == "graphite" }
    var isFabric: Bool { !isMetal }

    static var current: RopeSkin {
        get {
            let id = UserDefaults.standard.string(forKey: "ropeSkin") ?? "classic"
            return all.first { $0.id == id } ?? all[0]
        }
        set { UserDefaults.standard.set(newValue.id, forKey: "ropeSkin") }
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }

    /// 明暗调整：amount > 0 提亮，< 0 压暗
    func shade(_ amount: CGFloat) -> NSColor {
        guard let c = usingColorSpace(.sRGB) else { return self }
        if amount >= 0 {
            return NSColor(srgbRed: c.redComponent + (1 - c.redComponent) * amount,
                           green: c.greenComponent + (1 - c.greenComponent) * amount,
                           blue: c.blueComponent + (1 - c.blueComponent) * amount,
                           alpha: c.alphaComponent)
        } else {
            let k = 1 + amount
            return NSColor(srgbRed: c.redComponent * k, green: c.greenComponent * k,
                           blue: c.blueComponent * k, alpha: c.alphaComponent)
        }
    }
}

func makeBlurView(cornerRadius: CGFloat, material: NSVisualEffectView.Material = .hudWindow) -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.material = material
    v.blendingMode = .behindWindow
    v.state = .active
    v.wantsLayer = true
    v.layer?.cornerRadius = cornerRadius
    v.layer?.masksToBounds = true
    return v
}

/// 屏幕底部居中的轻提示
final class Toast {
    static let shared = Toast()
    private var window: NSWindow?
    private var label: NSTextField?
    private var hideWork: DispatchWorkItem?

    func show(_ text: String, symbol: String? = "checkmark.circle.fill") {
        hideWork?.cancel()

        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 220, height: 54),
                             styleMask: [.borderless],
                             backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.level = .statusBar
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false

            let blur = makeBlurView(cornerRadius: 14, material: .hudWindow)
            blur.frame = NSRect(x: 0, y: 0, width: 220, height: 54)
            blur.autoresizingMask = [.width, .height]
            w.contentView = blur

            let l = NSTextField(labelWithString: text)
            l.font = .systemFont(ofSize: 13, weight: .medium)
            l.alignment = .center
            l.textColor = .labelColor
            l.frame = NSRect(x: 10, y: 15, width: 200, height: 24)
            l.autoresizingMask = [.width, .minYMargin, .maxYMargin]
            blur.addSubview(l)
            label = l
            window = w
        }

        label?.stringValue = text

        guard let w = window else { return }
        let mouseScreen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let screen = mouseScreen {
            let size = w.frame.size
            let x = screen.visibleFrame.midX - size.width / 2
            let y = screen.visibleFrame.minY + 120
            w.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: false)
        }
        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            w.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self] in
            guard let w = self?.window else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                w.animator().alphaValue = 0
            }, completionHandler: {
                w.orderOut(nil)
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }
}

extension NSView {
    func pinEdges(to other: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor),
            trailingAnchor.constraint(equalTo: other.trailingAnchor),
            topAnchor.constraint(equalTo: other.topAnchor),
            bottomAnchor.constraint(equalTo: other.bottomAnchor)
        ])
    }
}

