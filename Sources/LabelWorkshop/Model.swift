import Foundation
import CoreGraphics

enum LabelShape: String, Codable, CaseIterable {
    case rectangle, round
}

/// Media type byte sent to the printer (1F 11 n).
enum MediaType: UInt8, Codable, CaseIterable, Identifiable {
    case gap = 0x0a
    case continuous = 0x0b
    case blackMark = 0x26

    var id: UInt8 { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .gap: return "Etiketter med mellomrom"
        case .continuous: return "Kontinuerlig rull (0x0B)"
        case .blackMark: return "Svart merke (0x26)"
        }
    }
    var displayName: String { tr(nameKey) }
}

/// A label printer the app can drive. Only the M110 exists for now: add an entry to `all` for another
/// model and it shows up in the printer menu of the Print tab.
struct PrinterModel: Identifiable, Hashable {
    let id: String
    let name: String
    /// Dots per millimetre (8 = 203 dpi).
    let dotsPerMM: Int
    /// Dots across the print head.
    let headDots: Int
    /// Widest content that is safe to print, in millimetres (a little inside the head).
    let printableWidthMM: Double
    /// Parts of Bluetooth and USB device names that give the printer away (upper case).
    let nameHints: [String]

    var headWidthMM: Double { Double(headDots) / Double(dotsPerMM) }
    var dpi: Int { Int((Double(dotsPerMM) * 25.4).rounded()) }

    static let m110 = PrinterModel(id: "phomemo-m110", name: "Phomemo M110", dotsPerMM: 8, headDots: 384,
                                   printableWidthMM: 47, nameHints: ["M110", "PHOMEMO"])
    static let all: [PrinterModel] = [m110]
    static func named(_ id: String?) -> PrinterModel { all.first { $0.id == id } ?? m110 }
    /// The model chosen in the Print tab; rendering and the head geometry follow it.
    static var current: PrinterModel = .m110
}

struct LabelSize: Codable, Hashable, Identifiable {
    var name: String
    /// Size of the design in millimetres, the way the label is read.
    var widthMM: Double
    var heightMM: Double
    var shape: LabelShape
    var media: MediaType = .gap
    /// `true` when the design is printed turned a quarter turn: the paper in the printer is then
    /// `heightMM` wide (across the print head) and `widthMM` long (feed direction). Only ever `true`
    /// or absent, so files written before this property existed compare equal to new ones.
    var rotatedOnPaper: Bool? = nil
    /// Width of the backing sheet that surrounds the label on every side, for die-cut labels that are
    /// smaller than the sheet they sit on (the shop's "Ø 50 mm" is a 48 mm circle on a 50 mm sheet).
    /// The printer positions the sheet, not the label. Absent for labels that fill their sheet.
    var sheetMarginMM: Double? = nil
    var sheetMargin: Double { sheetMarginMM ?? 0 }
    private var marginSuffix: String { sheetMargin > 0 ? "-m\(sheetMargin)" : "" }

    var id: String { "\(shape.rawValue)-\(widthMM)x\(heightMM)-\(media.rawValue)" + (isRotated ? "-r" : "") + marginSuffix }

    /// Two sizes are the same when they measure the same; the stored name (written in the interface
    /// language of the day) does not count.
    static func == (a: LabelSize, b: LabelSize) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var isRotated: Bool { rotatedOnPaper == true }
    /// Width of the physical label across the print head.
    var paperWidthMM: Double { isRotated ? heightMM : widthMM }
    /// Length of the physical label in the feed direction.
    var paperHeightMM: Double { isRotated ? widthMM : heightMM }
    /// Round and square labels look the same both ways.
    var canRotate: Bool { shape != .round && abs(widthMM - heightMM) > 0.01 }

    /// The physical label as it lies in the printer (never rotated).
    var paper: LabelSize {
        guard isRotated else { return self }
        return LabelSize.make(shape: shape, paperWidth: heightMM, paperHeight: widthMM, rotated: false, media: media, sheetMargin: sheetMargin)
    }

    /// Same paper, with the design upright (`false`) or turned a quarter turn (`true`).
    func rotated(_ on: Bool) -> LabelSize {
        LabelSize.make(shape: shape, paperWidth: paperWidthMM, paperHeight: paperHeightMM, rotated: on, media: media, sheetMargin: sheetMargin)
    }

