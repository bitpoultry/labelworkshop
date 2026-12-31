import AppKit
import Vision

// MARK: - Tabular data (CSV / Excel) for batch printing

struct DataTable {
    var columns: [String] = []
    var rows: [[String: String]] = []

    static func load(_ url: URL) throws -> DataTable {
        let grid: [[String]]
        if url.pathExtension.lowercased() == "xlsx" {
            grid = try XLSXReader.read(url)
        } else {
            let data = try Data(contentsOf: url)
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            grid = parseCSV(text)
        }
        return DataTable(grid: grid)
    }

    init() {}

    init(grid: [[String]]) {
        let nonEmpty = grid.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let header = nonEmpty.first else { return }
        columns = header.enumerated().map { index, name in
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? "kolonne\(index + 1)" : trimmed
        }
        rows = nonEmpty.dropFirst().map { row in
            var dict: [String: String] = [:]
            for (i, column) in columns.enumerated() { dict[column] = i < row.count ? row[i] : "" }
            return dict
        }
    }

    static func parseCSV(_ text: String) -> [[String]] {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let delimiter: Character = [";", "\t", ","].max { a, b in
            firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count
        } ?? ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quoted {
                if ch == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(ch) }
            } else if ch == "\"" {
                quoted = true
            } else if ch == delimiter {
                row.append(field); field = ""
            } else if ch == "\n" || ch == "\r" {
                row.append(field); field = ""
                rows.append(row); row = []
            } else {
                field.append(ch)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

/// Minimal .xlsx reader: first worksheet, shared and inline strings, plain values.
enum XLSXReader {
    private static func unzip(_ url: URL, _ member: String) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, member]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 && !data.isEmpty ? data : nil
    }

    private final class SharedStrings: NSObject, XMLParserDelegate {
        var strings: [String] = []
        private var current = ""
        private var inText = false
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "si" { current = "" }
            inText = name == "t"
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { current += string } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "t" { inText = false }
            if name == "si" { strings.append(current) }
        }
    }

    private final class Sheet: NSObject, XMLParserDelegate {
        let shared: [String]
        var cells: [(row: Int, column: Int, value: String)] = []
        private var ref = "", type = "", value = "", capture = false
        init(shared: [String]) { self.shared = shared }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "c" { ref = attributes["r"] ?? ""; type = attributes["t"] ?? ""; value = "" }
            capture = name == "v" || name == "t"
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if capture { value += string } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "v" || name == "t" { capture = false }
            guard name == "c" else { return }
            let letters = ref.prefix { $0.isLetter }
            guard let row = Int(ref.dropFirst(letters.count)) else { return }
            let column = letters.uppercased().unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 }
            var text = value
            if type == "s", let index = Int(value), index < shared.count { text = shared[index] }
            // Show whole numbers without a trailing ".0".
            if type.isEmpty, let number = Double(text), number == number.rounded(), abs(number) < 1e15 { text = String(Int(number)) }
            cells.append((row - 1, column - 1, text))
        }
    }

    static func read(_ url: URL) throws -> [[String]] {
        let shared = SharedStrings()
        if let data = unzip(url, "xl/sharedStrings.xml") {
            let parser = XMLParser(data: data)
            parser.delegate = shared
            parser.parse()
        }
        guard let sheetData = unzip(url, "xl/worksheets/sheet1.xml") else {
            throw PrinterError.io(tr("Kunne ikke lese første ark i Excel-filen."))
        }
        let sheet = Sheet(shared: shared.strings)
        let parser = XMLParser(data: sheetData)
        parser.delegate = sheet
        parser.parse()
        let rowCount = (sheet.cells.map(\.row).max() ?? -1) + 1
        let columnCount = (sheet.cells.map(\.column).max() ?? -1) + 1
        var grid = [[String]](repeating: [String](repeating: "", count: columnCount), count: rowCount)
        for cell in sheet.cells where cell.row >= 0 && cell.column >= 0 { grid[cell.row][cell.column] = cell.value }
        return grid
    }
}

