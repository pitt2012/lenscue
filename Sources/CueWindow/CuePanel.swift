import AppKit

@MainActor
final class CuePanel: NSObject, NSWindowDelegate {
    let panel: NSPanel = ScreenEdgePanel(
        contentRect: NSRect(x: 0, y: 0, width: 644, height: 244),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    let back = makeButton("chevron.left", label: "上一句")
    let forward = makeButton("chevron.right", label: "下一句")
    let edit = makeButton("pencil", label: "返回编辑稿子")

    private let status = NSTextField(labelWithString: "")
    private let progress = NSTextField(labelWithString: "")
    private let current = NSTextField(wrappingLabelWithString: "")
    private let preview = NSScrollView()
    private let upcoming = NSTextView()
    private let smaller = NSButton(title: "A−", target: nil, action: nil)
    private let larger = NSButton(title: "A+", target: nil, action: nil)
    private let currentColor = NSColor(srgbRed: 1, green: 0.87, blue: 0.55, alpha: 1)
    private let sideInset: CGFloat = 18
    private let minimumWidth: CGFloat = 390
    private var positioned = false
    private var displayedPosition: Int?
    private var fontSize: CGFloat = 28
    private var topInset: NSLayoutConstraint?

    override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = "近镜提词 · 悬浮窗"
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: minimumWidth, height: 126)
        panel.delegate = self

        let surface = GripView()
        surface.appearance = NSAppearance(named: .darkAqua)
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor(srgbRed: 0.074, green: 0.082, blue: 0.105, alpha: 0.96).cgColor
        surface.layer?.cornerRadius = 18
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        panel.contentView = surface

        let grip = GripView(symbol: "line.3.horizontal", label: "拖动悬浮窗")
        grip.toolTip = "拖到手机镜头旁"
        let resizeGrip = ResizeGripView(symbol: "arrow.up.left.and.arrow.down.right", label: "拖动调整窗口大小")
        resizeGrip.toolTip = "拖动右下角调整窗口大小"
        status.font = .systemFont(ofSize: 11, weight: .medium)
        status.textColor = .white.withAlphaComponent(0.68)
        status.lineBreakMode = .byTruncatingTail
        progress.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        progress.textColor = status.textColor
        progress.setContentCompressionResistancePriority(.required, for: .horizontal)
        for button in [smaller, larger] {
            button.target = self
            button.bezelStyle = .toolbar
            button.font = .systemFont(ofSize: 12, weight: .semibold)
            button.contentTintColor = .white.withAlphaComponent(0.88)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        smaller.action = #selector(decreaseFont)
        smaller.toolTip = "缩小字号"
        smaller.setAccessibilityLabel("缩小字号")
        larger.action = #selector(increaseFont)
        larger.toolTip = "放大字号"
        larger.setAccessibilityLabel("放大字号")
        let header = NSStackView(views: [grip, status, progress, smaller, larger, back, forward, edit])
        header.spacing = 7

        current.wantsLayer = true
        current.textColor = currentColor
        current.alignment = .center
        current.lineBreakMode = .byCharWrapping
        current.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        current.setContentCompressionResistancePriority(.required, for: .vertical)
        current.setContentHuggingPriority(.required, for: .vertical)
        configurePreview()

        let body = NSStackView(views: [header, current, preview])
        body.orientation = .vertical
        body.spacing = 9
        body.alignment = .leading
        body.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(body)
        resizeGrip.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(resizeGrip)
        let inset = body.topAnchor.constraint(equalTo: surface.topAnchor, constant: 9)
        topInset = inset
        NSLayoutConstraint.activate([
            inset,
            body.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: sideInset),
            body.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -sideInset),
            body.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -22),
            header.widthAnchor.constraint(equalTo: body.widthAnchor),
            header.heightAnchor.constraint(equalToConstant: 28),
            current.widthAnchor.constraint(equalTo: body.widthAnchor),
            preview.widthAnchor.constraint(equalTo: body.widthAnchor),
            grip.widthAnchor.constraint(equalToConstant: 21),
            grip.heightAnchor.constraint(equalToConstant: 24),
            resizeGrip.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -5),
            resizeGrip.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -5),
            resizeGrip.widthAnchor.constraint(equalToConstant: 22),
            resizeGrip.heightAnchor.constraint(equalToConstant: 22)
        ])
        applyFontSize()
    }

    private func configurePreview() {
        preview.borderType = .noBorder
        preview.drawsBackground = false
        preview.hasVerticalScroller = true
        preview.autohidesScrollers = true
        preview.scrollerStyle = .overlay
        preview.verticalScrollElasticity = .none
        preview.setAccessibilityLabel("后续稿件")
        preview.setContentHuggingPriority(.defaultLow, for: .vertical)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        upcoming.drawsBackground = false
        upcoming.isEditable = false
        upcoming.isSelectable = false
        upcoming.isVerticallyResizable = true
        upcoming.isHorizontallyResizable = false
        upcoming.autoresizingMask = [.width]
        upcoming.textContainerInset = .zero
        upcoming.textContainer?.lineFragmentPadding = 0
        upcoming.textContainer?.widthTracksTextView = true
        upcoming.textContainer?.heightTracksTextView = false
        preview.documentView = upcoming
    }

    func show() {
        displayedPosition = nil
        if !positioned, let screen = NSScreen.main {
            let frame = screen.frame
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - panel.frame.height))
            positioned = true
        }
        panel.orderFrontRegardless()
        refreshLayout()
    }

    func windowDidResize(_ notification: Notification) { refreshLayout() }
    func windowDidMove(_ notification: Notification) { refreshLayout() }

    func setStatus(_ message: String) {
        status.stringValue = message
        status.toolTip = message
    }

    func display(_ lines: [String], at position: Int) {
        if let displayedPosition {
            guard displayedPosition != position else { return }
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let change = CATransition()
                change.type = .push
                change.subtype = position > displayedPosition ? .fromBottom : .fromTop
                change.duration = 0.18
                current.layer?.add(change, forKey: "lineChange")
            }
        }
        displayedPosition = position
        current.stringValue = lines[position]
        updatePreview(lines.dropFirst(position + 1).joined(separator: "\n"))
        progress.stringValue = "\(position + 1) / \(lines.count)"
        back.isEnabled = position > 0
        forward.isEnabled = position + 1 < lines.count
        refreshLayout()
    }

    @objc private func decreaseFont() {
        fontSize = max(16, fontSize - 4)
        applyFontSize()
    }

    @objc private func increaseFont() {
        fontSize = min(56, fontSize + 4)
        applyFontSize()
    }

    private func applyFontSize() {
        current.font = .systemFont(ofSize: fontSize, weight: .semibold)
        updatePreview(upcoming.string)
        smaller.isEnabled = fontSize > 16
        larger.isEnabled = fontSize < 56
        refreshLayout()
    }

    private var previewFont: NSFont {
        .systemFont(ofSize: max(13, (fontSize * 0.72).rounded()), weight: .medium)
    }

    private func updatePreview(_ text: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.paragraphSpacing = 7
        upcoming.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
            .font: previewFont,
            .foregroundColor: NSColor.white.withAlphaComponent(0.61),
            .paragraphStyle: paragraph
        ]))
        preview.contentView.scroll(to: .zero)
        preview.reflectScrolledClipView(preview.contentView)
    }

    private func refreshLayout() {
        let frame = panel.frame
        let screen = panel.screen ?? NSScreen.main
        let reachesMenuBar = screen.map { frame.maxY > $0.visibleFrame.maxY } ?? false
        panel.level = reachesMenuBar ? NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) : .floating
        let notchOverlap = screen.map { max(0, frame.maxY - ($0.frame.maxY - $0.safeAreaInsets.top)) } ?? 0
        let top = max(9, notchOverlap - 34)
        topInset?.constant = top

        let width = max(1, frame.width - sideInset * 2)
        current.preferredMaxLayoutWidth = width
        let font = previewFont
        let previewLineHeight = font.ascender - font.descender + font.leading
        let textHeight = current.intrinsicContentSize.height + previewLineHeight
        let minimumHeight = max(126, ceil(top + 28 + 18 + textHeight + 22))
        panel.minSize = NSSize(width: minimumWidth, height: minimumHeight)
        if frame.height < minimumHeight - 0.5 {
            let taller = NSRect(x: frame.minX, y: frame.maxY - minimumHeight, width: frame.width, height: minimumHeight)
            panel.setFrame(taller, display: true)
        }
    }

    private static func makeButton(_ icon: String, label: String) -> NSButton {
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: nil, action: nil)
        button.bezelStyle = .toolbar
        button.contentTintColor = .white.withAlphaComponent(0.88)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }
}

