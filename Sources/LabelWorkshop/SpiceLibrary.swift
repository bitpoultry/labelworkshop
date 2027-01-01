import Foundation

struct Spice: Identifiable, Hashable {
    let name: String        // Norwegian
    let english: String
    let icon: String
    let category: String
    /// Names the spice had in earlier versions; stored libraries and the command line still find it by them.
    var aliases: [String] = []
    /// The Norwegian name identifies the spice in stored libraries.
    var id: String { name }
    /// Name shown in lists: follows the interface language (the label text follows `SpiceLanguage`).
    var displayName: String { AppLanguage.isEnglish ? english : name }
}

enum SpiceLanguage: String, CaseIterable, Identifiable, Codable {
    case norwegian, english, both
    var id: String { rawValue }
    /// Language names are shown in their own language, whatever the interface language is.
    var displayName: String {
        switch self {
        case .norwegian: return "Norsk"
        case .english: return "English"
        case .both: return tr("Begge")
        }
    }
    /// Label language for new spice labels: the interface language.
    static var standard: SpiceLanguage { AppLanguage.isEnglish ? .english : .norwegian }
}

enum SpiceStyle: String, CaseIterable, Identifiable, Codable {
    case classic, arc, banner, textOnly
    case inverted, stamp, split, bigIcon, lines, ribbon, monogram, footer, doubleRing, sideStripe, boxed, dotted
    var id: String { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .classic: return "Klassisk"
        case .arc: return "Buet tekst"
        case .banner: return "Banner"
        case .textOnly: return "Kun tekst"
        case .inverted: return "Invertert"
        case .stamp: return "Stempel"
        case .split: return "Delt"
        case .bigIcon: return "Stort ikon"
        case .lines: return "Linjer"
        case .ribbon: return "Bånd"
        case .monogram: return "Monogram"
        case .footer: return "Bunnfelt"
        case .doubleRing: return "Dobbel ring"
        case .sideStripe: return "Sidestripe"
        case .boxed: return "Innrammet"
        case .dotted: return "Prikkekant"
        }
    }
    /// Styles whose black areas run to the edge of the label; they are drawn without the ring.
    var bleeds: Bool { [.banner, .inverted, .split, .ribbon, .footer, .sideStripe].contains(self) }
    var displayName: String { tr(nameKey) }
}

enum SpiceLibrary {
    /// Norwegian category names, used as localization keys (show them through `tr`): first by type of
    /// spice, then the blends by cuisine.
    static let categories = [
        "Salt og pepper", "Basis", "Urter", "Frø og hele krydder", "Sterkt", "Søtt og baking", "Blandinger",
        "Meksikansk og tex-mex", "Amerikansk", "Italiensk og middelhav", "Asiatisk", "Indisk",
    ]

    private static func s(_ name: String, _ english: String, _ icon: String, _ category: Int, was aliases: String...) -> Spice {
        Spice(name: name, english: english, icon: icon, category: categories[category], aliases: aliases)
    }

