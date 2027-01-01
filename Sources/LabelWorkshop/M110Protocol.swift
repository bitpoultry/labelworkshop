import Foundation

/// Phomemo M110 raster protocol (ESC/POS dialect, 203 dpi, 384-dot head).
struct PrintJob {
    let header: [Data]
    let raster: Data
    let footer: Data
    let heightDots: Int

    /// Media type byte of the job (0a gap, 0b continuous, 26 black mark), nil when the header has none.
    var media: UInt8? {
        header.last { $0.count == 3 && $0[$0.startIndex] == 0x1f && $0[$0.startIndex + 1] == 0x11 }.map { $0[$0.startIndex + 2] }
    }

    /// Whole job as one byte stream (USB serial, CUPS raw queue, file export).
    var flattened: Data {
        var out = Data()
        header.forEach { out.append($0) }
        out.append(raster)
        out.append(footer)
        return out
    }
}

enum M110Protocol {
    static func job(bitmap: MonoBitmap, media: MediaType, settings: PrintSettings) -> PrintJob {
        let speed = UInt8(min(max(settings.speed, 1), 5))
        let density = UInt8(min(max(settings.density, 1), 15))
        let header: [Data] = [
            // ESC @ first: clears whatever an interrupted job left behind (the vendor app does the same).
            Data([0x1b, 0x40]),
            Data([0x1b, 0x4e, 0x0d, speed]),
            Data([0x1b, 0x4e, 0x04, density]),
            Data([0x1f, 0x11, media.rawValue]),
        ]
        let widthBytes = bitmap.bytesPerRow
        let rows = bitmap.height
        var raster = Data([0x1d, 0x76, 0x30, 0x00,
                           UInt8(widthBytes & 0xff), UInt8(widthBytes >> 8),
                           UInt8(rows & 0xff), UInt8(rows >> 8)])
        raster.append(contentsOf: bitmap.data[0..<(rows * widthBytes)])
        let footer = Data([0x1f, 0xf0, 0x05, 0x00, 0x1f, 0xf0, 0x03, 0x00])
        return PrintJob(header: header, raster: raster, footer: footer, heightDots: rows)
    }

    static func job(for doc: LabelDocument, settings: PrintSettings, values: [String: String] = Placeholders.standard()) -> PrintJob {
        job(bitmap: LabelRenderer.monoBitmap(for: doc, settings: settings, values: values), media: settings.transparentLabels && doc.size.media == .gap ? .blackMark : doc.size.media, settings: settings)
    }

    // Status queries (replies arrive as 1A <type> <value>).
    static let queryBattery = Data([0x1f, 0x11, 0x08])
    static let queryPaper = Data([0x1f, 0x11, 0x11])
    static let queryCover = Data([0x1f, 0x11, 0x12])
    /// Media type stored in the printer (reply `1a 0c <type>`).
    static let queryMedia = Data([0x1f, 0x11, 0x19])

    /// Feeds one label in the given media mode: a 1 × 1 blank raster, as the vendor's feed button sends.
    static func feedOneLabel(media: UInt8) -> [Data] {
        [Data([0x1b, 0x40]), Data([0x1f, 0x11, media]), Data([0x1d, 0x76, 0x30, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00])]
    }
}