private final class ScreenEdgePanel: NSPanel {
    override func constrainFrameRect(_ proposed: NSRect, to screen: NSScreen?) -> NSRect {
        guard let screen else { return proposed }
        let bounds = screen.frame
        var frame = proposed
        frame.origin.x = max(bounds.minX, min(frame.minX, bounds.maxX - frame.width))
        frame.origin.y = max(bounds.minY, min(frame.minY, bounds.maxY - frame.height))
        return frame
    }
}

private class GripView: NSView {
    private var initialFrame = NSRect.zero
    private var initialPoint = NSPoint.zero

    override init(frame: NSRect = .zero) { super.init(frame: frame) }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    convenience init(symbol: String, label: String) {
        self.init()
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        icon.contentTintColor = .white.withAlphaComponent(0.58)
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityLabel(label)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is NSImageView ? self : hit
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        initialFrame = window?.frame ?? .zero
        initialPoint = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? window.screen
        let delta = NSPoint(x: pointer.x - initialPoint.x, y: pointer.y - initialPoint.y)
        let bounds = screen?.frame ?? initialFrame
        let proposed = adjustedFrame(initialFrame, delta: delta, minimum: window.minSize, bounds: bounds)
        window.setFrame(window.constrainFrameRect(proposed, to: screen), display: true)
    }

    func adjustedFrame(_ frame: NSRect, delta: NSPoint, minimum: NSSize, bounds: NSRect) -> NSRect {
        var proposed = frame.offsetBy(dx: delta.x, dy: delta.y)
        if proposed.maxY >= bounds.maxY - 12 { proposed.origin.y = bounds.maxY - proposed.height }
        return proposed
    }
}

private final class ResizeGripView: GripView {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func adjustedFrame(_ frame: NSRect, delta: NSPoint, minimum: NSSize, bounds: NSRect) -> NSRect {
        let width = max(minimum.width, min(frame.width + delta.x, bounds.maxX - frame.minX))
        let height = max(minimum.height, min(frame.height - delta.y, frame.maxY - bounds.minY))
        return NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
    }
}