    /// Builds a size from the paper in the printer and the orientation of the design on it.
    static func make(shape: LabelShape, paperWidth: Double, paperHeight: Double, rotated: Bool = false, media: MediaType = .gap,
                     sheetMargin: Double = 0) -> LabelSize {
        let height = shape == .round ? paperWidth : paperHeight
        var size = LabelSize(name: "", widthMM: paperWidth, heightMM: height, shape: shape, media: media)
        if sheetMargin > 0 { size.sheetMarginMM = sheetMargin }
        if rotated && size.canRotate {
            size.widthMM = height
            size.heightMM = paperWidth
            size.rotatedOnPaper = true
        }
        size.name = size.standardName
        return size
    }

    private static func number(_ value: Double) -> String { String(format: "%g", (value * 100).rounded() / 100) }

    /// "40 × 60" for the design, without unit.
    var dimensionText: String {
        shape == .round ? "Ø \(Self.number(nominalDiameterMM))" : "\(Self.number(widthMM)) × \(Self.number(heightMM))"
    }
    /// Diameter a round label goes by: the size it is sold as, which is the sheet when the label sits
    /// on a larger one. Everything shown to the user says this; the drawing uses `widthMM`.
    var nominalDiameterMM: Double { widthMM + 2 * sheetMargin }
    /// "40 × 60" for the paper in the printer (width across the head first).
    var paperDimensionText: String {
        shape == .round ? "Ø \(Self.number(nominalDiameterMM))" : "\(Self.number(paperWidthMM)) × \(Self.number(paperHeightMM))"
    }
    /// True for the 30 × 45 mm cable label the shop sells.
    var isCableLabel: Bool { shape == .rectangle && paperWidthMM == 30 && paperHeightMM == 45 }

    /// "Ø 40 mm" or "60 × 40 mm": the dimensions of the design, as shown on the third tab.
    var shortName: String { dimensionText + " mm" }

    /// Identifies the paper in the printer, whichever way the design is turned on it.
    var paperKey: String { "\(shape.rawValue)-\(paperWidthMM)x\(paperHeightMM)-\(media.rawValue)" + marginSuffix }
    func samePaper(as other: LabelSize) -> Bool { paperKey == other.paperKey }

    /// Name in the interface language, e.g. "Round Ø 40 mm" or "60 × 40 mm".
    var standardName: String {
        if media == .continuous { return trf("Kontinuerlig %lld mm (lengde %lld mm)", Int(paperWidthMM), Int(paperHeightMM)) }
        // A label on a larger sheet goes by the size it is sold as (the sheet).
        if shape == .round { return trf("Rund Ø %lld mm", Int(nominalDiameterMM.rounded())) }
        let base = dimensionText + " mm"
        return isCableLabel ? "\(base) – \(tr("kabeletikett"))" : base
    }

    var outline: CGPath {
        let rect = CGRect(x: 0, y: 0, width: widthMM, height: heightMM)
        switch shape {
        case .round: return CGPath(ellipseIn: rect, transform: nil)
        case .rectangle:
            let r = min(1.5, min(widthMM, heightMM) / 4)
            return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        }
    }

    /// The M110's print head is 48 mm wide, so wider paper keeps its content inside about 47 mm.
    static var maxPrintWidthMM: Double { PrinterModel.current.printableWidthMM }

    /// Part of the design the print head can reach, in design coordinates.
    var printableRect: CGRect {
        let inset = max(0, (paperWidthMM - Self.maxPrintWidthMM) / 2)
        return isRotated
            ? CGRect(x: 0, y: inset, width: widthMM, height: heightMM - 2 * inset)
            : CGRect(x: inset, y: 0, width: widthMM - 2 * inset, height: heightMM)
    }
}

/// The label sizes the shop sells for the M110. Anything else is entered as custom dimensions.
enum LabelCatalog {
    private static func rect(_ w: Double, _ h: Double) -> LabelSize {
        LabelSize.make(shape: .rectangle, paperWidth: w, paperHeight: h)
    }
    private static func round(_ d: Double) -> LabelSize {
        LabelSize.make(shape: .round, paperWidth: d, paperHeight: d)
    }

    /// Sold as "Ø 50 mm": a 50 × 50 mm sheet with a 48 mm circle cut in it (measured on a ruler print).
    static let round50 = LabelSize.make(shape: .round, paperWidth: 48, paperHeight: 48, sheetMargin: 1)
    /// True for the size that stood for the Ø 50 mm labels before their real diameter was known.
    static func isLegacyRound50(_ size: LabelSize) -> Bool {
        size.shape == .round && size.widthMM == 50 && size.sheetMargin == 0 && size.media == .gap
    }
    /// Label used for new documents and when no size is given.
    static let standard = round(40)

