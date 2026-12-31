import Foundation
import CoreGraphics

/// Minimal SVG path parser (M L H V C S Q Z, absolute and relative).
enum SVGPath {
    private enum Token { case cmd(Character), num(CGFloat) }

    private static func tokenize(_ d: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        func flush() {
            if !current.isEmpty, let v = Double(current) { tokens.append(.num(CGFloat(v))) }
            current = ""
        }
        for ch in d {
            if ch.isLetter {
                flush(); tokens.append(.cmd(ch))
            } else if ch == "-" {
                flush(); current = "-"
            } else if ch.isNumber || ch == "." {
                current.append(ch)
            } else {
                flush()
            }
        }
        flush()
        return tokens
    }

    static func parse(_ d: String) -> CGPath {
        let tokens = tokenize(d)
        let path = CGMutablePath()
        var i = 0
        var cmd: Character = "M"
        var cur = CGPoint.zero
        var start = CGPoint.zero
        var lastCtrl: CGPoint? = nil

        func num() -> CGFloat {
            guard i < tokens.count, case .num(let v) = tokens[i] else { i += 1; return 0 }
            i += 1
            return v
        }
        func point(_ rel: Bool) -> CGPoint {
            let x = num(), y = num()
            return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
        }

        while i < tokens.count {
            if case .cmd(let c) = tokens[i] {
                cmd = c
                i += 1
                if c == "Z" || c == "z" {
                    path.closeSubpath(); cur = start; lastCtrl = nil
                    continue
                }
            }
            let rel = cmd.isLowercase
            switch Character(cmd.uppercased()) {
            case "M":
                let p = point(rel)
                path.move(to: p); cur = p; start = p; lastCtrl = nil
                cmd = rel ? "l" : "L"
            case "L":
                let p = point(rel)
                path.addLine(to: p); cur = p; lastCtrl = nil
            case "H":
                let x = num()
                cur = CGPoint(x: rel ? cur.x + x : x, y: cur.y)
                path.addLine(to: cur); lastCtrl = nil
            case "V":
                let y = num()
                cur = CGPoint(x: cur.x, y: rel ? cur.y + y : y)
                path.addLine(to: cur); lastCtrl = nil
            case "C":
                let c1 = point(rel), c2 = point(rel), p = point(rel)
                path.addCurve(to: p, control1: c1, control2: c2)
                cur = p; lastCtrl = c2
            case "S":
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = point(rel), p = point(rel)
                path.addCurve(to: p, control1: c1, control2: c2)
                cur = p; lastCtrl = c2
            case "Q":
                let c = point(rel), p = point(rel)
                path.addQuadCurve(to: p, control: c)
                cur = p; lastCtrl = nil
            default:
                i += 1
            }
        }
        return path
    }
}

/// Simple line-art icons drawn in a 100 × 100 box. Designed to stay legible at 203 dpi.
enum SpiceIcons {
    enum Ink {
        case fill, cut, line(CGFloat), cutLine(CGFloat)
    }

    indirect enum Op {
        case path(String, Ink)
        case oval(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Ink)  // cx, cy, rx, ry, rotation°, ink
        case group(CGFloat, CGFloat, CGFloat, [Op])                    // rotation°, pivot x, pivot y
        case shift(CGFloat, CGFloat, [Op])                             // dx, dy
    }

    struct Icon: Identifiable {
        let id: String
        /// Norwegian name, used as the localization key.
        let name: String
        let ops: [Op]
        var displayName: String { tr(name) }
    }