    static let all: [Spice] = [
        // Salt og pepper
        s("Salt", "Salt", "salt", 0),
        s("Havsalt", "Sea salt", "crystals", 0),
        s("Flaksalt", "Flaky salt", "crystals", 0),
        s("Himalayasalt", "Himalayan salt", "crystals", 0),
        s("Lettsalt", "Low-sodium salt", "salt", 0),
        s("Urtesalt", "Herb salt", "salt", 0),
        s("Hvitløksalt", "Garlic salt", "garlic", 0, was: "Hvitløkssalt"),
        s("Sellerisalt", "Celery salt", "salt", 0),
        s("Røyksalt", "Smoked salt", "crystals", 0),
        s("Sort pepper", "Black pepper", "peppercorns", 0, was: "Pepper"),
        s("Hvit pepper", "White pepper", "peppercorns", 0),
        s("Rosépepper", "Pink pepper", "peppercorns", 0),
        s("Peppermix", "Pepper mix", "peppercorns", 0, was: "Pepperblanding"),
        s("Sitronpepper", "Lemon pepper", "lemon", 0),
        s("Hvitløkspepper", "Garlic pepper", "garlic", 0),
        s("MSG", "MSG", "crystals", 0),
        // Basis
        s("Paprika", "Paprika", "bellpepper", 1),
        s("Røkt paprika", "Smoked paprika", "bellpepper", 1),
        s("Karri", "Curry powder", "bowl", 1),
        s("Curry", "Curry", "bowl", 1),
        s("Gurkemeie", "Turmeric", "ginger", 1),
        s("Ingefær", "Ginger", "ginger", 1),
        s("Hvitløkspulver", "Garlic powder", "garlic", 1),
        s("Løkpulver", "Onion powder", "onion", 1),
        s("Spisskummen", "Cumin", "ribbedseeds", 1),
        s("Koriander", "Coriander", "grains", 1),
        s("Muskatnøtt", "Nutmeg", "nutmeg", 1, was: "Muskat"),
        s("Muskatnøtt (malt)", "Ground nutmeg", "nutmeg", 1),
        // Urter
        s("Oregano", "Oregano", "sprig", 2),
        s("Basilikum", "Basil", "basil", 2),
        s("Timian", "Thyme", "sprig", 2),
        s("Rosmarin", "Rosemary", "rosemary", 2),
        s("Salvie", "Sage", "leaf", 2),
        s("Merian", "Marjoram", "sprig", 2),
        s("Estragon", "Tarragon", "rosemary", 2),
        s("Dill", "Dill", "dill", 2),
        s("Persille", "Parsley", "parsley", 2),
        s("Gressløk", "Chives", "chives", 2),
        s("Mynte", "Mint", "basil", 2),
        s("Laurbærblad", "Bay leaves", "bayleaf", 2),
        s("Løpstikke", "Lovage", "parsley", 2),
        s("Kjørvel", "Chervil", "parsley", 2),
        // Frø og hele krydder
        s("Karve", "Caraway", "ribbedseeds", 3),
        s("Fennikelfrø", "Fennel seeds", "ribbedseeds", 3),
        s("Anis", "Anise", "ribbedseeds", 3),
        s("Korianderfrø", "Coriander seeds", "grains", 3),
        s("Sennepsfrø", "Mustard seeds", "grains", 3),
        s("Sesamfrø", "Sesame seeds", "seeds", 3),
        s("Valmuefrø", "Poppy seeds", "grains", 3),
        s("Bukkehornkløver", "Fenugreek", "seeds", 3),
        s("Einebær", "Juniper berries", "juniper", 3),
        s("Allehånde", "Allspice", "peppercorns", 3),
        s("Nellik", "Cloves", "clove", 3),
        s("Nellikspiker", "Whole cloves", "clove", 3),
        s("Nellik (malt)", "Ground cloves", "clove", 3),
        s("Allehånde (malt)", "Ground allspice", "peppercorns", 3),
        s("Stjerneanis (malt)", "Ground star anise", "staranise", 3),
        s("Kanelstang", "Cinnamon sticks", "cinnamon", 3),
        s("Stjerneanis", "Star anise", "staranise", 3),
        s("Kardemomme", "Cardamom", "cardamom", 3),
        s("Safran", "Saffron", "flower", 3),
        s("Sumak", "Sumac", "juniper", 3, was: "Sumac"),
        // Sterkt
        s("Chili", "Chili", "chili", 4),
        s("Chiliflak", "Chili flakes", "chili", 4, was: "Chili flakes"),
        s("Chilipulver", "Chili powder", "chili", 4),
        s("Kajennepepper", "Cayenne pepper", "chili", 4, was: "Cayennepepper"),
        s("Chipotle", "Chipotle", "chili", 4),
        s("Chili de árbol", "Chile de árbol", "chili", 4),
        s("Guajillo", "Guajillo", "chili", 4),
        s("Ancho", "Ancho", "chili", 4),
        s("Pasilla", "Pasilla", "chili", 4),
        s("Peperoncino", "Peperoncino", "chili", 4),
        s("Gochugaru", "Gochugaru", "chili", 4),
        // Søtt og baking
        s("Kanel", "Cinnamon", "cinnamon", 5),
        s("Vanilje", "Vanilla", "vanilla", 5),
        s("Vaniljestang", "Vanilla pod", "vanilla", 5),
        s("Vaniljesukker", "Vanilla sugar", "vanilla", 5),
        s("Kanelsukker", "Cinnamon sugar", "cinnamon", 5),
        s("Pepperkakekrydder", "Gingerbread spice", "gingerbread", 5),
        s("Gløggkrydder", "Mulled wine spice", "staranise", 5),
        s("Gresskarkrydder", "Pumpkin spice", "nutmeg", 5),
        s("Kakao", "Cocoa", "bowl", 5),
        s("Bakepulver", "Baking powder", "bowl", 5),
        s("Natron", "Baking soda", "bowl", 5),
        s("Hjortetakksalt", "Baker's ammonia", "crystals", 5),
        // Blandinger
        s("Grillkrydder", "Grill seasoning", "flame", 6),
        s("Allkrydder", "All-purpose seasoning", "mortar", 6),
        s("Potetkrydder", "Potato seasoning", "mortar", 6),
        s("Pommes frites-krydder", "French fry seasoning", "salt", 6),
        s("Kyllingkrydder", "Chicken seasoning", "drumstick", 6),
        s("Fiskekrydder", "Fish seasoning", "fish", 6),
        s("Kebabkrydder", "Kebab seasoning", "flame", 6),
        s("Chilikrydder", "Chili seasoning", "chili", 6),
        // Meksikansk og tex-mex
        s("Tacokrydder", "Taco seasoning", "taco", 7),
        s("Fajitakrydder", "Fajita seasoning", "bellpepper", 7),
        s("Enchiladakrydder", "Enchilada seasoning", "taco", 7),
        s("Guacamolekrydder", "Guacamole seasoning", "bowl", 7),
        s("Chili-lime-krydder", "Chili-lime seasoning", "lemon", 7),
        s("Meksikansk oregano", "Mexican oregano", "sprig", 7),
        s("Achiote", "Achiote", "seeds", 7),
        s("Epazote", "Epazote", "leaf", 7),
        // Amerikansk
        s("Cajunkrydder", "Cajun seasoning", "flame", 8),
        s("Sjømatkrydder", "Seafood seasoning", "fish", 8),
        s("BBQ-rub", "BBQ rub", "flame", 8),
        s("Dry-rub", "Dry rub", "flame", 8),
        s("Ranchkrydder", "Ranch seasoning", "parsley", 8),
        s("Burgerkrydder", "Burger seasoning", "mortar", 8),
        s("Biffkrydder", "Steak seasoning", "peppercorns", 8),
        // Italiensk og middelhav
        s("Italiensk krydder", "Italian seasoning", "basil", 9),
        s("Pizzakrydder", "Pizza seasoning", "pizza", 9),
        s("Provencekrydder", "Herbes de Provence", "sprig", 9),
        s("Za'atar", "Za'atar", "sprig", 9),
        s("Ras el hanout", "Ras el hanout", "mortar", 9),
        s("Baharat", "Baharat", "mortar", 9),
        s("Harissakrydder", "Harissa spice", "chili", 9),
        // Asiatisk
        s("Five spice", "Five-spice", "staranise", 10),
        s("Sichuanpepper", "Sichuan pepper", "peppercorns", 10),
        s("Shichimi togarashi", "Shichimi togarashi", "chili", 10),
        s("Furikake", "Furikake", "seeds", 10),
        s("Sansho", "Sansho pepper", "peppercorns", 10),
        s("Wasabipulver", "Wasabi powder", "bowl", 10),
        s("Svart sesam", "Black sesame", "seeds", 10),
        s("Sitrongress", "Lemongrass", "chives", 10),
        s("Galangal", "Galangal", "ginger", 10),
        s("Thaibasilikum", "Thai basil", "basil", 10),
        s("Limeblad", "Lime leaves", "bayleaf", 10),
        s("Pho-krydder", "Pho spice", "staranise", 10),
        // Indisk
        s("Garam masala", "Garam masala", "mortar", 11),
        s("Tandoori masala", "Tandoori masala", "flame", 11, was: "Tandoori"),
        s("Raitakrydder", "Raita seasoning", "bowl", 11),
        s("Chaat masala", "Chaat masala", "mortar", 11),
        s("Karriblader", "Curry leaves", "bayleaf", 11),
    ]