    static let all: [LabelSize] = [
        standard, round50, rect(40, 30), rect(50, 30), rect(50, 50), rect(40, 60), rect(50, 70), rect(30, 45),
    ]

    /// Smallest and largest paper the custom entry accepts (mm).
    static let customWidthRange = 10.0...60.0
    static let customHeightRange = 10.0...300.0

    /// The shop size with the same paper, whatever the orientation of the design.
    static func shopSize(matching size: LabelSize) -> LabelSize? {
        all.first { $0.shape == size.shape && $0.paperWidthMM == size.paperWidthMM && $0.paperHeightMM == size.paperHeightMM && $0.sheetMargin == size.sheetMargin && size.media == .gap }
    }
}

enum ElementKind: String, Codable {
    case text, arcText, image, barcode, qr, shape, icon, table
}

enum BorderStyle: String, Codable, CaseIterable, Identifiable {
    case solid, dashed, dotted, double
    var id: String { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .solid: return "Hel"
        case .dashed: return "Stiplet"
        case .dotted: return "Prikket"
        case .double: return "Dobbel"
        }
    }
    var displayName: String { tr(nameKey) }
}

enum ShapeKind: String, Codable, CaseIterable, Identifiable {
    case rectangle, roundedRectangle, ellipse, line
    var id: String { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .rectangle: return "Rektangel"
        case .roundedRectangle: return "Avrundet rektangel"
        case .ellipse: return "Ellipse"
        case .line: return "Linje"
        }
    }
    var displayName: String { tr(nameKey) }
}

enum TextAlign: String, Codable, CaseIterable, Identifiable {
    case left, center, right
    var id: String { rawValue }
}

enum BarcodeKind: String, Codable, CaseIterable, Identifiable {
    case code128, code39, ean13, ean8, upca, itf, codabar
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .code128: return "Code 128"
        case .code39: return "Code 39"
        case .ean13: return "EAN-13"
        case .ean8: return "EAN-8"
        case .upca: return "UPC-A"
        case .itf: return tr("ITF (2 av 5)")
        case .codabar: return "Codabar"
        }
    }
}

struct LabelElement: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ElementKind
    /// Frame in millimetres, origin top-left of the label.
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var rotation: Double = 0

    // Text / arc text / barcode payload
    var text: String = ""
    var fontName: String = "Avenir Next"
    /// Font size in millimetres (em height).
    var fontSize: Double = 5
    var bold: Bool = true
    var italic: Bool = false
    var align: TextAlign = .center
    var autoFit: Bool = true
    /// White ink instead of black (text, icon, shape).
    var inverted: Bool = false
    var flipH: Bool = false
    var flipV: Bool = false
    /// Locked elements can be selected but not moved or resized on the canvas.
    var locked: Bool = false
    /// Filled background (text) or filled interior (shape).
    var filled: Bool = false
    /// Arc text runs along the bottom of the circle instead of the top.
    var arcBottom: Bool = false
    var underline: Bool = false
    /// Extra space between lines / characters in millimetres.
    var lineSpacing: Double = 0
    var letterSpacing: Double = 0

    // Image
    var imageData: Data? = nil
    var dither: Bool = true
    var threshold: Double = 0.5

    // Barcode
    var barcode: BarcodeKind = .code128
    var showBarcodeText: Bool = true

    // Shape
    var shape: ShapeKind = .rectangle
    var lineWidth: Double = 0.5
    var cornerRadius: Double = 2
    var borderStyle: BorderStyle = .solid

    // Table (cells stored row by row)
    var rows: Int = 2
    var columns: Int = 2
    var cells: [String] = []

    // Icon ("spice:<id>" or "sf:<symbol name>")
    var iconID: String = ""

    /// Marks the shape that is the label's frame (one per label, chosen in the Design tab).
    var isFrame: Bool = false

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var center: CGPoint { CGPoint(x: x + width / 2, y: y + height / 2) }

    /// Norwegian name of the element kind, used as the localization key.
    static func nameKey(for kind: ElementKind) -> String {
        switch kind {
        case .text: return "Tekst"
        case .arcText: return "Buet tekst"
        case .image: return "Bilde"
        case .barcode: return "Strekkode"
        case .qr: return "QR-kode"
        case .shape: return "Form"
        case .icon: return "Ikon"
        case .table: return "Tabell"
        }
    }
    var displayName: String {
        if isFrame { return tr("Ramme") }
        return kind == .shape ? shape.displayName : tr(Self.nameKey(for: kind))
    }
}

