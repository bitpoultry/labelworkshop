import AppKit
import SwiftUI

/// Interactive label canvas: click to select, drag to move, drag a corner handle to resize,
/// double-click a text to type into it. A click also gives the canvas the keyboard, so Backspace,
/// Delete and the arrow keys act on the selected element and not on a text field elsewhere.
struct CanvasView: View {
    @ObservedObject var store: EditorStore

    private enum DragMode {
        case move(LabelElement)
        case resize(LabelElement, corner: Int)   // 0 TL, 1 TR, 2 BR, 3 BL
        /// Dragging inside the text being typed into selects from this offset.
        case selectText(from: Int)
        case none
    }
    @ViewState private var drag: DragMode? = nil
    /// The element has been moved or resized since the mouse went down (an undo step was recorded).
    @ViewState private var dragChangedDocument = false
    /// Where the mouse went down, in canvas points.
    @ViewState private var dragStart = CGPoint.zero

    private let handleSize: CGFloat = 9

    var body: some View {
        let z = CGFloat(store.zoom)
        let size = store.document.size
        let canvas = CGSize(width: size.widthMM * z, height: size.heightMM * z)
        ZStack(alignment: .topLeading) {
            if let image = canvasImage(z: z) {
                Image(decorative: image, scale: 2)
                    .interpolation(.high)
                    .frame(width: canvas.width, height: canvas.height)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            }
            unprintableOverlay(z: z, canvas: canvas)
            if store.selection != nil {
                // Centre guides, as a help when positioning.
                Path { p in
                    p.move(to: CGPoint(x: canvas.width / 2, y: 0)); p.addLine(to: CGPoint(x: canvas.width / 2, y: canvas.height))
                    p.move(to: CGPoint(x: 0, y: canvas.height / 2)); p.addLine(to: CGPoint(x: canvas.width, y: canvas.height / 2))
                }
                .stroke(Color.pink.opacity(0.55), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                .allowsHitTesting(false)
            }
            if let el = store.selectedElement {
                selectionOverlay(el, z: z)
            }
            CanvasMouseLayer(
                onDown: { point, clicks, shift in mouseDown(at: point, clicks: clicks, shift: shift, z: z) },
                onDrag: { translation in mouseDragged(by: translation, z: z) },
                onUp: { drag = nil },
                onKey: { event in keyDown(event) },
                isTyping: { store.editingTextID != nil })
                .frame(width: canvas.width, height: canvas.height)
            if let el = store.selectedElement, el.id == store.editingTextID {
                textInput(for: el, z: z)
                TextEditOverlay(geometry: LabelRenderer.editGeometry(el, selection: store.editSelection), element: el, zoom: z)
                    .frame(width: canvas.width, height: canvas.height)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: canvas.width, height: canvas.height)
        .overlay(alignment: .topLeading) {
            RulerView(lengthMM: size.widthMM, zoom: z, vertical: false)
                .frame(width: canvas.width, height: 16).offset(y: -22).allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            RulerView(lengthMM: size.heightMM, zoom: z, vertical: true)
                .frame(width: 16, height: canvas.height).offset(x: -22).allowsHitTesting(false)
        }
    }

    // MARK: Typing into a text on the canvas

    /// The label as the canvas shows it. The text being typed into is drawn as typed (fields unresolved),
    /// by the same code as everything else, so what is seen while typing is the final result.
    private func canvasImage(z: CGFloat) -> CGImage? {
        LabelRenderer.literalTextID = store.editingTextID
        defer { LabelRenderer.literalTextID = nil }
        return LabelRenderer.image(for: store.document, pxPerMM: z * 2, values: store.previewValues)
    }

    /// Invisible text view that takes the keyboard while a text is typed into. The canvas keeps drawing
    /// the element itself from the live text; `TextEditOverlay` adds the caret and the selection.
    private func textInput(for el: LabelElement, z: CGFloat) -> some View {
        InPlaceTextEditor(
            text: Binding(get: { store.selectedElement?.text ?? "" }, set: { store.setEditedText($0) }),
            selection: Binding(get: { store.editSelection }, set: { if store.editSelection != $0 { store.editSelection = $0 } }),
            singleLine: el.kind == .arcText,
            onEnd: { store.endTextEditing() },
            onCancel: { store.cancelTextEditing() })
            .frame(width: 1, height: 1)
            .clipped()
            .position(x: CGFloat(el.center.x) * z, y: CGFloat(el.center.y) * z)
    }

    // MARK: Keyboard (the canvas has the keyboard after a click on it)

    /// Returns true when the key was used.
    private func keyDown(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let step = event.modifierFlags.contains(.shift) ? 1.0 : 0.25
        switch event.keyCode {
        case 51, 117:           // Backspace, Delete
            guard store.selection != nil else { return false }
            store.deleteSelected()
        case 123: store.nudge(dx: -step, dy: 0)
        case 124: store.nudge(dx: step, dy: 0)
        case 126: store.nudge(dx: 0, dy: -step)
        case 125: store.nudge(dx: 0, dy: step)
        case 36, 76:            // Return, Enter: type into the selected text
            guard let el = store.selectedElement, el.kind == .text || el.kind == .arcText else { return false }
            store.beginTextEditing(el.id)
        case 53:                // Esc
            guard store.selection != nil else { return false }
            store.selection = nil
        default:
            return false
        }
        return true
    }

    /// The print head covers 48 mm of the paper's width; shade whatever part of wider paper it cannot
    /// reach. On a rotated design the paper's width runs from top to bottom.
    @ViewBuilder
    private func unprintableOverlay(z: CGFloat, canvas: CGSize) -> some View {
        let size = store.document.size
        let headMM = Double(LabelRenderer.headDots) / 8
        let overflow = (size.paperWidthMM - headMM) / 2
        if overflow > 0 {
            let band = CGFloat(overflow) * z
            let stripe = Rectangle().fill(Color.red.opacity(0.18))
            Group {
                if size.isRotated {
                    VStack(spacing: 0) {
                        stripe.frame(height: band)
                        Spacer(minLength: 0)
                        stripe.frame(height: band)
                    }
                } else {
                    HStack(spacing: 0) {
                        stripe.frame(width: band)
                        Spacer(minLength: 0)
                        stripe.frame(width: band)
                    }
                }
            }
            .frame(width: canvas.width, height: canvas.height)
            .clipShape(LabelOutline(size: size, zoom: z))
            .allowsHitTesting(false)
            .help(tr("Skrivehodet er 48 mm bredt – det røde feltet kan ikke skrives ut"))
        }
    }

    private func selectionOverlay(_ el: LabelElement, z: CGFloat) -> some View {
        let w = CGFloat(el.width) * z, h = CGFloat(el.height) * z
        return ZStack {
            Rectangle()
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .frame(width: w, height: h)
            ForEach(0..<4, id: \.self) { corner in
                Rectangle()
                    .fill(Color.white)
                    .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.2))
                    .frame(width: handleSize, height: handleSize)
                    .offset(x: (corner == 1 || corner == 2 ? w : -w) / 2, y: (corner >= 2 ? h : -h) / 2)
            }
        }
        .rotationEffect(.degrees(el.rotation))
        .position(x: CGFloat(el.center.x) * z, y: CGFloat(el.center.y) * z)
        .allowsHitTesting(false)
    }

