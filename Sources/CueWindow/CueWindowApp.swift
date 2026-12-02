import AppKit
import OSLog

@main
@MainActor
enum CueWindowApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppController()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

@MainActor
private final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let logger = Logger(subsystem: "local.cuewindow.mandarin", category: "app")
    private let editor = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 560, height: 416),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false
    )
    private let script = NSTextView()
    private let startButton = NSButton(title: "打开提词窗", target: nil, action: nil)
    private let editorMessage = NSTextField(labelWithString: "")
    private let overlay = CuePanel()
    private var follower = ScriptFollower("")
    private var listening: Task<Void, Never>?
    private var sessionID: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        makeEditor()
        overlay.back.target = self
        overlay.back.action = #selector(previousLine)
        overlay.forward.target = self
        overlay.forward.action = #selector(nextLine)
        overlay.edit.target = self
        overlay.edit.action = #selector(editScript)
        showEditor()
        logger.info("Script editor opened")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showEditor() }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if !overlay.panel.isVisible { NSApp.terminate(nil) }
    }

    private func makeMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出近镜提词", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        bar.addItem(appItem)
        let editItem = NSMenuItem()
        editItem.title = "编辑"
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        bar.addItem(editItem)
        NSApp.mainMenu = bar
    }

    private func makeEditor() {
        editor.title = "近镜提词"
        editor.isReleasedWhenClosed = false
        editor.delegate = self
        editor.center()

        let title = NSTextField(labelWithString: "口播稿")
        title.font = .systemFont(ofSize: 28, weight: .semibold)
        let instructions = NSTextField(labelWithString: "粘贴稿子，把悬浮窗拖到手机镜头旁，然后在 iPhone 上开始录制。")
        instructions.textColor = .secondaryLabelColor

        let scroller = NSScrollView()
        scroller.hasVerticalScroller = true
        scroller.borderType = .bezelBorder
        scroller.documentView = script
        script.font = .systemFont(ofSize: 16)
        script.isRichText = false
        script.allowsUndo = true
        script.isAutomaticQuoteSubstitutionEnabled = false
        script.isAutomaticDashSubstitutionEnabled = false
        script.textContainerInset = NSSize(width: 12, height: 12)
        script.isVerticallyResizable = true
        script.autoresizingMask = [.width]
        script.textContainer?.widthTracksTextView = true
        script.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        startButton.target = self
        startButton.action = #selector(startPrompting)
        startButton.bezelStyle = .rounded
        startButton.keyEquivalent = "\r"
        editorMessage.textColor = .secondaryLabelColor
        let footer = NSStackView(views: [editorMessage, startButton])
        footer.spacing = 12
        startButton.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [title, instructions, scroller, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = editor.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            scroller.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    private func showEditor() {
        NSApp.activate()
        editor.makeKeyAndOrderFront(nil)
        editor.makeFirstResponder(script)
    }

    @objc private func startPrompting() {
        let newScript = ScriptFollower(script.string)
        guard !newScript.lines.isEmpty else {
            editorMessage.stringValue = "请先粘贴要读的稿子。"
            return
        }
        follower = newScript
        editorMessage.stringValue = ""
        editor.orderOut(nil)
        overlay.show()
        overlay.setStatus("正在准备普通话跟读…")
        refreshLines()
        let id = UUID()
        sessionID = id
        let previous = listening
        previous?.cancel()
        listening = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await SpeechInput.listen { [weak self] status in
                    guard let self, self.sessionID == id else { return }
                    self.overlay.setStatus(status)
                } heard: { [weak self] text, isFinal in
                    guard let self, self.sessionID == id else { return }
                    self.follower.follow(text, isFinal: isFinal)
                    self.refreshLines()
                }
                guard let self, self.sessionID == id else { return }
                self.overlay.setStatus("跟读已停止 · 可用箭头翻稿")
            } catch {
                guard let self, self.sessionID == id, !Task.isCancelled else { return }
                self.overlay.setStatus(error.localizedDescription)
                self.logger.error("Speech stopped: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @objc private func editScript() {
        sessionID = nil
        listening?.cancel()
        overlay.panel.orderOut(nil)
        showEditor()
    }

    @objc private func previousLine() {
        follower.move(by: -1)
        refreshLines()
    }

    @objc private func nextLine() {
        follower.move(by: 1)
        refreshLines()
    }

    private func refreshLines() {
        overlay.display(follower.lines, at: follower.position)
    }
}
