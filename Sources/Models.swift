import AppKit
import CryptoKit

enum RopeKind: String, Codable {
    case image
    case text
}

struct RopeItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: RopeKind
    var text: String? = nil
    var fileName: String? = nil
    var addedAt: Date = Date()
    var pinned: Bool = false

    var preview: String {
        guard let t = text else { return "" }
        let line = t.split(separator: "\n").first.map(String.init) ?? t
        return line
    }
}

final class Store {
    static let shared = Store()

    let root: URL
    let imagesDir: URL
    private var itemsInternal: [RopeItem] = []
    /// 最近收过的图（hash + 时间）。只挡 3 秒内的重复（同一张图被剪贴板和文件夹两条通道同时收到），
    /// 超过 3 秒再拷同一张就照常上绳，不会「拷了两次只出现一张」
    private var recentHashes: [(hash: String, at: Date)] = []

    var onChange: (() -> Void)?

    var items: [RopeItem] { itemsInternal }

    var imageItems: [RopeItem] { itemsInternal.filter { $0.kind == .image } }
    var textItems: [RopeItem] { itemsInternal.filter { $0.kind == .text } }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        root = base.appendingPathComponent("SnapLine", isDirectory: true)
        imagesDir = root.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - 持久化

    private var indexURL: URL { root.appendingPathComponent("items.json") }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([RopeItem].self, from: data) else { return }
        itemsInternal = decoded
    }

    private func save() {
        let snapshot = itemsInternal
        let url = indexURL
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func notify() {
        save()
        onChange?()
    }

    // MARK: - 添加

    @discardableResult
    func addImage(_ image: NSImage) -> RopeItem? {
        guard let png = Store.pngData(image) else { return nil }
        return addImageData(png)
    }

    @discardableResult
    func addImageData(_ data: Data) -> RopeItem? {
        let hash = SHA256.hash(data: data).description
        let now = Date()
        recentHashes.removeAll { now.timeIntervalSince($0.at) > 3 }
        if recentHashes.contains(where: { $0.hash == hash }) { return nil }
        recentHashes.append((hash, now))
        if recentHashes.count > 40 { recentHashes.removeFirst() }

        let name = "\(UUID().uuidString).png"
        let url = imagesDir.appendingPathComponent(name)
        guard (try? data.write(to: url)) != nil else { return nil }
        let item = RopeItem(kind: .image, fileName: name)
        itemsInternal.insert(item, at: 0)
        trim()
        notify()
        return item
    }

    @discardableResult
    func addText(_ text: String) -> RopeItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if itemsInternal.first(where: { $0.kind == .text && $0.text == text }) != nil { return nil }
        let item = RopeItem(kind: .text, text: text)
        itemsInternal.insert(item, at: 0)
        trim()
        notify()
        return item
    }

    private func trim() {
        // 只保留最近 500 条记录，超出时清理最旧的图片文件
        if itemsInternal.count > 500 {
            let dropped = itemsInternal[500...]
            for item in dropped where item.kind == .image {
                if let f = item.fileName {
                    try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(f))
                }
            }
            itemsInternal.removeLast(itemsInternal.count - 500)
        }
    }

    // MARK: - 读取

    func image(for item: RopeItem) -> NSImage? {
        guard item.kind == .image, let f = item.fileName else { return nil }
        return NSImage(contentsOf: imagesDir.appendingPathComponent(f))
    }

    func url(for item: RopeItem) -> URL? {
        guard item.kind == .image, let f = item.fileName else { return nil }
        return imagesDir.appendingPathComponent(f)
    }

    /// 「复制」：另存一份新文件（与 Finder 的「复制」同一个意思：产生新文件，不是写剪贴板）
    /// 依次试 桌面 → 下载 → 图片，都没有权限时落到应用自己的 exports 目录
    func duplicate(_ item: RopeItem) -> URL? {
        guard let src = url(for: item) else { return nil }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let stamp = fmt.string(from: Date())

        var targets: [URL] = []
        for dir in [FileManager.SearchPathDirectory.desktopDirectory, .downloadsDirectory, .picturesDirectory] {
            if let u = FileManager.default.urls(for: dir, in: .userDomainMask).first { targets.append(u) }
        }
        let fallback = root.appendingPathComponent("exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        targets.append(fallback)

        for dir in targets {
            var dst = dir.appendingPathComponent("晾图 \(stamp).png")
            var n = 2
            while FileManager.default.fileExists(atPath: dst.path) {
                dst = dir.appendingPathComponent("晾图 \(stamp) (\(n)).png")
                n += 1
            }
            do {
                try FileManager.default.copyItem(at: src, to: dst)
                return dst
            } catch {
                continue
            }
        }
        return nil
    }

    // MARK: - 删除

    func remove(_ item: RopeItem) {
        itemsInternal.removeAll { $0.id == item.id }
        if item.kind == .image, let f = item.fileName {
            try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(f))
        }
        notify()
    }

    func removeAllImages() {
        for item in imageItems { remove(item) }
    }

    func removeAllTexts() {
        for item in textItems { remove(item) }
    }

    func setPinned(_ item: RopeItem, _ pinned: Bool) {
        if let idx = itemsInternal.firstIndex(where: { $0.id == item.id }) {
            itemsInternal[idx].pinned = pinned
            notify()
        }
    }

    // MARK: - 工具

    static func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return png
    }

    static func copyToPasteboard(_ image: NSImage, fileURL: URL? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        var objects: [NSPasteboardWriting] = [image]
        if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            objects.append(fileURL as NSURL)
        }
        pb.writeObjects(objects)
    }
}