/// The built-in spice label a design was made from, with the look it was drawn in. Designs that
/// carry it can be redrawn in another style or label language from the Design tab.
struct SpiceSource: Codable, Equatable {
    /// `Spice.id` of the built-in spice.
    var spice: String
    /// The user's own text for the label; nil prints the built-in name.
    var name: String? = nil
    var style: SpiceStyle
    var language: SpiceLanguage
}

struct LabelDocument: Codable, Equatable {
    var title: String = tr("Uten navn")
    /// Every label has its own dimensions.
    var size: LabelSize
    var elements: [LabelElement] = []
    /// Set on labels that come from a built-in spice; free designs have none.
    var source: SpiceSource? = nil
    /// Style and label language the user has marked a free design or template with, for the filter in
    /// the Print tab. They do not change how the label is drawn. Nil = not set: matches every filter.
    var styleTag: SpiceStyle? = nil
    var languageTag: SpiceLanguage? = nil

    /// The label's style as the filter sees it: that of the spice layout, else the user's own mark.
    var lookStyle: SpiceStyle? { source?.style ?? styleTag }
    var lookLanguage: SpiceLanguage? { source?.language ?? languageTag }

    /// True when the other document shows the same thing (element identifiers aside).
    func sameDesign(as other: LabelDocument) -> Bool {
        func plain(_ elements: [LabelElement]) -> [LabelElement] {
            let fixed = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
            return elements.map { var el = $0; el.id = fixed; return el }
        }
        return size == other.size && plain(elements) == plain(other.elements)
    }

    /// Every element property with its default value, as JSON.
    private static let elementDefaults: [String: Any] = {
        let template = LabelElement(kind: .text, x: 0, y: 0, width: 1, height: 1)
        return ((try? JSONSerialization.jsonObject(with: JSONEncoder().encode(template))) as? [String: Any]) ?? [:]
    }()

    /// Fills in element properties that older files do not have yet.
    static func upgrade(_ root: [String: Any]) -> [String: Any] {
        var root = root
        if let elements = root["elements"] as? [[String: Any]] {
            root["elements"] = elements.map { elementDefaults.merging($0) { _, new in new } }
        }
        return root
    }

    /// Decodes a document, filling in properties that older files do not have yet.
    static func load(_ data: Data) throws -> LabelDocument {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try JSONDecoder().decode(LabelDocument.self, from: JSONSerialization.data(withJSONObject: upgrade(root)))
    }

    // MARK: Frame

    /// Index of the label's frame: the element marked as frame, or (in documents made before the
    /// mark existed) an unfilled outline centred on the label that spans most of it.
    var frameIndex: Int? {
        if let marked = elements.firstIndex(where: { $0.isFrame }) { return marked }
        let box = size.printableRect
        return elements.firstIndex { el in
            el.kind == .shape && el.shape != .line && !el.filled && !el.inverted && abs(el.rotation) < 0.01
                && abs(el.center.x - size.widthMM / 2) < 1.5 && abs(el.center.y - size.heightMM / 2) < 1.5
                && el.width >= box.width * 0.8 && el.height >= box.height * 0.8
        }
    }

    /// Style of the frame, nil when the label has none.
    var frameStyle: BorderStyle? { frameIndex.map { elements[$0].borderStyle } }

    /// Sets the one frame of the label; nil removes it. An existing frame keeps its place and line width.
    mutating func setFrame(_ style: BorderStyle?) {
        guard let style else {
            while let index = frameIndex { elements.remove(at: index) }
            return
        }
        if let index = frameIndex {
            elements[index].borderStyle = style
            elements[index].isFrame = true
            // Only one frame: drop any other element marked as one.
            let keep = elements[index].id
            elements.removeAll { $0.isFrame && $0.id != keep }
            return
        }
        let box = size.printableRect
        var el = LabelElement(kind: .shape, x: box.minX + 1, y: box.minY + 1, width: box.width - 2, height: box.height - 2)
        if size.shape == .round {
            let side = min(box.width, box.height) - 2
            el = LabelElement(kind: .shape, x: (size.widthMM - side) / 2, y: (size.heightMM - side) / 2, width: side, height: side)
        }
        el.shape = size.shape == .round ? .ellipse : .roundedRectangle
        el.borderStyle = style
        el.lineWidth = 0.4
        el.isFrame = true
        elements.insert(el, at: 0)
    }

