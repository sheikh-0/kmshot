import AppKit

enum Tool: Int, CaseIterable {
    case arrow, draw, text

    var label: String { ["Arrow", "Draw", "Text"][rawValue] }
    var symbol: String { ["arrow.up.right", "scribble", "textformat"][rawValue] }
    var shortcut: String { ["a", "d", "t"][rawValue] }
}

/// Shows the capture scaled by `zoom` and collects annotations in image
/// point coordinates, so the final render is resolution-independent.
/// Without an image the canvas is transparent and overlays a video player;
/// each annotation then lives in a time span and shows only inside it.
final class CanvasView: NSView, NSTextFieldDelegate {
    var tool: Tool = .arrow {
        didSet {
            commitText()
            window?.invalidateCursorRects(for: self)
        }
    }
    var onToolShortcut: ((Tool) -> Void)?
    var onCloseRequest: (() -> Void)?
    /// Called before a new annotation starts (video: pause playback).
    var onInteraction: (() -> Void)?
    var onItemsChanged: (() -> Void)?
    /// Gets keys the canvas doesn't handle itself; return true if consumed.
    var onKey: ((NSEvent) -> Bool)?

    private(set) var items: [TimedAnnotation] = []
    var annotations: [Annotation] { items.map(\.annotation) }
    var isEditingText: Bool { textField != nil }

    /// Playhead; new annotations start here and only visible ones are drawn.
    var currentTime: Double = 0 { didSet { if currentTime != oldValue { needsDisplay = true } } }
    /// Where new annotations end (the video's duration; screenshots: forever).
    var newItemEnd = Double.infinity
    var selectedIndex: Int? { didSet { needsDisplay = true } }

    private let image: NSImage?
    private let zoom: CGFloat
    private var draft: Annotation?
    private var textField: NSTextField?
    private var textStartTime: Double = 0

    init(image: NSImage?, pointSize: CGSize, zoom: CGFloat) {
        self.image = image
        self.zoom = zoom
        let size = CGSize(width: (pointSize.width * zoom).rounded(), height: (pointSize.height * zoom).rounded())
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
        image?.draw(in: CGRect(origin: .zero, size: image?.size ?? .zero))
        for index in TimedAnnotation.visibleIndices(items, at: currentTime) {
            AnnotationRenderer.draw(items[index].annotation)
        }
        if let draft { AnnotationRenderer.draw(draft) }
        drawSelection()
    }

    private func drawSelection() {
        guard let selectedIndex, items.indices.contains(selectedIndex),
              items[selectedIndex].isVisible(at: currentTime) else { return }
        let box = NSBezierPath(rect: AnnotationRenderer.bounds(of: items[selectedIndex].annotation).insetBy(dx: -6, dy: -6))
        box.lineWidth = 1.5 / zoom
        box.setLineDash([4 / zoom, 3 / zoom], count: 2, phase: 0)
        NSColor.white.setStroke()
        box.stroke()
    }

    // MARK: - Editing

    func undo() {
        if isEditingText { cancelText(); return }
        guard !items.isEmpty else { NSSound.beep(); return }
        items.removeLast()
        if let selectedIndex, selectedIndex >= items.count { self.selectedIndex = nil }
        changed()
    }

    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        selectedIndex = nil
        changed()
    }

    func setSpan(at index: Int, start: Double, end: Double) {
        guard items.indices.contains(index) else { return }
        items[index] = TimedAnnotation(annotation: items[index].annotation, start: start, end: end)
        changed()
    }

    func commitText() {
        guard let field = textField else { return }
        let text = field.stringValue
        let origin = CGPoint(x: (field.frame.minX + 2) / zoom, y: field.frame.minY / zoom)
        removeTextField()
        add(.text(text, origin: origin), start: textStartTime)
        needsDisplay = true
    }

    private func add(_ annotation: Annotation, start: Double) {
        guard annotation.isMeaningful else { return }
        items.append(TimedAnnotation(annotation: annotation, start: start, end: max(newItemEnd, start)))
        changed()
    }

    private func changed() {
        needsDisplay = true
        onItemsChanged?()
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        commitText()
        onInteraction?()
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
        if let draft { add(draft, start: currentTime) }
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
            } else if onKey?(event) != true {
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
        textStartTime = currentTime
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
