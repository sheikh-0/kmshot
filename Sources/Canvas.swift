import AppKit

enum Tool: Int, CaseIterable {
    case arrow, draw, text

    var label: String { ["Arrow", "Draw", "Text"][rawValue] }
    var symbol: String { ["arrow.up.right", "scribble", "textformat"][rawValue] }
    var shortcut: String { ["a", "d", "t"][rawValue] }
}

/// Shows the capture scaled by `zoom` and collects annotations in image
/// point coordinates, so the final render is resolution-independent.
final class CanvasView: NSView, NSTextFieldDelegate {
    var tool: Tool = .arrow {
        didSet {
            commitText()
            window?.invalidateCursorRects(for: self)
        }
    }
    var onToolShortcut: ((Tool) -> Void)?
    var onCloseRequest: (() -> Void)?
    private(set) var annotations: [Annotation] = []
    var isEditingText: Bool { textField != nil }

    private let image: NSImage
    private let zoom: CGFloat
    private var draft: Annotation?
    private var textField: NSTextField?

    init(image: NSImage, zoom: CGFloat) {
        self.image = image
        self.zoom = zoom
        let size = CGSize(width: (image.size.width * zoom).rounded(), height: (image.size.height * zoom).rounded())
        super.init(frame: CGRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: tool == .text ? .iBeam : .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.scale(by: zoom)
        transform.concat()
        image.draw(in: CGRect(origin: .zero, size: image.size))
        annotations.forEach(AnnotationRenderer.draw)
        if let draft { AnnotationRenderer.draw(draft) }
    }

    // MARK: - Editing

    func undo() {
        if isEditingText { cancelText(); return }
        guard !annotations.isEmpty else { NSSound.beep(); return }
        annotations.removeLast()
        needsDisplay = true
    }

    func commitText() {
        guard let field = textField else { return }
        let text = field.stringValue
        let origin = CGPoint(x: (field.frame.minX + 2) / zoom, y: field.frame.minY / zoom)
        removeTextField()
        let annotation = Annotation.text(text, origin: origin)
        if annotation.isMeaningful { annotations.append(annotation) }
        needsDisplay = true
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        commitText()
        let p = imagePoint(of: event)
        switch tool {
        case .arrow: draft = .arrow(from: p, to: p)
        case .draw: draft = .stroke([p])
        case .text: beginText(at: convert(event.locationInWindow, from: nil))
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = imagePoint(of: event)
        switch draft {
        case let .arrow(from, _): draft = .arrow(from: from, to: p)
        case let .stroke(points): draft = .stroke(points + [p])
        default: return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let draft, draft.isMeaningful { annotations.append(draft) }
        draft = nil
        needsDisplay = true
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53, 36, 76:                                   // Esc, Return, keypad Enter
            onCloseRequest?()
        default:
            let key = event.charactersIgnoringModifiers?.lowercased()
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
               let tool = Tool.allCases.first(where: { $0.shortcut == key }) {
                onToolShortcut?(tool)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    // MARK: - Text field

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): commitText(); return true
        case #selector(NSResponder.cancelOperation(_:)): cancelText(); return true
        default: return false
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = textField, let font = field.font else { return }
        let width = (field.stringValue as NSString).size(withAttributes: [.font: font]).width
        field.frame.size.width = max(minFieldWidth, ceil(width) + 24)
    }

    private var minFieldWidth: CGFloat { 120 * zoom + 40 }

    private func beginText(at point: CGPoint) {
        let font = NSFont.systemFont(ofSize: Config.fontSize * zoom, weight: .heavy)
        let height = ceil(NSLayoutManager().defaultLineHeight(for: font))
        let field = NSTextField(string: "")
        field.font = font
        field.textColor = Config.annotationColor
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = self
        field.frame = CGRect(x: point.x, y: point.y - height / 2, width: minFieldWidth, height: height)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
    }

    private func cancelText() {
        removeTextField()
        needsDisplay = true
    }

    private func removeTextField() {
        guard let field = textField else { return }
        textField = nil
        field.delegate = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    private func imagePoint(of event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / zoom, y: p.y / zoom)
    }
}