    // MARK: Size

    /// The same design on another label size. The content keeps how much of the label it fills and where
    /// it sits in the free space, so going to another size and back gives the same design again
    /// (turning between portrait and landscape must not shrink it a little every time).
    /// The frame follows the edge of the new label at the distance it had.
    func scaled(to newSize: LabelSize) -> LabelDocument {
        guard newSize != size else { return self }
        var doc = self
        let old = size.printableRect, new = newSize.printableRect
        let frame = frameIndex
        let content = elements.indices.filter { $0 != frame }.map { elements[$0].frame }
            .reduce(CGRect.null) { $0.union($1) }
        var scale: CGFloat = 1
        var from = CGPoint(x: old.midX, y: old.midY), to = CGPoint(x: new.midX, y: new.midY)
        if !content.isNull, content.width > 0.01, content.height > 0.01 {
            // Share of the old label the content fills along its tightest side; the same share of the new one.
            let fill = max(content.width / max(old.width, 1), content.height / max(old.height, 1))
            scale = fill * min(new.width / content.width, new.height / content.height)
            // Where the content sits in the room it has left: -0.5 … 0.5 of the free space on each axis.
            func relative(_ mid: CGFloat, _ boxMid: CGFloat, _ free: CGFloat) -> CGFloat {
                abs(free) > 0.01 ? (mid - boxMid) / free : 0
            }
            let rx = relative(content.midX, old.midX, old.width - content.width)
            let ry = relative(content.midY, old.midY, old.height - content.height)
            from = CGPoint(x: content.midX, y: content.midY)
            to = CGPoint(x: new.midX + rx * (new.width - content.width * scale),
                         y: new.midY + ry * (new.height - content.height * scale))
        }
        for i in doc.elements.indices {
            var el = doc.elements[i]
            if i == frame {
                let inset = max(0, min(el.x - old.minX, el.y - old.minY))
                if newSize.shape == .round {
                    let side = max(1, min(new.width, new.height) - 2 * inset)
                    el.x = newSize.widthMM / 2 - side / 2
                    el.y = newSize.heightMM / 2 - side / 2
                    el.width = side
                    el.height = side
                    el.shape = .ellipse
                } else {
                    el.x = new.minX + inset
                    el.y = new.minY + inset
                    el.width = max(1, new.width - 2 * inset)
                    el.height = max(1, new.height - 2 * inset)
                    if size.shape == .round, el.shape == .ellipse { el.shape = .roundedRectangle }
                }
                doc.elements[i] = el
                continue
            }
            let cx = (el.center.x - from.x) * scale + to.x
            let cy = (el.center.y - from.y) * scale + to.y
            el.width *= scale
            el.height *= scale
            el.fontSize *= scale
            el.lineSpacing *= scale
            el.letterSpacing *= scale
            el.cornerRadius *= scale
            el.lineWidth = max(0.125, el.lineWidth * scale)
            el.x = cx - el.width / 2
            el.y = cy - el.height / 2
            doc.elements[i] = el
        }
        doc.size = newSize
        return doc
    }

    /// True when any text payload contains the given {{placeholder}}.
    func uses(_ key: String) -> Bool {
        let needle = "{{\(key)}}"
        return elements.contains { $0.text.lowercased().contains(needle) || $0.cells.contains { $0.lowercased().contains(needle) } }
    }
}

/// Values substituted into {{placeholders}} at render time (serial number, date, data columns).
enum Placeholders {
    /// The labels are Norwegian localization keys; show them through `tr`.
    static let builtIn: [(key: String, label: String)] = [
        ("nr", "Serienummer"), ("dato", "Dato (31.12.2026)"), ("dato-kort", "Dato (31.12.26)"),
        ("iso", "Dato (2026-12-31)"), ("dato+30", "Holdbar til (i dag + 30 dager)"), ("tid", "Klokkeslett"), ("uke", "Ukenummer"),
    ]

    private static func format(_ pattern: String, _ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nb_NO")
        f.dateFormat = pattern
        return f.string(from: date)
    }