    /// Lower-case Norwegian names and earlier names → spice.
    private static let byName: [String: Spice] = {
        var index: [String: Spice] = [:]
        for spice in all { for alias in spice.aliases { index[alias.lowercased()] = spice } }
        // Current names win over earlier names of other spices.
        for spice in all { index[spice.name.lowercased()] = spice }
        return index
    }()

    /// The spice with this identifier (Norwegian name) or one of its earlier names.
    static func find(_ id: String) -> Spice? { byName[id.lowercased()] }

    /// For the command line: Norwegian name, earlier name or English name, upper or lower case.
    static func lookup(_ text: String) -> Spice? {
        let wanted = text.trimmingCharacters(in: .whitespaces).lowercased()
        return byName[wanted] ?? all.first { $0.english.lowercased() == wanted }
    }

    /// The spices of version 1.2 by the category they were in then, under the names they had then.
    /// A library stored by that version knows these and no others (see `Library.upgrade`).
    static let version1: [(category: String, names: [String])] = [
        ("Basis", ["Salt", "Havsalt", "Flaksalt", "Urtesalt", "Pepper", "Hvit pepper", "Sitronpepper", "Paprika", "Røkt paprika",
                   "Karri", "Gurkemeie", "Ingefær", "Hvitløkspulver", "Hvitløkssalt", "Løkpulver", "Spisskummen", "Koriander",
                   "Muskat", "Muskatnøtt (malt)", "Curry", "MSG"]),
        ("Urter", ["Oregano", "Basilikum", "Timian", "Rosmarin", "Salvie", "Merian", "Estragon", "Dill", "Persille", "Gressløk",
                   "Mynte", "Laurbærblad", "Løpstikke", "Kjørvel"]),
        ("Frø og hele krydder", ["Karve", "Fennikelfrø", "Anis", "Korianderfrø", "Sennepsfrø", "Sesamfrø", "Valmuefrø",
                                 "Bukkehornkløver", "Einebær", "Allehånde", "Rosépepper", "Nellik", "Nellikspiker", "Nellik (malt)",
                                 "Allehånde (malt)", "Stjerneanis (malt)", "Kanelstang", "Sumac", "Stjerneanis", "Kardemomme",
                                 "Safran", "Sumak"]),
        ("Sterkt", ["Chili", "Chiliflak", "Chili flakes", "Chilipulver", "Cayennepepper", "Chipotle"]),
        ("Søtt og baking", ["Kanel", "Vanilje", "Vaniljesukker", "Kanelsukker", "Pepperkakekrydder", "Kakao", "Bakepulver", "Natron",
                            "Hjortetakksalt"]),
        ("Blandinger", ["Grillkrydder", "Dry-rub", "Tacokrydder", "Pizzakrydder", "Kyllingkrydder", "Fiskekrydder", "Kebabkrydder",
                        "Provencekrydder", "Italiensk krydder", "Garam masala", "Tandoori", "Ras el hanout", "Za'atar", "Five spice",
                        "Gløggkrydder", "Pepperblanding"]),
    ]
}

enum SpiceTemplates {
    /// Title of the calibration prints; these are kept out of the print history.
    static let calibrationTitle = tr("Kalibrering")
    static let fontFamily = "Avenir Next Condensed"
    /// The print head is 48 mm wide, so wider labels keep their content inside ~47 mm.
    static let maxPrintWidth = LabelSize.maxPrintWidthMM

    private static func text(_ string: String, x: Double, y: Double, w: Double, h: Double, size: Double) -> LabelElement {
        var el = LabelElement(kind: .text, x: x, y: y, width: w, height: h)
        el.text = string
        el.fontName = fontFamily
        el.fontSize = size
        return el
    }

    private static func icon(_ id: String, cx: Double, cy: Double, side: Double) -> LabelElement {
        var el = LabelElement(kind: .icon, x: cx - side / 2, y: cy - side / 2, width: side, height: side)
        el.iconID = "spice:\(id)"
        return el
    }

    /// Last parts of long Norwegian compound names, where such a name may be broken over two lines.
    private static let compoundEndings = ["krydder", "pulver", "pepper", "sukker", "kløver", "basilikum", "salt"]

    /// Names of more than one word are split over two lines at the most even break. Long names may
    /// also break after a hyphen ("Pommes frites-" / "krydder"), and long compound words before their
    /// last part.
    static func twoLines(_ name: String) -> String {
        // Pieces that can start a new line, each with the separator that goes before it on the same line.
        var pieces: [(text: String, joiner: String)] = []
        for word in name.split(separator: " ").map(String.init) {
            var parts = [word]
            if name.count > 12 {
                parts = []
                var current = ""
                for character in word {
                    current.append(character)
                    if character == "-" { parts.append(current); current = "" }
                }
                if !current.isEmpty { parts.append(current) }
                // A hyphen at the very end of the name is no place to break.
                if parts.count > 1, let last = parts.last, last == "-" { parts = [word] }
            }
            for (index, part) in parts.enumerated() { pieces.append((part, index == 0 ? " " : "")) }
        }
        guard pieces.count > 1 else {
            // One long compound word: break it before its last part, with a hyphen ("Guacamole-" / "krydder").
            let lower = name.lowercased()
            if name.count >= 13, let ending = compoundEndings.first(where: { lower.hasSuffix($0) && name.count - $0.count >= 4 }) {
                return String(name.dropLast(ending.count)) + "-\n" + String(name.suffix(ending.count))
            }
            return name
        }
        func line(_ range: Range<Int>) -> String {
            var out = ""
            for index in range { out += (index == range.lowerBound ? "" : pieces[index].joiner) + pieces[index].text }
            return out
        }
        var best = 1, bestDiff = Int.max
        for i in 1..<pieces.count {
            let diff = abs(line(0..<i).count - line(i..<pieces.count).count)
            // Prefer a break at a space over one after a hyphen when they are equally even.
            if diff < bestDiff || (diff == bestDiff && pieces[i].joiner == " " && pieces[best].joiner != " ") { bestDiff = diff; best = i }
        }
        return line(0..<best) + "\n" + line(best..<pieces.count)
    }

