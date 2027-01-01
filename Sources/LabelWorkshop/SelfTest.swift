import AppKit
import Vision

/// Offline checks that need no printer: barcodes are decoded back with Vision, data import,
/// document round-trip, the printer byte stream, rotated (landscape) printing, the frame choice, the
/// library model (variants, filter, print queue, upgrade of stored libraries) and the spice list are verified. Nothing is read from or written to the user's own data.
enum SelfTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : "  – \(detail)")")
        if !ok { failures += 1 }
    }

    /// Renders one element exactly as the printer would and enlarges it for the decoder.
    private static func printedImage(_ element: LabelElement, size: LabelSize) -> CGImage? {
        var doc = LabelDocument(size: size)
        doc.elements = [element]
        let bitmap = LabelRenderer.monoBitmap(for: doc, settings: PrintSettings.neutral)
        guard let small = bitmap.cgImage(),
              let ctx = CGContext(data: nil, width: small.width * 3, height: small.height * 3, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(small, in: CGRect(x: 0, y: 0, width: small.width * 3, height: small.height * 3))
        return ctx.makeImage()
    }

    static func run() -> Bool {
        let size = LabelSize(name: "test", widthMM: 48, heightMM: 30, shape: .rectangle)

        // 1. Barcodes survive rasterisation at 203 dpi.
        let cases: [(BarcodeKind, String, String)] = [
            (.code128, "LABEL-12345", "LABEL-12345"), (.code39, "M110-7", "M110-7"),
            (.ean13, "703801000001", "7038010000010"), (.ean8, "1234567", "12345670"),
            (.upca, "03600029145", "036000291452"), (.itf, "00012345678905", "00012345678905"), (.codabar, "A40156B", "A40156B"),
        ]
        for (kind, input, expected) in cases {
            var el = LabelElement(kind: .barcode, x: 2, y: 6, width: 44, height: 16)
            el.barcode = kind
            el.text = input
            el.showBarcodeText = false
            let decoded = printedImage(el, size: size).map { ImageScanner.scan($0).codes.map(\.payload) } ?? []
            // Vision reports UPC-A as EAN-13 with a leading zero.
            let ok = decoded.contains(expected) || decoded.contains("0" + expected) || decoded.contains { $0.replacingOccurrences(of: "*", with: "") == expected }
                || (kind == .codabar && decoded.contains { $0.uppercased().contains("40156") })
            check("barcode \(kind.displayName)", ok, "decoded \(decoded)")
        }
        var qr = LabelElement(kind: .qr, x: 12, y: 3, width: 24, height: 24)
        qr.text = "https://example.com/æøå?id={{nr}}"
        var qrDoc = LabelDocument(size: size)
        qrDoc.elements = [qr]
        let qrDecoded = printedImage(qr, size: size).map { ImageScanner.scan($0).codes.map(\.payload) } ?? []
        check("QR code with placeholder", qrDecoded.contains("https://example.com/æøå?id=1"), "decoded \(qrDecoded)")

        // 2. Text recognition (scan feature) reads a printed spice label.
        if let spice = SpiceLibrary.all.first(where: { $0.name == "Kanel" }),
           let image = LabelRenderer.image(for: SpiceTemplates.make(spice, size: LabelCatalog.round50, style: .classic, language: .norwegian), pxPerMM: 24) {
            let text = ImageScanner.scan(image).text
            check("OCR of spice label", text.lowercased().contains("kanel"), "read \"\(text)\"")
        }

        // 3. Every spice × style × label size renders some ink inside the printable area.
        var blank: [String] = []
        let allSizes = LabelCatalog.all + LabelCatalog.all.filter(\.canRotate).map { $0.rotated(true) }
        for labelSize in allSizes {
            for style in SpiceStyle.allCases {
                let spice = SpiceLibrary.all[(labelSize.id.count + style.rawValue.count) % SpiceLibrary.all.count]
                let bitmap = LabelRenderer.monoBitmap(for: SpiceTemplates.make(spice, size: labelSize, style: style, language: .both), settings: PrintSettings.neutral)
                // The raster is as long as the paper, whichever way the design is turned on it.
                if bitmap.blackDots < 150 || bitmap.height != Int(((labelSize.paperHeightMM + labelSize.sheetMargin) * 8).rounded()) { blank.append("\(labelSize.id)/\(style.rawValue)") }
            }
        }
        check("spice templates on the \(LabelCatalog.all.count) shop sizes, both orientations (\(allSizes.count) sizes)", LabelCatalog.all.count == 8 && blank.isEmpty, blank.joined(separator: ", "))
        let missingIcons = SpiceLibrary.all.filter { SpiceIcons.byID[$0.icon] == nil }.map(\.name)
        check("all \(SpiceLibrary.all.count) spices have an icon", missingIcons.isEmpty, missingIcons.joined(separator: ", "))
        var emptyTemplates: [String] = []
        for template in TemplateLibrary.all {
            for labelSize in [LabelCatalog.round50, LabelSize(name: "40x30", widthMM: 40, heightMM: 30, shape: .rectangle)] {
                if LabelRenderer.monoBitmap(for: template.make(for: labelSize), settings: PrintSettings.neutral).blackDots < 100 { emptyTemplates.append(template.name) }
            }
        }
        check("general templates render", emptyTemplates.isEmpty, emptyTemplates.joined(separator: ", "))

        // 4. Printer byte stream for a round 50 mm label (48 mm circle, 1 mm of sheet above it).
        let round = SpiceTemplates.make(SpiceLibrary.all[0], size: LabelCatalog.round50, style: .classic, language: .norwegian)
        let job = M110Protocol.job(for: round, settings: PrintSettings.neutral)
        let bytes = [UInt8](job.flattened)
        let expectedHeader: [UInt8] = [0x1b, 0x40, 0x1b, 0x4e, 0x0d, 0x03, 0x1b, 0x4e, 0x04, 0x0a, 0x1f, 0x11, 0x0a, 0x1d, 0x76, 0x30, 0x00, 48, 0, 0x88, 0x01]
        check("job header (init, speed, density, gap media, GS v 0, 48 bytes × 392 lines)", Array(bytes.prefix(21)) == expectedHeader)
        check("job length and footer", bytes.count == 21 + 48 * 392 + 8 && Array(bytes.suffix(8)) == [0x1f, 0xf0, 0x05, 0x00, 0x1f, 0xf0, 0x03, 0x00])
        // Status replies: longer replies must not swallow or misread the frame that follows them.
        let status = PrinterManager()
        status.parseStatus([0x1a, 0x07, 1, 2, 3, 0x1a, 0x04, 0xa2, 0x1a, 0x05, 0x99, 0x1a, 0x0f, 0x0c])
        check("status: firmware reply followed by other frames",
              status.firmware == "1.2.3" && status.battery == 5 && status.coverOpen && status.completions == 1,
              "\(status.firmware ?? "-") \(status.battery ?? -1) \(status.coverOpen) \(status.completions)")
        status.parseStatus([0x1a, 0x08] + [UInt8](repeating: 0x1a, count: 15) + [0x1a, 0x06, 0x88, 0x1a, 0x03, 0xa9, 0x1a, 0x05, 0x98])
        check("status: serial reply is skipped whole; paper out, too hot, cover closed",
              status.paperOut && status.overheated && !status.coverOpen && status.completions == 1)
        var continuous = round
        continuous.size = LabelSize(name: "c", widthMM: 30, heightMM: 50, shape: .rectangle, media: .continuous)
        check("continuous media byte", [UInt8](M110Protocol.job(for: continuous, settings: PrintSettings.neutral).header[3]) == [0x1f, 0x11, 0x0b])
        // Calibration offset moves the raster by whole dots.
        let base = LabelRenderer.monoBitmap(for: round, settings: PrintSettings.neutral)
        var shifted = PrintSettings.neutral
        shifted.xOffsetMM = 1
        let moved = LabelRenderer.monoBitmap(for: round, settings: shifted)
        var same = true
        for y in stride(from: 0, to: base.height, by: 7) { for x in 0..<(base.width - 8) where base.get(x, y) != moved.get(x + 8, y) { same = false } }
        check("x offset of 1 mm shifts raster 8 dots", same)

        // 5. Data import and placeholders.
        let csv = DataTable(grid: DataTable.parseCSV("navn;pris\n\"Kanel; malt\";29\nPepper;35\n"))
        check("CSV import", csv.columns == ["navn", "pris"] && csv.rows.count == 2 && csv.rows[0]["navn"] == "Kanel; malt")
        let inThirty = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
        check("date offset placeholder", Placeholders.resolve("Best før {{dato+30}}", Placeholders.standard()) == "Best før " + (Placeholders.standard(date: inThirty)["dato"] ?? ""))
        var mirrored = PrintSettings.neutral
        mirrored.mirror = true
        let flipped = LabelRenderer.monoBitmap(for: round, settings: mirrored)
        var isMirror = true
        for y in stride(from: 0, to: base.height, by: 5) { for x in 0..<base.width where base.get(x, y) != flipped.get(base.width - 1 - x, y) { isMirror = false } }
        check("mirror printing flips the raster", isMirror && base.blackDots > 0)
        check("placeholders", Placeholders.resolve("{{Navn}} kr {{pris}} #{{nr}}", Placeholders.standard(serial: "7").merging(csv.rows[1]) { _, r in r }) == "Pepper kr 35 #7")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("labelworkshop-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if let xlsx = makeXLSX(in: tmp), let table = try? DataTable.load(xlsx) {
            check("Excel import", table.columns == ["navn", "antall"] && table.rows.count == 2 && table.rows[1]["navn"] == "Timian" && table.rows[0]["antall"] == "3",
                  "\(table.columns) \(table.rows)")
        } else {
            check("Excel import", false, "could not build or read test workbook")
        }

        // 6. Documents survive save → load, including files written before newer properties existed.
        var doc = TemplateLibrary.all[0].make(for: LabelCatalog.round50)
        var table = LabelElement(kind: .table, x: 5, y: 5, width: 30, height: 10)
        table.cells = ["a", "b", "c", "d"]
        doc.elements.append(table)
        if let data = try? JSONEncoder().encode(doc), let back = try? LabelDocument.load(data) {
            check("document round-trip", back == doc)
        } else { check("document round-trip", false) }
        let legacy = #"{"title":"old","size":{"name":"x","widthMM":40,"heightMM":30,"shape":"rectangle","media":10},"elements":[{"kind":"text","x":1,"y":1,"width":10,"height":5,"text":"hei"}]}"#
        check("older file without new properties loads", (try? LabelDocument.load(Data(legacy.utf8)))?.elements.first?.text == "hei")

        landscapeChecks()
        frameChecks()
        libraryChecks(in: tmp)

        // 7. PDF page import.
        let pdfURL = tmp.appendingPathComponent("page.pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 120)
        if let ctx = CGContext(pdfURL as CFURL, mediaBox: &box, nil) {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 20, y: 20, width: 160, height: 80))
            ctx.endPDFPage()
            ctx.closePDF()
        }
        let pages = DocumentImporter.pages(from: pdfURL)
        let pdfInk = pages.first.map { LabelRenderer.monoBitmap(for: DocumentImporter.label(with: $0, title: "pdf", size: size), settings: PrintSettings.neutral).blackDots } ?? 0
        check("PDF page becomes a printable label", pages.count == 1 && pdfInk > 5000, "ink \(pdfInk)")

        // 8. English translations: the table loads and covers every string that comes from a table in the code.
        if let english = AppLanguage.englishTable() {
            let empty = english.filter { $0.value.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.key)
            let known = ["Skriv ut", "Utskriftskø", "Mål", "Skriv ut «%@»", "Ferdig – %lld etiketter sendt", "Uten navn"]
            check("English string table loads (\(english.count) entries, none empty)",
                  english.count > 200 && empty.isEmpty && known.allSatisfy { english[$0] != nil }, empty.joined(separator: ", "))
            func specifiers(_ text: String) -> [String] {
                guard let regex = try? NSRegularExpression(pattern: "%(\\.\\d+)?(lld|d|f|@)") else { return [] }
                let ns = text as NSString
                return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
            }
            let badFormats = english.filter { specifiers($0.key) != specifiers($0.value) }.map(\.key)
            check("English format strings keep their arguments", badFormats.isEmpty, badFormats.joined(separator: ", "))
            // Template text needs a translation only when it holds words besides {{placeholders}}.
            let templateText = TemplateLibrary.all.flatMap { $0.lines.map(\.text) }.filter {
                $0.replacingOccurrences(of: "\\{\\{[^}]*\\}\\}", with: "", options: .regularExpression).contains(where: \.isLetter)
            }
            var keys: [String] = SpiceLibrary.categories + TemplateLibrary.categories + TemplateLibrary.all.map(\.name) + templateText
            keys += SpiceIcons.all.map(\.name) + SymbolCatalog.categories.map(\.name) + Placeholders.builtIn.map(\.label)
            keys += MediaType.allCases.map(\.nameKey) + BorderStyle.allCases.map(\.nameKey) + AppTab.allCases.map(\.nameKey)
            keys += ShapeKind.allCases.map(\.nameKey) + HeadAlignment.allCases.map(\.nameKey)
            keys += SpiceStyle.allCases.map(\.nameKey) + [Library.myLabelsKey]
            keys += [ElementKind.text, .arcText, .image, .barcode, .qr, .shape, .icon, .table].map(LabelElement.nameKey(for:))
            let untranslated = Set(keys).filter { english[$0] == nil }.sorted()
            check("English translation for all \(Set(keys).count) names in tables and enums", untranslated.isEmpty, untranslated.joined(separator: ", "))
            let noEnglishName = SpiceLibrary.all.filter { $0.english.isEmpty }.map(\.name)
            check("all spices have an English name", noEnglishName.isEmpty, noEnglishName.joined(separator: ", "))
            // The language in effect decides the spice names in lists and the default label language.
            let pepper = SpiceLibrary.find("Sort pepper")
            check("interface language \(AppLanguage.current) drives spice names and tr()",
                  AppLanguage.isEnglish
                      ? pepper?.displayName == "Black pepper" && SpiceLanguage.standard == .english && tr("Skriv ut") == "Print"
                      : pepper?.displayName == "Sort pepper" && SpiceLanguage.standard == .norwegian && tr("Skriv ut") == "Skriv ut")
        } else {
            check("English string table loads", false, "en.lproj/Localizable.strings not found – run the binary inside the app bundle")
        }

        print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
        return failures == 0
    }

    // MARK: Landscape (a design turned a quarter turn on the paper)

    private static func landscapeChecks() {
        let portrait = LabelSize.make(shape: .rectangle, paperWidth: 40, paperHeight: 60)
        let landscape = portrait.rotated(true)
        check("landscape: design 60 × 40 on paper 40 × 60",
              landscape.widthMM == 60 && landscape.heightMM == 40 && landscape.paperWidthMM == 40 && landscape.paperHeightMM == 60
                  && landscape.isRotated && landscape.paper == portrait && landscape.rotated(false) == portrait
                  && !LabelCatalog.standard.rotated(true).isRotated,
              "\(landscape)")

        // A black block near the top-left corner of the design: 10 × 4 mm at (2, 2).
        var block = LabelElement(kind: .shape, x: 2, y: 2, width: 10, height: 4)
        block.shape = .rectangle
        block.filled = true
        var doc = LabelDocument(size: landscape)
        doc.elements = [block]
        let settings = PrintSettings.neutral            // paper centred under the head, no calibration
        let bitmap = LabelRenderer.monoBitmap(for: doc, settings: settings)
        let left = (LabelRenderer.headDots - 320) / 2   // left edge of the 40 mm paper in the raster
        check("landscape raster follows the paper (384 × 480 dots)", bitmap.width == 384 && bitmap.height == 480, "\(bitmap.width) × \(bitmap.height)")
        // Turned clockwise, the design's top-left corner lies at the paper's top-right corner:
        // design x 16…95, y 16…47 → paper x 272…303, y 16…95.
        var inside = 0, outside = 0
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width where bitmap.get(x, y) {
                if (left + 272...left + 303).contains(x) && (16...95).contains(y) { inside += 1 } else { outside += 1 }
            }
        }
        check("landscape ink lands turned 90° on the paper", inside == 32 * 80 && outside == 0 && !bitmap.get(left + 20, 20), "inside \(inside), outside \(outside)")
        var upright = doc
        upright.size = portrait
        let straight = LabelRenderer.monoBitmap(for: upright, settings: settings)
        check("portrait ink stays where it is drawn", straight.height == 480 && straight.get(left + 50, 30) && !straight.get(left + 290, 60) && straight.blackDots == 80 * 32)
        var turned = settings
        turned.rotate180 = true
        let half = LabelRenderer.monoBitmap(for: doc, settings: turned)
        check("landscape with a half turn ends in the opposite corner", half.get(left + 319 - 288, 479 - 56) && half.blackDots == bitmap.blackDots)
        check("landscape job is as long as the paper", M110Protocol.job(for: doc, settings: settings).heightDots == 480)
        let preview = LabelRenderer.previewImage(for: doc)
        check("landscape preview shows the paper (320 × 480)", preview?.width == 320 && preview?.height == 480)

        // Everything about the head follows the paper width, not the design width.
        var calibrated = PrintSettings()
        calibrated.setOffset(x: 1.25, y: -0.5, for: landscape)
        let wide = LabelSize.make(shape: .rectangle, paperWidth: 50, paperHeight: 70)
        check("head position and offsets use the paper width",
              calibrated.labelLeftMM(for: landscape) == calibrated.labelLeftMM(for: portrait)
                  && calibrated.offset(for: portrait).x == 1.25 && calibrated.offset(for: portrait).y == -0.5
                  && !PrintSettings().headMisses(landscape) && PrintSettings().headMisses(wide) && PrintSettings().headMisses(wide.rotated(true)))
        check("a dropped job is told from a printed one by label length",
              PrinterManager.droppedJobSeconds(rows: 240) > 1.12 && PrinterManager.droppedJobSeconds(rows: 320) < 1.8
                  && PrinterManager.droppedJobSeconds(rows: 400) > 1.65 && PrinterManager.droppedJobSeconds(rows: 400) < 3.1)
        check("the Ø 50 mm label is placed as a 48 mm circle on its sheet",
              PrintSettings().totalOffset(for: LabelCatalog.round50).x == 0.875 && PrintSettings().totalOffset(for: LabelCatalog.standard).x == 0.5
                  && PrintSettings().labelLeftMM(for: LabelCatalog.round50) == -0.125
                  && PrintSettings.neutral.totalOffset(for: LabelCatalog.round50).y == 1 && LabelCatalog.round50.widthMM == 48
                  && LabelCatalog.round50.rotated(false) == LabelCatalog.round50 && LabelCatalog.round50 != LabelSize.make(shape: .round, paperWidth: 48, paperHeight: 48))
        var bleed = LabelDocument(title: "bleed", size: LabelCatalog.round50)
        var bleedBar = LabelElement(kind: .shape, x: 0, y: 24, width: 50, height: 2)
        bleedBar.shape = .rectangle
        bleedBar.filled = true
        bleed.elements = [bleedBar]
        let bleedMap = LabelRenderer.monoBitmap(for: bleed, settings: PrintSettings())
        let bleedRow = (0..<384).filter { bleedMap.get($0, 212) }
        let legacy = LabelSize.make(shape: .round, paperWidth: 50, paperHeight: 50)
        var legacyLibrary = Library.seeded()
        legacyLibrary.categories[0].items.append(LibraryItem(document: LabelDocument(title: "old", size: legacy)))
        _ = legacyLibrary.upgrade()
        check("labels saved as Ø 50 mm move to the 48 mm circle on its 50 mm sheet",
              LabelCatalog.isLegacyRound50(legacy) && legacyLibrary.categories[0].items.last?.document?.size == LabelCatalog.round50
                  && !PrintSettings().headMisses(LabelCatalog.round50))
        check("a label that starts left of the head is left blank equally on both sides",
              PrintSettings().blankMarginMM(for: LabelCatalog.round50) == 0.125 && PrintSettings().blankMarginMM(for: LabelCatalog.standard) == nil
                  && bleedRow.first == 0 && bleedRow.last == 381, "ink \(bleedRow.first ?? -1)…\(bleedRow.last ?? -1)")
        // Saving from Design and finding the label again in the Print Queue tab.
        // Nothing this store does may reach the user's own library or settings, now or in a delayed save:
        // storing stays switched off for the rest of the self-test.
        PrintSettings.persistenceDisabled = true
        LibraryStore.persistenceDisabled = true
        let flow = EditorStore()
        flow.library = Library.seeded()
        flow.queue = []
        if let pepper = flow.library.allItems.first(where: { $0.spice == "Sort pepper" }) {
            flow.filter = LibraryFilter(style: .banner, language: nil, size: LabelCatalog.standard)
            let chosen = flow.variant(for: pepper) ?? .standard
            flow.queue = [QueueEntry(itemID: pepper.id, variant: chosen, quantity: 3)]
            flow.edit(pepper.id, variant: chosen)
            // Another style and size than the filter shows: the saved label would be hidden without help.
            flow.setSpiceLook(style: .classic)
            flow.setSize(LabelCatalog.round50)
            flow.filter = LibraryFilter(style: .banner, language: nil, size: LabelCatalog.standard)
            flow.completeSave(name: "Mine", categoryID: flow.library.myLabelsID, newCategoryName: nil)
            let saved = flow.editingItem
            check("a label saved from Design shows in Print Queue whatever the filter was",
                  saved.map { $0.matches(flow.filter) && $0.searchText.contains("mine") } == true && flow.filter.style == nil
                      && flow.filter.size == LabelCatalog.round50, "filter \(flow.filter)")
            // The same again with the variant that was opened: the print selection follows the saved label.
            flow.queue = [QueueEntry(itemID: pepper.id, variant: chosen, quantity: 3)]
            flow.edit(pepper.id, variant: chosen)
            flow.document.elements.removeLast()
            flow.completeSave(name: "Mine too", categoryID: flow.library.myLabelsID, newCategoryName: nil)
            check("a chosen built-in label that is changed and saved is printed as saved",
                  flow.queue.count == 1 && flow.queue.first?.itemID == flow.editingItemID && flow.queue.first?.quantity == 3
                      && flow.queuedLabels.first?.document.title == "Mine too")
        }
        flow.flushLibrary()
        check("round labels on a larger sheet go by the size they are sold as",
              LabelCatalog.round50.dimensionText == "Ø 50" && LabelCatalog.round50.shortName == "Ø 50 mm" && LabelCatalog.standard.dimensionText == "Ø 40")

        let ringDoc = SpiceTemplates.calibration(for: LabelCatalog.round50)
        check("the calibration ring on a round label is a circle round its centre",
              ringDoc.elements.first.map { $0.width == 45 && $0.height == 45 && $0.x == 1.5 && $0.y == 1.5 } == true)
        let mediaJob = M110Protocol.job(for: SpiceTemplates.calibration(for: LabelCatalog.standard), settings: PrintSettings())
        let stateProbe = PrinterManager()
        stateProbe.parseStatus([0x1a, 0x0c, 0x26])
        check("job media type and the printer's stored type can be compared",
              mediaJob.media == 0x26 && stateProbe.storedMedia == 0x26
                  && M110Protocol.feedOneLabel(media: 0x0a).map { [UInt8]($0) } == [[0x1b, 0x40], [0x1f, 0x11, 0x0a], [0x1d, 0x76, 0x30, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00]])
        check("printable area of a rotated 50 mm paper is cut top and bottom",
              wide.rotated(true).printableRect == CGRect(x: 0, y: 1.5, width: 70, height: 47) && wide.printableRect == CGRect(x: 1.5, y: 0, width: 47, height: 70))

        // A design made for one paper fits on another.
        let round = SpiceTemplates.make(SpiceLibrary.all[0], size: LabelCatalog.standard, style: .classic, language: .norwegian)
        let fitted = [landscape, portrait, LabelCatalog.all[2], LabelCatalog.round50].map { round.scaled(to: $0) }
        let fits = fitted.allSatisfy { doc in
            doc.elements.allSatisfy { $0.x >= -0.01 && $0.y >= -0.01 && $0.x + $0.width <= doc.size.widthMM + 0.01 && $0.y + $0.height <= doc.size.heightMM + 0.01 }
        }
        // Turning a design between portrait and landscape again and again must not shrink it.
        var flipDoc = LabelDocument(size: portrait)
        var flipText = LabelElement(kind: .text, x: 6, y: 8, width: 24, height: 10)
        flipText.text = "Turn"
        flipText.fontSize = 6
        var flipIcon = LabelElement(kind: .shape, x: 12, y: 30, width: 14, height: 14)
        flipIcon.filled = true
        flipDoc.elements = [flipText, flipIcon]
        flipDoc.setFrame(.solid)
        let flipStart = flipDoc
        for _ in 0..<6 { flipDoc = flipDoc.scaled(to: landscape).scaled(to: portrait) }
        var flipDrift: CGFloat = 0
        for (a, b) in zip(flipDoc.elements, flipStart.elements) {
            let parts: [CGFloat] = [a.width - b.width, a.height - b.height, a.x - b.x, a.y - b.y, a.fontSize - b.fontSize]
            for part in parts { flipDrift = max(flipDrift, abs(part)) }
        }
        let flipOnce = flipStart.scaled(to: landscape)
        let flipBox = flipOnce.size.printableRect.insetBy(dx: -0.01, dy: -0.01)
        let flipInside = flipOnce.elements.allSatisfy { flipBox.contains($0.frame) }
        check("portrait ↔ landscape six times gives the same design back", flipDrift < 0.001 && flipInside, "drift \(flipDrift) inside \(flipInside)")
        check("a label scaled to another paper stays inside it", fits && round.scaled(to: LabelCatalog.standard) == round)

        var stored = PrintSettings()
        stored.paperSize = landscape
        let again = (try? JSONEncoder().encode(stored)).flatMap { try? JSONDecoder().decode(PrintSettings.self, from: $0) }
        check("the last used dimensions survive saving the settings", again?.currentPaper == landscape && PrintSettings().currentPaper == LabelCatalog.standard)
    }

    // MARK: Frame (one per label, "None" removes it)

    private static func frameChecks() {
        var doc = SpiceTemplates.make(SpiceLibrary.all[0], size: LabelCatalog.standard, style: .classic, language: .norwegian)
        let count = doc.elements.count
        check("the ring of a round spice label is its frame", doc.frameStyle == .solid && doc.elements.filter(\.isFrame).count == 1)
        doc.setFrame(.dotted)
        doc.setFrame(.double)
        check("choosing a frame style replaces the frame", doc.frameStyle == .double && doc.elements.count == count && doc.elements.filter(\.isFrame).count == 1)
        doc.setFrame(nil)
        check("frame “None” removes the frame", doc.frameStyle == nil && doc.elements.count == count - 1 && !doc.elements.contains { $0.kind == .shape })
        doc.setFrame(.dashed)
        check("a frame can be added again", doc.frameStyle == .dashed && doc.elements.count == count && doc.elements[0].isFrame && doc.elements[0].shape == .ellipse)

        var rectangular = TemplateLibrary.all[0].make(for: LabelCatalog.all[2])
        check("a label without a frame reports none", rectangular.frameStyle == nil)
        rectangular.setFrame(.solid)
        let frame = rectangular.elements[0]
        check("frame on a rectangular label lies inside it",
              rectangular.frameStyle == .solid && frame.shape == .roundedRectangle && frame.x == 1 && frame.y == 1 && frame.width == 38 && frame.height == 28)

        // Documents saved before frames were marked: an unfilled outline around the whole label counts.
        var legacy = LabelDocument(size: LabelCatalog.standard)
        var ring = LabelElement(kind: .shape, x: 0.9, y: 0.9, width: 38.2, height: 38.2)
        ring.shape = .ellipse
        var small = LabelElement(kind: .shape, x: 10, y: 10, width: 8, height: 8)
        small.shape = .rectangle
        legacy.elements = [small, ring]
        let detected = legacy.frameIndex
        legacy.setFrame(nil)
        check("an older unmarked frame is recognised and removed", detected == 1 && legacy.elements.count == 1 && legacy.elements[0].id == small.id && legacy.frameStyle == nil)
    }

    // MARK: Library (categories of labels shown in the Print tab)

    private static func libraryChecks(in folder: URL) {
        let standard = LabelVariant(style: .classic, language: .norwegian, size: LabelCatalog.standard)
        func drawn(_ item: LibraryItem?, _ style: SpiceStyle = .classic) -> LabelDocument? {
            var variant = standard
            variant.style = style
            return item?.makeDocument(variant)
        }
        let own = TemplateLibrary.all[1].make(for: LabelCatalog.round50)
        var library = Library.seeded(saved: [own])
        let builtInCount = SpiceLibrary.all.count + TemplateLibrary.all.count
        check("library is seeded with the built-in content and earlier saved labels",
              library.categories.count == 1 + SpiceLibrary.categories.count + TemplateLibrary.categories.count
                  && library.categories[0].builtIn == Library.myLabelsKey && library.categories[0].items.map(\.document) == [own]
                  && library.allItems.count == builtInCount + 1 && library.allItems.filter(\.isPristine).count == builtInCount
                  && Set(library.allItems.map(\.id)).count == builtInCount + 1 && library.version == Library.currentVersion
                  && library.knownBuiltIns?.count == builtInCount && !SpiceLibrary.categories.contains { c in !SpiceLibrary.all.contains { $0.category == c } },
              "\(library.categories.count) categories, \(library.allItems.count) labels")
        check("a saved label keeps its own dimensions", drawn(library.categories[0].items.first)?.size == LabelCatalog.round50)

        // Categories: add, rename, collapse.
        let shelf = library.addCategory(named: "  Hylle 2  ")
        check("add category", shelf != nil && library.categories.last?.displayName == "Hylle 2" && library.addCategory(named: "   ") == nil)
        guard let shelf, let karri = library.allItems.first(where: { $0.spice == "Karri" }),
              let pepper = library.allItems.first(where: { $0.spice == "Sort pepper" }),
              let basics = library.categories.first(where: { $0.builtIn == "Basis" }),
              let salts = library.categories.first(where: { $0.builtIn == "Salt og pepper" }) else {
            check("library fixtures", false)
            return
        }
        library.renameCategory(shelf, to: "Øverste hylle")
        library.renameCategory(basics.id, to: "Hverdag")
        library.setCollapsed(true, category: shelf)
        check("rename and collapse category",
              library.categories.last?.displayName == "Øverste hylle" && library.categories.last?.isCollapsed == true
                  && library.categories.first { $0.id == basics.id }?.displayName == "Hverdag" && library.categories[1].isCollapsed == false)

        // Labels: move, rename, duplicate.
        library.moveItem(karri.id, to: shelf)
        check("move label to another category", library.category(of: karri.id)?.id == shelf && library.allItems.count == builtInCount + 1
              && library.categories.first { $0.id == basics.id }?.items.contains { $0.id == karri.id } == false)
        library.renameItem(karri.id, to: "Karri sterk")
        let renamed = drawn(library.item(karri.id), .banner)
        check("a renamed spice label prints its new name, whatever the variant",
              library.item(karri.id)?.displayName == "Karri sterk" && renamed?.title == "Karri sterk"
                  && renamed?.elements.contains { $0.text.replacingOccurrences(of: "\n", with: " ") == "Karri sterk" } == true
                  && renamed?.elements.contains { $0.kind == .icon } == true && renamed?.source?.name == "Karri sterk" && renamed?.source?.spice == "Karri")
        let copy = library.duplicateItem(pepper.id, name: "Pepper kopi")
        check("duplicate label", copy != nil && copy != pepper.id && library.item(copy ?? pepper.id)?.displayName == "Pepper kopi"
              && library.category(of: copy ?? pepper.id)?.id == salts.id && library.allItems.count == builtInCount + 2)

        // Variants: a built-in spice label exists in every style, label language and size; the filter picks one.
        let tall = LabelSize.make(shape: .rectangle, paperWidth: 40, paperHeight: 60)
        let salt = library.allItems.first { $0.spice == "Salt" }
        let everything = LibraryFilter()
        let narrow = LibraryFilter(style: .banner, language: .both, size: tall)
        let shownSalt = salt?.variant(for: narrow)
        let saltDoc = shownSalt.flatMap { salt?.makeDocument($0) }
        check("without a filter built-in labels show their standard variant", salt?.variant(for: everything) == LabelVariant.standard && LabelVariant.standard.size == LabelCatalog.standard
              && LabelVariant.standard.style == .classic && LabelVariant.standard.language == SpiceLanguage.standard)
        check("the filter picks the variant of a built-in spice label",
              shownSalt == LabelVariant(style: .banner, language: .both, size: tall) && saltDoc?.size == tall
                  && saltDoc?.source == SpiceSource(spice: "Salt", name: nil, style: .banner, language: .both)
                  && saltDoc.map { $0.sameDesign(as: SpiceTemplates.make(SpiceLibrary.all[0], size: tall, style: .banner, language: .both)) } == true
                  && salt?.matches(narrow) == true)
        let template = library.allItems.first { $0.template != nil }
        check("general templates follow the size filter only",
              template?.variant(for: narrow)?.size == tall && template?.variant(for: narrow).flatMap { template?.makeDocument($0).size } == tall
                  && template?.variant(for: LibraryFilter(style: .banner))?.key == template?.variant(for: everything)?.key)

        // Saving from Design: a built-in label is never overwritten; the user's own label is updated in place.
        var edited = drawn(pepper) ?? LabelDocument(size: LabelCatalog.standard)
        edited.title = "Min pepper"
        edited.setFrame(.dashed)
        let total = library.allItems.count
        let savedID = library.save(edited, as: pepper.id, in: salts.id)
        check("saving an edited built-in label adds the user's own label and leaves the built-in one alone",
              savedID != pepper.id && library.item(pepper.id)?.isPristine == true && library.item(savedID)?.document == edited
                  && library.item(savedID)?.spice == nil && library.allItems.count == total + 1 && library.category(of: savedID)?.id == salts.id
                  && library.item(savedID)?.displayName == "Min pepper" && library.item(savedID)?.document?.source?.spice == "Sort pepper")
        var again = edited
        again.setFrame(.double)
        let place = library.location(of: savedID)
        check("saving one of the user's own labels updates it in place",
              library.save(again, as: savedID) == savedID && library.item(savedID)?.document == again && library.allItems.count == total + 1
                  && library.location(of: savedID)?.item == place?.item && library.item(savedID)?.revision == 1)
        let newID = library.save(edited)
        check("a new label is saved to “My labels”", library.category(of: newID)?.builtIn == Library.myLabelsKey && library.item(newID)?.document == edited)

        // The user's own labels are shown only when they match the filter.
        let mine = library.item(savedID)
        var free = LabelDocument(title: "Fritt", size: tall.rotated(true))
        free.elements = [LabelElement(kind: .text, x: 2, y: 2, width: 30, height: 8)]
        let freeID = library.save(free)
        let freeItem = library.item(freeID)
        check("the user's own labels match the filter by size, and by style and language when they have them",
              mine?.matches(everything) == true && mine?.variant(for: everything)?.isOwn == true && mine?.variant(for: everything)?.size == LabelCatalog.standard
                  && mine?.matches(LibraryFilter(style: .classic, language: .norwegian, size: LabelCatalog.standard)) == true
                  && mine?.matches(LibraryFilter(style: .banner)) == false && mine?.variant(for: LibraryFilter(style: .banner)) == nil
                  && mine?.matches(LibraryFilter(language: .english)) == false && mine?.matches(LibraryFilter(size: tall)) == false
                  && freeItem?.matches(LibraryFilter(style: .banner, language: .english, size: tall)) == true
                  && freeItem?.matches(LibraryFilter(size: LabelCatalog.standard)) == false)
        // A free design can be marked with a style and a label language of its own; the filter uses them.
        var tagged = free
        tagged.styleTag = .banner
        tagged.languageTag = .english
        let taggedID = library.save(tagged)
        let taggedItem = library.item(taggedID)
        let taggedData = try? JSONEncoder().encode(tagged)
        let taggedBack = taggedData.flatMap { try? JSONDecoder().decode(LabelDocument.self, from: $0) }
        let untaggedBack = (try? JSONEncoder().encode(free)).flatMap { try? JSONDecoder().decode(LabelDocument.self, from: $0) }
        check("a free design matches the filter by its own style and language marks",
              taggedItem?.matches(LibraryFilter(style: .banner, language: .english, size: tall)) == true
                  && taggedItem?.matches(LibraryFilter(style: .banner)) == true && taggedItem?.matches(LibraryFilter(language: .english)) == true
                  && taggedItem?.matches(LibraryFilter(style: .classic)) == false && taggedItem?.matches(LibraryFilter(language: .norwegian)) == false
                  && taggedItem?.matches(LibraryFilter(size: tall)) == true
                  && taggedItem?.variant(for: LibraryFilter(size: tall))?.style == .banner && taggedItem?.variant(for: LibraryFilter(size: tall))?.language == .english
                  && taggedItem?.variant(for: LibraryFilter(style: .arc)) == nil)
        check("the marks are stored with the label, do not change the design, and files without them still load",
              taggedBack == tagged && taggedBack?.lookStyle == .banner && taggedBack?.lookLanguage == .english
                  && tagged.sameDesign(as: free) && tagged != free
                  && untaggedBack == free && untaggedBack?.lookStyle == nil && untaggedBack?.lookLanguage == nil
                  && taggedData.map { String(decoding: $0, as: UTF8.self).contains("styleTag") } == true
                  && again.lookStyle == again.source?.style)
        check("an edited label keeps its own look whatever variant is asked for",
              mine?.makeDocument(LabelVariant(style: .banner, language: .english, size: tall)) == again && drawn(salt, .banner) != drawn(salt, .classic))

        // The print queue remembers the variant and is grouped by the paper each label needs.
        if let salt, let freeItem {
            let wide = LabelSize.make(shape: .rectangle, paperWidth: 50, paperHeight: 30)
            let entries = [
                QueueEntry(itemID: salt.id, variant: .standard, quantity: 2),
                QueueEntry(itemID: salt.id, variant: LabelVariant(style: .banner, language: .english, size: tall), quantity: 3),
                QueueEntry(itemID: savedID, variant: LabelVariant(style: .classic, language: .norwegian, size: LabelCatalog.standard, isOwn: true), quantity: 1),
                QueueEntry(itemID: freeItem.id, variant: LabelVariant(style: .classic, language: .norwegian, size: free.size, isOwn: true), quantity: 4),
                QueueEntry(itemID: salt.id, variant: LabelVariant(style: .arc, language: .norwegian, size: wide), quantity: 1),
                QueueEntry(itemID: UUID(), variant: .standard, quantity: 9),
            ]
            let groups = QueueGroup.groups(of: entries, in: library)
            check("the same spice can be queued in several variants", Set(entries.prefix(2).map(\.id)).count == 2
                  && groups.first?.labels.first?.document.source?.style == .classic && groups.dropFirst().first?.labels.first?.document.source?.style == .banner)
            check("the print queue is grouped by paper, portrait and landscape together",
                  groups.map(\.paper) == [LabelCatalog.standard, tall, wide] && groups.map(\.total) == [3, 7, 1]
                      && groups.map { $0.labels.count } == [2, 2, 1] && groups[1].labels[1].document.size.isRotated
                      && groups.allSatisfy { group in group.labels.allSatisfy { $0.document.size.samePaper(as: group.paper) } },
                  groups.map { "\($0.paper.id)=\($0.total)" }.joined(separator: " "))
        } else { check("queue fixtures", false) }

        // Style, label language and size of a spice label in Design.
        let classic = SpiceTemplates.make(SpiceLibrary.all[0], size: LabelCatalog.standard, style: .classic, language: .norwegian)
        let asBanner = classic.regenerated(style: .banner, language: .english)
        var touched = classic
        touched.elements[1].x += 3
        check("a spice label is redrawn in another style and label language",
              asBanner?.source?.style == .banner && asBanner?.source?.language == .english && asBanner?.size == classic.size
                  && asBanner.map { $0.sameDesign(as: SpiceTemplates.make(SpiceLibrary.all[0], size: LabelCatalog.standard, style: .banner, language: .english)) } == true
                  && classic.isUntouchedSpiceDesign && !touched.isUntouchedSpiceDesign && free.regenerated(style: .banner) == nil)
        let relaid = classic.resized(to: tall.rotated(true)), scaledUp = touched.resized(to: tall)
        check("changing the dimensions lays an untouched spice label out again and scales anything else",
              relaid.isUntouchedSpiceDesign && relaid.size == tall.rotated(true) && scaledUp.size == tall && !scaledUp.isUntouchedSpiceDesign
                  && scaledUp.elements.count == touched.elements.count && scaledUp == touched.scaled(to: tall) && classic.resized(to: classic.size) == classic)

        // Round trip through the file format, including each label's own dimensions.
        let file = folder.appendingPathComponent("library.json")
        library.filter = narrow
        let written: Library? = {
            guard let data = try? library.encoded(), (try? data.write(to: file)) != nil,
                  let read = try? Data(contentsOf: file) else { return nil }
            return try? Library.decode(read)
        }()
        check("library survives save → load", written == library && written?.filter == narrow)
        check("every label keeps its own dimensions, style and language through save → load",
              written?.item(freeItem?.id ?? UUID())?.document?.size == tall.rotated(true) && written?.item(freeItem?.id ?? UUID())?.document?.size.isRotated == true
                  && written?.item(savedID)?.document?.size == LabelCatalog.standard && written?.item(savedID)?.document?.source == again.source
                  && written?.categories[0].items.first?.document?.size == LabelCatalog.round50)
        var unchanged = written ?? library
        check("an up-to-date library is left alone on load", unchanged.upgrade() == false)
        library.filter = nil
        // A file written before a newer element property existed still loads.
        let older = (try? library.encoded()).flatMap { String(data: $0, encoding: .utf8) }?
            .replacingOccurrences(of: "\"isFrame\":true,", with: "").replacingOccurrences(of: "\"isFrame\":false,", with: "")
        let upgraded = older.flatMap { try? Library.decode(Data($0.utf8)) }
        check("library file without newer properties loads", upgraded?.allItems.count == library.allItems.count && upgraded?.item(newID)?.document?.elements.count == edited.elements.count)

        // Delete, then restore the defaults without losing the user's own content.
        library.deleteItem(library.allItems.first { $0.spice == "Salt" }?.id ?? UUID())
        library.deleteCategory(library.categories.first { $0.builtIn == "Urter" }?.id ?? UUID())
        check("delete label and category", !library.allItems.contains { $0.spice == "Salt" } && !library.categories.contains { $0.builtIn == "Urter" }
              && !library.allItems.contains { $0.spice == "Basilikum" })
        let ownBefore = library.allItems.filter { !$0.isPristine }.map(\.id)
        let keptID = library.allItems.first { $0.spice == "Kanel" }?.id
        library.restoreDefaults()
        let pristine = library.allItems.filter(\.isPristine)
        let restoredSalts = library.categories.first { $0.builtIn == "Salt og pepper" }
        check("restore defaults brings every built-in category and label back",
              pristine.count == builtInCount && Set(pristine.compactMap { $0.spice ?? $0.template }).count == builtInCount
                  && library.categories.filter { $0.builtIn != nil }.map(\.builtIn) == Library.seeded().categories.map(\.builtIn)
                  && library.categories.first { $0.builtIn == "Basis" }?.displayName == tr("Basis")
                  && restoredSalts?.items.prefix(5).map(\.spice) == ["Salt", "Havsalt", "Flaksalt", "Himalayasalt", "Lettsalt"]
                  && library.allItems.first { $0.spice == "Kanel" }?.id == keptID,
              "\(pristine.count) built-in labels")
        check("restore defaults keeps the user's own categories and labels",
              ownBefore.allSatisfy { library.item($0) != nil } && library.item(karri.id)?.displayName == "Karri sterk"
                  && library.category(of: karri.id)?.displayName == "Øverste hylle" && library.item(savedID)?.document == again
                  && library.item(newID) != nil && library.categories[0].items.contains { $0.document == own })

        spiceChecks()
        upgradeChecks()
        textEditChecks()
    }

    // MARK: Spices (names, earlier names, long names)

    private static func spiceChecks() {
        let wanted = ["Allehånde", "Basilikum", "Chili de árbol", "Chiliflak", "Chilikrydder", "Chilipulver", "Chipotle", "Dill", "Einebær",
                      "Enchiladakrydder", "Estragon", "Fajitakrydder", "Fennikelfrø", "Flaksalt", "Garam masala", "Gressløk", "Grillkrydder",
                      "Guacamolekrydder", "Guajillo", "Gurkemeie", "Himalayasalt", "Hvit pepper", "Hvitløkspepper", "Hvitløkspulver", "Hvitløksalt",
                      "Ingefær", "Kajennepepper", "Kanel", "Kardemomme", "Karri", "Karve", "Koriander", "Korianderfrø", "Laurbærblad", "Lettsalt",
                      "Løkpulver", "Muskatnøtt", "Nellik", "Oregano", "Paprika", "Peppermix", "Persille", "Allkrydder", "Pizzakrydder",
                      "Pommes frites-krydder", "Potetkrydder", "Provencekrydder", "Raitakrydder", "Rosmarin", "Salt", "Sitronpepper", "Sort pepper",
                      "Spisskummen", "Stjerneanis", "Sumak", "Tacokrydder", "Tandoori masala", "Timian", "Valmuefrø", "Vaniljestang"]
        let names = SpiceLibrary.all.map(\.name)
        let missing = wanted.filter { !names.contains($0) }
        check("the \(wanted.count) spices on the owner's list exist under exactly those names", missing.isEmpty, missing.joined(separator: ", "))
        let doubles = Dictionary(grouping: names.map { $0.lowercased() } + SpiceLibrary.all.flatMap { $0.aliases.map { $0.lowercased() } }) { $0 }.filter { $0.value.count > 1 }.keys.sorted()
        check("spice names and earlier names are unique (\(names.count) spices)", doubles.isEmpty, doubles.joined(separator: ", "))
        let earlier = SpiceLibrary.version1.flatMap(\.names).filter { SpiceLibrary.find($0) == nil }
        check("every spice name of version 1.2 still finds its spice", earlier.isEmpty, earlier.joined(separator: ", "))
        check("earlier and English names are aliases (command line and stored libraries)",
              SpiceLibrary.find("Pepper")?.id == "Sort pepper" && SpiceLibrary.find("cayennepepper")?.id == "Kajennepepper"
                  && SpiceLibrary.find("Sumac")?.id == "Sumak" && SpiceLibrary.find("Chili flakes")?.id == "Chiliflak"
                  && SpiceLibrary.find("Hvitløkssalt")?.id == "Hvitløksalt" && SpiceLibrary.find("Muskat")?.id == "Muskatnøtt"
                  && SpiceLibrary.find("Tandoori")?.id == "Tandoori masala" && SpiceLibrary.find("Pepperblanding")?.id == "Peppermix"
                  && SpiceLibrary.lookup("KARRI")?.id == "Karri" && SpiceLibrary.lookup("black pepper")?.id == "Sort pepper"
                  && SpiceLibrary.lookup("Chile de árbol")?.id == "Chili de árbol" && SpiceLibrary.lookup("finnes ikke") == nil)
        check("long names split over two lines, also after a hyphen",
              SpiceTemplates.twoLines("Pommes frites-krydder") == "Pommes frites-\nkrydder" && SpiceTemplates.twoLines("Chili de árbol") == "Chili\nde árbol"
                  && SpiceTemplates.twoLines("Chili-lime-krydder") == "Chili-lime-\nkrydder" && SpiceTemplates.twoLines("Dry-rub") == "Dry-rub"
                  && SpiceTemplates.twoLines("Sort pepper") == "Sort\npepper" && SpiceTemplates.twoLines("Karri") == "Karri"
                  && SpiceTemplates.twoLines("Guacamolekrydder") == "Guacamole-\nkrydder" && SpiceTemplates.twoLines("Kajennepepper") == "Kajenne-\npepper"
                  && SpiceTemplates.twoLines("Sitronpepper") == "Sitronpepper" && SpiceTemplates.twoLines("Himalayasalt") == "Himalayasalt",
              [SpiceTemplates.twoLines("Pommes frites-krydder"), SpiceTemplates.twoLines("Chili de árbol"), SpiceTemplates.twoLines("Chili-lime-krydder")].joined(separator: " | ").replacingOccurrences(of: "\n", with: "/"))
        // The text of every spice, in every style and language, stays inside a round 40 mm label when printed.
        var outside: [String] = []
        let size = LabelCatalog.standard
        for spice in SpiceLibrary.all {
            for style in SpiceStyle.allCases {
                for language in SpiceLanguage.allCases {
                    let bitmap = LabelRenderer.monoBitmap(for: SpiceTemplates.make(spice, size: size, style: style, language: language, border: false), settings: PrintSettings.neutral)
                    let left = (bitmap.width - 320) / 2
                    var bad = false
                    for y in stride(from: 0, to: bitmap.height, by: 2) where !bad {
                        for x in stride(from: 0, to: 320, by: 2) where bitmap.get(left + x, y) {
                            let dx = Double(x) - 160, dy = Double(y) - 160
                            // Some styles have black areas that are meant to run to the edge of the label.
                            if dx * dx + dy * dy > 158 * 158 && !style.bleeds { bad = true; break }
                        }
                    }
                    if bad || bitmap.blackDots < 150 { outside.append("\(spice.name)/\(style.rawValue)/\(language.rawValue)") }
                }
            }
        }
        check("every spice prints inside a round 40 mm label in every style and language", outside.isEmpty, outside.prefix(8).joined(separator: ", "))
    }

    // MARK: Typing on the canvas: caret and selection sit where the text is drawn

    private static func textEditChecks() {
        var text = LabelElement(kind: .text, x: 4.8, y: 19.6, width: 30.4, height: 14)
        text.text = "Black\npepper mix"
        text.fontName = SpiceTemplates.fontFamily
        text.fontSize = 6.4
        text.bold = true
        text.autoFit = true
        text.lineSpacing = -2.4
        let length = (text.text as NSString).length
        let start = LabelRenderer.editGeometry(text, selection: NSRange(location: 0, length: 0)).caret
        let end = LabelRenderer.editGeometry(text, selection: NSRange(location: length, length: 0)).caret
        let secondLine = LabelRenderer.editGeometry(text, selection: NSRange(location: 6, length: 0)).caret
        let all = LabelRenderer.editGeometry(text, selection: NSRange(location: 0, length: length)).selection
        // The element's box with room for the caret to reach a little above and below the letters.
        let inside = CGRect(x: -15.3, y: -8.5, width: 30.6, height: 17)
        check("the caret of a centred two-line text stands in the element, at both ends of the text",
              start.map { inside.contains($0) && $0.midX < -2 && $0.midY < -2 } == true
                  && end.map { inside.contains($0) && $0.midX > 10 && $0.midY > 0 } == true
                  && secondLine.map { $0.midX < -10 && abs($0.midY - (end?.midY ?? 99)) < 0.01 } == true,
              "\(String(describing: start)) \(String(describing: end)) \(String(describing: secondLine))")
        check("selecting everything gives one band per line", all.count == 2 && all.allSatisfy { inside.contains($0) } && all[0].width < all[1].width && all[0].maxY < all[1].maxY, "\(all)")
        let offsets = (0...length).filter { offset in
            guard let caret = LabelRenderer.editGeometry(text, selection: NSRange(location: offset, length: 0)).caret else { return true }
            // Offset 5 (end of the first line) and 6 (start of the second) are different places.
            return LabelRenderer.textOffset(text, at: CGPoint(x: caret.midX, y: caret.midY)) != offset
        }
        check("a click where the caret stands gives the same place in the text", offsets.isEmpty || offsets == [5],
              (0...length).map { o in LabelRenderer.editGeometry(text, selection: NSRange(location: o, length: 0)).caret.map { "\(o)->\(LabelRenderer.textOffset(text, at: CGPoint(x: $0.midX, y: $0.midY)))" } ?? "?" }.joined(separator: " "))
        var wide = text
        wide.autoFit = true
        wide.text = "Black\npepper mix and a lot more text than fits"
        let fitted = LabelRenderer.editGeometry(wide, selection: NSRange(location: (wide.text as NSString).length, length: 0)).caret
        check("the caret follows a text that is shrunk to fit", fitted.map { inside.contains($0) && $0.height < (end?.height ?? 0) } == true, "\(String(describing: fitted))")
        var empty = text
        empty.text = ""
        check("an empty text has a caret in the middle", LabelRenderer.editGeometry(empty, selection: NSRange()).caret.map { abs($0.midX) < 0.2 && abs($0.midY) < 1.5 } == true,
              "\(String(describing: LabelRenderer.editGeometry(empty, selection: NSRange()).caret))")

        var arc = LabelElement(kind: .arcText, x: 2.2, y: 2.2, width: 35.6, height: 35.6)
        arc.text = "SORT PEPPER"
        arc.fontName = SpiceTemplates.fontFamily
        arc.fontSize = 6
        let arcLength = (arc.text as NSString).length
        let first = LabelRenderer.editGeometry(arc, selection: NSRange(location: 0, length: 0)).caretLine
        let last = LabelRenderer.editGeometry(arc, selection: NSRange(location: arcLength, length: 0)).caretLine
        let band = LabelRenderer.editGeometry(arc, selection: NSRange(location: 0, length: arcLength)).selectionArc
        check("the caret of a curved text stands on the curve, left of the top at the start and right of it at the end",
              first.map { $0.to.x < -3 && $0.to.y < 0 && abs(hypot($0.to.x, $0.to.y) - 17.8) < 0.01 } == true
                  && last.map { $0.to.x > 3 && $0.to.y < 0 && hypot($0.from.x, $0.from.y) < 17.8 } == true
                  && band.map { $0.from < $0.to && $0.radius < 17.8 } == true)
        let arcOffsets = (0...arcLength).filter { offset in
            guard let line = LabelRenderer.editGeometry(arc, selection: NSRange(location: offset, length: 0)).caretLine else { return true }
            return LabelRenderer.textOffset(arc, at: CGPoint(x: (line.from.x + line.to.x) / 2, y: (line.from.y + line.to.y) / 2)) != offset
        }
        check("a click on a curved text finds the place in the text", arcOffsets.isEmpty, "\(arcOffsets)")
    }

    // MARK: Upgrading a stored library (version 1.2 → 1.3, and later additions)

    private static func upgradeChecks() {
        // A library as version 1.2 stored it: one shared style and language, the spices of that version.
        var ids: [String: String] = [:]
        func item(_ spice: String, name: String? = nil) -> [String: Any] {
            let id = UUID().uuidString
            ids[name ?? spice] = id
            var out: [String: Any] = ["id": id, "spice": spice]
            if let name { out["name"] = name }
            return out
        }
        var ownDocument = TemplateLibrary.all[0].make(for: LabelSize.make(shape: .rectangle, paperWidth: 40, paperHeight: 60))
        ownDocument.title = "Syltetøy"
        let ownJSON = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(ownDocument))) ?? [:]
        var categories: [[String: Any]] = [["id": UUID().uuidString, "builtIn": Library.myLabelsKey, "items": [["id": UUID().uuidString, "document": ownJSON, "revision": 2]]]]
        for (category, names) in SpiceLibrary.version1 {
            // The user deleted Salt, renamed Karri and moved Kanel to a category of their own.
            let kept = names.filter { $0 != "Salt" && $0 != "Kanel" }
            categories.append(["id": UUID().uuidString, "builtIn": category, "collapsed": category == "Urter",
                               "items": kept.map { $0 == "Karri" ? item("Karri", name: "Karri sterk") : item($0) }])
        }
        categories.append(["id": UUID().uuidString, "name": "Hylle", "items": [item("Kanel")]])
        categories.append(["id": UUID().uuidString, "builtIn": TemplateLibrary.categories[0],
                           "items": TemplateLibrary.all.filter { $0.category == TemplateLibrary.categories[0] }.map { ["id": UUID().uuidString, "template": $0.id] }])
        let root: [String: Any] = ["version": 1, "style": "banner", "language": "both", "categories": categories]
        let tall = LabelSize.make(shape: .rectangle, paperWidth: 40, paperHeight: 60)
        guard let data = try? JSONSerialization.data(withJSONObject: root), var library = try? Library.decode(data) else {
            check("version 1 library decodes", false)
            return
        }
        let before = library
        let changed = library.upgrade(sharedPaper: tall.rotated(true))
        func category(of spice: String) -> String? { library.categories.first { $0.items.contains { $0.spice == spice } }?.builtIn }
        func id(of spice: String) -> String? { library.allItems.first { $0.spice == spice && $0.isPristine }?.id.uuidString }
        check("version 1 library: the shared style, language and paper become the filter",
              changed && library.version == 2 && library.style == nil && library.language == nil
                  && library.filter == LibraryFilter(style: .banner, language: .both, size: tall.rotated(true)))
        check("version 1 library: renamed spices keep their label and move to the new categories",
              id(of: "Sort pepper") == ids["Pepper"] && category(of: "Sort pepper") == "Salt og pepper"
                  && id(of: "Kajennepepper") == ids["Cayennepepper"] && category(of: "Kajennepepper") == "Sterkt"
                  && id(of: "Tandoori masala") == ids["Tandoori"] && category(of: "Tandoori masala") == "Indisk"
                  && id(of: "Tacokrydder") == ids["Tacokrydder"] && category(of: "Tacokrydder") == "Meksikansk og tex-mex"
                  && library.allItems.filter { $0.spice == "Sumak" }.count == 1 && library.allItems.filter { $0.spice == "Chiliflak" }.count == 1
                  && !library.allItems.contains { $0.spice == "Pepper" || $0.spice == "Sumac" })
        let spiceOrder = library.categories.compactMap(\.builtIn).filter { SpiceLibrary.categories.contains($0) }
        check("version 1 library: new spices and categories are added in the order of this version",
              spiceOrder == SpiceLibrary.categories && category(of: "Himalayasalt") == "Salt og pepper" && category(of: "Chili de árbol") == "Sterkt"
                  && category(of: "Furikake") == "Asiatisk" && library.categories.first { $0.builtIn == "Salt og pepper" }?.items.first?.spice == "Havsalt"
                  && library.categories.first { $0.builtIn == "Urter" }?.isCollapsed == true,
              spiceOrder.joined(separator: ", "))
        let karri = library.allItems.first { $0.name == "Karri sterk" }
        check("version 1 library: what the user deleted, renamed, moved or made stays as it was",
              !library.allItems.contains { $0.spice == "Salt" } && karri?.id.uuidString == ids["Karri sterk"] && karri?.spice == "Karri"
                  && library.categories.first { $0.items.contains { $0.id == karri?.id } }?.builtIn == "Basis"
                  && library.allItems.filter { $0.spice == "Kanel" }.count == 1 && library.categories.first { $0.name == "Hylle" }?.items.first?.id.uuidString == ids["Kanel"]
                  && library.categories[0].items.first?.document == ownDocument && library.categories[0].items.first?.revision == 2
                  && before.allItems.filter { !$0.isPristine || $0.spice == "Kanel" }.allSatisfy { library.item($0.id) != nil }
                  && library.allItems.filter { $0.template != nil }.count == before.allItems.filter { $0.template != nil }.count)
        let again = library
        check("upgrading twice changes nothing more", library.upgrade(sharedPaper: tall) == false && library == again)
        let shown = library.allItems.first { $0.spice == "Sort pepper" }?.variant(for: library.filter ?? LibraryFilter())
        check("version 1 library: built-in labels are still shown the way they were", shown?.style == .banner && shown?.language == .both && shown?.size == tall.rotated(true)
              && library.categories[0].items.first?.matches(library.filter ?? LibraryFilter()) == true)

        // A later version of the app brings new built-in labels: they are added, deleted ones stay away.
        var later = Library.seeded()
        later.deleteItem(later.allItems.first { $0.spice == "Furikake" }?.id ?? UUID())
        later.deleteItem(later.allItems.first { $0.spice == "Salt" }?.id ?? UUID())
        later.deleteCategory(later.categories.first { $0.builtIn == "Indisk" }?.id ?? UUID())
        later.knownBuiltIns = later.knownBuiltIns?.filter { $0 != "spice:Furikake" && $0 != "spice:Garam masala" }
        let count = later.allItems.count
        let merged = later.upgrade()
        let asian = later.categories.first { $0.builtIn == "Asiatisk" }
        let indian = later.categories.firstIndex { $0.builtIn == "Indisk" }
        check("new built-in labels are merged into a stored library; deleted ones stay away",
              merged && later.allItems.count == count + 2 && asian?.items.last?.spice == "Furikake" && !later.allItems.contains { $0.spice == "Salt" }
                  && indian.map { later.categories[$0].items.map(\.spice) == ["Garam masala"] && later.categories[$0 - 1].builtIn == "Asiatisk" } == true
                  && later.knownBuiltIns?.contains("spice:Furikake") == true && later.upgrade() == false)

        // A built-in spice that was replaced by one with another name: the old entry goes, the new one comes.
        var replaced = Library.seeded()
        if let c = replaced.categories.firstIndex(where: { $0.items.contains { $0.spice == "Allkrydder" } }),
           let i = replaced.categories[c].items.firstIndex(where: { $0.spice == "Allkrydder" }) {
            replaced.categories[c].items[i].spice = "A spice that is gone"
        }
        replaced.knownBuiltIns = replaced.knownBuiltIns?.filter { $0 != "spice:Allkrydder" }
        let replacedCount = replaced.allItems.count
        _ = replaced.upgrade()
        check("a built-in spice that no longer exists is replaced by its successor",
              replaced.allItems.count == replacedCount && !replaced.allItems.contains { $0.spice == "A spice that is gone" }
                  && replaced.allItems.filter { $0.spice == "Allkrydder" }.count == 1 && replaced.upgrade() == false)
    }

    /// Writes a tiny two-row workbook using the system zip tool.
    private static func makeXLSX(in folder: URL) -> URL? {
        let root = folder.appendingPathComponent("xlsx")
        let files: [String: String] = [
            "[Content_Types].xml": #"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/></Types>"#,
            "xl/sharedStrings.xml": #"<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>navn</t></si><si><t>antall</t></si><si><t>Kanel</t></si><si><r><t>Tim</t></r><r><t>ian</t></r></si></sst>"#,
            "xl/worksheets/sheet1.xml": #"<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row><row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>3</v></c></row><row r="3"><c r="A3" t="s"><v>3</v></c><c r="B3"><v>12</v></c></row></sheetData></worksheet>"#,
        ]
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
        let out = folder.appendingPathComponent("test.xlsx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = root
        zip.arguments = ["-q", "-r", out.path, "."]
        zip.standardOutput = Pipe()
        guard (try? zip.run()) != nil else { return nil }
        zip.waitUntilExit()
        return zip.terminationStatus == 0 ? out : nil
    }
}
