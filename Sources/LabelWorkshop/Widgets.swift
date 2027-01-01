import SwiftUI

// MARK: - Shared look of the three tabs

enum Theme {
    /// Padding inside every panel.
    static let padding: CGFloat = 14
    static let sidePanelWidth: CGFloat = 280
    static let panel = Color(nsColor: .windowBackgroundColor)
    /// Calm backdrop behind labels and cards (the system's under-page grey is too heavy in light mode).
    static let workArea = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.86, alpha: 1)
    })
    static let card = Color(nsColor: .controlBackgroundColor)
    static let hairline = Color.primary.opacity(0.1)
}

/// Title at the top of a panel, with an optional explanation below.
struct PanelTitle: View {
    let title: String
    var subtitle: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title3.weight(.semibold)).lineLimit(1)
            if !subtitle.isEmpty {
                Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Heading of a group of controls inside a panel.
struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Rounded tile that shows whether it is the chosen one.
struct ChoiceBackground: View {
    let selected: Bool
    var radius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
    }
}

// MARK: - Thumbnails

/// Picture of a label, cached under a key the caller changes whenever the label changes.
struct LabelThumbnail: View {
    let key: String
    var side: CGFloat = 66
    /// Fills the width it is given (a square), drawn sharp enough for `side` points.
    var flexible = false
    let document: () -> LabelDocument
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 600
        return cache
    }()

    private var image: CGImage? {
        let cacheKey = "\(key)@\(Int(side))" as NSString
        if let hit = Self.cache.object(forKey: cacheKey) { return hit }
        let doc = document()
        let ppm = side * 2 / max(doc.size.widthMM, doc.size.heightMM)
        guard let image = LabelRenderer.image(for: doc, pxPerMM: ppm) else { return nil }
        Self.cache.setObject(image, forKey: cacheKey)
        return image
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
            } else {
                Color.clear
            }
        }
        .frame(width: flexible ? nil : side, height: flexible ? nil : side)
        .frame(maxWidth: flexible ? .infinity : nil)
        .aspectRatio(flexible ? 1 : nil, contentMode: .fit)
    }
}

// MARK: - Small controls

struct NumberField: View {
    @Binding var value: Double
    var unit: String = ""
    var step: Double = 1

    var body: some View {
        HStack(spacing: 4) {
            TextField("", value: $value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 56)
                .multilineTextAlignment(.trailing)
            Stepper("", value: $value, step: step).labelsHidden()
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary).font(.caption).fixedSize() }
        }
    }
}

/// System symbols offered as icons in the Design tab.
enum SymbolCatalog {
    /// The names are Norwegian localization keys; show them through `tr`.
    static let categories: [(name: String, symbols: [String])] = [
        ("Mat", ["fork.knife", "cup.and.saucer", "birthday.cake", "carrot", "fish", "wineglass", "mug", "takeoutbag.and.cup.and.straw",
                 "popcorn", "frying.pan", "refrigerator", "oven", "microwave", "waterbottle", "basket"]),
        ("Dyr", ["pawprint", "hare", "tortoise", "bird", "ant", "ladybug", "cat", "dog", "lizard", "fossil.shell"]),
        ("Natur", ["leaf", "tree", "sun.max", "moon", "cloud", "snowflake", "drop", "flame", "bolt", "mountain.2", "camera.macro", "globe"]),
        ("Hjem", ["house", "bed.double", "sofa", "lamp.desk", "washer", "shower", "bathtub", "toilet", "key", "lock", "trash",
                  "lightbulb", "powerplug", "tv", "door.left.hand.closed", "wrench.and.screwdriver", "hammer", "paintbrush"]),
        ("Kontor", ["folder", "doc", "book", "pencil", "scissors", "paperclip", "envelope", "phone", "printer", "calendar", "tag",
                    "archivebox", "shippingbox", "briefcase", "cart", "creditcard", "desktopcomputer", "cable.connector"]),
        ("Klær", ["tshirt", "shoe", "bag", "eyeglasses", "backpack", "hanger", "handbag", "suitcase"]),
        ("Helse", ["pills", "cross.case", "heart.fill", "bandage", "stethoscope", "syringe", "thermometer.medium", "figure.walk", "dumbbell"]),
        ("Fest", ["gift", "party.popper", "balloon", "star.fill", "sparkles", "heart", "crown", "music.note", "camera"]),
        ("Tegn", ["exclamationmark.triangle", "checkmark.circle", "xmark.circle", "arrow.right", "arrow.up", "questionmark.circle",
                  "info.circle", "hand.raised", "nosign", "wifi", "battery.100", "arrow.3.trianglepath", "bell", "pin"]),
        ("Transport", ["car", "bicycle", "airplane", "bus", "tram", "sailboat", "fuelpump", "figure.child"]),
    ]
}

/// Renders one of the built-in spice icons, following the current text colour.
struct SpiceIconView: View {
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                SpiceIcons.draw(id, in: CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3), ctx: cg, inverted: scheme == .dark)
            }
        }
    }
}


/// Own line drawing of the label printer this app is made for.
struct PrinterIllustration: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let ink = GraphicsContext.Shading.color(Color(white: 0.22))
            let line = StrokeStyle(lineWidth: max(1.2, w * 0.03), lineCap: .round, lineJoin: .round)
            // Label coming out of the top.
            let label = CGRect(x: w * 0.30, y: h * 0.04, width: w * 0.40, height: h * 0.34)
            ctx.fill(Path(roundedRect: label, cornerRadius: w * 0.03), with: .color(.white))
            ctx.stroke(Path(roundedRect: label, cornerRadius: w * 0.03), with: ink, style: line)
            ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.40, y: h * 0.10, width: w * 0.20, height: w * 0.20)), with: ink, style: line)
            // Body with rounded corners and the lid seam.
            let body = CGRect(x: w * 0.10, y: h * 0.30, width: w * 0.80, height: h * 0.64)
            ctx.fill(Path(roundedRect: body, cornerRadius: w * 0.14), with: .color(Color(white: 0.96)))
            ctx.stroke(Path(roundedRect: body, cornerRadius: w * 0.14), with: ink, style: line)
            var slot = Path()
            slot.move(to: CGPoint(x: w * 0.24, y: h * 0.40)); slot.addLine(to: CGPoint(x: w * 0.76, y: h * 0.40))
            ctx.stroke(slot, with: ink, style: line)
            var seam = Path()
            seam.move(to: CGPoint(x: w * 0.10, y: h * 0.58)); seam.addLine(to: CGPoint(x: w * 0.90, y: h * 0.58))
            ctx.stroke(seam, with: .color(Color(white: 0.6)), style: StrokeStyle(lineWidth: 1))
            // Power button and indicator.
            ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.44, y: h * 0.68, width: w * 0.12, height: w * 0.12)), with: ink, style: line)
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.72, y: h * 0.72, width: w * 0.05, height: w * 0.05)), with: .color(.green))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