    static func standard(serial: String = "1", date: Date = Date()) -> [String: String] {
        ["nr": serial, "dato": format("dd.MM.yyyy", date), "dato-kort": format("dd.MM.yy", date),
         "iso": format("yyyy-MM-dd", date), "tid": format("HH:mm", date), "uke": format("w", date)]
    }

    static func resolve(_ text: String, _ values: [String: String]) -> String {
        guard text.contains("{{") else { return text }
        var out = text
        // Date offset in days, e.g. {{dato+30}} for a best-before date.
        let patterns = ["dato": "dd.MM.yyyy", "dato-kort": "dd.MM.yy", "iso": "yyyy-MM-dd"]
        if let regex = try? NSRegularExpression(pattern: "\\{\\{(dato-kort|dato|iso)([+-]\\d{1,4})\\}\\}", options: .caseInsensitive) {
            let ns = out as NSString
            for match in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
                let key = ns.substring(with: match.range(at: 1)).lowercased()
                let days = Int(ns.substring(with: match.range(at: 2))) ?? 0
                let date = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
                out = (out as NSString).replacingCharacters(in: match.range, with: format(patterns[key] ?? "dd.MM.yyyy", date))
            }
        }
        for (key, value) in values {
            out = out.replacingOccurrences(of: "{{\(key)}}", with: value, options: .caseInsensitive)
        }
        return out
    }
}

/// Where the label roll sits under the 48 mm print head.
enum HeadAlignment: String, Codable, CaseIterable, Identifiable {
    case left, center, right
    var id: String { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .left: return "Venstre"
        case .center: return "Midten"
        case .right: return "Høyre"
        }
    }
    var displayName: String { tr(nameKey) }
}

struct PrintSettings: Codable, Equatable {
    /// The M110 holds the roll against its right-hand guide, whatever the label width.
    var alignment: HeadAlignment = .right
    /// 1...15
    var density: Int = 10
    /// 1...5
    var speed: Int = 3
    /// Extra horizontal shift in mm on top of the built-in calibration (positive = right).
    var xOffsetMM: Double = 0
    /// Extra vertical shift in mm on top of the built-in calibration (positive = down).
    var yOffsetMM: Double = 0
    /// Adds the built-in M110 calibration, so that 0/0 means "centred on the label".
    var applyBaseline: Bool = true

    /// Bumped when the meaning of the stored calibration changes; older settings are reset on load.
    var calibrationVersion: Int = 2
    /// Fine adjustment per label size ("round-40.0x40.0" → [x, y] in mm); other sizes use xOffsetMM/yOffsetMM.
    var sizeOffsets: [String: [Double]] = [:]
    /// Label type last used with each paper ("round-40.0x40.0" → transparent), so that changing roll
    /// brings the right type back.
    var labelTypes: [String: Bool] = [:]
    mutating func rememberLabelType(for size: LabelSize) { labelTypes[Self.offsetKey(size)] = transparentLabels }
    mutating func recallLabelType(for size: LabelSize) {
        if let transparent = labelTypes[Self.offsetKey(size)] { transparentLabels = transparent }
    }

    /// Offsets belong to the paper in the printer, whichever way the design is turned on it.
    private static func offsetKey(_ size: LabelSize) -> String { "\(size.shape.rawValue)-\(size.paperWidthMM)x\(size.paperHeightMM)" }

    /// The user's own fine adjustment for a label size.
    func offset(for size: LabelSize) -> (x: Double, y: Double) {
        if let pair = sizeOffsets[Self.offsetKey(size)], pair.count == 2 { return (pair[0], pair[1]) }
        return (xOffsetMM, yOffsetMM)
    }
    mutating func setOffset(x: Double? = nil, y: Double? = nil, for size: LabelSize) {
        let old = offset(for: size)
        sizeOffsets[Self.offsetKey(size)] = [x ?? old.x, y ?? old.y]
    }