    // MARK: Hit testing

    /// Point in the element's own (unrotated) coordinate space, relative to its centre, in mm.
    private func local(_ point: CGPoint, in el: LabelElement, z: CGFloat) -> CGPoint {
        let dx = Double(point.x / z) - el.center.x, dy = Double(point.y / z) - el.center.y
        let a = -el.rotation * .pi / 180
        return CGPoint(x: dx * cos(a) - dy * sin(a), y: dx * sin(a) + dy * cos(a))
    }

    private func corner(at point: CGPoint, of el: LabelElement, z: CGFloat) -> Int? {
        let p = local(point, in: el, z: z)
        let tolerance = Double(handleSize / z)
        let corners = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)]
        for (i, c) in corners.enumerated() {
            if abs(p.x - c.0 * el.width / 2) <= tolerance && abs(p.y - c.1 * el.height / 2) <= tolerance { return i }
        }
        return nil
    }

    private func element(at point: CGPoint, z: CGFloat) -> LabelElement? {
        // Prefer small elements over large ones lying on top (e.g. a border ring).
        let hits = store.document.elements.enumerated().filter { _, el in
            let p = local(point, in: el, z: z)
            let slack = 0.6
            return abs(p.x) <= el.width / 2 + slack && abs(p.y) <= el.height / 2 + slack
        }
        return hits.min { a, b in
            let areaA = a.element.width * a.element.height, areaB = b.element.width * b.element.height
            if abs(areaA - areaB) > 0.01 { return areaA < areaB }
            return a.offset > b.offset
        }?.element
    }

    /// Returns true when the click went to the text being typed into (the keyboard stays there).
    private func mouseDown(at point: CGPoint, clicks: Int, shift: Bool, z: CGFloat) -> Bool {
        dragChangedDocument = false
        dragStart = point
        if let el = store.selectedElement, el.id == store.editingTextID {
            let p = local(point, in: el, z: z)
            if abs(p.x) <= el.width / 2 + 0.6 && abs(p.y) <= el.height / 2 + 0.6 {
                // A click in the text moves the caret, Shift-click and dragging select, a double-click selects all.
                let offset = LabelRenderer.textOffset(el, at: p)
                let anchor = shift ? store.editSelection.location : offset
                if clicks >= 2 {
                    InPlaceTextEditor.select(NSRange(location: 0, length: (el.text as NSString).length))
                    drag = DragMode.none
                } else {
                    InPlaceTextEditor.select(NSRange(location: min(anchor, offset), length: abs(offset - anchor)))
                    drag = .selectText(from: anchor)
                }
                return true
            }
            // A click outside the text ends typing.
            store.editingTextID = nil
        }
        if clicks >= 2, let hit = element(at: point, z: z), hit.kind == .text || hit.kind == .arcText {
            store.beginTextEditing(hit.id)
            drag = DragMode.none
        } else if let selected = store.selectedElement, !selected.locked, let c = corner(at: point, of: selected, z: z) {
            drag = .resize(selected, corner: c)
        } else if let hit = element(at: point, z: z) {
            store.selection = hit.id
            drag = hit.locked ? DragMode.none : .move(hit)
        } else {
            store.selection = nil
            drag = DragMode.none
        }
        return false
    }

    private func mouseDragged(by translation: CGSize, z: CGFloat) {
        guard let mode = drag, let index = store.selectedIndex else { return }
        if case .none = mode { return }
        if case .selectText(let anchor) = mode {
            let el = store.document.elements[index]
            guard el.id == store.editingTextID else { return }
            // The drag is measured from where the mouse went down; `dragStart` remembers that point.
            let point = CGPoint(x: dragStart.x + translation.width, y: dragStart.y + translation.height)
            let offset = LabelRenderer.textOffset(el, at: local(point, in: el, z: z))
            InPlaceTextEditor.select(NSRange(location: min(anchor, offset), length: abs(offset - anchor)))
            return
        }
        if !dragChangedDocument {
            // A click that does not move anything leaves no undo step behind.
            guard abs(translation.width) + abs(translation.height) >= 1 else { return }
            store.checkpoint()
            dragChangedDocument = true
        }
        let dx = Double(translation.width / z), dy = Double(translation.height / z)
        switch mode {
        case .none, .selectText:
            break
        case .move(let start):
            var x = start.x + dx, y = start.y + dy
            // Snap the centre to the label centre.
            let cx = store.document.size.widthMM / 2, cy = store.document.size.heightMM / 2
            if abs(x + start.width / 2 - cx) < 0.6 { x = cx - start.width / 2 }
            if abs(y + start.height / 2 - cy) < 0.6 { y = cy - start.height / 2 }
            store.document.elements[index].x = x
            store.document.elements[index].y = y
        case .resize(let start, let corner):
            let a = -start.rotation * .pi / 180
            let lx = dx * cos(a) - dy * sin(a), ly = dx * sin(a) + dy * cos(a)
            let sx: Double = (corner == 1 || corner == 2) ? 1 : -1
            let sy: Double = corner >= 2 ? 1 : -1
            var w = max(1, start.width + sx * lx), h = max(1, start.height + sy * ly)
            let keepAspect = start.kind == .icon || start.kind == .qr || start.kind == .image || start.kind == .arcText
            if keepAspect {
                let scale = max(w / start.width, h / start.height)
                w = start.width * scale
                h = start.height * scale
            }
            // Keep the opposite corner fixed (in the element's rotated frame).
            let shiftLocal = CGPoint(x: sx * (w - start.width) / 2, y: sy * (h - start.height) / 2)
            let r = start.rotation * .pi / 180
            let cx = start.center.x + shiftLocal.x * cos(r) - shiftLocal.y * sin(r)
            let cy = start.center.y + shiftLocal.x * sin(r) + shiftLocal.y * cos(r)
            store.document.elements[index].width = w
            store.document.elements[index].height = h
            store.document.elements[index].x = cx - w / 2
            store.document.elements[index].y = cy - h / 2
        }
    }
}

