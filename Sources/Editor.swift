import AppKit

/// An open editor window that a new capture can wrap up.
@MainActor
protocol CaptureEditor: AnyObject {
    /// Finish as if the user had closed the window (copy / save), without
    /// waiting for them. Called when a new capture starts.
    func finishForNewCapture()
    /// A background save failed and the user should see the editor again.
    var needsAttention: Bool { get }
    func show()
}

/// Annotation window. However it is closed, the annotated image ends up on
/// the clipboard.
@MainActor
final class EditorController: NSObject, NSWindowDelegate, CaptureEditor {
    private let base: CGImage
    private let pointSize: CGSize
    private let window: EditorWindow
    private let canvas: CanvasView
    private let toolPicker: NSSegmentedControl
    private let onClose: (EditorController) -> Void

    init(image: CGImage, pointSize: CGSize, visibleFrame: CGRect, onClose: @escaping (EditorController) -> Void) {
        self.base = image
        self.pointSize = pointSize
        self.onClose = onClose

        let room = CGSize(width: visibleFrame.width - 2 * Config.editorMargin,
                          height: visibleFrame.height - 2 * Config.editorMargin
                              - Config.toolbarHeight - Config.titleBarAllowance)
        let zoom = Geometry.fitZoom(content: pointSize, into: room)
        canvas = CanvasView(image: NSImage(cgImage: image, size: pointSize), pointSize: pointSize, zoom: zoom)
        toolPicker = NSSegmentedControl(labels: Tool.allCases.map(\.label), trackingMode: .selectOne,
                                        target: nil, action: nil)

        let contentSize = CGSize(width: max(canvas.frame.width, Config.minEditorWidth),
                                 height: canvas.frame.height + Config.toolbarHeight)
        window = EditorWindow(contentRect: CGRect(origin: .zero, size: contentSize),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()

        window.title = "KMshot — close to copy"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.keyHandler = { [weak self] event in self?.handleKeyEquivalent(event) ?? false }
        layout(contentSize: contentSize)
        center(in: visibleFrame)

        canvas.onToolShortcut = { [weak self] tool in self?.select(tool) }
        canvas.onCloseRequest = { [weak self] in self?.window.performClose(nil) }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    func finishForNewCapture() { window.close() }       // windowWillClose copies
    var needsAttention: Bool { false }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        canvas.commitText()
        copyAnnotated()
        window.delegate = nil
        onClose(self)
    }

    // MARK: - Actions

    @objc private func toolChanged(_ sender: NSSegmentedControl) {
        canvas.tool = Tool(rawValue: sender.selectedSegment) ?? .arrow
        window.makeFirstResponder(canvas)
    }

    @objc private func undo(_ sender: Any?) {
        canvas.undo()
        window.makeFirstResponder(canvas)
    }

    @objc private func copyAndClose(_ sender: Any?) { window.performClose(nil) }

    private func select(_ tool: Tool) {
        toolPicker.selectedSegment = tool.rawValue
        canvas.tool = tool
    }

    private func copyAnnotated() {
        guard let output = AnnotationRenderer.compose(base: base, pointSize: pointSize,
                                                      annotations: canvas.annotations) else {
            NSLog("KMshot: failed to render annotated image; clipboard keeps the plain capture")
            NSSound.beep()
            return
        }
        Clipboard.copy(output, pointSize: pointSize)
    }

    private func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "z": canvas.undo(); return true
        case "w": window.performClose(nil); return true
        case "c" where !canvas.isEditingText: copyAnnotated(); return true
        default: return false
        }
    }

    // MARK: - Layout

    private func layout(contentSize: CGSize) {
        guard let content = window.contentView else { return }
        let canvasX = ((contentSize.width - canvas.frame.width) / 2).rounded()
        canvas.setFrameOrigin(CGPoint(x: canvasX, y: 0))
        content.addSubview(canvas)

        let toolbar = NSView(frame: CGRect(x: 0, y: canvas.frame.height,
                                           width: contentSize.width, height: Config.toolbarHeight))
        content.addSubview(toolbar)

        for tool in Tool.allCases {
            toolPicker.setImage(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.label),
                                forSegment: tool.rawValue)
            toolPicker.setToolTip("\(tool.label) (\(tool.shortcut.uppercased()))", forSegment: tool.rawValue)
        }
        toolPicker.selectedSegment = Tool.arrow.rawValue
        toolPicker.target = self
        toolPicker.action = #selector(toolChanged(_:))

        let undoButton = NSButton(title: "Undo", target: self, action: #selector(undo(_:)))
        undoButton.toolTip = "Undo last annotation (⌘Z)"
        let doneButton = NSButton(title: "Copy & Close", target: self, action: #selector(copyAndClose(_:)))
        doneButton.toolTip = "Copy annotated image and close (Esc / Return / ⌘W)"

        var x: CGFloat = 12
        for control in [toolPicker, undoButton] as [NSControl] {
            control.sizeToFit()
            control.setFrameOrigin(CGPoint(x: x, y: ((Config.toolbarHeight - control.frame.height) / 2).rounded()))
            toolbar.addSubview(control)
            x = control.frame.maxX + 8
        }
        doneButton.sizeToFit()
        doneButton.setFrameOrigin(CGPoint(x: contentSize.width - doneButton.frame.width - 12,
                                          y: ((Config.toolbarHeight - doneButton.frame.height) / 2).rounded()))
        toolbar.addSubview(doneButton)
    }

    private func center(in visibleFrame: CGRect) {
        let size = window.frame.size
        window.setFrameOrigin(CGPoint(x: visibleFrame.midX - size.width / 2,
                                      y: visibleFrame.midY - size.height / 2))
    }
}

/// Routes ⌘-shortcuts to the controller before the (invisible) main menu.
final class EditorWindow: NSWindow {
    var keyHandler: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyHandler?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
