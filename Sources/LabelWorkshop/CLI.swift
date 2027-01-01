import AppKit
import Combine
import CoreGraphics

/// Command-line helpers used for verification and scripting (no GUI needed).
enum CLI {
    static func writePNG(_ image: CGImage, to path: String) {
        let rep = NSBitmapImageRep(cgImage: image)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    private static func sheet(cells: Int, columns: Int, cell: Int, draw: (Int, CGContext, CGRect) -> Void) -> CGImage? {
        let rows = (cells + columns - 1) / columns
        guard let ctx = LabelRenderer.makeContext(width: columns * cell, height: rows * cell, gray: false) else { return nil }
        ctx.setFillColor(gray: 0.85, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: columns * cell, height: rows * cell))
        for i in 0..<cells {
            let rect = CGRect(x: (i % columns) * cell, y: (i / columns) * cell, width: cell, height: cell)
            ctx.saveGState()
            draw(i, ctx, rect)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    private static func size(named id: String?) -> LabelSize {
        guard let id else { return LabelCatalog.standard }
        if let match = LabelCatalog.all.first(where: { $0.id == id || $0.name == id }) { return match }
        // "round:50" or "40x30" (paper width x length); add --landscape to turn the design a quarter turn.
        return DebugHooks.paper(named: id, rotated: CommandLine.arguments.contains("--landscape")) ?? LabelCatalog.standard
    }

    /// Returns true when a CLI command was handled.
    static func handle(_ args: [String]) -> Bool {
        guard args.count >= 2 else { return false }
        setvbuf(stdout, nil, _IONBF, 0)
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        switch args[1] {
        case "--icon-sheet":
            let out = args.count > 2 ? args[2] : "icons.png"
            let icons = SpiceIcons.all
            if let img = sheet(cells: icons.count, columns: 8, cell: 160, draw: { i, ctx, rect in
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.fill(rect.insetBy(dx: 4, dy: 4))
                SpiceIcons.draw(icons[i].id, in: rect.insetBy(dx: 16, dy: 16), ctx: ctx)
            }) { writePNG(img, to: out) }
            return true

        case "--spice-sheet":
            let out = args.count > 2 ? args[2] : "spices.png"
            let style = SpiceStyle(rawValue: value("--style") ?? "classic") ?? .classic
            let language = SpiceLanguage(rawValue: value("--language") ?? "norwegian") ?? .norwegian
            let labelSize = size(named: value("--size"))
            let mono = args.contains("--mono")
            // --offset n --limit n pick a page; --long-names keeps only the names that are hardest to fit.
            let limit = Int(value("--limit") ?? "") ?? SpiceLibrary.all.count
            var pool = SpiceLibrary.all
            if args.contains("--long-names") {
                pool = pool.filter { (language == .english ? $0.english : $0.name).count >= 13 || $0.name.contains("-") || $0.name.contains("á") }
            }
            let spices = Array(pool.dropFirst(Int(value("--offset") ?? "") ?? 0).prefix(limit))
            let ppm = CGFloat(Double(value("--ppm") ?? "") ?? 8)
            let cell = max(Int(max(labelSize.widthMM, labelSize.heightMM) * ppm), mono ? LabelRenderer.headDots : 0) + 16
            if let img = sheet(cells: spices.count, columns: Int(value("--columns") ?? "") ?? 8, cell: cell, draw: { i, ctx, rect in
                let doc = SpiceTemplates.make(spices[i], size: labelSize, style: style, language: language)
                let image: CGImage?
                if mono {
                    image = LabelRenderer.monoBitmap(for: doc, settings: PrintSettings()).cgImage()
                } else {
                    image = LabelRenderer.image(for: doc, pxPerMM: ppm)
                }
                guard let image else { return }
                let w = CGFloat(image.width), h = CGFloat(image.height)
                ctx.translateBy(x: rect.midX - w / 2, y: rect.midY + h / 2)
                ctx.scaleBy(x: 1, y: -1)
                ctx.interpolationQuality = .none
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }) { writePNG(img, to: out) }
            return true

        case "--render":
            // --render <document.label> <out.png> [--mono]
            guard args.count > 3, let data = try? Data(contentsOf: URL(fileURLWithPath: args[2])),
                  let doc = try? LabelDocument.load(data) else {
                FileHandle.standardError.write("usage: --render <document.label> <out.png> [--mono]\n".data(using: .utf8)!)
                exit(2)
            }
            let image = args.contains("--mono")
                ? LabelRenderer.monoBitmap(for: doc, settings: PrintSettings.load()).cgImage()
                : LabelRenderer.image(for: doc, pxPerMM: 16)
            if let image { writePNG(image, to: args[3]) }
            return true

        case "--spice-job":
            // --spice-job <spice name> <out.bin> [--size id] [--style s]: raw printer bytes for one label
            guard args.count > 3, let spice = SpiceLibrary.lookup(args[2]) else {
                FileHandle.standardError.write("unknown spice\n".data(using: .utf8)!)
                exit(2)
            }
            let style = SpiceStyle(rawValue: value("--style") ?? "classic") ?? .classic
            let doc = SpiceTemplates.make(spice, size: size(named: value("--size")), style: style, language: .norwegian)
            let job = M110Protocol.job(for: doc, settings: PrintSettings())
            try? job.flattened.write(to: URL(fileURLWithPath: args[3]))
            print("bytes=\(job.flattened.count) lines=\(job.heightDots)")
            return true

        case "--lang-info":
            // Shows which interface language is in effect (see AppLanguage).
            print("current=\(AppLanguage.current) preference=\(AppLanguage.preference) system=\(AppLanguage.systemLanguage) bundle=\(Bundle.main.preferredLocalizations)")
            print("sample: \(tr("Skriv ut")) / \(trf("Skriv ut %lld etiketter", 3))")
            return true
        case "--self-test":
            exit(SelfTest.run() ? 0 : 1)

        case "--scan":
            // --scan [seconds]: list printers this Mac can see (Bluetooth LE, USB serial).
            let seconds = Double(args.count > 2 ? args[2] : "") ?? 8
            let manager = PrinterManager()
            manager.startScan()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            print("bluetooth: \(manager.bluetoothMessage)")
            for device in manager.devices {
                print("\(device.likely ? "*" : " ") \(device.kindLabel)\t\(device.name)\t\(device.id)\t\(device.rssi.map(String.init) ?? "")")
            }
            if manager.devices.isEmpty { print("no devices found") }
            return true

        case "--status":
            let manager = PrinterManager()
            manager.log = { print("  " + $0) }
            manager.forceWithResponse = args.contains("--with-response")
            manager.startScan()
            RunLoop.main.run(until: Date().addingTimeInterval(8))
            guard let device = manager.selectedDevice, device.likely else { print("no M110 found"); exit(3) }
            print("querying \(device.name)")
            Task { @MainActor in
                do {
                    try await manager.queryStatus()
                    // --listen <seconds>: stay connected and log whatever the printer says on its own.
                    if let seconds = Double(value("--listen") ?? "") {
                        print("listening for \(Int(seconds)) s")
                        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                        try await manager.queryStatus()
                    }
                    print("battery=\(manager.battery.map(String.init) ?? "?") paperOut=\(manager.paperOut) coverOpen=\(manager.coverOpen)")
                    exit(0)
                } catch { print("failed: \(error.localizedDescription)"); exit(4) }
            }
            RunLoop.main.run()
            return true

        case "--print-spice":
            // --print-spice <name> [--size id] [--style s] [--device id]: print one label on the first likely printer.
            // The name is a Norwegian name, a name the spice had in an earlier version, or its English name.
            // Special names: "linjal" (ruler pattern across the whole head) and "kalibrering" (frame + cross).
            var settings = PrintSettings.load()
            // --head-dots <n>: experiment with rows wider than the 384 dots the head is known to have.
            if let dots = Int(value("--head-dots") ?? ""), dots % 8 == 0, (8...432).contains(dots) {
                let base = PrinterModel.m110
                PrinterModel.current = PrinterModel(id: base.id, name: base.name, dotsPerMM: base.dotsPerMM, headDots: dots,
                                                    printableWidthMM: Double(dots) / Double(base.dotsPerMM), nameHints: base.nameHints)
            }
            if let a = value("--align"), let alignment = HeadAlignment(rawValue: a) { settings.alignment = alignment }
            if let x = Double(value("--x") ?? "") { settings.xOffsetMM = x }
            if let y = Double(value("--y") ?? "") { settings.yOffsetMM = y }
            // --speed 1…5 and --hold <seconds> (stay alive after the print) are for timing tests.
            if let speed = Int(value("--speed") ?? ""), (1...5).contains(speed) { settings.speed = speed }
            let style = SpiceStyle(rawValue: value("--style") ?? "classic") ?? .classic
            var wanted = args.count > 2 ? args[2].lowercased() : ""
            if wanted == "ruler" { wanted = "linjal" }
            if wanted == "calibration" { wanted = "kalibrering" }
            var doc: LabelDocument
            if wanted == "linjal" {
                doc = SpiceTemplates.rulers(heightMM: size(named: value("--size")).heightMM, widthMM: PrinterModel.current.headWidthMM)
                settings.alignment = .center; settings.xOffsetMM = 0; settings.yOffsetMM = 0; settings.applyBaseline = false
            } else if wanted == "kalibrering" {
                doc = SpiceTemplates.calibration(for: size(named: value("--size")))
            } else if let spice = SpiceLibrary.lookup(wanted) {
                doc = SpiceTemplates.make(spice, size: size(named: value("--size")), style: style, language: .norwegian)
            } else {
                FileHandle.standardError.write("unknown spice\n".data(using: .utf8)!)
                exit(2)
            }
            if wanted != "linjal", value("--x") != nil || value("--y") != nil {
                settings.setOffset(x: Double(value("--x") ?? ""), y: Double(value("--y") ?? ""), for: doc.size)
            }
            switch value("--media") {
            case "continuous": doc.size.media = .continuous
            case "blackmark": settings.transparentLabels = true
            case "gap": settings.transparentLabels = false
            default: break
            }
            if args.contains("--save-settings") { settings.save() }
            // Experiments for comparing with the vendor's behaviour on paper (command line only):
            //   --tag <text>  small text under the centre, to tell test prints apart
            //   --narrow      rows as wide as the label instead of the full head; the printer places them
            if let tag = value("--tag") {
                var mark = LabelElement(kind: .text, x: doc.size.widthMM / 2 - 8, y: doc.size.heightMM * 0.68, width: 16, height: 4)
                mark.text = tag
                mark.fontSize = 3
                doc.elements.append(mark)
            }
            var bitmap = LabelRenderer.monoBitmap(for: doc, settings: settings)
            if args.contains("--narrow") {
                var flush = settings
                flush.alignment = .left
                flush.setOffset(x: 0, for: doc.size)
                flush.xOffsetMM = 0
                let full = LabelRenderer.monoBitmap(for: doc, settings: flush)
                let paperDots = Int((doc.size.paperWidthMM * LabelRenderer.dotsPerMM).rounded())
                let bytes = min(full.bytesPerRow, (paperDots + 7) / 8)
                var narrow = MonoBitmap(width: bytes * 8, height: full.height)
                for row in 0..<full.height {
                    for b in 0..<bytes { narrow.data[row * bytes + b] = full.data[row * full.bytesPerRow + b] }
                }
                bitmap = narrow
            }
            let media: MediaType = settings.transparentLabels && doc.size.media == .gap ? .blackMark : doc.size.media
            let job = M110Protocol.job(bitmap: bitmap, media: media, settings: settings)
            print("job: \(bitmap.bytesPerRow) bytes per row, \(bitmap.height) rows, media \(String(format: "%02x", media.rawValue)), header \(job.header.map { $0.map { String(format: "%02x", $0) }.joined(separator: " ") }.joined(separator: " | "))")
            if let preview = value("--preview"), let image = bitmap.cgImage() {
                writePNG(image, to: preview)
            }
            if args.contains("--dry-run") { print("dry run: \(job.flattened.count) bytes"); return true }
            let manager = PrinterManager()
            manager.log = { print("  " + $0) }
            manager.forceWithResponse = args.contains("--with-response")
            manager.skipStatusQueries = args.contains("--no-status")
            manager.startScan()
            RunLoop.main.run(until: Date().addingTimeInterval(8))
            if let wanted = value("--device") { manager.selectedID = wanted }
            guard let device = manager.selectedDevice, device.likely || value("--device") != nil else {
                print("no M110 found (\(manager.bluetoothMessage))")
                exit(3)
            }
            print("printing on \(device.name) [\(device.kindLabel)] \(job.flattened.count) bytes, \(job.heightDots) lines")
            let statusLog = manager.$statusLine.removeDuplicates().sink { if !$0.isEmpty { print("status: \($0)") } }
            let progressLog = manager.$progress.map { Int($0 * 4) }.removeDuplicates().sink { print("progress: \($0 * 25) %") }
            defer { statusLog.cancel(); progressLog.cancel() }
            Task { @MainActor in
                do {
                    try await manager.print([job])
                    print("ok: \(manager.statusLine) battery=\(manager.battery.map(String.init) ?? "?")")
                    // Listen a little longer so late printer messages show up in the log.
                    let hold = Double(value("--hold") ?? "") ?? 3
                    try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
                    print("end: connected=\(manager.isConnected) battery=\(manager.battery.map(String.init) ?? "?")")
                    exit(0)
                } catch {
                    print("failed: \(error.localizedDescription)")
                    exit(4)
                }
            }
            RunLoop.main.run()
            return true

        case "--app-icon":
            let out = args.count > 2 ? args[2] : "icon.png"
            let side = 1024
            guard let ctx = LabelRenderer.makeContext(width: side, height: side, gray: false) else { return true }
            let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
            ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
            // A red tile with the label printer seen from the front, drawn in a 200-unit design space (y down).
            let unit = tile.width / 180
            let yDown = ctx.ctm.d < 0
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                let top = (y - 10) * unit
                return CGRect(x: tile.minX + (x - 10) * unit,
                              y: yDown ? tile.minY + top : tile.maxY - top - h * unit,
                              width: w * unit, height: h * unit)
            }
            func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
                CGPath(roundedRect: rect, cornerWidth: radius * unit, cornerHeight: radius * unit, transform: nil)
            }
            ctx.saveGState()
            ctx.clip()
            let colors = [CGColor(red: 0.89, green: 0.34, blue: 0.24, alpha: 1),
                          CGColor(red: 0.72, green: 0.20, blue: 0.12, alpha: 1)] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                let topY = yDown ? tile.minY : tile.maxY, bottomY = yDown ? tile.maxY : tile.minY
                ctx.drawLinearGradient(gradient, start: CGPoint(x: tile.midX, y: topY),
                                       end: CGPoint(x: tile.midX, y: bottomY), options: [])
            }
            ctx.restoreGState()
            let dark = CGColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 1)
            let accent = CGColor(red: 0.89, green: 0.34, blue: 0.24, alpha: 1)
            func fill(_ rect: CGRect, radius: CGFloat, _ color: CGColor) {
                ctx.addPath(rounded(rect, radius))
                ctx.setFillColor(color)
                ctx.fillPath()
            }
            let white = CGColor(gray: 1, alpha: 1)
            // The label on its way up out of the printer, with two text lines
            fill(box(66, 40, 68, 62), radius: 5, white)
            fill(box(78, 54, 44, 6), radius: 3, dark)
            fill(box(86, 67, 28, 5), radius: 2.5, CGColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 0.55))
            // The printer seen from the front: body, paper slot, button and indicator light
            fill(box(44, 86, 112, 76), radius: 16, white)
            fill(box(58, 86, 84, 7), radius: 3.5, dark)
            ctx.setStrokeColor(dark)
            ctx.setLineWidth(4 * unit)
            ctx.strokeEllipse(in: box(119, 129, 14, 14))
            ctx.setFillColor(accent)
            ctx.fillEllipse(in: box(60, 132, 8, 8))
            if let img = ctx.makeImage() { writePNG(img, to: out) }
            return true

        default:
            // An unknown option must not silently start the app.
            if args[1].hasPrefix("--") {
                print("Unknown option \(args[1]). See README.md for the command line options.")
                exit(2)
            }
            return false
        }
    }
}