/// Millimetre ruler along one edge of the canvas.
struct RulerView: View {
    let lengthMM: Double
    let zoom: CGFloat
    let vertical: Bool

    var body: some View {
        Canvas { context, size in
            let color = Color.secondary
            var ticks = Path()
            for mm in 0...Int(lengthMM.rounded(.down)) {
                let pos = CGFloat(mm) * zoom
                let long: CGFloat = mm % 10 == 0 ? 9 : (mm % 5 == 0 ? 6 : 3)
                if zoom < 5 && mm % 5 != 0 { continue }
                if vertical {
                    ticks.move(to: CGPoint(x: size.width, y: pos)); ticks.addLine(to: CGPoint(x: size.width - long, y: pos))
                } else {
                    ticks.move(to: CGPoint(x: pos, y: size.height)); ticks.addLine(to: CGPoint(x: pos, y: size.height - long))
                }
                if mm % 10 == 0 {
                    let label = context.resolve(Text("\(mm)").font(.system(size: 8)).foregroundColor(color))
                    context.draw(label, at: vertical ? CGPoint(x: 1, y: pos + 1) : CGPoint(x: pos + 2, y: 0), anchor: .topLeading)
                }
            }
            context.stroke(ticks, with: .color(color), lineWidth: 0.7)
        }
    }
}