    /// Draws a spice label. `name` is the user's own text for it; nil prints the built-in name in the
    /// label language. The result remembers what it was made from (`LabelDocument.source`).
    static func make(_ spice: Spice, name: String? = nil, size: LabelSize, style: SpiceStyle, language: SpiceLanguage, border: Bool = true) -> LabelDocument {
        let plain = name ?? (language == .english ? spice.english : spice.name)
        let primary = [.arc, .stamp, .bigIcon, .monogram].contains(style) ? plain : twoLines(plain)
        let split = primary.contains("\n")
        let secondary = name == nil && language == .both && spice.english.lowercased() != spice.name.lowercased() ? spice.english : nil
        var doc = LabelDocument(title: name ?? (language == .english ? spice.english : spice.displayName), size: size)
        doc.source = SpiceSource(spice: spice.id, name: name, style: style, language: language)
        let W = size.widthMM, H = size.heightMM
        // Part of the design the print head reaches (the whole label unless the paper is over 47 mm wide).
        let printable = size.printableRect
        let cx = W / 2, cy = H / 2

        let squarish = size.shape == .round || W <= H * 1.25
        if squarish {
            let D = min(printable.width, printable.height)
            let isRound = size.shape == .round
            // A tall label is not a round one with air above and below: positions are spread over the
            // height (V), and pictures and text grow with it as far as the width allows.
            let stretch = isRound ? 1.0 : min(max(printable.height / D, 1), 1.5)
            let V = D * stretch
            let grow = min(stretch, 1.3)
            if border && isRound && !style.bleeds {
                var ring = LabelElement(kind: .shape, x: cx - D / 2 + 0.9, y: cy - D / 2 + 0.9, width: D - 1.8, height: D - 1.8)
                ring.shape = .ellipse
                ring.lineWidth = max(0.35, D * 0.014)
                if style == .doubleRing { ring.borderStyle = .double; ring.lineWidth = max(0.5, D * 0.02) }
                if style == .dotted { ring.borderStyle = .dotted; ring.lineWidth = max(0.6, D * 0.024) }
                ring.isFrame = true
                doc.elements.append(ring)
            }
            // Building blocks of the styles below, in fractions of the label's diameter.
            func block(_ x: Double, _ y: Double, _ w: Double, _ h: Double, white: Bool = false) -> LabelElement {
                var el = LabelElement(kind: .shape, x: x, y: y, width: w, height: h)
                el.shape = .rectangle
                el.filled = true
                el.inverted = white
                return el
            }
            /// The name, one or two lines, in a box centred on the label (or on `centre`).
            func nameBox(y: Double, h: Double, size: Double, w: Double = 0.76, white: Bool = false, centre: Double? = nil) -> LabelElement {
                var label = text(primary, x: (centre ?? cx) - w / 2 * D, y: cy + y * V, w: w * D, h: h * V, size: (split ? size * 0.8 : size) * D * grow)
                if split { label.lineSpacing = -0.06 * D * grow }
                label.inverted = white
                return label
            }
            /// A small line of capitals with wide letter spacing.
            func caption(_ string: String, y: Double, size: Double = 0.085, w: Double = 0.64, white: Bool = false) -> LabelElement {
                // A long name takes two lines instead of shrinking to nothing.
                let long = string.count > 12
                let shown = long ? twoLines(string) : string
                let lines = shown.contains("\n") ? 2.0 : 1.0
                let width = lines > 1 ? max(w, 0.68) : w
                var label = text(shown.uppercased(), x: cx - width / 2 * D, y: cy + y * V, w: width * D, h: size * (lines > 1 ? 2.2 : 1.5) * V, size: size * (lines > 1 ? 0.72 : 1) * D * grow)
                if lines > 1 { label.lineSpacing = -0.02 * D }
                label.letterSpacing = (lines > 1 ? 0.004 : 0.02) * D
                label.inverted = white
                return label
            }
            func subtitle(y: Double, white: Bool = false, w: Double = 0.56) -> LabelElement? {
                guard let secondary else { return nil }
                var label = text(secondary, x: cx - w / 2 * D, y: cy + y * V, w: w * D, h: 0.1 * V, size: 0.085 * D * grow)
                label.bold = false
                label.inverted = white
                return label
            }
            func picture(y: Double, side: Double, white: Bool = false, centre: Double? = nil) -> LabelElement {
                var el = icon(spice.icon, cx: centre ?? cx, cy: cy + y * V, side: side * D * grow)
                el.inverted = white
                return el
            }
            let stackH = V
            switch style {
            case .classic:
                doc.elements.append(icon(spice.icon, cx: cx, cy: cy - (split ? 0.22 : 0.19) * stackH, side: (split ? 0.38 : 0.42) * D * grow))
                if split && secondary == nil {
                    var label = text(primary, x: cx - 0.38 * D, y: cy - 0.01 * stackH, w: 0.76 * D, h: 0.35 * stackH, size: 0.16 * D * grow)
                    label.lineSpacing = -0.06 * D
                    doc.elements.append(label)
                } else {
                    doc.elements.append(text(primary, x: cx - 0.38 * D, y: cy + 0.05 * stackH, w: 0.76 * D, h: 0.22 * stackH, size: 0.19 * D * grow))
                }
                if let secondary {
                    var sub = text(secondary, x: cx - 0.3 * D, y: cy + 0.29 * stackH, w: 0.6 * D, h: 0.1 * stackH, size: 0.085 * D * grow)
                    sub.bold = false
                    doc.elements.append(sub)
                }
            case .arc:
                let inset = isRound ? 2.2 : 1.0
                var arc = LabelElement(kind: .arcText, x: cx - D / 2 + inset, y: cy - D / 2 + inset, width: D - 2 * inset, height: D - 2 * inset)
                arc.text = primary.uppercased()
                arc.fontName = fontFamily
                arc.fontSize = 0.15 * D
                doc.elements.append(arc)
                doc.elements.append(icon(spice.icon, cx: cx, cy: cy + (secondary == nil ? 0.06 : 0.02) * D, side: 0.46 * D))
                if let secondary {
                    var sub = arc
                    sub.id = UUID()
                    sub.text = secondary.uppercased()
                    sub.fontSize = 0.09 * D
                    sub.bold = false
                    sub.arcBottom = true
                    doc.elements.append(sub)
                }
            case .banner:
                doc.elements.append(icon(spice.icon, cx: cx, cy: cy - 0.22 * stackH, side: 0.34 * D * grow))
                let tall = split && secondary == nil
                var band = LabelElement(kind: .shape, x: 0, y: cy - 0.01 * stackH, width: W, height: (tall ? 0.36 : 0.27) * stackH)
                band.shape = .rectangle
                band.filled = true
                doc.elements.append(band)
                var label = text(primary, x: cx - 0.41 * D, y: cy + 0.01 * stackH, w: 0.82 * D, h: (tall ? 0.32 : 0.23) * stackH, size: (tall ? 0.15 : 0.19) * D * grow)
                label.inverted = true
                if tall { label.lineSpacing = -0.06 * D }
                doc.elements.append(label)
                if let secondary {
                    var sub = text(secondary, x: cx - 0.28 * D, y: cy + 0.28 * stackH, w: 0.56 * D, h: 0.1 * stackH, size: 0.085 * D * grow)
                    sub.bold = false
                    doc.elements.append(sub)
                }
            case .textOnly:
                if split && secondary == nil {
                    // Two lines get a taller box, so they are not squeezed into the height of one.
                    var label = text(primary, x: cx - 0.38 * D, y: cy - 0.27 * stackH, w: 0.76 * D, h: 0.54 * stackH, size: 0.22 * D * grow)
                    label.lineSpacing = -0.05 * D
                    doc.elements.append(label)
                } else {
                    doc.elements.append(text(primary, x: cx - 0.41 * D, y: cy - 0.2 * stackH, w: 0.82 * D, h: (secondary == nil ? 0.4 : 0.3) * stackH, size: 0.26 * D * grow))
                }
                if let secondary {
                    var sub = text(secondary, x: cx - 0.32 * D, y: cy + 0.12 * stackH, w: 0.64 * D, h: 0.12 * stackH, size: 0.1 * D * grow)
                    sub.bold = false
                    doc.elements.append(sub)
                }
            case .inverted:
                doc.elements.append(block(0, 0, W, H))
                if isRound {
                    var ring = LabelElement(kind: .shape, x: cx - 0.44 * D, y: cy - 0.44 * V, width: 0.88 * D, height: 0.88 * D)
                    ring.shape = .ellipse
                    ring.lineWidth = max(0.3, D * 0.01)
                    ring.inverted = true
                    doc.elements.append(ring)
                }
                // A two-line name with a second language under it: the stack moves up to make room.
                let crowded = split && secondary != nil
                doc.elements.append(picture(y: crowded ? -0.23 : -0.19, side: crowded ? 0.32 : 0.38, white: true))
                doc.elements.append(nameBox(y: crowded ? -0.04 : 0.03, h: split ? 0.3 : 0.22, size: 0.19, w: 0.7, white: true))
                if let sub = subtitle(y: crowded ? 0.275 : 0.27, white: true, w: crowded ? 0.46 : 0.56) { doc.elements.append(sub) }
            case .stamp:
                var inner = LabelElement(kind: .shape, x: cx - 0.3 * D, y: cy - 0.3 * D, width: 0.6 * D, height: 0.6 * D)
                inner.shape = .ellipse
                inner.lineWidth = max(0.25, D * 0.008)
                inner.borderStyle = .dashed
                doc.elements.append(inner)
                let inset = isRound ? 2.4 : 1.2
                var arc = LabelElement(kind: .arcText, x: cx - D / 2 + inset, y: cy - D / 2 + inset, width: D - 2 * inset, height: D - 2 * inset)
                arc.text = primary.uppercased()
                arc.fontName = fontFamily
                arc.fontSize = 0.115 * D
                arc.letterSpacing = 0.02 * D
                doc.elements.append(arc)
                doc.elements.append(picture(y: 0.01, side: 0.36))
                var below = arc
                below.id = UUID()
                below.text = (secondary ?? "• • •").uppercased()
                below.fontSize = 0.075 * D
                below.bold = secondary == nil
                below.arcBottom = true
                doc.elements.append(below)
            case .split:
                doc.elements.append(block(0, 0, W, cy))
                doc.elements.append(picture(y: -0.22, side: 0.36, white: true))
                let crowded = split && secondary != nil
                doc.elements.append(nameBox(y: crowded ? 0.035 : 0.05, h: split ? (crowded ? 0.26 : 0.3) : 0.22, size: crowded ? 0.18 : 0.2, w: 0.72))
                if let sub = subtitle(y: crowded ? 0.305 : 0.29, w: crowded ? 0.44 : 0.56) { doc.elements.append(sub) }
            case .bigIcon:
                let tight = primary.count > 12 || secondary != nil
                doc.elements.append(picture(y: tight ? -0.13 : -0.08, side: tight ? 0.5 : 0.6))
                doc.elements.append(caption(primary, y: primary.count > 12 || secondary != nil ? 0.19 : 0.25, size: 0.1, w: 0.6))
                if primary.count <= 12, let sub = subtitle(y: 0.33, w: 0.36) { doc.elements.append(sub) }
            case .lines:
                doc.elements.append(picture(y: split ? -0.32 : -0.29, side: split ? 0.2 : 0.24))
                let rule = max(0.25, D * 0.008)
                doc.elements.append(block(cx - 0.32 * D, cy - (split ? 0.2 : 0.15) * V, 0.64 * D, rule))
                doc.elements.append(block(cx - 0.32 * D, cy + (split ? 0.21 : 0.16) * V, 0.64 * D, rule))
                doc.elements.append(nameBox(y: split ? -0.14 : -0.13, h: split ? 0.33 : 0.27, size: split ? 0.21 : 0.2, w: 0.62))
                if let secondary { doc.elements.append(caption(secondary, y: split ? 0.24 : 0.2, size: 0.07, w: 0.5)) }
            case .ribbon:
                doc.elements.append(picture(y: -0.23, side: 0.34))
                let bandH = (split ? 0.32 : 0.24) * D * min(stretch, 1.15), bandY = cy - 0.02 * V
                doc.elements.append(block(cx - 0.46 * D, bandY, 0.92 * D, bandH))
                // The split ends: a white square on its corner over each end of the band.
                let notch = bandH / 2.0.squareRoot()
                for end in [cx - 0.46 * D, cx + 0.46 * D] {
                    var cut = block(end - notch / 2, bandY + bandH / 2 - notch / 2, notch, notch, white: true)
                    cut.rotation = 45
                    doc.elements.append(cut)
                }
                // The name stays inside the band, clear of the notches, however tall the label is.
                var ribbonName = text(primary, x: cx - 0.31 * D, y: bandY + 0.02 * D, w: 0.62 * D, h: bandH - 0.04 * D, size: (split ? 0.136 : 0.17) * D * min(stretch, 1.15))
                if split { ribbonName.lineSpacing = -0.06 * D }
                ribbonName.inverted = true
                doc.elements.append(ribbonName)
                if var sub = subtitle(y: 0) {
                    sub.y = bandY + bandH + 0.02 * D
                    doc.elements.append(sub)
                }
            case .monogram:
                var letter = text(String(plain.prefix(1)).uppercased(), x: cx - 0.25 * D, y: cy - 0.36 * V, w: 0.5 * D, h: 0.5 * V, size: 0.5 * D * grow)
                letter.autoFit = true
                doc.elements.append(letter)
                doc.elements.append(caption(primary, y: primary.count > 12 ? 0.15 : 0.17, size: 0.095, w: 0.62))
                if primary.count <= 12, let sub = subtitle(y: 0.3, w: 0.44) { doc.elements.append(sub) }
            case .footer:
                // A two-line name with a second language under it: the band starts higher to hold both.
                let crowded = split && secondary != nil
                doc.elements.append(block(0, cy + (crowded ? 0.04 : 0.1) * V, W, H))
                doc.elements.append(picture(y: crowded ? -0.2 : -0.17, side: crowded ? 0.4 : 0.44))
                doc.elements.append(nameBox(y: crowded ? 0.06 : 0.12, h: split ? 0.27 : 0.2, size: 0.17, w: 0.6, white: true))
                if let secondary {
                    var sub = text(secondary, x: cx - 0.2 * D, y: cy + (crowded ? 0.34 : 0.33) * V, w: 0.4 * D, h: 0.08 * V, size: 0.07 * D * grow)
                    sub.bold = false
                    sub.inverted = true
                    doc.elements.append(sub)
                }
            case .doubleRing:
                let crowded = split && secondary != nil
                doc.elements.append(picture(y: crowded ? -0.23 : -0.17, side: crowded ? 0.28 : 0.34))
                doc.elements.append(nameBox(y: crowded ? -0.08 : 0.04, h: split ? 0.29 : 0.2, size: 0.17, w: 0.66))
                if let sub = subtitle(y: crowded ? 0.215 : 0.26, w: crowded ? 0.44 : 0.5) { doc.elements.append(sub) }
            case .sideStripe:
                let stripe = cx - 0.14 * D
                doc.elements.append(block(0, 0, stripe, H))
                doc.elements.append(picture(y: 0, side: 0.26 / grow, white: true, centre: cx - 0.3 * D))
                doc.elements.append(nameBox(y: -0.15, h: 0.3, size: 0.16, w: 0.56, centre: cx + 0.17 * D))
                if let secondary {
                    var sub = text(secondary, x: cx - 0.09 * D, y: cy + 0.15 * V, w: 0.5 * D, h: 0.09 * V, size: 0.075 * D * grow)
                    sub.bold = false
                    doc.elements.append(sub)
                }
            case .boxed:
                var box = LabelElement(kind: .shape, x: cx - 0.35 * D, y: cy - 0.1 * V, width: 0.7 * D, height: (split ? 0.4 : 0.34) * V)
                box.shape = .roundedRectangle
                box.cornerRadius = 0.05 * D
                box.lineWidth = max(0.4, D * 0.014)
                doc.elements.append(box)
                // The icon sits on the top edge of the box, which is opened up behind it.
                doc.elements.append(block(cx - 0.15 * D, cy - 0.14 * V, 0.3 * D, 0.08 * V, white: true))
                doc.elements.append(picture(y: -0.15, side: 0.26))
                doc.elements.append(nameBox(y: 0.02, h: split ? 0.26 : 0.19, size: 0.17, w: 0.62))
                if let sub = subtitle(y: split ? 0.32 : 0.27, w: 0.5) { doc.elements.append(sub) }
            case .dotted:
                let crowded = split && secondary != nil
                doc.elements.append(nameBox(y: crowded ? -0.29 : -0.25, h: split ? (crowded ? 0.29 : 0.32) : 0.26, size: crowded ? 0.19 : 0.21, w: crowded ? 0.6 : 0.66))
                if let sub = subtitle(y: 0.03, w: 0.5) { doc.elements.append(sub) }
                doc.elements.append(picture(y: crowded ? 0.25 : 0.23, side: crowded ? 0.24 : 0.28))
            }
            if stretch > 1.05 && style != .arc && style != .stamp {
                // The layouts are drawn for a circle, where the text sits in the widest part. On a tall
                // label the content is centred instead: as a whole, or in each half when a black field
                // from the top or bottom edge divides the label.
                func top(_ e: LabelElement) -> Bool { e.y <= 0.01 }
                func bottom(_ e: LabelElement) -> Bool { e.y + e.height >= H - 0.01 }
                func field(_ e: LabelElement) -> Bool { e.kind == .shape && e.filled && e.rotation == 0 && e.x <= 0.01 && e.x + e.width >= W - 0.01 && top(e) != bottom(e) }
                var zones = [(0.0, H)]
                if let divider = doc.elements.first(where: field) {
                    let edge = top(divider) ? divider.y + divider.height : divider.y
                    zones = [(0, edge), (edge, H)]
                }
                for zone in zones {
                    let members = doc.elements.indices.filter { index in
                        let e = doc.elements[index]
                        let middle = e.y + e.height / 2
                        return !e.isFrame && !field(e) && !(top(e) && bottom(e)) && e.kind != .arcText && middle >= zone.0 && middle <= zone.1
                    }
                    guard let low = members.map({ doc.elements[$0].y }).min(),
                          let high = members.map({ doc.elements[$0].y + doc.elements[$0].height }).max() else { continue }
                    let shift = (zone.0 + zone.1) / 2 - (low + high) / 2
                    for index in members { doc.elements[index].y += shift }
                }
            }
        } else {
            // Wide rectangle: icon left, text right.
            let m = min(1.5, H * 0.08)
            let left = printable.minX + m
            let right = printable.maxX - m
            let top = printable.minY + m
            let innerH = printable.height - 2 * m
            var textLeft = left
            func filledRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> LabelElement {
                var el = LabelElement(kind: .shape, x: x, y: y, width: w, height: h)
                el.shape = .rectangle
                el.filled = true
                return el
            }
            if style == .arc {
                // The name on a gentle curve across the label, the picture under it.
                let span = right - left
                // A circle wider than the label, so that long names do not run down the sides.
                let circle = span * 1.5
                var arc = LabelElement(kind: .arcText, x: cx - circle / 2, y: top, width: circle, height: circle)
                arc.text = plain.uppercased()
                arc.fontName = fontFamily
                arc.fontSize = min(innerH * 0.2, 6)
                arc.letterSpacing = 0.3
                doc.elements.append(arc)
                let side = innerH * (secondary == nil ? 0.5 : 0.4)
                doc.elements.append(icon(spice.icon, cx: cx, cy: top + innerH * (secondary == nil ? 0.68 : 0.58), side: side))
                if let secondary {
                    var sub = text(secondary, x: left, y: top + innerH * 0.82, w: span, h: innerH * 0.18, size: min(innerH * 0.15, 4))
                    sub.bold = false
                    doc.elements.append(sub)
                }
                return doc
            }
            if style == .footer {
                // The picture on top, the name in a black band along the bottom edge.
                let bandTop = top + innerH * (secondary == nil ? 0.58 : 0.5)
                doc.elements.append(filledRect(0, bandTop, W, H - bandTop))
                let side = min(bandTop - top - m * 0.5, right - left)
                doc.elements.append(icon(spice.icon, cx: cx, cy: (top + bandTop) / 2, side: side))
                let bandH = top + innerH - bandTop
                var label = text(plain, x: left, y: bandTop + bandH * 0.04, w: right - left, h: bandH * (secondary == nil ? 0.92 : 0.6), size: min(bandH * 0.75, 9))
                label.inverted = true
                doc.elements.append(label)
                if let secondary {
                    var sub = text(secondary, x: left, y: bandTop + bandH * 0.64, w: right - left, h: bandH * 0.32, size: min(bandH * 0.28, 4))
                    sub.bold = false
                    sub.inverted = true
                    doc.elements.append(sub)
                }
                return doc
            }
            // What the square styles do with black areas and frames, carried over to the wide layout.
            let whiteText = style == .inverted
            let darkIcon = [.inverted, .split].contains(style)
            if style == .inverted { doc.elements.append(filledRect(0, 0, W, H)) }
            if let frameStyle: BorderStyle = [.doubleRing: .double, .dotted: .dotted, .stamp: .dashed, .boxed: .solid][style] {
                var frame = LabelElement(kind: .shape, x: left - m * 0.4, y: top - m * 0.4, width: right - left + m * 0.8, height: innerH + m * 0.8)
                frame.shape = style == .boxed ? .roundedRectangle : .rectangle
                frame.borderStyle = frameStyle
                frame.lineWidth = frameStyle == .solid ? 0.4 : 0.5
                frame.isFrame = true
                doc.elements.append(frame)
                textLeft += m
            }
            if style == .sideStripe {
                // A black stripe down the left edge; picture and name on white beside it.
                let stripe = max(3, W * 0.09)
                doc.elements.append(filledRect(0, 0, printable.minX + stripe, H))
                textLeft = printable.minX + stripe + m
            }
            if style == .lines {
                // A rule along the top and one along the bottom, the whole width of the label.
                doc.elements.append(filledRect(left, top, right - left, 0.35))
                doc.elements.append(filledRect(left, top + innerH - 0.35, right - left, 0.35))
            }
            if style != .textOnly {
                var side = min(innerH, (right - left) * (style == .bigIcon ? 0.5 : 0.34)) - (textLeft > left ? m : 0)
                if style == .lines { side = min(side, innerH - 2 * m) }
                if style == .split { doc.elements.append(filledRect(0, 0, textLeft + side + m / 2, H)) }
                if style == .monogram {
                    doc.elements.append(text(String(plain.prefix(1)).uppercased(), x: textLeft, y: cy - side / 2, w: side, h: side, size: side))
                } else {
                    var picture = icon(spice.icon, cx: textLeft + side / 2, cy: cy, side: side)
                    picture.inverted = darkIcon
                    doc.elements.append(picture)
                }
                textLeft += side + m
            }
            let textW = right - textLeft - (textLeft > left + m && [.doubleRing, .dotted, .stamp, .boxed].contains(style) ? m : 0)
            var mainH = secondary == nil ? innerH : innerH * 0.68
            var mainY = top
            var label = text(primary, x: textLeft, y: top, w: textW, h: mainH, size: min(innerH * 0.6, 9))
            if style == .banner {
                label.inverted = true
                label.filled = true
            }
            if style == .ribbon {
                // A black band with a notched end, the name in white on it.
                mainH = innerH * (secondary == nil ? 0.6 : 0.54)
                mainY = secondary == nil ? cy - mainH / 2 : top + innerH * 0.08
                doc.elements.append(filledRect(textLeft, mainY, right - textLeft, mainH))
                let notch = mainH / 2.0.squareRoot()
                var cut = filledRect(right - notch / 2, mainY + mainH / 2 - notch / 2, notch, notch)
                cut.inverted = true
                cut.rotation = 45
                doc.elements.append(cut)
                label = text(primary, x: textLeft + m * 0.6, y: mainY, w: right - textLeft - mainH / 2 - m, h: mainH, size: min(mainH * 0.58, 9))
                label.inverted = true
            }
            if style == .bigIcon || style == .stamp {
                // A small line of capitals beside a picture that fills the height.
                label.text = primary.uppercased()
                label.fontSize = min(innerH * 0.34, 6)
                label.letterSpacing = 0.25
            }
            if whiteText { label.inverted = true }
            doc.elements.append(label)
            if let secondary {
                var sub = text(secondary, x: textLeft, y: mainY + mainH, w: textW, h: top + innerH - mainY - mainH, size: min(innerH * 0.26, 4))
                sub.bold = false
                sub.inverted = whiteText
                doc.elements.append(sub)
            }
        }
        return doc
    }

