import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = Store.shared
    let clipboard = ClipboardWatcher()
    let rope = RopeController()
    let shots = FolderWatcher()

    private var statusItem: NSStatusItem!
    private var collectImages = (UserDefaults.standard.object(forKey: "collectImages") as? Bool) ?? true
    private var collectTexts = (UserDefaults.standard.object(forKey: "collectTexts") as? Bool) ?? false
    private var watchEnabled = (UserDefaults.standard.object(forKey: "watchEnabled") as? Bool) ?? true
    private var watchFolders: [String] = AppDelegate.loadedFolders()

    private var deniedNotified: Set<String> = []

    static func loadedFolders() -> [String] {
        if let saved = UserDefaults.standard.array(forKey: "watchFolders") as? [String], !saved.isEmpty {
            return saved
        }
        return defaultFolders()
    }

    static func defaultFolders() -> [String] {
        var out: [String] = []
        if let u = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first { out.append(u.path) }
        if let u = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { out.append(u.path) }
        return out
    }

    static func folderLabel(_ path: String) -> String {
        let map: [(FileManager.SearchPathDirectory, String)] = [
            (.desktopDirectory, "桌面"), (.downloadsDirectory, "下载"),
            (.picturesDirectory, "图片"), (.documentDirectory, "文稿"),
            (.moviesDirectory, "影片"), (.musicDirectory, "音乐"),
        ]
        for (dir, label) in map {
            if let u = FileManager.default.urls(for: dir, in: .userDomainMask).first, u.path == path { return label }
        }
        return (path as NSString).lastPathComponent
    }

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupClipboard()
        setupRope()
        setupStatusItem()
        setupHotKeys()
        if watchEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.startFolderWatch()
            }
        }

        store.onChange = { [weak self] in
            self?.rope.reload()
            self?.refreshStatusIcon()
        }
        rope.reload()

        if !UserDefaults.standard.bool(forKey: "didShowWelcome") {
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showWelcome()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboard.stop()
        shots.stop()
    }

    // MARK: - 剪贴板

    private func setupClipboard() {
        clipboard.collectImages = collectImages
        clipboard.collectTexts = collectTexts
        clipboard.onImage = { [weak self] image in
            self?.store.addImage(image)
        }
        clipboard.onText = { [weak self] text in
            self?.store.addText(text)
        }
        clipboard.start()
        AppActions.shared.clipboard = clipboard
    }

    // MARK: - 绳子

    private func setupRope() {
        rope.onCopy = { [weak self] item in
            AppActions.shared.copy(item)
            _ = self
        }
        rope.onMenu = { [weak self] item, point in
            self?.showItemMenu(item: item, at: point)
        }
        rope.onBasket = { BasketWindowController.shared.show() }
        rope.onEnvelope = { EnvelopeWindowController.shared.show() }
        rope.onDelete = { [weak self] item in
            self?.store.remove(item)
            Toast.shared.show("已从绳子上移除")
        }
        rope.build()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.rope.updateLayout()
        }
    }

    private func showItemMenu(item: RopeItem, at point: NSPoint) {
        let menu = NSMenu()
        let copy = NSMenuItem(title: "拷贝到剪贴板", action: #selector(menuCopy(_:)), keyEquivalent: "c")
        copy.keyEquivalentModifierMask = [.command]
        copy.representedObject = item
        copy.target = self
        menu.addItem(copy)

        let dup = NSMenuItem(title: "复制一份到桌面", action: #selector(menuDuplicate(_:)), keyEquivalent: "d")
        dup.keyEquivalentModifierMask = [.command]
        dup.representedObject = item
        dup.target = self
        menu.addItem(dup)

        let pinTitle = item.pinned ? "挂回绳子" : "钉在桌面"
        let pin = NSMenuItem(title: pinTitle, action: #selector(menuPin(_:)), keyEquivalent: "")
        pin.representedObject = item
        pin.target = self
        menu.addItem(pin)

        menu.addItem(.separator())

        let edit = NSMenuItem(title: "编辑标注…", action: #selector(menuEdit(_:)), keyEquivalent: "")
        edit.representedObject = item
        edit.target = self
        menu.addItem(edit)

        let preview = NSMenuItem(title: "用预览打开", action: #selector(menuOpenPreview(_:)), keyEquivalent: "")
        preview.representedObject = item
        preview.target = self
        menu.addItem(preview)

        let reveal = NSMenuItem(title: "在 Finder 中显示", action: #selector(menuReveal(_:)), keyEquivalent: "")
        reveal.representedObject = item
        reveal.target = self
        menu.addItem(reveal)

        menu.addItem(.separator())

        let del = NSMenuItem(title: "从绳子上删除", action: #selector(menuDelete(_:)), keyEquivalent: "")
        del.representedObject = item
        del.target = self
        menu.addItem(del)

        menu.popUp(positioning: nil, at: point, in: nil)
    }

    @objc private func menuCopy(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        AppActions.shared.copy(item)
    }

    @objc private func menuDuplicate(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        AppActions.shared.duplicate(item)
    }

    @objc private func menuPin(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        PinManager.shared.toggle(item: item)
        rope.reload()
    }

    @objc private func menuEdit(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        AppActions.shared.edit(item)
    }

    @objc private func menuOpenPreview(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem,
              let url = Store.shared.url(for: item) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func menuReveal(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        AppActions.shared.reveal(item)
    }

    @objc private func menuDelete(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? RopeItem else { return }
        store.remove(item)
        Toast.shared.show("已删除")
    }

    // MARK: - 状态栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: "晾图")
            button.image?.isTemplate = true
            button.toolTip = "晾图 · 顶部挂图"
        }
        statusItem.menu = makeStatusMenu()
        statusItem.menu?.delegate = self
    }

    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let n = store.imageItems.count
        if deniedNotified.isEmpty {
            button.toolTip = "晾图 · 已挂 \(n) 张"
        } else {
            button.toolTip = "晾图 · 已挂 \(n) 张（有文件夹没授权，打开「监视的文件夹」看看）"
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        statusItem.menu = makeStatusMenu()
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()

        menu.addItem(item("显示 / 收起晾图", #selector(toggleRope), key: "T"))
        menu.addItem(item("区域截图", #selector(captureRegion), key: "S"))
        menu.addItem(item("图片篮子（\(store.imageItems.count)）", #selector(openBasket), key: "B"))
        menu.addItem(item("文字信封（\(store.textItems.count)）", #selector(openEnvelope), key: ""))
        menu.addItem(.separator())

        let images = item("收集图片", #selector(toggleCollectImages), key: "")
        images.state = collectImages ? .on : .off
        menu.addItem(images)

        let texts = item("收集文字", #selector(toggleCollectTexts), key: "")
        texts.state = collectTexts ? .on : .off
        menu.addItem(texts)

        let watch = item("自动收集新图片（截图 · 复制 · 下载）", #selector(toggleWatch(_:)), key: "")
        watch.state = watchEnabled ? .on : .off
        menu.addItem(watch)

        menu.addItem(folderRootItem())

        let redirect = item("⌘⇧4 截图存到晾图目录（免授权）", #selector(toggleScreenshotRedirect(_:)), key: "")
        redirect.state = UserDefaults.standard.bool(forKey: "screencaptureManaged") ? .on : .off
        menu.addItem(redirect)

        menu.addItem(.separator())

        let skinMenu = NSMenu()
        for skin in RopeSkin.all {
            let mi = NSMenuItem(title: skin.name, action: #selector(changeSkin(_:)), keyEquivalent: "")
            mi.representedObject = skin.id
            mi.state = RopeSkin.current.id == skin.id ? .on : .off
            mi.target = self
            skinMenu.addItem(mi)
        }
        let skinItem = NSMenuItem(title: "绳子外观", action: nil, keyEquivalent: "")
        skinItem.submenu = skinMenu
        menu.addItem(skinItem)

        menu.addItem(.separator())

        let login = item("开机启动", #selector(toggleLogin), key: "")
        login.state = isLoginEnabled() ? .on : .off
        menu.addItem(login)

        menu.addItem(item("打开数据目录", #selector(openDataFolder), key: ""))

        menu.addItem(.separator())
        menu.addItem(item("退出晾图", #selector(quit), key: "Q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty {
            i.keyEquivalentModifierMask = [.control, .option]
        }
        i.target = self
        return i
    }

    private func folderItem(_ title: String, path: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: #selector(toggleFolder(_:)), keyEquivalent: "")
        mi.representedObject = path
        mi.target = self
        mi.state = watchFolders.contains(path) ? .on : .off
        return mi
    }

    private func folderRootItem() -> NSMenuItem {
        let sub = NSMenu()
        let pairs: [(FileManager.SearchPathDirectory, String)] = [
            (.desktopDirectory, "桌面（⌘⇧4 截图、复制出来的图）"),
            (.downloadsDirectory, "下载"),
            (.picturesDirectory, "图片"),
            (.documentDirectory, "文稿"),
        ]
        var fixedPaths: [String] = []
        for (dir, label) in pairs {
            guard let u = FileManager.default.urls(for: dir, in: .userDomainMask).first else { continue }
            fixedPaths.append(u.path)
            sub.addItem(folderItem(label, path: u.path))
        }
        for path in watchFolders where !fixedPaths.contains(path) {
            sub.addItem(folderItem("\(AppDelegate.folderLabel(path)) — \(path)", path: path))
        }
        sub.addItem(.separator())
        sub.addItem(item("添加其他文件夹…", #selector(addFolder), key: ""))
        sub.addItem(item("恢复默认（桌面 + 下载）", #selector(resetFolders), key: ""))
        let root = NSMenuItem(title: "监视的文件夹", action: nil, keyEquivalent: "")
        root.submenu = sub
        return root
    }

    @objc private func toggleRope() { rope.toggle() }
    @objc private func openBasket() { BasketWindowController.shared.show() }
    @objc private func openEnvelope() { EnvelopeWindowController.shared.show() }

    @objc private func toggleCollectImages(_ sender: NSMenuItem) {
        collectImages.toggle()
        clipboard.collectImages = collectImages
        UserDefaults.standard.set(collectImages, forKey: "collectImages")
        sender.state = collectImages ? .on : .off
    }

    @objc private func toggleCollectTexts(_ sender: NSMenuItem) {
        collectTexts.toggle()
        clipboard.collectTexts = collectTexts
        UserDefaults.standard.set(collectTexts, forKey: "collectTexts")
        sender.state = collectTexts ? .on : .off
    }

    private func startFolderWatch() {
        shots.onPermissionDenied = { [weak self] dirs in
            guard let self else { return }
            let fresh = dirs.filter { !self.deniedNotified.contains($0) }
            guard !fresh.isEmpty else { return }
            self.deniedNotified.formUnion(fresh)
            let names = fresh.map { AppDelegate.folderLabel($0) }.joined(separator: "、")
            self.refreshStatusIcon()
            // 每天最多弹一次设置页，别反复打扰
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd"
            let today = fmt.string(from: Date())
            guard UserDefaults.standard.string(forKey: "deniedPromptDay") != today else { return }
            UserDefaults.standard.set(today, forKey: "deniedPromptDay")
            Toast.shared.show("读不到「\(names)」里的新图：系统设置 → 隐私与安全性 → 文件与文件夹 里打开晾图；嫌麻烦就用菜单里的「⌘⇧4 截图存到晾图目录（免授权）」")
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                NSWorkspace.shared.open(url)
            }
        }
        shots.start(folders: watchEnabled ? watchFolders : []) { [weak self] data, url in
            guard let self, self.collectImages else { return }
            guard self.store.addImageData(data) != nil else { return }
            Toast.shared.show("新图已上绳：\((url.lastPathComponent as NSString).deletingPathExtension)")
        }
    }

    @objc private func toggleWatch(_ sender: NSMenuItem) {
        watchEnabled.toggle()
        UserDefaults.standard.set(watchEnabled, forKey: "watchEnabled")
        if watchEnabled {
            startFolderWatch()
            Toast.shared.show("已开启：新图自动上绳")
        } else {
            shots.stop()
            Toast.shared.show("已关闭：新图不再自动上绳")
        }
        sender.state = watchEnabled ? .on : .off
    }

    @objc private func toggleFolder(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        if let idx = watchFolders.firstIndex(of: path) {
            watchFolders.remove(at: idx)
        } else {
            watchFolders.append(path)
        }
        UserDefaults.standard.set(watchFolders, forKey: "watchFolders")
        shots.update(folders: watchEnabled ? watchFolders : [])
        sender.state = watchFolders.contains(path) ? .on : .off
    }

    @objc private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "加入监视"
        panel.message = "选择要自动收集新图片的文件夹（桌面、下载以外的位置也行）"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !watchFolders.contains(url.path) {
            watchFolders.append(url.path)
        }
        UserDefaults.standard.set(watchFolders, forKey: "watchFolders")
        shots.update(folders: watchEnabled ? watchFolders : [])
        Toast.shared.show("已加入监视：\(panel.urls.map { $0.lastPathComponent }.joined(separator: "、"))")
    }

    @objc private func resetFolders() {
        watchFolders = AppDelegate.defaultFolders()
        UserDefaults.standard.set(watchFolders, forKey: "watchFolders")
        shots.update(folders: watchEnabled ? watchFolders : [])
        Toast.shared.show("监视目录已恢复：桌面 + 下载")
    }

    /// 把系统 ⌘⇧4 的保存位置改到晾图自己的目录：这个目录不受「文件与文件夹」授权限制，稳定可用
    @objc private func toggleScreenshotRedirect(_ sender: NSMenuItem) {
        let shotsDir = store.root.appendingPathComponent("Shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        let managed = UserDefaults.standard.bool(forKey: "screencaptureManaged")

        if managed {
            runShell("/usr/bin/defaults", ["delete", "com.apple.screencapture", "location"])
            runShell("/usr/bin/killall", ["SystemUIServer"])
            UserDefaults.standard.set(false, forKey: "screencaptureManaged")
            watchFolders.removeAll { $0 == shotsDir.path }
            Toast.shared.show("⌘⇧4 已恢复：截图还是存桌面")
        } else {
            runShell("/usr/bin/defaults", ["write", "com.apple.screencapture", "location", shotsDir.path])
            runShell("/usr/bin/killall", ["SystemUIServer"])
            UserDefaults.standard.set(true, forKey: "screencaptureManaged")
            if !watchFolders.contains(shotsDir.path) { watchFolders.append(shotsDir.path) }
            Toast.shared.show("⌘⇧4 的截图现在直接进晾图（不存桌面，也不用授权）")
        }
        UserDefaults.standard.set(watchFolders, forKey: "watchFolders")
        shots.update(folders: watchEnabled ? watchFolders : [])
        sender.state = UserDefaults.standard.bool(forKey: "screencaptureManaged") ? .on : .off
    }

    private func runShell(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        do {
            try p.run()
            p.waitUntilExit()
        } catch { }
    }

    @objc private func changeSkin(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let skin = RopeSkin.all.first(where: { $0.id == id }) else { return }
        RopeSkin.current = skin
        rope.reloadSkin()
        Toast.shared.show("已切换：\(skin.name)")
    }

    @objc private func openDataFolder() {
        NSWorkspace.shared.open(store.root)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 区域截图

    @objc private func captureRegion() {
        rope.collapseAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-i", "-c"]
            do {
                try task.run()
            } catch {
                Toast.shared.show("截图启动失败")
            }
        }
    }

    // MARK: - 开机启动

    private func isLoginEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    @objc private func toggleLogin() {
        guard #available(macOS 13.0, *) else { return }
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                Toast.shared.show("已关闭开机启动")
            } else {
                try service.register()
                Toast.shared.show("已开启开机启动")
            }
        } catch {
            Toast.shared.show("设置失败，请检查权限")
        }
        statusItem.menu = makeStatusMenu()
    }

    // MARK: - 快捷键

    private func setupHotKeys() {
        GlobalHotKey.register(id: GlobalHotKey.controlOptionT,
                              keyCode: GlobalHotKey.keyT,
                              modifiers: GlobalHotKey.modControl | GlobalHotKey.modOption) { [weak self] in
            self?.rope.toggle()
        }
        GlobalHotKey.register(id: GlobalHotKey.controlOptionS,
                              keyCode: GlobalHotKey.keyS,
                              modifiers: GlobalHotKey.modControl | GlobalHotKey.modOption) { [weak self] in
            self?.captureRegion()
        }
        GlobalHotKey.register(id: GlobalHotKey.controlOptionB,
                              keyCode: GlobalHotKey.keyB,
                              modifiers: GlobalHotKey.modControl | GlobalHotKey.modOption) {
            BasketWindowController.shared.show()
        }
    }

    // MARK: - 欢迎

    private func showWelcome() {
        let alert = NSAlert()
        alert.messageText = "晾图已经挂好了"
        alert.informativeText = """
        鼠标移到屏幕最上沿，绳子会展开。

        · 单击图片「拷贝」到剪贴板，按住拖到聊天框、文档里直接用
        · 右键「复制一份到桌面」是另存一个新文件，和访达里的「复制」一个意思
        · 右键「编辑标注…」可以画框、箭头、文字、打马赛克、裁剪、旋转
        · ⌃⌥T 显示/收起，⌃⌥S 区域截图，⌃⌥B 图片篮子

        桌面和「下载」里的新图会自动上绳（⌘⇧4 截图、⌘D 复制出来的副本都算）。
        程序还要读这两个文件夹，第一次会弹一次「访问桌面/下载文件夹」，点「允许」；
        如果点过「不允许」，去「系统设置 → 隐私与安全性 → 文件与文件夹」里把晾图打开。
        托盘菜单「监视的文件夹」里可以把「图片」「文稿」或其他目录加进来，权限处理跟桌面完全一样。
        如果区域截图没反应，去「系统设置 → 隐私与安全 → 屏幕录制」里给晾图勾选。
        """
        alert.addButton(withTitle: "知道了")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - 文件夹监听（桌面 / 下载 / 图片 / 文稿 / 自选目录，权限一致）

final class FolderWatcher {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "gif", "tiff", "tif", "bmp", "webp"]

    private var timer: Timer?
    private var known: [String: Set<String>] = [:]
    private var folders: [String] = []
    private var onNew: ((Data, URL) -> Void)?
    var onPermissionDenied: (([String]) -> Void)?
    private let queue = DispatchQueue(label: "local.snapline.folderwatch")

    func start(folders: [String], onNew: @escaping (Data, URL) -> Void) {
        self.onNew = onNew
        self.folders = folders
        baseline(folders)
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.scan()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func update(folders: [String]) {
        self.folders = folders
        baseline(folders)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 简单诊断日志（超过 1MB 自动重来），出问题时能看清哪个目录读不到
    private func writeLog(_ line: String) {
        let url = Store.shared.root.appendingPathComponent("watch.log")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int, size > 1_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        guard let data = "[\(fmt.string(from: Date()))] \(line)\n".data(using: .utf8) else { return }
        if let handle = FileHandle(forWritingAtPath: url.path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try? data.write(to: url)
        }
    }

    private func baseline(_ dirs: [String]) {
        queue.async { [weak self] in
            guard let self else { return }
            for dir in dirs {
                if let now = self.snapshot(dir) {
                    self.known[dir] = now
                }
            }
        }
    }

    /// 目录里的图片文件名；目录不存在返回空集合；没有访问权限返回 nil
    private func snapshot(_ dir: String) -> Set<String>? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
            return []
        }
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: dir)
            let exts = FolderWatcher.imageExtensions
            return Set(names.filter { exts.contains(($0 as NSString).pathExtension.lowercased()) })
        } catch {
            return nil
        }
    }

    private func scan() {
        let dirs = folders
        queue.async { [weak self] in
            guard let self else { return }
            var added: [URL] = []
            var denied: [String] = []
            var report: [String] = []
            for dir in dirs {
                guard let now = self.snapshot(dir) else {
                    denied.append(dir)
                    report.append("DENY \(dir)")
                    continue
                }
                guard let old = self.known[dir] else {
                    self.known[dir] = now     // 刚加入的目录：先记基线，不把已有的图全收上来
                    report.append("BASE \(dir) \(now.count)")
                    continue
                }
                for name in now.subtracting(old) {
                    added.append(URL(fileURLWithPath: (dir as NSString).appendingPathComponent(name)))
                }
                report.append("OK \(dir) \(now.count)/\(old.count)")
                self.known[dir] = now
            }
            self.writeLog(report.joined(separator: " | "))
            if !denied.isEmpty {
                DispatchQueue.main.async { self.onPermissionDenied?(denied) }
            }
            guard !added.isEmpty else { return }
            var payload: [(Data, URL)] = []
            for url in added {
                if let data = try? Data(contentsOf: url) {
                    payload.append((data, url))
                }
            }
            guard !payload.isEmpty else { return }
            DispatchQueue.main.async {
                for (data, url) in payload { self.onNew?(data, url) }
            }
        }
    }
}