struct LabelOutline: Shape {
    let size: LabelSize
    let zoom: CGFloat
    func path(in rect: CGRect) -> Path {
        var t = CGAffineTransform(scaleX: zoom, y: zoom)
        return Path(size.outline.copy(using: &t) ?? size.outline)
    }
}

// MARK: - Mouse and keyboard on the canvas

/// AppKit view on top of the label that receives the mouse and, after a click, the keyboard.
/// (SwiftUI gestures never take the keyboard away from a text field, which made Backspace edit the
/// label's name instead of deleting the selected element.)
struct CanvasMouseLayer: NSViewRepresentable {
    /// Point in canvas coordinates (origin top-left), the click count and whether Shift is held.
    /// Returns true when the keyboard must stay where it is (a click in the text being typed into).
    var onDown: (CGPoint, Int, Bool) -> Bool
    /// Movement since the mouse went down.
    var onDrag: (CGSize) -> Void
    var onUp: () -> Void
    /// Returns true when the key was used.
    var onKey: (NSEvent) -> Bool
    /// A text on the canvas is being typed into.
    var isTyping: () -> Bool

    func makeNSView(context: Context) -> CanvasMouseView {
        let view = CanvasMouseView()
        view.handler = self
        CanvasMouseView.current = view
        return view
    }

    func updateNSView(_ view: CanvasMouseView, context: Context) {
        view.handler = self
        CanvasMouseView.current = view
    }
}

final class CanvasMouseView: NSView {
    /// The canvas of the Design tab while it is on screen (see `EditorStore.focusCanvas`).
    static weak var current: CanvasMouseView?
    var handler: CanvasMouseLayer?
    private var start = CGPoint.zero

    override var isFlipped: Bool { true }
    /// While a text is typed into, a click must not take the keyboard from it by itself: the window
    /// gives the keyboard to the clicked view before `mouseDown`, and a click in the text only moves the caret.
    override var acceptsFirstResponder: Bool { !(handler?.isTyping() ?? false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        let keepsKeyboard = handler?.onDown(start, event.clickCount, event.modifierFlags.contains(.shift)) ?? false
        if !keepsKeyboard { window?.makeFirstResponder(self) }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        handler?.onDrag(CGSize(width: point.x - start.x, height: point.y - start.y))
    }

    override func mouseUp(with event: NSEvent) {
        handler?.onUp()
    }

    override func keyDown(with event: NSEvent) {
        if handler?.onKey(event) != true { super.keyDown(with: event) }
    }
}

/// AppKit view behind the label: a click beside the label reaches it like any other click
/// (a SwiftUI tap gesture here missed clicks and never ended typing in a text box).
struct ClickCatcher: NSViewRepresentable {
    var onClick: () -> Void