    /// Full-head ruler pattern: read off which numbers land on the label edges to find the exact offsets.
    static func rulers(heightMM: Double = 40, widthMM: Double = 48) -> LabelDocument {
        var doc = LabelDocument(title: calibrationTitle, size: LabelSize(name: tr("Linjal"), widthMM: widthMM, heightMM: heightMM, shape: .rectangle))
        func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
            var el = LabelElement(kind: .shape, x: x, y: y, width: w, height: h)
            el.shape = .rectangle
            el.filled = true
            doc.elements.append(el)
        }
        func number(_ n: Int, _ x: Double, _ y: Double) {
            var el = LabelElement(kind: .text, x: x, y: y, width: 4, height: 2.6)
            el.text = String(n)
            el.fontSize = 2.3
            el.autoFit = false
            doc.elements.append(el)
        }
        let midY = heightMM / 2
        bar(0, midY - 0.1, widthMM, 0.25)
        for mm in 0...Int(widthMM) {
            let long = mm % 5 == 0
            bar(Double(mm) - 0.06, midY - (long ? 2.2 : 1), 0.125, long ? 2.2 : 1)
            if long { number(mm, Double(mm) - 2, midY - 5) }
        }
        let midX = (widthMM / 2).rounded(.down)
        bar(midX - 0.1, 0, 0.25, heightMM)
        for mm in 0...Int(heightMM) {
            let long = mm % 5 == 0
            bar(midX, Double(mm) - 0.06, long ? 2.2 : 1, 0.125)
            if long && abs(Double(mm) - midY) > 3 { number(mm, midX + 2.2, Double(mm) - 1.3) }
        }
        return doc
    }

    /// Frame + cross used to calibrate the x/y offset for a given label size.
    static func calibration(for size: LabelSize) -> LabelDocument {
        var doc = LabelDocument(title: calibrationTitle, size: size)
        let W = size.widthMM, H = size.heightMM
        let box = size.printableRect
        var frame = LabelElement(kind: .shape, x: box.minX + 1, y: box.minY + 1, width: box.width - 2, height: box.height - 2)
        if size.shape == .round {
            // A true circle, the same distance from the edge all the way round, so that an uneven gap
            // can only come from the position of the print.
            let side = min(box.width, box.height) - 2
            frame = LabelElement(kind: .shape, x: (W - side) / 2, y: (H - side) / 2, width: side, height: side)
        }
        frame.shape = size.shape == .round ? .ellipse : .rectangle
        frame.lineWidth = 0.3
        doc.elements.append(frame)
        var h = LabelElement(kind: .shape, x: W / 2 - 5, y: H / 2 - 0.15, width: 10, height: 0.3)
        h.shape = .rectangle; h.filled = true
        var v = LabelElement(kind: .shape, x: W / 2 - 0.15, y: H / 2 - 5, width: 0.3, height: 10)
        v.shape = .rectangle; v.filled = true
        doc.elements.append(h)
        doc.elements.append(v)
        var top = LabelElement(kind: .text, x: W / 2 - 8, y: H * 0.14, width: 16, height: min(4, H * 0.2))
        top.text = tr("TOPP ▲")
        top.fontSize = 2.6
        doc.elements.append(top)
        return doc
    }
}

extension LabelDocument {
    /// The same spice label drawn again, optionally in another style, label language or size.
    /// Nil for designs that do not come from a built-in spice.
    func regenerated(style: SpiceStyle? = nil, language: SpiceLanguage? = nil, size: LabelSize? = nil) -> LabelDocument? {
        guard let source, let spice = SpiceLibrary.find(source.spice) else { return nil }
        var doc = SpiceTemplates.make(spice, name: source.name, size: size ?? self.size, style: style ?? source.style, language: language ?? source.language)
        doc.title = title
        return doc
    }

    /// True for a spice label that still looks exactly as it was drawn: nothing moved, changed or added.
    var isUntouchedSpiceDesign: Bool { regenerated().map { sameDesign(as: $0) } ?? false }

    /// The design at another size: an untouched spice label is laid out again for the new size,
    /// anything else is scaled to fit.
    func resized(to newSize: LabelSize) -> LabelDocument {
        guard newSize != size else { return self }
        if isUntouchedSpiceDesign, let fresh = regenerated(size: newSize) { return fresh }
        return scaled(to: newSize)
    }
}