    /// Built-in calibration in mm, measured on an M110 (Q199, firmware 2.2.6): the label's right edge lies
    /// about 0.5 mm beyond the head (clear round 40 mm and white 40 × 30 mm labels), and the label starts
    /// 1 mm after the print start in mark mode and at the print start in gap mode (white 40 × 30 mm).
    /// 50 mm paper lies a little further right and wanders: on four prints of the Ø 50 mm labels the
    /// sheet's right edge lay between 48.5 and 49.2 mm. The value is their average. In gap mode the
    /// print starts at the top of the sheet. Only the right-hand roll position is calibrated.
    func baselineMM(for size: LabelSize) -> (x: Double, y: Double) {
        guard applyBaseline else { return (0, 0) }
        let wide = size.paperWidthMM + 2 * size.sheetMargin > PrinterModel.current.headWidthMM
        return (alignment == .right ? (wide ? 0.875 : 0.5) : 0, transparentLabels ? 1.0 : 0)
    }
    /// True when part of the paper lies outside the 48 mm print head.
    func headMisses(_ size: LabelSize) -> Bool {
        let left = labelLeftMM(for: size)
        return left < -1 || left + size.paperWidthMM > 49
    }
    /// Position of the paper's left edge in head coordinates (mm from the left end of the 48 mm head).
    func labelLeftMM(for size: LabelSize) -> Double {
        let head = PrinterModel.current.headWidthMM
        let base: Double
        switch alignment {
        case .left: base = size.sheetMargin
        case .center: base = (head - size.paperWidthMM) / 2
        case .right: base = head - size.paperWidthMM - size.sheetMargin
        }
        return base + totalOffset(for: size).x
    }
    /// A label that starts left of the head loses a strip there. The same width is left blank on the
    /// right, so that a design running to the edges stays centred on the label. Nil when the head
    /// reaches the label's left edge.
    func blankMarginMM(for size: LabelSize) -> Double? {
        let left = labelLeftMM(for: size)
        guard left < 0 else { return nil }
        return max(-left, left + size.paperWidthMM - PrinterModel.current.headWidthMM)
    }
    func totalOffset(for size: LabelSize) -> (x: Double, y: Double) {
        let own = offset(for: size)
        let base = baselineMM(for: size)
        // The print starts at the top of the sheet; the label begins one sheet margin further down.
        return (base.x + own.x, base.y + own.y + size.sheetMargin)
    }
    var rotate180: Bool = false
    /// Transparent die-cut labels have a printed mark on the liner; the gap sensor cannot see their
    /// edges, and in gap mode the M110 feeds every other job through without printing.
    var transparentLabels: Bool = true

    /// No calibration at all (the defaults above are calibrated on a real M110 with clear round 40 mm labels).
    static var neutral: PrintSettings {
        var s = PrintSettings()
        s.applyBaseline = false; s.transparentLabels = false; s.alignment = .center
        return s
    }
    /// Mirror the whole label (for sticking on the inside of glass).
    var mirror: Bool = false

    /// The dimensions last chosen in the Dimensions tab; new labels start with them. (Up to version 1.2
    /// this was the one paper shared by every label, hence the name of the stored key.)
    var paperSize: LabelSize? = nil
    var currentPaper: LabelSize { paperSize ?? LabelCatalog.standard }
    /// `PrinterModel.id` of the printer chosen in the Print tab.
    var printerModel: String = PrinterModel.m110.id
    /// Set while taking debug snapshots, so that nothing a debug run changes is stored.
    static var persistenceDisabled = false

    private static let key = "printSettings"
    static func load() -> PrintSettings {
        if let data = UserDefaults.standard.data(forKey: key),
           var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            // Fill in settings added in later versions.
            let defaults = ((try? JSONSerialization.jsonObject(with: JSONEncoder().encode(PrintSettings()))) as? [String: Any]) ?? [:]
            // Settings saved before the calibration was built in stored it as the offsets themselves.
            if dict["calibrationVersion"] == nil {
                dict["xOffsetMM"] = 0; dict["yOffsetMM"] = 0; dict["alignment"] = HeadAlignment.right.rawValue
            }
            dict = defaults.merging(dict) { _, saved in saved }
            // The roll cannot be moved in the printer: it always lies against the right-hand wall.
            // (The setting is no longer in the interface; only the command line can override it.)
            dict["alignment"] = HeadAlignment.right.rawValue
            if let merged = try? JSONSerialization.data(withJSONObject: dict),
               var value = try? JSONDecoder().decode(PrintSettings.self, from: merged) {
                if let paper = value.paperSize, LabelCatalog.isLegacyRound50(paper) {
                    value.paperSize = LabelCatalog.round50
                    if let type = value.labelTypes[offsetKey(paper)] { value.labelTypes[offsetKey(LabelCatalog.round50)] = type }
                }
                return value
            }
        }
        return PrintSettings()
    }
    func save() {
        guard !Self.persistenceDisabled else { return }
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: PrintSettings.key)
        }
    }
}
