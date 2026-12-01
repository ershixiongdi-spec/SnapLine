import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = Store.shared
    let clipboard = ClipboardWatcher()
    let rope = RopeController()
    let shots = DesktopShotWatcher()

    private var statusItem: NSStatusItem!
    private var collectImages = (UserDefaults.standard.object(forKey: "collectImages") as? Bool) ?? true
    private var collectTexts = (UserDefaults.standard.object(forKey: "collectTexts") as? Bool) ?? false
    private var watchDesktop = (UserDefaults.standard.object(forKey: "watchDesktopScreenshots") as? Bool) ?? true

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupClipboard()
        setupRope()
        setupStatusItem()
        setupHotKeys()
        if watchDesktop {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.startDesktopWatch()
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
        let copy = NSMenuItem(title: "复制到剪贴板", action: #selector(menuCopy(_:)), keyEquivalent: "")
        copy.representedObject = item
        copy.target = self
        menu.addItem(copy)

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
        button.toolTip = "晾图 · 已挂 \(n) 张"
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

        let desktop = item("自动收集桌面截图", #selector(toggleDesktopWatch), key: "")
        desktop.state = watchDesktop ? .on : .off
        menu.addItem(desktop)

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

    private func startDesktopWatch() {
        shots.onPermissionDenied = {
            Toast.shared.show("没有桌面访问权限，⌘⇧4 的截图收不到。请到系统设置 → 隐私与安全性 → 文件与文件夹 里允许晾图访问桌面")
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                NSWorkspace.shared.open(url)
            }
        }
        shots.start { [weak self] data in
            guard let self, self.collectImages else { return }
            _ = self.store.addImageData(data)
            Toast.shared.show("新截图已上绳")
        }
    }

    @objc private func toggleDesktopWatch(_ sender: NSMenuItem) {
        watchDesktop.toggle()
        UserDefaults.standard.set(watchDesktop, forKey: "watchDesktopScreenshots")
        if watchDesktop {
            startDesktopWatch()
        } else {
            shots.stop()
        }
        sender.state = watchDesktop ? .on : .off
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

        · 单击图片复制，按住拖到聊天框、文档里直接用
        · 右键「编辑标注…」可以画框、箭头、文字、打马赛克、裁剪、旋转
        · 右键还能钉在桌面、用预览打开、删除
        · ⌃⌥T 显示/收起，⌃⌥S 区域截图，⌃⌥B 图片篮子

        Mac 自带的 ⌘⇧4 截图存到桌面后会自动上绳（需要桌面访问授权，系统会弹一次，选「允许」）。
        ⌘⇧⌃4 截到剪贴板的图也会自动收进来。
        如果区域截图没反应，去「系统设置 → 隐私与安全 → 屏幕录制」里给晾图勾选。
        """
        alert.addButton(withTitle: "知道了")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - 桌面截图监听

final class DesktopShotWatcher {
    private var timer: Timer?
    private var known: Set<String> = []
    private var onNew: ((Data) -> Void)?
    var onPermissionDenied: (() -> Void)?
    private var reportedDenied = false
    private let queue = DispatchQueue(label: "local.picrope.deskwatch")

    private var desktop: URL? {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    }

    private let keywords = ["screenshot", "screen shot", "截屏", "截图", "屏幕快照", "屏幕截图", "截圖"]

    func start(onNew: @escaping (Data) -> Void) {
        self.onNew = onNew
        queue.async { [weak self] in
            guard let self else { return }
            self.known = self.currentFiles()
        }
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.scan()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func currentFiles() -> Set<String> {
        guard let desktop else { return [] }
        let list: [URL]
        do {
            list = try FileManager.default.contentsOfDirectory(at: desktop,
                                                               includingPropertiesForKeys: nil,
                                                               options: [.skipsHiddenFiles])
        } catch {
            if !reportedDenied {
                reportedDenied = true
                DispatchQueue.main.async { [weak self] in self?.onPermissionDenied?() }
            }
            return []
        }
        var out: Set<String> = []
        for url in list {
            let name = url.lastPathComponent.lowercased()
            guard name.hasSuffix(".png") || name.hasSuffix(".jpg") || name.hasSuffix(".jpeg") else { continue }
            guard keywords.contains(where: { name.contains($0) }) else { continue }
            out.insert(url.path)
        }
        return out
    }

    private func scan() {
        queue.async { [weak self] in
            guard let self else { return }
            let now = self.currentFiles()
            let added = now.subtracting(self.known)
            self.known = now
            guard !added.isEmpty else { return }
            var datas: [Data] = []
            for path in added {
                if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                    datas.append(data)
                }
            }
            guard !datas.isEmpty else { return }
            DispatchQueue.main.async {
                for data in datas { self.onNew?(data) }
            }
        }
    }
}