    func makeNSView(context: Context) -> ClickCatcherView {
        let view = ClickCatcherView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: ClickCatcherView, context: Context) { view.onClick = onClick }
}

final class ClickCatcherView: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// Takes the keyboard while a text element is typed into on the canvas. It draws nothing itself (the
/// canvas shows the element, `TextEditOverlay` the caret); it is a real text view so that accents, dead
/// keys, input methods, copy and paste and the arrow keys work as everywhere else.
/// Return ends typing (Shift- or Option-Return starts a new line in a straight text), Esc brings the
/// old text back, Tab or a click elsewhere ends typing.
struct InPlaceTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    var singleLine: Bool
    var onEnd: () -> Void
    var onCancel: () -> Void

    /// The text view of the text being typed into, for clicks on the canvas that move the caret.
    private static weak var current: NSTextView?

    static func select(_ range: NSRange) {
        guard let view = current else { return }
        let length = (view.string as NSString).length
        let location = min(max(range.location, 0), length)
        view.setSelectedRange(NSRange(location: location, length: min(max(range.length, 0), length - location)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = false
        view.drawsBackground = false
        view.textColor = .clear
        view.insertionPointColor = .clear
        view.selectedTextAttributes = [.backgroundColor: NSColor.clear]
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        // Lines break only where the user breaks them, so Up and Down move between the label's lines.
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = NSSize(width: 100_000, height: 100_000)
        view.string = text
        view.setSelectedRange(selection)
        Self.current = view
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.parent = self
        // Undo and the inspector can change the text while it is being typed into.
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            Self.select(selection)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: InPlaceTextEditor
        private var ended = false
        init(_ parent: InPlaceTextEditor) { self.parent = parent }

        private func end(cancel: Bool = false) {
            guard !ended else { return }
            ended = true
            let action = cancel ? parent.onCancel : parent.onEnd
            DispatchQueue.main.async { action() }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            parent.selection = view.selectedRange()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            // While the text itself is changing, `textDidChange` reports text and caret together.
            if view.string == parent.text { parent.selection = view.selectedRange() }
        }

        func textDidEndEditing(_ notification: Notification) { end() }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                end(cancel: true)
                return true
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                end()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                // Return ends typing; with Shift it starts a new line.
                if !parent.singleLine, NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    end()
                }
                return true
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), #selector(NSResponder.insertLineBreak(_:)):
                // Option-Return: a new line, except in a curved text, which has one line.
                return parent.singleLine
            default:
                return false
            }
        }
    }
}

/// Caret and selection of the text being typed into, drawn over the label where the renderer puts
/// the characters. The caret blinks, except in snapshot runs, where it must be in the picture.
struct TextEditOverlay: View {
    let geometry: LabelRenderer.TextEditGeometry
    let element: LabelElement
    let zoom: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { timeline in
            let visible = DebugHooks.snapshotPrefix != nil || Int(timeline.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Canvas { context, _ in
                // Element coordinates: millimetres from the element's centre, turned with the element.
                context.translateBy(x: CGFloat(element.center.x) * zoom, y: CGFloat(element.center.y) * zoom)
                context.rotate(by: .degrees(element.rotation))
                context.scaleBy(x: zoom, y: zoom)
                let highlight = GraphicsContext.Shading.color(Color.accentColor.opacity(0.4))
                for rect in geometry.selection { context.fill(Path(rect), with: highlight) }
                if let arc = geometry.selectionArc {
                    var band = Path()
                    band.addArc(center: .zero, radius: arc.radius, startAngle: .radians(arc.from), endAngle: .radians(arc.to), clockwise: arc.to < arc.from)
                    context.stroke(band, with: highlight, style: StrokeStyle(lineWidth: arc.width))
                }
                guard visible else { return }
                let ink = GraphicsContext.Shading.color(Color.accentColor)
                let width = max(1.6 / zoom, 0.1)
                if let caret = geometry.caret {
                    context.fill(Path(CGRect(x: caret.midX - width / 2, y: caret.minY, width: width, height: caret.height)), with: ink)
                }
                if let line = geometry.caretLine {
                    var path = Path()
                    path.move(to: line.from)
                    path.addLine(to: line.to)
                    context.stroke(path, with: ink, style: StrokeStyle(lineWidth: width))
                }
            }
        }
    }
}