// MARK: - Print history and the labels saved by earlier versions

/// Folders with `.label` files. `Saved` was the library of earlier versions (now migrated into
/// `Library`, the files are left where they are); `History` remembers what was printed.
enum LabelLibrary {
    struct Entry: Identifiable {
        let url: URL
        let document: LabelDocument
        var id: String { url.path }
    }

    /// The app's folder in Application Support.
    static var baseFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LabelWorkshop", isDirectory: true)
    }

    private static func folder(_ name: String) -> URL {
        let base = baseFolder.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var savedFolder: URL { folder("Saved") }
    static var historyFolder: URL { folder("History") }

    static func entries(in folder: URL) -> [Entry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return files.filter { $0.pathExtension == "label" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                return da > db
            }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url), let doc = try? LabelDocument.load(data) else { return nil }
                return Entry(url: url, document: doc)
            }
    }

    static func write(_ doc: LabelDocument, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(doc).write(to: url)
    }

    private static func fileName(_ title: String) -> String {
        let cleaned = title.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == " " ? $0 : "_" }
        return String(cleaned).trimmingCharacters(in: .whitespaces).prefix(40) + "-" + String(UUID().uuidString.prefix(6))
    }

    /// Remembers what was printed; keeps the 30 most recent labels.
    static func addToHistory(_ docs: [LabelDocument]) {
        for doc in docs.prefix(30) {
            let existing = entries(in: historyFolder)
            existing.filter { $0.document == doc }.forEach { try? FileManager.default.removeItem(at: $0.url) }
            try? write(doc, to: historyFolder.appendingPathComponent(fileName(doc.title) + ".label"))
        }
        entries(in: historyFolder).dropFirst(30).forEach { try? FileManager.default.removeItem(at: $0.url) }
    }
}

// MARK: - General-purpose templates

struct LabelTemplate: Identifiable {
    struct Line {
        /// Norwegian text, used as the localization key; {{placeholders}} are the same in every language.
        let text: String
        var weight: Double = 1
        var bold: Bool = true
        var inverted: Bool = false
    }
    /// Norwegian name and category, used as localization keys.
    let name: String
    let category: String
    var displayName: String { tr(name) }
    var icon: String? = nil               // "sf:…" or "spice:…"
    var lines: [Line] = []
    var code: (kind: ElementKind, barcode: BarcodeKind, payload: String)? = nil
    var id: String { category + "/" + name }

    /// Lays the template out for any label size.
    func make(for size: LabelSize) -> LabelDocument {
        var doc = LabelDocument(title: displayName, size: size)
        let W = size.widthMM, H = size.heightMM
        let printable = size.printableRect
        var box: CGRect
        if size.shape == .round {
            let side = min(printable.width, printable.height) * 0.7
            box = CGRect(x: (W - side) / 2, y: (H - side) / 2, width: side, height: side)
        } else {
            let m = min(2, min(printable.width, printable.height) * 0.08)
            box = printable.insetBy(dx: m, dy: m)
        }
        if let icon {
            let wide = box.width > box.height * 1.6
            let side = wide ? min(box.height, box.width * 0.3) : min(box.width, box.height * 0.34)
            var el = LabelElement(kind: .icon, x: wide ? box.minX : box.midX - side / 2,
                                  y: wide ? box.midY - side / 2 : box.minY, width: side, height: side)
            el.iconID = icon
            doc.elements.append(el)
            if wide {
                box = CGRect(x: box.minX + side + 1, y: box.minY, width: box.width - side - 1, height: box.height)
            } else {
                box = CGRect(x: box.minX, y: box.minY + side + 0.5, width: box.width, height: box.height - side - 0.5)
            }
        }
        if let code {
            let share = lines.isEmpty ? 1.0 : 0.55
            let h = box.height * share
            var el: LabelElement
            if code.kind == .qr {
                let side = min(h, box.width)
                el = LabelElement(kind: .qr, x: box.midX - side / 2, y: box.maxY - side, width: side, height: side)
            } else {
                el = LabelElement(kind: .barcode, x: box.minX, y: box.maxY - h, width: box.width, height: h)
                el.barcode = code.barcode
            }
            el.text = tr(code.payload)
            doc.elements.append(el)
            box = CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height - el.height - 0.5)
        }
        let total = max(lines.reduce(0) { $0 + $1.weight }, 0.01)
        var y = box.minY
        for line in lines {
            let h = box.height * line.weight / total
            var el = LabelElement(kind: .text, x: box.minX, y: y + h * 0.04, width: box.width, height: h * 0.92)
            el.text = tr(line.text)
            el.fontName = SpiceTemplates.fontFamily
            el.fontSize = min(h * 0.75, 12)
            el.bold = line.bold
            el.inverted = line.inverted
            el.filled = line.inverted
            doc.elements.append(el)
            y += h
        }
        return doc
    }
}

