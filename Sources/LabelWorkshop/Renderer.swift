import AppKit
import CoreGraphics
import CoreImage

/// 1-bit raster, one row per print line, MSB = leftmost dot, 1 = black.
struct MonoBitmap {
    let width: Int
    let height: Int
    var data: [UInt8]
    var bytesPerRow: Int { width / 8 }

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.data = [UInt8](repeating: 0, count: (width / 8) * height)
    }

    mutating func set(_ x: Int, _ y: Int) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        data[y * bytesPerRow + x / 8] |= 0x80 >> UInt8(x % 8)
    }

    func get(_ x: Int, _ y: Int) -> Bool {
        data[y * bytesPerRow + x / 8] & (0x80 >> UInt8(x % 8)) != 0
    }

    var blackDots: Int { data.reduce(0) { $0 + $1.nonzeroBitCount } }

    func cgImage() -> CGImage? {
        var gray = [UInt8](repeating: 255, count: width * height)
        for y in 0..<height {
            for x in 0..<width where get(x, y) { gray[y * width + x] = 0 }
        }
        guard let provider = CGDataProvider(data: Data(gray) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

enum LabelRenderer {
    /// Resolution and head width of the chosen printer (M110: 8 dots per mm = 203 dpi, 384 dots).
    static var dotsPerMM: CGFloat { CGFloat(PrinterModel.current.dotsPerMM) }
    static var headDots: Int { PrinterModel.current.headDots }

    // MARK: Contexts

    static func makeContext(width: Int, height: Int, gray: Bool) -> CGContext? {
        let ctx: CGContext?
        if gray {
            ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        } else {
            ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        // Top-left origin, y down.
        ctx?.translateBy(x: 0, y: CGFloat(height))
        ctx?.scaleBy(x: 1, y: -1)
        return ctx
    }

    /// Smooth preview image (transparent outside the label outline).
    static func image(for doc: LabelDocument, pxPerMM: CGFloat, values: [String: String] = Placeholders.standard()) -> CGImage? {
        let w = max(1, Int((doc.size.widthMM * pxPerMM).rounded()))
        let h = max(1, Int((doc.size.heightMM * pxPerMM).rounded()))
        guard let ctx = makeContext(width: w, height: h, gray: false) else { return nil }
        draw(doc, in: ctx, pxPerMM: pxPerMM, values: values)
        return ctx.makeImage()
    }

    /// The design as 8-bit gray at print resolution (row 0 = top), or nil when no context can be made.
    private static func grayPixels(for doc: LabelDocument, values: [String: String]) -> (width: Int, height: Int, pixels: [UInt8])? {
        let w = max(8, Int((doc.size.widthMM * dotsPerMM).rounded()))
        let h = max(8, Int((doc.size.heightMM * dotsPerMM).rounded()))
        guard let ctx = makeContext(width: w, height: h, gray: true) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        draw(doc, in: ctx, pxPerMM: dotsPerMM, values: values)
        guard let raw = ctx.data else { return nil }
        let source = raw.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * h)
        var pixels = [UInt8](repeating: 255, count: w * h)
        for y in 0..<h {
            for x in 0..<w { pixels[y * w + x] = source[y * ctx.bytesPerRow + x] }
        }
        return (w, h, pixels)
    }

    /// Where a design dot ends up on the paper. A rotated design is turned a quarter turn clockwise:
    /// its left edge leaves the printer first and its top edge lies along the right side of the paper.
    @inline(__always)
    private static func paperPoint(x: Int, y: Int, designHeight: Int, rotated: Bool) -> (x: Int, y: Int) {
        rotated ? (designHeight - 1 - y, x) : (x, y)
    }

    /// What ends up on the label itself: the 1-bit print image as it lies on the paper (a rotated
    /// design is shown turned), without head position or calibration.
    static func previewImage(for doc: LabelDocument, values: [String: String] = Placeholders.standard()) -> CGImage? {
        guard let design = grayPixels(for: doc, values: values) else { return nil }
        let rotated = doc.size.isRotated
        let pw = rotated ? design.height : design.width, ph = rotated ? design.width : design.height
        var out = [UInt8](repeating: 255, count: pw * ph)
        for y in 0..<design.height {
            for x in 0..<design.width where design.pixels[y * design.width + x] < 128 {
                let p = paperPoint(x: x, y: y, designHeight: design.height, rotated: rotated)
                out[p.y * pw + p.x] = 0
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: pw,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Print raster: always the full head width, with the paper placed by roll position plus calibration
    /// offset. The raster follows the paper: a rotated design is turned a quarter turn into it.
    static func monoBitmap(for doc: LabelDocument, settings: PrintSettings,
                           values: [String: String] = Placeholders.standard()) -> MonoBitmap {
        let dw = max(8, Int((doc.size.widthMM * dotsPerMM).rounded()))
        let dh = max(8, Int((doc.size.heightMM * dotsPerMM).rounded()))
        let rotated = doc.size.isRotated
        let pw = rotated ? dh : dw, ph = rotated ? dw : dh
        let offset = settings.totalOffset(for: doc.size)
        // A downward offset lengthens the raster so the bottom of the label is not cut off.
        let extraRows = max(0, Int((offset.y * dotsPerMM).rounded()))
        var bitmap = MonoBitmap(width: headDots, height: ph + extraRows)
        guard let design = grayPixels(for: doc, values: values) else { return bitmap }
        let base: Int
        switch settings.alignment {
        case .left: base = 0
        case .center: base = (headDots - pw) / 2
        case .right: base = headDots - pw
        }
        let dx = base + Int((offset.x * dotsPerMM).rounded())
        let dy = Int((offset.y * dotsPerMM).rounded())
        // Paper wider than the head: leave the same strip blank on both sides (see `blankMarginMM`).
        let margin = pw > headDots ? max(0, -dx, dx + pw - headDots) : 0
        for y in 0..<dh {
            for x in 0..<dw where design.pixels[y * dw + x] < 128 {
                // Mirroring flips the design as it is read; the half turn applies to the paper.
                var p = paperPoint(x: settings.mirror ? dw - 1 - x : x, y: y, designHeight: dh, rotated: rotated)
                if settings.rotate180 { p = (pw - 1 - p.x, ph - 1 - p.y) }
                if p.x < margin || p.x >= pw - margin { continue }
                bitmap.set(p.x + dx, p.y + dy)
            }
        }
        return bitmap
    }

    // MARK: Drawing

    /// Placeholder values for the document being drawn (rendering always happens on the main thread).
    private static var values: [String: String] = [:]

    static func draw(_ doc: LabelDocument, in ctx: CGContext, pxPerMM: CGFloat, values: [String: String] = Placeholders.standard()) {
        self.values = values
        ctx.saveGState()
        ctx.scaleBy(x: pxPerMM, y: pxPerMM)
        ctx.addPath(doc.size.outline)
        ctx.clip()
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: doc.size.widthMM, height: doc.size.heightMM))

        let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        for el in doc.elements { draw(el, ctx: ctx) }
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    /// The text element being typed into on the canvas is drawn as typed, with its `{{fields}}` unresolved,
    /// so the caret can be placed in it. Set only around the canvas rendering.
    static var literalTextID: UUID? = nil

    private static func draw(_ source: LabelElement, ctx: CGContext) {
        var el = source
        if el.id != literalTextID { el.text = Placeholders.resolve(el.text, values) }
        el.cells = el.cells.map { Placeholders.resolve($0, values) }
        ctx.saveGState()
        ctx.translateBy(x: el.center.x, y: el.center.y)
        ctx.rotate(by: el.rotation * .pi / 180)
        if el.flipH || el.flipV { ctx.scaleBy(x: el.flipH ? -1 : 1, y: el.flipV ? -1 : 1) }
        let rect = CGRect(x: -el.width / 2, y: -el.height / 2, width: el.width, height: el.height)
        switch el.kind {
        case .text: drawText(el, rect, ctx)
        case .arcText: drawArcText(el, rect, ctx)
        case .image: drawImage(el, rect, ctx)
        case .barcode: drawBarcode(el, rect, ctx)
        case .qr: drawQR(el, rect, ctx)
        case .shape: drawShape(el, rect, ctx)
        case .icon: drawIcon(el, rect, ctx)
        case .table: drawTable(el, rect, ctx)
        }
        ctx.restoreGState()
    }

    static func font(_ el: LabelElement, size: CGFloat) -> NSFont {
        var traits: NSFontTraitMask = []
        if el.bold { traits.insert(.boldFontMask) }
        if el.italic { traits.insert(.italicFontMask) }
        if let f = NSFontManager.shared.font(withFamily: el.fontName, traits: traits, weight: el.bold ? 9 : 5, size: size) {
            return f
        }
        return el.bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
    }

    private static func attributes(_ el: LabelElement, size: CGFloat) -> [NSAttributedString.Key: Any] {
        let para = NSMutableParagraphStyle()
        switch el.align {
        case .left: para.alignment = .left
        case .center: para.alignment = .center
        case .right: para.alignment = .right
        }
        para.lineBreakMode = .byWordWrapping
        if el.lineSpacing >= 0 {
            para.lineSpacing = CGFloat(el.lineSpacing)
        } else {
            // Negative spacing tightens the lines, but never below roughly the cap height.
            let f = font(el, size: size)
            let natural = f.ascender - f.descender + f.leading
            para.maximumLineHeight = max(size * 0.98, natural + CGFloat(el.lineSpacing))
        }
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(el, size: size),
            .foregroundColor: el.inverted ? NSColor.white : NSColor.black,
            .paragraphStyle: para,
        ]
        if el.letterSpacing != 0 { attrs[.kern] = CGFloat(el.letterSpacing) }
        if el.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        return attrs
    }

    private static let drawOptions: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// A text as it is drawn: the string at its fitted size and where it goes inside the element.
    private struct FittedText {
        var string: NSAttributedString
        /// The box the lines are laid out in (element coordinates, origin at the element's centre).
        var inner: CGRect
        /// Top of the first line.
        var y: CGFloat
        var height: CGFloat
        /// Font size after fitting.
        var size: CGFloat
    }

    private static func fittedText(_ el: LabelElement, _ rect: CGRect, text: String) -> FittedText {
        let inner = el.filled ? rect.insetBy(dx: min(1, rect.width * 0.05), dy: 0) : rect
        var size = CGFloat(max(el.fontSize, 0.8))
        var string = NSAttributedString(string: text, attributes: attributes(el, size: size))
        var bounds = string.boundingRect(with: CGSize(width: inner.width, height: 10_000), options: drawOptions)
        if el.autoFit {
            let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
            while size > 0.8 {
                let attrs = attributes(el, size: size)
                let widest = words.map { NSAttributedString(string: $0, attributes: attrs).size().width }.max() ?? 0
                if bounds.height <= inner.height + 0.01 && widest <= inner.width { break }
                size *= 0.96
                string = NSAttributedString(string: text, attributes: attributes(el, size: size))
                bounds = string.boundingRect(with: CGSize(width: inner.width, height: 10_000), options: drawOptions)
            }
        }
        return FittedText(string: string, inner: inner, y: inner.minY + (inner.height - bounds.height) / 2, height: bounds.height, size: size)
    }

    private static func drawText(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        if el.filled {
            ctx.setFillColor(gray: el.inverted ? 0 : 1, alpha: 1)
            let r = min(rect.height * 0.18, 1.5)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
        }
        guard !el.text.isEmpty else { return }
        let fitted = fittedText(el, rect, text: el.text)
        ctx.saveGState()
        ctx.clip(to: rect.insetBy(dx: -0.5, dy: -0.5))
        fitted.string.draw(with: CGRect(x: fitted.inner.minX, y: fitted.y, width: fitted.inner.width, height: fitted.height + 1), options: drawOptions)
        ctx.restoreGState()
    }

    /// A curved text as it is drawn: the fitted font size and where every character sits on the circle.
    private struct FittedArc {
        var size: CGFloat
        /// Angle each character takes up, in radians.
        var steps: [CGFloat]
        /// Angle where the first character starts (clockwise on screen; -90° is the top of the circle).
        var start: CGFloat
        var radius: CGFloat
        var lineHeight: CGFloat
    }

    private static func fittedArc(_ el: LabelElement, _ rect: CGRect, chars: [String]) -> FittedArc {
        let R = min(rect.width, rect.height) / 2
        var size = CGFloat(max(el.fontSize, 0.8))
        var widths: [CGFloat] = []
        var lineHeight: CGFloat = 0
        var baseRadius: CGFloat = 0
        let maxAngle: CGFloat = el.arcBottom ? 2.4 : 3.3   // radians of arc available
        while true {
            var attrs = attributes(el, size: size)
            attrs[.paragraphStyle] = nil
            let f = font(el, size: size)
            lineHeight = f.ascender - f.descender
            let spacing = size * 0.06
            widths = chars.map { NSAttributedString(string: $0, attributes: attrs).size().width + spacing }
            // Radius of the circle through the middle of the glyphs.
            baseRadius = max(R - lineHeight / 2, 0.1)
            let total = widths.reduce(0, +) / baseRadius
            if !el.autoFit || total <= maxAngle || size <= 0.8 { break }
            size *= 0.96
        }
        let total = widths.reduce(0, +) / baseRadius
        return FittedArc(size: size, steps: widths.map { $0 / baseRadius },
                         start: el.arcBottom ? CGFloat.pi / 2 + total / 2 : -CGFloat.pi / 2 - total / 2,
                         radius: R, lineHeight: lineHeight)
    }

    private static func drawArcText(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        let chars = Array(el.text).map(String.init)
        guard !chars.isEmpty else { return }
        let arc = fittedArc(el, rect, chars: chars)
        let R = arc.radius, lineHeight = arc.lineHeight
        var attrs = attributes(el, size: arc.size)
        attrs[.paragraphStyle] = nil
        var angle = arc.start
        for (i, ch) in chars.enumerated() {
            let step = arc.steps[i]
            let mid = el.arcBottom ? angle - step / 2 : angle + step / 2
            ctx.saveGState()
            if el.arcBottom {
                ctx.translateBy(x: cos(mid) * R, y: sin(mid) * R)
                ctx.rotate(by: mid - .pi / 2)
            } else {
                ctx.translateBy(x: cos(mid) * (R - lineHeight), y: sin(mid) * (R - lineHeight))
                ctx.rotate(by: mid + .pi / 2)
            }
            let s = NSAttributedString(string: ch, attributes: attrs)
            s.draw(at: CGPoint(x: -s.size().width / 2, y: -lineHeight))
            ctx.restoreGState()
            angle += el.arcBottom ? -step : step
        }
    }

    // MARK: Caret and selection while typing on the canvas

    /// Where the caret and the selection of a text being typed into are, in millimetres from the
    /// element's centre (before the element's rotation). Uses the same fitting as the drawing.
    struct TextEditGeometry {
        /// Caret of a straight text: a thin upright bar.
        var caret: CGRect? = nil
        /// Caret of a curved text: from the inner to the outer edge of the letters.
        var caretLine: (from: CGPoint, to: CGPoint)? = nil
        var selection: [CGRect] = []
        /// Selection of a curved text: a band along the circle.
        var selectionArc: (radius: CGFloat, width: CGFloat, from: CGFloat, to: CGFloat)? = nil
    }

    /// The caret layout is made at the label's own scale (font sizes of a few "points"), exactly as the
    /// text is drawn: at these sizes the typesetter rounds line heights, so an enlarged layout would put
    /// the lines elsewhere than the drawing does.
    private static let layoutScale: CGFloat = 1

    /// Layout of a straight text for caret positions; the container starts at `origin` (millimetres
    /// from the element's centre).
    private static func layout(_ el: LabelElement) -> (manager: NSLayoutManager, container: NSTextContainer, storage: NSTextStorage, origin: CGPoint, empty: Bool, size: CGFloat) {
        let rect = CGRect(x: -el.width / 2, y: -el.height / 2, width: el.width, height: el.height)
        // An empty text still has a line for the caret to stand in.
        let text = el.text.isEmpty ? " " : el.text
        let fitted = fittedText(el, rect, text: text)
        var large = el
        large.lineSpacing = el.lineSpacing * Double(layoutScale)
        large.letterSpacing = el.letterSpacing * Double(layoutScale)
        let storage = NSTextStorage(string: text, attributes: attributes(large, size: fitted.size * layoutScale))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: fitted.inner.width * layoutScale, height: 1_000_000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return (manager, container, storage, CGPoint(x: fitted.inner.minX, y: fitted.y), el.text.isEmpty, fitted.size)
    }

    /// `selection` is a range of UTF-16 units in the element's text, as a text view reports it.
    static func editGeometry(_ el: LabelElement, selection: NSRange) -> TextEditGeometry {
        var result = TextEditGeometry()
        let length = (el.text as NSString).length
        let location = min(max(selection.location, 0), length)
        let range = NSRange(location: location, length: min(max(selection.length, 0), length - location))
        if el.kind == .arcText {
            let rect = CGRect(x: -el.width / 2, y: -el.height / 2, width: el.width, height: el.height)
            let chars = Array(el.text).map(String.init)
            let arc = fittedArc(el, rect, chars: chars.isEmpty ? [" "] : chars)
            let direction: CGFloat = el.arcBottom ? -1 : 1
            // Angle in front of the character that holds the given UTF-16 offset.
            func angle(at offset: Int) -> CGFloat {
                var units = 0, angle = arc.start
                for (i, ch) in chars.enumerated() {
                    if units >= offset { break }
                    units += (ch as NSString).length
                    angle += direction * arc.steps[i]
                }
                return angle
            }
            let inner = arc.radius - arc.lineHeight, outer = arc.radius
            if range.length > 0 {
                result.selectionArc = (radius: (inner + outer) / 2, width: arc.lineHeight, from: angle(at: range.location), to: angle(at: NSMaxRange(range)))
            } else {
                let a = angle(at: range.location)
                result.caretLine = (CGPoint(x: cos(a) * inner, y: sin(a) * inner), CGPoint(x: cos(a) * outer, y: sin(a) * outer))
            }
            return result
        }
        let (manager, container, storage, origin, empty, size) = layout(el)
        let glyphs = manager.numberOfGlyphs
        let k = layoutScale
        // Caret and selection reach from just above the capitals to the bottom of the descenders of the
        // line they are on. (Neither the line's box nor the font's ascender is a guide: tight line spacing
        // moves the box, and the ascender of many fonts lies far above the letters.)
        let metrics = font(el, size: size)
        let above = metrics.capHeight * 1.12, below = min(-metrics.descender, metrics.capHeight * 0.36)
        func span(baseline: CGFloat) -> (y: CGFloat, height: CGFloat) {
            (origin.y + baseline / k - above, above + below)
        }
        func baseline(ofGlyph glyph: Int) -> CGFloat {
            manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + manager.location(forGlyphAt: glyph).y
        }
        if range.length > 0, !empty {
            let glyphRange = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            manager.enumerateEnclosingRects(forGlyphRange: glyphRange, withinSelectedGlyphRange: glyphRange, in: container) { rect, _ in
                let glyph = manager.glyphIndex(for: CGPoint(x: rect.minX + 1, y: rect.midY), in: container)
                let line = span(baseline: baseline(ofGlyph: glyph))
                // Only the text itself, not the rest of the line up to the edges of the box.
                let used = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
                let minX = max(rect.minX, used.minX), maxX = min(rect.maxX, used.maxX)
                guard maxX > minX else { return }
                result.selection.append(CGRect(x: origin.x + minX / k, y: line.y, width: (maxX - minX) / k, height: line.height))
            }
            return result
        }
        var line = CGRect.zero
        var x: CGFloat = 0
        var base: CGFloat = 0
        if empty {
            let whole = manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
            x = el.align == .left ? whole.minX : (el.align == .right ? whole.maxX : whole.midX)
            base = baseline(ofGlyph: 0)
        } else if range.location >= storage.length {
            if manager.extraLineFragmentTextContainer != nil, glyphs > 0 {
                // After a line break at the end: the caret stands on the new, empty line.
                line = manager.extraLineFragmentRect
                let used = manager.extraLineFragmentUsedRect
                x = el.align == .left ? used.minX : (el.align == .right ? line.maxX : line.midX)
                let previous = manager.lineFragmentRect(forGlyphAt: glyphs - 1, effectiveRange: nil)
                base = line.minY + (baseline(ofGlyph: glyphs - 1) - previous.minY)
            } else if glyphs > 0 {
                line = manager.lineFragmentRect(forGlyphAt: glyphs - 1, effectiveRange: nil)
                base = baseline(ofGlyph: glyphs - 1)
                // After the last character: where it starts plus its own width.
                let last = manager.characterIndexForGlyph(at: glyphs - 1)
                let tail = storage.attributedSubstring(from: NSRange(location: last, length: storage.length - last))
                x = line.minX + manager.location(forGlyphAt: glyphs - 1).x + tail.size().width
            }
        } else {
            let glyph = manager.glyphIndexForCharacter(at: range.location)
            line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            x = line.minX + manager.location(forGlyphAt: glyph).x
            base = baseline(ofGlyph: glyph)
        }
        let height = span(baseline: base)
        let width = max(0.12, height.height * 0.035)
        result.caret = CGRect(x: origin.x + x / k - width / 2, y: height.y, width: width, height: height.height)
        return result
    }

    /// The UTF-16 offset in the element's text nearest to a point (millimetres from the element's centre).
    static func textOffset(_ el: LabelElement, at point: CGPoint) -> Int {
        let length = (el.text as NSString).length
        if el.kind == .arcText {
            let rect = CGRect(x: -el.width / 2, y: -el.height / 2, width: el.width, height: el.height)
            let chars = Array(el.text).map(String.init)
            guard !chars.isEmpty else { return 0 }
            let arc = fittedArc(el, rect, chars: chars)
            let direction: CGFloat = el.arcBottom ? -1 : 1
            // How far along the text the point lies, measured the way the text runs.
            var along = (atan2(point.y, point.x) - arc.start) * direction
            while along > .pi { along -= 2 * .pi }
            while along < -.pi { along += 2 * .pi }
            var units = 0, passed: CGFloat = 0
            for (i, ch) in chars.enumerated() {
                if along < passed + arc.steps[i] / 2 { return units }
                passed += arc.steps[i]
                units += (ch as NSString).length
            }
            return length
        }
        guard length > 0 else { return 0 }
        // The storage must stay alive while the layout manager is asked.
        let (manager, container, storage, origin, _, _) = layout(el)
        defer { withExtendedLifetime(storage) {} }
        var fraction: CGFloat = 0
        let index = manager.characterIndex(for: CGPoint(x: (point.x - origin.x) * layoutScale, y: (point.y - origin.y) * layoutScale), in: container,
                                           fractionOfDistanceBetweenInsertionPoints: &fraction)
        return min(length, index + (fraction > 0.5 ? 1 : 0))
    }

    private static func drawShape(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        let gray: CGFloat = el.inverted ? 1 : 0
        ctx.setFillColor(gray: gray, alpha: 1)
        ctx.setStrokeColor(gray: gray, alpha: 1)
        let lw = CGFloat(max(el.lineWidth, 0.125))
        ctx.setLineWidth(lw)
        if el.shape == .line {
            ctx.setLineCap(.butt)
            ctx.move(to: CGPoint(x: rect.minX, y: 0))
            ctx.addLine(to: CGPoint(x: rect.maxX, y: 0))
            ctx.strokePath()
            return
        }
        func outline(_ r: CGRect, radius: CGFloat) -> CGPath {
            switch el.shape {
            case .ellipse: return CGPath(ellipseIn: r, transform: nil)
            case .roundedRectangle:
                let c = max(0, min(radius, min(r.width, r.height) / 2))
                return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
            default: return CGPath(rect: r, transform: nil)
            }
        }
        let r = el.filled ? rect : rect.insetBy(dx: lw / 2, dy: lw / 2)
        guard r.width > 0, r.height > 0 else { return }
        ctx.addPath(outline(r, radius: CGFloat(el.cornerRadius)))
        if el.filled { ctx.fillPath(); return }
        switch el.borderStyle {
        case .solid: break
        case .dashed: ctx.setLineDash(phase: 0, lengths: [lw * 4, lw * 2.5])
        case .dotted:
            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [0.001, lw * 2.2])
        case .double: break
        }
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        if el.borderStyle == .double {
            let inner = r.insetBy(dx: lw * 2.5, dy: lw * 2.5)
            if inner.width > 0, inner.height > 0 {
                ctx.addPath(outline(inner, radius: CGFloat(el.cornerRadius) - lw * 2.5))
                ctx.strokePath()
            }
        }
    }

    private static func drawTable(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        let rows = max(1, el.rows), cols = max(1, el.columns)
        let lw = CGFloat(max(el.lineWidth, 0.125))
        let grid = rect.insetBy(dx: lw / 2, dy: lw / 2)
        let cw = grid.width / CGFloat(cols), ch = grid.height / CGFloat(rows)
        ctx.setStrokeColor(gray: 0, alpha: 1)
        ctx.setLineWidth(lw)
        ctx.stroke(grid)
        for c in 1..<max(cols, 1) where cols > 1 {
            ctx.move(to: CGPoint(x: grid.minX + CGFloat(c) * cw, y: grid.minY))
            ctx.addLine(to: CGPoint(x: grid.minX + CGFloat(c) * cw, y: grid.maxY))
        }
        for r in 1..<max(rows, 1) where rows > 1 {
            ctx.move(to: CGPoint(x: grid.minX, y: grid.minY + CGFloat(r) * ch))
            ctx.addLine(to: CGPoint(x: grid.maxX, y: grid.minY + CGFloat(r) * ch))
        }
        ctx.strokePath()
        for r in 0..<rows {
            for c in 0..<cols {
                let index = r * cols + c
                guard index < el.cells.count, !el.cells[index].isEmpty else { continue }
                var cell = el
                cell.text = el.cells[index]
                cell.filled = false
                cell.inverted = false
                cell.autoFit = true
                let pad = min(0.6, cw * 0.08)
                drawText(cell, CGRect(x: grid.minX + CGFloat(c) * cw, y: grid.minY + CGFloat(r) * ch, width: cw, height: ch)
                    .insetBy(dx: pad + lw / 2, dy: lw / 2), ctx)
            }
        }
    }

    private static func drawIcon(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        if el.iconID.hasPrefix("spice:") {
            SpiceIcons.draw(String(el.iconID.dropFirst(6)), in: rect, ctx: ctx, inverted: el.inverted)
        } else if el.iconID.hasPrefix("sf:") {
            let name = String(el.iconID.dropFirst(3))
            let config = NSImage.SymbolConfiguration(pointSize: 120, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [el.inverted ? .white : .black]))
            guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
            let s = symbol.size
            guard s.width > 0, s.height > 0 else { return }
            let scale = min(rect.width / s.width, rect.height / s.height)
            let target = CGRect(x: rect.midX - s.width * scale / 2, y: rect.midY - s.height * scale / 2,
                                width: s.width * scale, height: s.height * scale)
            symbol.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    // MARK: Images

    private static let imageCache = NSCache<NSString, CGImage>()

    private static func drawImage(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        guard let data = el.imageData else {
            ctx.setStrokeColor(gray: 0.5, alpha: 1); ctx.setLineWidth(0.2); ctx.stroke(rect)
            return
        }
        let key = "\(el.id)-\(data.count)-\(Int(el.width * 8))x\(Int(el.height * 8))-\(el.dither)-\(el.threshold)" as NSString
        var processed = imageCache.object(forKey: key)
        if processed == nil, let source = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = min(el.width / Double(source.width), el.height / Double(source.height))
            let w = max(1, Int(Double(source.width) * scale * 8)), h = max(1, Int(Double(source.height) * scale * 8))
            processed = binarize(source, width: w, height: h, dither: el.dither, threshold: el.threshold)
            if let processed { imageCache.setObject(processed, forKey: key) }
        }
        guard let image = processed else { return }
        let scale = min(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: rect.midX - w / 2, y: rect.midY + h / 2)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    /// Scales to the print resolution and reduces to pure black/white (threshold or Floyd–Steinberg).
    static func binarize(_ source: CGImage, width: Int, height: Int, dither: Bool, threshold: Double) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raw = ctx.data else { return nil }
        let p = raw.bindMemory(to: UInt8.self, capacity: width * height)
        let stride = ctx.bytesPerRow
        let cut = Float(min(max(threshold, 0.05), 0.95)) * 255
        if dither {
            var buf = [Float](repeating: 0, count: width * height)
            for y in 0..<height { for x in 0..<width { buf[y * width + x] = Float(p[y * stride + x]) } }
            // Shift mid-point so the threshold slider also controls dithered brightness.
            let bias = 127.5 - cut
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    let old = buf[i] + bias
                    let new: Float = old < 127.5 ? 0 : 255
                    let err = old - new
                    p[y * stride + x] = UInt8(new)
                    if x + 1 < width { buf[i + 1] += err * 7 / 16 }
                    if y + 1 < height {
                        if x > 0 { buf[i + width - 1] += err * 3 / 16 }
                        buf[i + width] += err * 5 / 16
                        if x + 1 < width { buf[i + width + 1] += err / 16 }
                    }
                }
            }
        } else {
            for y in 0..<height { for x in 0..<width { p[y * stride + x] = Float(p[y * stride + x]) < cut ? 0 : 255 } }
        }
        return ctx.makeImage()
    }

    // MARK: Barcodes

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: true])

    /// Reads a generated CoreImage code back as a module matrix (true = dark).
    private static func modules(of image: CIImage) -> (w: Int, h: Int, bits: [Bool])? {
        let extent = image.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        guard w > 0, h > 0, let cg = ciContext.createCGImage(image, from: extent),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let p = raw.bindMemory(to: UInt8.self, capacity: w * h)
        var bits = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w { bits[y * w + x] = p[y * ctx.bytesPerRow + x] < 128 } }
        return (w, h, bits)
    }

    static func code128Modules(_ message: String) -> [Bool]? {
        guard let data = message.data(using: .ascii), !data.isEmpty,
              let filter = CIFilter(name: "CICode128BarcodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(0, forKey: "inputQuietSpace")
        guard let out = filter.outputImage, let m = modules(of: out) else { return nil }
        return Array(m.bits[0..<m.w])
    }

    static func ean13Modules(_ message: String) -> (bits: [Bool], digits: String)? {
        var digits = message.compactMap { $0.wholeNumberValue }
        guard digits.count == 12 || digits.count == 13 else { return nil }
        let sum = digits.prefix(12).enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        let check = (10 - sum % 10) % 10
        if digits.count == 12 { digits.append(check) } else { digits[12] = check }
        let L = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
        let parity = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]
        func R(_ d: Int) -> String { String(L[d].map { $0 == "0" ? "1" : "0" }) }
        func G(_ d: Int) -> String { String(R(d).reversed()) }
        var pattern = "101"
        let p = Array(parity[digits[0]])
        for i in 0..<6 { pattern += p[i] == "L" ? L[digits[i + 1]] : G(digits[i + 1]) }
        pattern += "01010"
        for i in 7..<13 { pattern += R(digits[i]) }
        pattern += "101"
        return (pattern.map { $0 == "1" }, digits.map(String.init).joined())
    }

    static func ean8Modules(_ message: String) -> (bits: [Bool], digits: String)? {
        var digits = message.compactMap { $0.wholeNumberValue }
        guard digits.count == 7 || digits.count == 8 else { return nil }
        let sum = digits.prefix(7).enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 3 : 1) }
        let check = (10 - sum % 10) % 10
        if digits.count == 7 { digits.append(check) } else { digits[7] = check }
        let L = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
        var pattern = "101"
        for i in 0..<4 { pattern += L[digits[i]] }
        pattern += "01010"
        for i in 4..<8 { pattern += String(L[digits[i]].map { $0 == "0" ? "1" : "0" }) }
        pattern += "101"
        return (pattern.map { $0 == "1" }, digits.map(String.init).joined())
    }

    /// Builds modules from narrow/wide element widths, starting with a bar.
    private static func bars(fromWidths widths: [Int]) -> [Bool] {
        var out: [Bool] = []
        for (i, w) in widths.enumerated() { out.append(contentsOf: [Bool](repeating: i % 2 == 0, count: w)) }
        return out
    }

    static func code39Modules(_ message: String) -> [Bool]? {
        let table: [Character: String] = [
            "0": "nnnwwnwnn", "1": "wnnwnnnnw", "2": "nnwwnnnnw", "3": "wnwwnnnnn", "4": "nnnwwnnnw", "5": "wnnwwnnnn",
            "6": "nnwwwnnnn", "7": "nnnwnnwnw", "8": "wnnwnnwnn", "9": "nnwwnnwnn", "A": "wnnnnwnnw", "B": "nnwnnwnnw",
            "C": "wnwnnwnnn", "D": "nnnnwwnnw", "E": "wnnnwwnnn", "F": "nnwnwwnnn", "G": "nnnnnwwnw", "H": "wnnnnwwnn",
            "I": "nnwnnwwnn", "J": "nnnnwwwnn", "K": "wnnnnnnww", "L": "nnwnnnnww", "M": "wnwnnnnwn", "N": "nnnnwnnww",
            "O": "wnnnwnnwn", "P": "nnwnwnnwn", "Q": "nnnnnnwww", "R": "wnnnnnwwn", "S": "nnwnnnwwn", "T": "nnnnwnwwn",
            "U": "wwnnnnnnw", "V": "nwwnnnnnw", "W": "wwwnnnnnn", "X": "nwnnwnnnw", "Y": "wwnnwnnnn", "Z": "nwwnwnnnn",
            "-": "nwnnnnwnw", ".": "wwnnnnwnn", " ": "nwwnnnwnn", "*": "nwnnwnwnn", "$": "nwnwnwnnn", "/": "nwnwnnnwn",
            "+": "nwnnnwnwn", "%": "nnnwnwnwn",
        ]
        let text = message.uppercased()
        guard !text.isEmpty, !text.contains("*") else { return nil }
        var widths: [Int] = []
        for ch in "*" + text + "*" {
            guard let pattern = table[ch] else { return nil }
            widths.append(contentsOf: pattern.map { $0 == "w" ? 3 : 1 })
            widths.append(1)   // inter-character gap
        }
        widths.removeLast()
        return bars(fromWidths: widths)
    }

    static func itfModules(_ message: String) -> (bits: [Bool], digits: String)? {
        var digits = message.compactMap { $0.wholeNumberValue }
        guard !digits.isEmpty, digits.count == message.count else { return nil }
        if digits.count % 2 == 1 { digits.insert(0, at: 0) }
        let table = ["nnwwn", "wnnnw", "nwnnw", "wwnnn", "nnwnw", "wnwnn", "nwwnn", "nnnww", "wnnwn", "nwnwn"]
        var widths = [1, 1, 1, 1]
        for i in stride(from: 0, to: digits.count, by: 2) {
            let a = Array(table[digits[i]]), b = Array(table[digits[i + 1]])
            for k in 0..<5 {
                widths.append(a[k] == "w" ? 3 : 1)
                widths.append(b[k] == "w" ? 3 : 1)
            }
        }
        widths.append(contentsOf: [3, 1, 1])
        return (bars(fromWidths: widths), digits.map(String.init).joined())
    }

    static func codabarModules(_ message: String) -> [Bool]? {
        let table: [Character: String] = [
            "0": "0000011", "1": "0000110", "2": "0001001", "3": "1100000", "4": "0010010", "5": "1000010",
            "6": "0100001", "7": "0100100", "8": "0110000", "9": "1001000", "-": "0001100", "$": "0011000",
            ":": "1000101", "/": "1010001", ".": "1010100", "+": "0010101",
            "A": "0011010", "B": "0101001", "C": "0001011", "D": "0001110",
        ]
        var text = message.uppercased()
        guard !text.isEmpty else { return nil }
        if !("ABCD".contains(text.first!) && "ABCD".contains(text.last!) && text.count >= 2) { text = "A" + text + "A" }
        var widths: [Int] = []
        for ch in text {
            guard let pattern = table[ch] else { return nil }
            widths.append(contentsOf: pattern.map { $0 == "1" ? 3 : 1 })
            widths.append(1)
        }
        widths.removeLast()
        return bars(fromWidths: widths)
    }

    /// Module pattern and human-readable caption for any supported 1D symbology.
    static func barcodeModules(_ kind: BarcodeKind, _ text: String) -> (bits: [Bool], caption: String)? {
        switch kind {
        case .code128: return code128Modules(text).map { ($0, text) }
        case .code39: return code39Modules(text).map { ($0, text.uppercased()) }
        case .ean13: return ean13Modules(text).map { ($0.bits, $0.digits) }
        case .ean8: return ean8Modules(text).map { ($0.bits, $0.digits) }
        case .upca:
            let digits = text.filter(\.isNumber)
            guard digits.count == 11 || digits.count == 12, let r = ean13Modules("0" + digits) else { return nil }
            return (r.bits, String(r.digits.dropFirst()))
        case .itf: return itfModules(text).map { ($0.bits, $0.digits) }
        case .codabar: return codabarModules(text).map { ($0, text.uppercased()) }
        }
    }

    private static func drawBarcode(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        let encoded = barcodeModules(el.barcode, el.text)
        let bits = encoded?.bits
        let caption = encoded?.caption ?? el.text
        guard let bars = bits, !bars.isEmpty else {
            drawPlaceholder(tr("Ugyldig kode"), rect, ctx)
            return
        }
        let captionH: CGFloat = el.showBarcodeText ? min(rect.height * 0.28, 3.2) : 0
        // Snap the module width to whole printer dots so the bars stay crisp.
        let quiet = 4
        let dots = max(1, Int(rect.width * dotsPerMM) / (bars.count + 2 * quiet))
        let module = CGFloat(dots) / dotsPerMM
        let total = module * CGFloat(bars.count)
        let x0 = rect.midX - total / 2
        ctx.setFillColor(gray: 0, alpha: 1)
        var i = 0
        while i < bars.count {
            if bars[i] {
                var j = i
                while j < bars.count && bars[j] { j += 1 }
                ctx.fill(CGRect(x: x0 + CGFloat(i) * module, y: rect.minY, width: CGFloat(j - i) * module, height: rect.height - captionH))
                i = j
            } else { i += 1 }
        }
        if el.showBarcodeText {
            var t = el
            t.inverted = false; t.bold = false; t.align = .center
            let s = NSAttributedString(string: caption, attributes: attributes(t, size: captionH * 0.8))
            s.draw(with: CGRect(x: rect.minX, y: rect.maxY - captionH, width: rect.width, height: captionH + 1), options: drawOptions)
        }
    }

    private static func drawQR(_ el: LabelElement, _ rect: CGRect, _ ctx: CGContext) {
        guard let data = el.text.data(using: .utf8), !data.isEmpty,
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            drawPlaceholder("QR", rect, ctx)
            return
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = filter.outputImage, let m = modules(of: out) else { return }
        let side = min(rect.width, rect.height)
        let dots = max(1, Int(side * dotsPerMM) / m.w)
        let module = CGFloat(dots) / dotsPerMM
        let x0 = rect.midX - module * CGFloat(m.w) / 2, y0 = rect.midY - module * CGFloat(m.h) / 2
        ctx.setFillColor(gray: 0, alpha: 1)
        for y in 0..<m.h {
            for x in 0..<m.w where m.bits[y * m.w + x] {
                ctx.fill(CGRect(x: x0 + CGFloat(x) * module, y: y0 + CGFloat(y) * module,
                                width: module + 0.001, height: module + 0.001))
            }
        }
    }

    private static func drawPlaceholder(_ label: String, _ rect: CGRect, _ ctx: CGContext) {
        ctx.setStrokeColor(gray: 0.4, alpha: 1)
        ctx.setLineWidth(0.2)
        ctx.setLineDash(phase: 0, lengths: [1, 1])
        ctx.stroke(rect)
        ctx.setLineDash(phase: 0, lengths: [])
        let s = NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 2.5), .foregroundColor: NSColor.gray])
        s.draw(at: CGPoint(x: rect.minX + 1, y: rect.minY + 1))
    }
}
