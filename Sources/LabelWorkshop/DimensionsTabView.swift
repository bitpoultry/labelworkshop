import SwiftUI

/// Dimensions tab: the dimensions of the label open in Design (every label has its own), and how the
/// label lies on that paper in the printer.
struct DimensionsTabView: View {
    @ObservedObject var store: EditorStore

    var body: some View {
        HStack(spacing: 0) {
            PaperSetupPanel(store: store)
                .frame(width: 370)
            Divider()
            PaperPreview(store: store)
        }
    }
}

// MARK: - Paper setup

struct PaperSetupPanel: View {
    @ObservedObject var store: EditorStore

    private var paper: LabelSize { store.document.size }
    private var shopSize: LabelSize? { store.customSizeSelected ? nil : LabelCatalog.shopSize(matching: paper) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PanelTitle(title: tr("Mål for etiketten"),
                           subtitle: store.hasContent
                               ? trf("Målene til «%@», etiketten som er åpen i Design. Hver etikett har sine egne mål.", store.document.title)
                               : tr("Målene til den nye etiketten i Design. Hver etikett har sine egne mål."))
                group(tr("Størrelse")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(LabelCatalog.all) { size in
                            sizeTile(size)
                        }
                        customTile
                    }
                    if store.customSizeSelected {
                        CustomSizeEditor(store: store)
                    }
                }
                group(tr("Retning")) {
                    orientation
                }
                group(tr("Etikettype i skriveren")) {
                    HStack(spacing: 8) {
                        materialTile(transparent: true, title: tr("Gjennomsiktige"), detail: tr("Merke på bærepapiret"))
                        materialTile(transparent: false, title: tr("Hvite"), detail: tr("Mellomrom mellom etikettene"))
                    }
                    Text(tr("Huskes for hver papirstørrelse og mellom hver gang appen åpnes. Med feil type mater skriveren feil."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if paper.paperWidthMM > 48 {
                    Label(trf("Skrivehodet er 48 mm bredt. På %@ mm bredt papir kan omtrent %@ mm langs hver kant ikke skrives ut.",
                              String(format: "%g", paper.paperWidthMM), String(format: "%g", (paper.paperWidthMM - 48) / 2)),
                          systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Theme.padding)
        }
        .background(Theme.panel)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            content()
        }
    }

    /// Drawing of a label to scale (the largest shop size fills the tile height).
    private func shape(_ size: LabelSize, scale: CGFloat = 0.6) -> some View {
        LabelOutline(size: size, zoom: scale)
            .fill(Color.white)
            .overlay(LabelOutline(size: size, zoom: scale).stroke(Color.black.opacity(0.35), lineWidth: 1))
            .frame(width: CGFloat(size.widthMM) * scale, height: CGFloat(size.heightMM) * scale)
            .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
    }

    private func sizeTile(_ size: LabelSize) -> some View {
        Button {
            store.customSizeSelected = false
            store.setSize(size)
        } label: {
            VStack(spacing: 5) {
                shape(size).frame(height: 44)
                Text(verbatim: size.paperDimensionText + " mm").font(.callout.weight(.medium)).lineLimit(1)
                Text(size.isCableLabel ? tr("Kabeletikett") : (size.shape == .round ? tr("Rund") : tr("Rektangulær")))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(ChoiceBackground(selected: shopSize?.id == size.id))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(size.standardName)
    }

    private var customTile: some View {
        Button {
            store.customSizeSelected = true
        } label: {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    .frame(width: 40, height: 30)
                    .overlay(Image(systemName: "ruler").font(.system(size: 14)).foregroundStyle(.secondary))
                    .frame(height: 44)
                Text(tr("Egne mål")).font(.callout.weight(.medium)).lineLimit(1)
                Text(tr("Skriv inn selv")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(ChoiceBackground(selected: store.customSizeSelected))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(tr("Skriv inn bredde, lengde og form selv"))
    }

    /// X × Y or Y × X: the same paper, with the design upright or turned a quarter turn on it.
    @ViewBuilder
    private var orientation: some View {
        if paper.canRotate {
            HStack(spacing: 8) {
                orientationTile(paper.rotated(false))
                orientationTile(paper.rotated(true))
            }
            if paper.isRotated {
                Text(trf("Papiret er det samme (%@ mm). Etiketten skrives ut rotert 90° på det.", paper.paperDimensionText))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(tr("Runde og kvadratiske etiketter er like begge veier."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func orientationTile(_ size: LabelSize) -> some View {
        let scale = min(0.6, 36 / CGFloat(max(size.widthMM, size.heightMM)))
        return Button {
            store.setSize(size)
        } label: {
            HStack(spacing: 8) {
                shape(size, scale: scale)
                    .overlay(
                        // Lines of text show which way the label is read.
                        VStack(spacing: 2.5) {
                            Capsule().fill(Color.black.opacity(0.55)).frame(width: CGFloat(size.widthMM) * scale * 0.6, height: 2)
                            Capsule().fill(Color.black.opacity(0.3)).frame(width: CGFloat(size.widthMM) * scale * 0.4, height: 2)
                        }
                    )
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: size.dimensionText + " mm").font(.callout.weight(.medium)).lineLimit(1)
                    Text(size.widthMM > size.heightMM ? tr("Liggende") : tr("Stående"))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(ChoiceBackground(selected: paper.isRotated == size.isRotated))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(size.isRotated ? tr("Etiketten skrives ut rotert 90° på papiret") : tr("Etiketten skrives ut rett på papiret"))
    }

    private func materialTile(transparent: Bool, title: String, detail: String) -> some View {
        Button {
            store.setTransparentLabels(transparent)
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(transparent ? Color.white.opacity(0.25) : Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: transparent ? [3, 2] : [])))
                    .frame(width: 38, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(ChoiceBackground(selected: store.settings.transparentLabels == transparent))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

/// Width, length and shape typed in by hand, for paper the shop list does not have.
struct CustomSizeEditor: View {
    @ObservedObject var store: EditorStore

    private func update(shape: LabelShape? = nil, width: Double? = nil, height: Double? = nil) {
        let old = store.document.size
        let w = min(max(width ?? (old.shape == .round ? old.nominalDiameterMM : old.paperWidthMM), LabelCatalog.customWidthRange.lowerBound), LabelCatalog.customWidthRange.upperBound)
        let h = min(max(height ?? old.paperHeightMM, LabelCatalog.customHeightRange.lowerBound), LabelCatalog.customHeightRange.upperBound)
        // "Ø 50 mm" typed in by hand is the shop's label: a 48 mm circle on a 50 mm sheet.
        if (shape ?? old.shape) == .round, w == LabelCatalog.round50.nominalDiameterMM { store.setSize(LabelCatalog.round50); return }
        store.setSize(LabelSize.make(shape: shape ?? old.shape, paperWidth: w, paperHeight: h, rotated: old.isRotated))
    }

    var body: some View {
        let paper = store.document.size
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(tr("Form"))
                    Picker("", selection: Binding(get: { paper.shape }, set: { update(shape: $0) })) {
                        Text(tr("Rektangulær")).tag(LabelShape.rectangle)
                        Text(tr("Rund")).tag(LabelShape.round)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    Text(paper.shape == .round ? tr("Diameter") : tr("Bredde"))
                    HStack(spacing: 8) {
                        NumberField(value: Binding(get: { paper.shape == .round ? paper.nominalDiameterMM : paper.paperWidthMM }, set: { update(width: $0) }), unit: paper.shape == .round ? "mm" : "")
                        if paper.shape != .round {
                            Text(tr("Lengde")).lineLimit(1).fixedSize().padding(.leading, 4)
                            NumberField(value: Binding(get: { paper.paperHeightMM }, set: { update(height: $0) }), unit: "mm")
                        }
                    }
                }
            }
            Text(tr("Bredden er på tvers av skriveren, lengden er i materetningen. Skrivehodet rekker 48 mm i bredden."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: - Preview

/// The current label at the chosen size, and how it lies on the roll in the printer.
struct PaperPreview: View {
    @ObservedObject var store: EditorStore

    var body: some View {
        let doc = store.document
        let paper = doc.size
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pane(tr("Slik ser etiketten ut")) { size in
                    design(doc, in: size)
                }
                Divider()
                pane(tr("Slik ligger den i skriveren")) { size in
                    RollDiagram(document: doc, transparent: store.settings.transparentLabels, available: size)
                }
                .frame(width: 290)
            }
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(paper.standardName).font(.title3.weight(.semibold)).lineLimit(1)
                Text(summary(paper)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(Theme.padding)
            .background(Theme.panel)
        }
        .background(Theme.workArea)
    }

    private func summary(_ paper: LabelSize) -> String {
        let material = store.settings.transparentLabels ? tr("gjennomsiktige etiketter") : tr("hvite etiketter")
        if paper.isRotated {
            return trf("Skrives ut rotert 90° på %@ mm papir · %@", paper.paperDimensionText, material)
        }
        return paper.shape == .round ? material : trf("%@ mm bredt og %@ mm langt papir · %@", String(format: "%g", paper.paperWidthMM), String(format: "%g", paper.paperHeightMM), material)
    }

    private func pane<Content: View>(_ title: String, @ViewBuilder content: @escaping (CGSize) -> Content) -> some View {
        VStack(spacing: 0) {
            SectionTitle(title).padding([.horizontal, .top], Theme.padding)
            GeometryReader { geo in
                content(geo.size).frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    @ViewBuilder
    private func design(_ doc: LabelDocument, in available: CGSize) -> some View {
        let scale = max(1, min((available.width - 60) / doc.size.widthMM, (available.height - 60) / doc.size.heightMM, 9))
        if let image = LabelRenderer.image(for: doc, pxPerMM: scale * 2, values: store.previewValues) {
            Image(decorative: image, scale: 2)
                .interpolation(.high)
                .frame(width: doc.size.widthMM * scale, height: doc.size.heightMM * scale)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                .overlay {
                    if doc.elements.isEmpty {
                        Text(tr("Tom etikett")).font(.callout).foregroundStyle(Color.black.opacity(0.4))
                    }
                }
        }
    }
}

/// Backing paper with the label on it, the way it leaves the printer (top edge first).
struct RollDiagram: View {
    let document: LabelDocument
    let transparent: Bool
    let available: CGSize

    var body: some View {
        let size = document.size
        let paper = size.paper
        let margin = 1.5, gap = 3.0
        let stripHeight = max(80, available.height - 86)
        let scale = max(0.5, min((available.width - 50) / (paper.widthMM + 2 * margin), stripHeight * 0.6 / paper.heightMM, 4.5))
        let w = paper.widthMM * scale, h = paper.heightMM * scale
        VStack(spacing: 8) {
            Label(tr("Ut av skriveren"), systemImage: "arrow.up").font(.caption).foregroundStyle(.secondary)
            ZStack {
                // Backing paper running through the printer.
                Rectangle()
                    .fill(Color(white: transparent ? 0.88 : 0.8))
                    .frame(width: w + 2 * margin * scale)
                ForEach([-1, 1], id: \.self) { n in
                    LabelOutline(size: paper, zoom: scale)
                        .fill(Color.white.opacity(0.75))
                        .frame(width: w, height: h)
                        .offset(y: CGFloat(n) * (h + gap * scale))
                }
                ZStack {
                    Color.white
                    if let image = LabelRenderer.image(for: document, pxPerMM: scale * 2) {
                        Image(decorative: image, scale: 2)
                            .interpolation(.high)
                            .frame(width: size.widthMM * scale, height: size.heightMM * scale)
                            .rotationEffect(.degrees(size.isRotated ? 90 : 0))
                    }
                }
                .frame(width: w, height: h)
                .clipShape(LabelOutline(size: paper, zoom: scale))
                .overlay(LabelOutline(size: paper, zoom: scale).stroke(Color.black.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            }
            .frame(width: w + 2 * margin * scale, height: stripHeight)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(verbatim: paper.paperDimensionText + " mm").font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
    }
}
