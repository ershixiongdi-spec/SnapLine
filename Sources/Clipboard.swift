import AppKit

/// 轮询剪贴板，收集截图与文字
final class ClipboardWatcher {
    var collectImages = true
    var collectTexts = true
    var onImage: ((NSImage) -> Void)?
    var onText: ((String) -> Void)?

    private var timer: Timer?
    private var lastChangeCount: Int
    private var paused = false

    init() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func markCurrent() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// 避免自己写入剪贴板时把自己收集回去
    func withPause(_ body: () -> Void) {
        paused = true
        body()
        lastChangeCount = NSPasteboard.general.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.paused = false
        }
    }

    private func poll() {
        guard !paused else { return }
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        if collectImages {
            let images = readImages(from: pb)
            if !images.isEmpty {
                for img in images where img.size.width >= 8 || img.size.height >= 8 {
                    onImage?(img)
                }
                return
            }
        }

        if collectTexts, let str = pb.string(forType: .string), !str.isEmpty, str.count <= 200_000 {
            // 纯文件路径或链接也收集，但过滤空白
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                onText?(str)
            }
        }
    }

    /// 读剪贴板里的图片：先按「拷贝过来的文件」读（不管它在哪个文件夹），再退到图像数据
    private func readImages(from pb: NSPasteboard) -> [NSImage] {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            var imgs: [NSImage] = []
            for url in urls {
                if let img = NSImage(contentsOf: url) { imgs.append(img) }
            }
            if !imgs.isEmpty { return imgs }
        }

        if let list = pb.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !list.isEmpty {
            var imgs: [NSImage] = []
            for path in list {
                if let img = NSImage(contentsOf: URL(fileURLWithPath: path)) { imgs.append(img) }
            }
            if !imgs.isEmpty { return imgs }
        }

        let types: [NSPasteboard.PasteboardType] = [
            .png, .tiff,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic"),
            NSPasteboard.PasteboardType("public.heif"),
            NSPasteboard.PasteboardType("com.compuserve.gif"),
            NSPasteboard.PasteboardType("public.webp"),
        ]
        for type in types {
            if let data = pb.data(forType: type), let img = NSImage(data: data) {
                return [img]
            }
        }
        return []
    }
}
