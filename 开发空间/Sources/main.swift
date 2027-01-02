import AppKit
import CryptoKit
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: ReadingHomeCoordinator?
    private var quitApproved = false
    private var instanceDescriptor: Int32 = -1
    private var openEvent = NSNotification.Name("qingyue.open")

    private func ensureCoordinator() -> ReadingHomeCoordinator {
        if let coordinator { return coordinator }
        let created = ReadingHomeCoordinator()
        coordinator = created
        return created
    }
    private var supportDirectory: URL {
        ReaderDefaults.resolvedSupportDirectory()
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LightReader")
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        do {
            let root = supportDirectory
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let identity = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
            openEvent = NSNotification.Name("qingyue.open." + identity)
            instanceDescriptor = Darwin.open(root.appendingPathComponent("Instance.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
            guard instanceDescriptor >= 0 else { throw NSError(domain: "Qingyue", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法取得应用数据目录锁，已停止启动以保护草稿。 "]) }
            if flock(instanceDescriptor, LOCK_EX | LOCK_NB) != 0 {
                DistributedNotificationCenter.default().postNotificationName(openEvent, object: nil, userInfo: ["paths": Array(CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") })], deliverImmediately: true)
                quitApproved = true; NSApp.terminate(nil); return
            }
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(receiveOpen(_:)), name: openEvent, object: nil)
        } catch {
            NSAlert(error: error).runModal(); quitApproved = true; NSApp.terminate(nil); return
        }
        let flow = ensureCoordinator()
        buildMenus(reader: flow.reader)
        let paths = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if !paths.isEmpty { flow.openURLs(paths.map { URL(fileURLWithPath: $0) }) }
        flow.presentInitialWindowIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func receiveOpen(_ notification: Notification) {
        let flow = ensureCoordinator()
        if let paths = notification.userInfo?["paths"] as? [String], !paths.isEmpty {
            flow.openURLs(paths.map { URL(fileURLWithPath: $0) })
        } else { flow.showHome() }
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        if instanceDescriptor >= 0 { close(instanceDescriptor) }
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        ensureCoordinator().openURLs(filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: .success)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitApproved { return .terminateNow }
        guard let coordinator else { quitApproved = true; return .terminateNow }
        coordinator.prepareToQuit { [weak self] approved in
            DispatchQueue.main.async {
                guard let self else { return }
                self.quitApproved = approved
                sender.reply(toApplicationShouldTerminate: approved)
            }
        }
        return .terminateLater
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let flow = ensureCoordinator()
        if !flag { flow.showHome() }
        return true
    }
    @objc private func showHome(_ sender: Any?) { ensureCoordinator().showHome() }
    @objc private func commandPalette(_ sender: Any?) { ensureCoordinator().quickOpen() }
    @objc func about(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.6.7"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "34"
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "轻阅旗舰版", .applicationVersion: version + " · Mac 构建 " + build, .credits: NSAttributedString(string: "轻量、本机、原生。\nTXT · JSON · YAML · Markdown · EPUB · 配置文件")])
    }
    private func buildMenus(reader: ReaderWindow) {
        let menus = ReaderMenus(reader: reader, applicationTarget: self, aboutAction: #selector(about(_:)))
        if let view = menus.mainMenu.item(withTitle: "视图")?.submenu {
            let home = NSMenuItem(title: "浮光书房首页", action: #selector(showHome(_:)), keyEquivalent: "0")
            home.keyEquivalentModifierMask = [.command, .shift]; home.target = self
            view.insertItem(home, at: 0)
            let command = NSMenuItem(title: "命令与搜索…", action: #selector(commandPalette(_:)), keyEquivalent: "k")
            command.target = self; view.insertItem(command, at: 1)
        }
        NSApp.mainMenu = menus.mainMenu
        reader.configureWindowMenus(menus.windowGroups)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