    // Shorthands
    private static func F(_ d: String) -> Op { .path(d, .fill) }
    private static func S(_ d: String, _ w: CGFloat = 5) -> Op { .path(d, .line(w)) }
    private static func C(_ d: String) -> Op { .path(d, .cut) }
    private static func CS(_ d: String, _ w: CGFloat = 3) -> Op { .path(d, .cutLine(w)) }
    private static func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Op { .oval(x, y, r, r, 0, .fill) }
    private static func cutDot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Op { .oval(x, y, r, r, 0, .cut) }
    private static func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ w: CGFloat = 5) -> Op { .oval(x, y, r, r, 0, .line(w)) }
    private static func O(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ rot: CGFloat, _ ink: Ink = .fill) -> Op {
        .oval(x, y, rx, ry, rot, ink)
    }
    private static func G(_ rot: CGFloat, _ px: CGFloat, _ py: CGFloat, _ ops: [Op]) -> Op { .group(rot, px, py, ops) }
    private static func radial(_ count: Int, _ ops: [Op], offset: CGFloat = 0) -> [Op] {
        (0..<count).map { G(offset + CGFloat($0) * 360 / CGFloat(count), 50, 50, ops) }
    }
    private static func berry(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> [Op] {
        [dot(x, y, r), cutDot(x - r * 0.3, y - r * 0.3, r * 0.22)]
    }
    private static func cube(_ cx: CGFloat, _ cy: CGFloat, _ s: CGFloat) -> [Op] {
        let dx = s * 0.87, dy = s * 0.5
        let hex = "M\(cx) \(cy - s) L\(cx + dx) \(cy - dy) L\(cx + dx) \(cy + dy) L\(cx) \(cy + s) L\(cx - dx) \(cy + dy) L\(cx - dx) \(cy - dy) Z"
        let inner = "M\(cx) \(cy) L\(cx - dx) \(cy - dy) M\(cx) \(cy) L\(cx + dx) \(cy - dy) M\(cx) \(cy) L\(cx) \(cy + s)"
        return [S(hex, 4.5), S(inner, 3.5)]
    }

    private static let leafShape: [Op] = [
        S("M50 90 C22 70 22 34 50 8 C78 34 78 70 50 90 Z", 5),
        S("M50 98 L50 28", 4),
        S("M50 72 L34 58 M50 72 L66 58 M50 54 L37 42 M50 54 L63 42", 3.5),
    ]
    private static let smallLeaf: [Op] = [
        S("M50 88 C32 74 32 52 50 38 C68 52 68 74 50 88 Z", 4.5),
        S("M50 88 L50 54", 3.5),
    ]
    private static let cloveShape: [Op] = [
        dot(50, 14, 9),
        F("M37 30 L31 13 L44 24 Z"), F("M63 30 L69 13 L56 24 Z"),
        F("M40 26 L60 26 C59 50 56 76 52 96 L48 96 C44 76 41 50 40 26 Z"),
    ]

    static let all: [Icon] = [
        Icon(id: "leaf", name: "Blad", ops: leafShape),
        Icon(id: "bayleaf", name: "Laurbærblad", ops: [G(38, 50, 52, leafShape)]),
        Icon(id: "basil", name: "Bladkvast", ops: [
            S("M50 90 C22 70 24 36 50 12 C76 36 78 70 50 90 Z", 5),
            S("M50 98 L50 32", 4),
            S("M50 70 L36 58 M50 70 L64 58 M50 52 L39 42 M50 52 L61 42", 3.5),
            G(-62, 50, 92, smallLeaf), G(62, 50, 92, smallLeaf),
        ]),
        Icon(id: "sprig", name: "Urtekvist", ops: [
            S("M50 98 C48 70 52 40 50 14", 4),
            O(35, 78, 13, 7, 28), O(65, 78, 13, 7, -28),
            O(36, 60, 12, 6.5, 28), O(64, 60, 12, 6.5, -28),
            O(38, 43, 10.5, 6, 28), O(62, 43, 10.5, 6, -28),
            O(40, 28, 9, 5, 28), O(60, 28, 9, 5, -28),
            O(50, 11, 5.5, 9, 0),
        ]),
        Icon(id: "rosemary", name: "Rosmarin", ops: [
            S("M50 98 L50 8", 4.5),
            S("M50 88 L28 72 M50 88 L72 72 M50 76 L28 60 M50 76 L72 60 M50 64 L29 48 M50 64 L71 48 M50 52 L31 36 M50 52 L69 36 M50 40 L34 25 M50 40 L66 25 M50 28 L38 14 M50 28 L62 14", 4),
        ]),
        Icon(id: "dill", name: "Dill", ops: [
            S("M50 98 L50 52", 4),
            S("M50 52 L20 26 M50 52 L35 16 M50 52 L50 12 M50 52 L65 16 M50 52 L80 26", 3.5),
            dot(20, 26, 6.5), dot(35, 16, 6.5), dot(50, 12, 6.5), dot(65, 16, 6.5), dot(80, 26, 6.5),
            S("M50 84 L30 70 M50 84 L70 70 M50 70 L36 60 M50 70 L64 60", 3.5),
        ]),
        Icon(id: "chives", name: "Gressløk", ops: [
            S("M44 94 L24 16 M47 94 L38 6 M50 94 L52 4 M53 94 L66 8 M56 94 L78 20", 5),
            S("M38 72 L62 72", 7),
        ]),
        Icon(id: "parsley", name: "Persille", ops: [
            S("M50 98 L50 56 M50 76 L28 62 M50 76 L72 62", 4.5),
            dot(50, 22, 14), dot(35, 34, 12), dot(65, 34, 12), dot(50, 44, 13),
            dot(22, 54, 10), dot(30, 66, 8), dot(78, 54, 10), dot(70, 66, 8),
        ]),
        Icon(id: "chili", name: "Chili", ops: [
            F("M58 26 C80 28 84 56 64 72 C50 84 34 90 14 90 C32 82 42 70 44 56 C45 44 44 32 58 26 Z"),
            S("M60 25 C62 16 68 9 78 7", 6),
            CS("M68 42 C70 52 66 60 60 66", 3),
        ]),
        Icon(id: "bellpepper", name: "Paprika", ops: [
            S("M50 30 C36 22 14 30 14 54 C14 78 30 92 40 92 C46 92 48 88 50 88 C52 88 54 92 60 92 C70 92 86 78 86 54 C86 30 64 22 50 30 Z", 5),
            S("M37 34 C31 50 33 74 40 90 M63 34 C69 50 67 74 60 90", 3.5),
            S("M50 30 C50 20 52 13 60 7", 6.5),
        ]),
        Icon(id: "peppercorns", name: "Pepperkorn", ops:
            berry(34, 38, 16) + berry(67, 36, 14) + berry(51, 66, 17) + berry(22, 70, 10) + berry(80, 68, 11)
        ),
        Icon(id: "grains", name: "Runde frø", ops: [
            dot(30, 28, 7.5), dot(53, 22, 7.5), dot(74, 32, 7.5), dot(40, 48, 7.5), dot(62, 52, 7.5),
            dot(22, 64, 7.5), dot(46, 72, 7.5), dot(70, 74, 7.5), dot(84, 54, 6.5), dot(16, 44, 6.5), dot(56, 90, 6.5), dot(30, 86, 6.5),
        ]),
        Icon(id: "seeds", name: "Frø", ops: [
            O(28, 28, 6.5, 13, 30), O(54, 20, 6.5, 13, -20), O(78, 36, 6.5, 13, 60), O(42, 52, 6.5, 13, -50),
            O(68, 64, 6.5, 13, 15), O(22, 72, 6.5, 13, 70), O(48, 84, 6.5, 13, -30), O(84, 84, 6, 11, 40),
        ]),
        Icon(id: "ribbedseeds", name: "Stripete frø", ops: [
            G(30, 30, 30, [O(30, 30, 8, 20, 0, .line(4)), S("M30 12 L30 48", 3)]),
            G(-35, 68, 30, [O(68, 30, 8, 20, 0, .line(4)), S("M68 12 L68 48", 3)]),
            G(75, 36, 72, [O(36, 72, 8, 20, 0, .line(4)), S("M36 54 L36 90", 3)]),
            G(10, 74, 70, [O(74, 70, 8, 20, 0, .line(4)), S("M74 52 L74 88", 3)]),
        ]),
        Icon(id: "garlic", name: "Hvitløk", ops: [
            S("M50 12 C50 28 20 40 20 64 C20 84 36 92 50 92 C64 92 80 84 80 64 C80 40 50 28 50 12 Z", 5),
            S("M50 30 C39 50 39 74 50 92 M50 30 C61 50 61 74 50 92", 3.5),
            S("M50 14 L50 4", 5.5),
        ]),
        Icon(id: "onion", name: "Løk", ops: [
            S("M50 26 C24 28 12 46 12 62 C12 82 32 92 50 92 C68 92 88 82 88 62 C88 46 76 28 50 26 Z", 5),
            S("M50 26 C32 44 32 74 50 92 M50 26 C68 44 68 74 50 92", 3.5),
            S("M50 26 C48 17 44 10 36 6 M50 26 C52 17 56 10 64 6", 4.5),
        ]),
        Icon(id: "ginger", name: "Ingefær", ops: [
            S("M14 60 C10 48 22 40 32 46 C34 32 46 28 54 36 C60 22 80 24 78 38 C92 38 94 56 82 60 C88 72 76 84 64 76 C56 88 38 86 36 74 C26 78 16 72 14 60 Z", 5),
            S("M32 46 C36 52 36 58 34 64 M54 36 C56 44 54 50 50 54 M82 60 C76 58 72 58 68 62", 3.5),
        ]),
        Icon(id: "cinnamon", name: "Kanel", ops: [
            S("M10 55 L76 15 L84 29 L18 69 Z", 4.5), S("M16 60 L78 23", 3),
            S("M17 77 L85 49 L91 63 L23 91 Z", 4.5), S("M22 83 L86 57", 3),
        ]),
        Icon(id: "staranise", name: "Stjerneanis", ops:
            radial(8, [S("M50 50 C40 40 41 22 50 8 C59 22 60 40 50 50 Z", 4), dot(50, 27, 3.8)])
        ),
        Icon(id: "clove", name: "Nellik", ops: [
            .shift(-17, 0, [G(-14, 50, 55, cloveShape)]), .shift(17, 0, [G(14, 50, 55, cloveShape)]),
        ]),
        Icon(id: "nutmeg", name: "Muskat", ops: [
            O(50, 52, 31, 39, 0, .line(5)),
            S("M34 40 C44 46 40 54 48 58 C56 62 52 70 62 76", 3.5),
            S("M50 26 C58 32 54 40 64 46", 3.5), S("M32 62 C38 66 36 72 44 78", 3.5),
        ]),
        Icon(id: "cardamom", name: "Kardemomme", ops: [
            G(28, 54, 46, [
                O(54, 46, 21, 38, 0, .line(5)),
                S("M54 10 C46 30 46 62 54 82 M54 10 C62 30 62 62 54 82", 3.5),
            ]),
            dot(14, 78, 5), dot(26, 88, 5), dot(10, 92, 4),
        ]),
        Icon(id: "vanilla", name: "Vanilje", ops: [
            S("M30 94 C42 66 60 42 90 22", 7), S("M52 94 C60 76 72 58 94 46", 7),
            O(30, 17, 9, 5.5, -90, .line(3.5)), O(42.4, 26, 9, 5.5, -18, .line(3.5)), O(37.6, 40.5, 9, 5.5, 54, .line(3.5)),
            O(22.4, 40.5, 9, 5.5, 126, .line(3.5)), O(17.6, 26, 9, 5.5, 198, .line(3.5)),
            dot(30, 30, 4.5),
        ]),
        Icon(id: "flower", name: "Blomst", ops:
            radial(6, [S("M50 50 C37 40 38 22 50 8 C62 22 63 40 50 50 Z", 4)]) + [dot(50, 50, 7)]
        ),
        Icon(id: "juniper", name: "Bær", ops: [
            S("M12 88 C40 72 60 42 88 12", 4.5),
            S("M32 74 L22 56 M32 74 L50 82 M54 52 L42 36 M54 52 L72 60 M72 30 L62 16 M72 30 L88 36", 4),
        ] + berry(38, 50, 10) + berry(62, 76, 10) + berry(78, 52, 9)),
        Icon(id: "lemon", name: "Sitron", ops: [
            S("M10 52 C20 46 22 28 50 26 C78 24 82 46 90 52 C82 58 78 80 50 78 C22 80 20 58 10 52 Z", 5),
            F("M50 26 C52 12 66 6 78 8 C76 22 62 28 50 26 Z"),
            dot(40, 46, 2.5), dot(56, 60, 2.5), dot(62, 44, 2.5), dot(42, 64, 2.5),
        ]),
        Icon(id: "salt", name: "Saltbøsse", ops: [
            S("M31 42 L27 92 L73 92 L69 42 Z", 5),
            F("M28 42 C28 16 72 16 72 42 Z"),
            cutDot(41, 31, 3), cutDot(50, 26, 3), cutDot(59, 31, 3),
            S("M36 62 L64 62 M35 74 L65 74", 3.5),
        ]),
        Icon(id: "crystals", name: "Krystaller", ops: cube(34, 62, 24) + cube(70, 66, 18) + cube(58, 26, 16)),
        Icon(id: "bowl", name: "Skål med pulver", ops: [
            S("M10 52 L90 52 C90 78 70 92 50 92 C30 92 10 78 10 52 Z", 5),
            F("M22 50 C30 28 44 20 50 20 C56 20 70 28 78 50 Z"),
        ]),
        Icon(id: "mortar", name: "Morter", ops: [
            S("M54 44 L84 8", 10),
            F("M12 44 L88 44 C88 70 72 86 50 86 C28 86 12 70 12 44 Z"),
            F("M34 84 L66 84 L72 95 L28 95 Z"),
            CS("M22 56 L78 56", 3),
        ]),
        Icon(id: "flame", name: "Flamme", ops: [
            F("M52 4 C56 26 82 40 82 64 C82 84 66 96 50 96 C34 96 18 84 18 64 C18 50 28 42 32 28 C38 38 42 42 46 44 C44 30 44 16 52 4 Z"),
            C("M50 56 C56 64 62 70 62 78 C62 86 56 90 50 90 C44 90 38 86 38 78 C38 70 46 66 50 56 Z"),
        ]),
        Icon(id: "pizza", name: "Pizza", ops: [
            S("M10 22 C36 9 64 9 90 22 L50 95 Z", 5),
            S("M15 32 C38 21 62 21 85 32", 3.5),
            dot(40, 44, 5.5), dot(61, 46, 5.5), dot(50, 66, 5.5),
        ]),
        Icon(id: "taco", name: "Taco", ops: [
            S("M8 76 C8 42 28 22 50 22 C72 22 92 42 92 76 Z", 5),
            S("M20 76 C20 52 34 37 50 37 C66 37 80 52 80 76", 3.5),
            dot(38, 60, 4.5), dot(53, 52, 4.5), dot(64, 62, 4.5), dot(49, 68, 4.5),
        ]),
        Icon(id: "fish", name: "Fisk", ops: [
            S("M8 50 C26 24 58 24 74 50 C58 76 26 76 8 50 Z", 5),
            S("M72 50 L93 30 L93 70 Z", 5),
            dot(26, 45, 4), S("M42 36 C47 45 47 55 42 64", 3.5),
        ]),
        Icon(id: "drumstick", name: "Kyllinglår", ops: [
            O(40, 40, 30, 24, -42, .line(5)),
            S("M58 62 L78 84", 9), dot(84, 80, 7), dot(75, 90, 7),
        ]),
        Icon(id: "gingerbread", name: "Pepperkakemann", ops: [
            dot(50, 20, 14),
            S("M22 46 L78 46", 15), S("M50 36 L50 62", 20), S("M48 60 L34 90", 15), S("M52 60 L66 90", 15),
            cutDot(45, 17, 2.4), cutDot(55, 17, 2.4), CS("M44 24 C48 28 52 28 56 24", 2.2),
            cutDot(50, 44, 2.8), cutDot(50, 55, 2.8),
        ]),
    ]

    static let byID: [String: Icon] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func draw(_ id: String, in rect: CGRect, ctx: CGContext, inverted: Bool = false) {
        guard let icon = byID[id] else { return }
        let side = min(rect.width, rect.height)
        ctx.saveGState()
        ctx.translateBy(x: rect.midX - side / 2, y: rect.midY - side / 2)
        ctx.scaleBy(x: side / 100, y: side / 100)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let ink = CGColor(gray: inverted ? 1 : 0, alpha: 1)
        let paper = CGColor(gray: inverted ? 0 : 1, alpha: 1)
        for op in icon.ops { draw(op, ctx: ctx, ink: ink, paper: paper) }
        ctx.restoreGState()
    }

    private static func draw(_ op: Op, ctx: CGContext, ink: CGColor, paper: CGColor) {
        switch op {
        case .path(let d, let style):
            paint(SVGPath.parse(d), style, ctx: ctx, ink: ink, paper: paper)
        case .oval(let cx, let cy, let rx, let ry, let rot, let style):
            ctx.saveGState()
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: rot * .pi / 180)
            paint(CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry), transform: nil),
                  style, ctx: ctx, ink: ink, paper: paper)
            ctx.restoreGState()
        case .group(let rot, let px, let py, let ops):
            ctx.saveGState()
            ctx.translateBy(x: px, y: py)
            ctx.rotate(by: rot * .pi / 180)
            ctx.translateBy(x: -px, y: -py)
            for child in ops { draw(child, ctx: ctx, ink: ink, paper: paper) }
            ctx.restoreGState()
        case .shift(let dx, let dy, let ops):
            ctx.saveGState()
            ctx.translateBy(x: dx, y: dy)
            for child in ops { draw(child, ctx: ctx, ink: ink, paper: paper) }
            ctx.restoreGState()
        }
    }

    private static func paint(_ path: CGPath, _ style: Ink, ctx: CGContext, ink: CGColor, paper: CGColor) {
        ctx.addPath(path)
        switch style {
        case .fill:
            ctx.setFillColor(ink); ctx.fillPath()
        case .cut:
            ctx.setFillColor(paper); ctx.fillPath()
        case .line(let w):
            ctx.setStrokeColor(ink); ctx.setLineWidth(w); ctx.strokePath()
        case .cutLine(let w):
            ctx.setStrokeColor(paper); ctx.setLineWidth(w); ctx.strokePath()
        }
    }
}