enum TemplateLibrary {
    static let categories = ["Kjøkken", "Hjem", "Kontor", "Butikk", "Helse"]
    private typealias L = LabelTemplate.Line

    static let all: [LabelTemplate] = [
        LabelTemplate(name: "Fryser", category: "Kjøkken", icon: "sf:snowflake",
                      lines: [L(text: "Innhold", weight: 1.4), L(text: "Fryst {{dato}}", bold: false)]),
        LabelTemplate(name: "Best før", category: "Kjøkken", lines: [L(text: "BEST FØR", inverted: true), L(text: "{{dato}}", weight: 1.3)]),
        LabelTemplate(name: "Åpnet", category: "Kjøkken", lines: [L(text: "Åpnet", bold: false), L(text: "{{dato-kort}}", weight: 1.6)]),
        LabelTemplate(name: "Hjemmelaget", category: "Kjøkken", icon: "sf:heart.fill",
                      lines: [L(text: "Hjemmelaget", weight: 1.3), L(text: "{{dato}}", bold: false)]),
        LabelTemplate(name: "Syltetøy", category: "Kjøkken", icon: "spice:juniper",
                      lines: [L(text: "Jordbærsyltetøy", weight: 1.3), L(text: "{{iso}}", bold: false)]),
        LabelTemplate(name: "Matboks", category: "Kjøkken", icon: "sf:fork.knife", lines: [L(text: "Navn")]),
        LabelTemplate(name: "Oppbevaring", category: "Hjem", icon: "sf:shippingbox", lines: [L(text: "Innhold", weight: 1.4), L(text: "Rom / hylle", bold: false)]),
        LabelTemplate(name: "Tilhører", category: "Hjem", lines: [L(text: "Tilhører", bold: false), L(text: "Navn", weight: 1.6)]),
        LabelTemplate(name: "Gjeste-WiFi", category: "Hjem", lines: [L(text: "Gjeste-WiFi")],
                      code: (.qr, .code128, "WIFI:T:WPA;S:Nettverk;P:passord;;")),
        LabelTemplate(name: "Nøkkel", category: "Hjem", icon: "sf:key", lines: [L(text: "Bod")]),
        LabelTemplate(name: "Plante", category: "Hjem", icon: "sf:leaf", lines: [L(text: "Basilikum", weight: 1.3), L(text: "Sådd {{dato}}", bold: false)]),
        LabelTemplate(name: "Kabel", category: "Hjem", icon: "sf:bolt", lines: [L(text: "TV")]),
        LabelTemplate(name: "Navneskilt", category: "Kontor", lines: [L(text: "HEI, JEG HETER", weight: 0.7, inverted: true), L(text: "Navn", weight: 1.6)]),
        LabelTemplate(name: "Adresse", category: "Kontor", lines: [L(text: "Ola Nordmann"), L(text: "Storgata 1", bold: false), L(text: "0155 Oslo", bold: false)]),
        LabelTemplate(name: "Inventar", category: "Kontor", lines: [L(text: "Inventar")], code: (.barcode, .code128, "INV-{{nr}}")),
        LabelTemplate(name: "Perm", category: "Kontor", icon: "sf:book", lines: [L(text: "Regnskap", weight: 1.3), L(text: "2026", bold: false)]),
        LabelTemplate(name: "Lenke (QR)", category: "Kontor", code: (.qr, .code128, "https://example.com")),
        LabelTemplate(name: "Pris", category: "Butikk", lines: [L(text: "Produkt", bold: false), L(text: "kr 99,-", weight: 1.8)]),
        LabelTemplate(name: "Tilbud", category: "Butikk", lines: [L(text: "TILBUD", inverted: true), L(text: "kr 49,-", weight: 1.5)]),
        LabelTemplate(name: "Vare (EAN)", category: "Butikk", lines: [L(text: "Varenavn")], code: (.barcode, .ean13, "7038010000010")),
        LabelTemplate(name: "Takk", category: "Butikk", icon: "sf:heart.fill", lines: [L(text: "Takk for handelen!")]),
        LabelTemplate(name: "Forsiktig", category: "Butikk", icon: "sf:exclamationmark.triangle", lines: [L(text: "FORSIKTIG"), L(text: "Skjørt", bold: false)]),
        LabelTemplate(name: "Gave", category: "Butikk", icon: "sf:gift", lines: [L(text: "Til:", bold: false), L(text: "Fra:", bold: false)]),
        LabelTemplate(name: "Medisin", category: "Helse", icon: "sf:pills", lines: [L(text: "Navn", weight: 1.3), L(text: "1 tablett morgen", bold: false)]),
        LabelTemplate(name: "Allergi", category: "Helse", icon: "sf:exclamationmark.triangle", lines: [L(text: "ALLERGI", inverted: true), L(text: "Nøtter")]),
        LabelTemplate(name: "Førstehjelp", category: "Helse", icon: "sf:cross.case", lines: [L(text: "Førstehjelp")]),
    ]
}

// MARK: - Scan (barcode / text recognition from an image)

enum ImageScanner {
    struct Result {
        var codes: [(symbology: VNBarcodeSymbology, payload: String)] = []
        var text: String = ""
    }

    static func scan(_ image: CGImage) -> Result {
        var result = Result()
        let barcodes = VNDetectBarcodesRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["nb-NO", "en-US"]
        text.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([barcodes, text])
        for observation in barcodes.results ?? [] {
            if let payload = observation.payloadStringValue { result.codes.append((observation.symbology, payload)) }
        }
        result.text = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        return result
    }
}

// MARK: - PDF / image pages as printable labels

enum DocumentImporter {
    /// One PNG per PDF page (or per image file), ready to place on a label.
    static func pages(from url: URL, limit: Int = 50) -> [Data] {
        if url.pathExtension.lowercased() == "pdf", let pdf = CGPDFDocument(url as CFURL) {
            var out: [Data] = []
            for index in 1...max(1, min(pdf.numberOfPages, limit)) {
                guard let page = pdf.page(at: index) else { continue }
                let box = page.getBoxRect(.cropBox)
                let scale = 1400 / max(box.width, box.height, 1)
                let w = Int(box.width * scale), h = Int(box.height * scale)
                guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                        space: CGColorSpaceCreateDeviceRGB(),
                                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.scaleBy(x: scale, y: scale)
                ctx.translateBy(x: -box.minX, y: -box.minY)
                ctx.drawPDFPage(page)
                if let image = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                    out.append(png)
                }
            }
            return out
        }
        if let data = try? Data(contentsOf: url), NSImage(data: data) != nil { return [data] }
        return []
    }

    static func label(with imageData: Data, title: String, size: LabelSize) -> LabelDocument {
        var doc = LabelDocument(title: title, size: size)
        let box = size.printableRect
        var el = LabelElement(kind: .image, x: box.minX, y: box.minY, width: box.width, height: box.height)
        el.imageData = imageData
        doc.elements.append(el)
        return doc
    }
}
