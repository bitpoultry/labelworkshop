import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: EditorStore

    private static let fontFamilies: [String] = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let el = store.selectedElement {
                    HStack {
                        Text(el.displayName).font(.title3.weight(.semibold))
                        Spacer()
                        Button { store.duplicateSelected() } label: { Image(systemName: "plus.square.on.square") }.help("Dupliser")
                        Button { store.deleteSelected() } label: { Image(systemName: "trash") }.help("Slett")
                    }
                    content(for: el)
                    Divider()
                    geometry
                    Divider()
                    arrange
                } else {
                    PanelTitle(title: tr("Egenskaper"),
                               subtitle: store.hasContent
                                   ? tr("Klikk på et element på etiketten for å endre det. Dobbeltklikk på en tekst for å skrive i den.")
                                   : tr("Her vises innstillingene for elementet du velger på etiketten."))
                    layers
                }
            }
            .padding(Theme.padding)
        }
    }

    @ViewBuilder
    private func content(for el: LabelElement) -> some View {
        switch el.kind {
        case .text, .arcText:
            // The rounded system field shows one line only; this one grows with the text.
            TextField("Tekst", text: store.binding(\.text, fallback: ""), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.secondary.opacity(0.35)))
            fieldMenu
            fontControls
            if el.kind == .text {
                Toggle("Understreket", isOn: store.binding(\.underline, fallback: false))
                LabeledContent("Linjeavstand") { NumberField(value: store.binding(\.lineSpacing, fallback: 0), unit: "mm", step: 0.25) }
                Picker("Justering", selection: store.binding(\.align, fallback: .center)) {
                    Image(systemName: "text.alignleft").tag(TextAlign.left)
                    Image(systemName: "text.aligncenter").tag(TextAlign.center)
                    Image(systemName: "text.alignright").tag(TextAlign.right)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Toggle("Hvit tekst", isOn: store.binding(\.inverted, fallback: false))
                Toggle("Svart bakgrunn", isOn: Binding(
                    get: { el.filled },
                    set: { on in
                        store.binding(\.filled, fallback: false).wrappedValue = on
                        store.binding(\.inverted, fallback: false).wrappedValue = on
                    }))
            } else {
                Toggle("Langs nedre kant", isOn: store.binding(\.arcBottom, fallback: false))
                Toggle("Hvit tekst", isOn: store.binding(\.inverted, fallback: false))
            }
        case .image:
            Toggle("Rastrering (gråtoner)", isOn: store.binding(\.dither, fallback: true))
            LabeledContent("Lysstyrke") {
                Slider(value: store.binding(\.threshold, fallback: 0.5), in: 0.1...0.9)
            }
        case .barcode:
            TextField("Innhold", text: store.binding(\.text, fallback: ""))
                .textFieldStyle(.roundedBorder)
            Picker("Type", selection: store.binding(\.barcode, fallback: .code128)) {
                ForEach(BarcodeKind.allCases) { Text($0.displayName).tag($0) }
            }
            Toggle("Vis tekst under", isOn: store.binding(\.showBarcodeText, fallback: true))
            fieldMenu
            if LabelRenderer.barcodeModules(el.barcode, Placeholders.resolve(el.text, store.previewValues)) == nil {
                Label(trf("Innholdet passer ikke for %@.", el.barcode.displayName), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            } else if let modules = LabelRenderer.barcodeModules(el.barcode, Placeholders.resolve(el.text, store.previewValues))?.bits.count,
                      Int(el.width * 8) / (modules + 8) < 2 {
                Label("Strekene blir svært smale og kan være vanskelige å skanne. Gjør koden bredere eller innholdet kortere.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        case .qr:
            TextField("Innhold (tekst eller lenke)", text: store.binding(\.text, fallback: ""), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
            fieldMenu
        case .table:
            Stepper(trf("Rader: %lld", el.rows), value: Binding(get: { el.rows }, set: { resizeTable(rows: $0, columns: el.columns) }), in: 1...8)
            Stepper(trf("Kolonner: %lld", el.columns), value: Binding(get: { el.columns }, set: { resizeTable(rows: el.rows, columns: $0) }), in: 1...6)
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<el.rows, id: \.self) { r in
                    GridRow {
                        ForEach(0..<el.columns, id: \.self) { c in
                            TextField("", text: cellBinding(r * el.columns + c))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        }
                    }
                }
            }
            fontControls
            LabeledContent("Strek") { NumberField(value: store.binding(\.lineWidth, fallback: 0.25), unit: "mm", step: 0.125) }
        case .shape:
            Picker("Form", selection: store.binding(\.shape, fallback: .rectangle)) {
                ForEach(ShapeKind.allCases) { Text($0.displayName).tag($0) }
            }
            if el.shape != .line {
                Toggle("Fylt", isOn: store.binding(\.filled, fallback: false))
                Picker("Kantlinje", selection: store.binding(\.borderStyle, fallback: .solid)) {
                    ForEach(BorderStyle.allCases) { Text($0.displayName).tag($0) }
                }
            }
            LabeledContent("Strek") { NumberField(value: store.binding(\.lineWidth, fallback: 0.5), unit: "mm", step: 0.125) }
            if el.shape == .roundedRectangle {
                LabeledContent("Hjørneradius") { NumberField(value: store.binding(\.cornerRadius, fallback: 2), unit: "mm", step: 0.5) }
            }
            Toggle("Hvit (på svart bakgrunn)", isOn: store.binding(\.inverted, fallback: false))
        case .icon:
            Toggle("Hvit (på svart bakgrunn)", isOn: store.binding(\.inverted, fallback: false))
        }
    }

    /// Menu that appends a {{placeholder}} (serial number, date, data column) to the element.
    private var fieldMenu: some View {
        Menu("Sett inn felt") {
            ForEach(Placeholders.builtIn, id: \.key) { field in
                Button(tr(field.label)) { store.insertField(field.key) }
            }
            if !store.data.columns.isEmpty {
                Divider()
                ForEach(store.data.columns, id: \.self) { column in
                    Button(trf("Kolonne: %@", column)) { store.insertField(column) }
                }
            }
        }
        .fixedSize()
    }

    private func cellBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { (store.selectedElement?.cells ?? []).indices.contains(index) ? store.selectedElement!.cells[index] : "" },
            set: { value in
                guard let i = store.selectedIndex else { return }
                store.checkpoint("cell-\(index)")
                var cells = store.document.elements[i].cells
                while cells.count <= index { cells.append("") }
                cells[index] = value
                store.document.elements[i].cells = cells
            })
    }

    private func resizeTable(rows: Int, columns: Int) {
        guard let i = store.selectedIndex else { return }
        store.checkpoint()
        let old = store.document.elements[i]
        var cells = [String](repeating: "", count: rows * columns)
        for r in 0..<min(rows, old.rows) {
            for c in 0..<min(columns, old.columns) where r * old.columns + c < old.cells.count {
                cells[r * columns + c] = old.cells[r * old.columns + c]
            }
        }
        store.document.elements[i].rows = rows
        store.document.elements[i].columns = columns
        store.document.elements[i].cells = cells
    }

    private var fontControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Skrift", selection: store.binding(\.fontName, fallback: "Avenir Next")) {
                ForEach(Self.fontFamilies, id: \.self) { Text($0).tag($0) }
            }
            LabeledContent("Størrelse") { NumberField(value: store.binding(\.fontSize, fallback: 5), unit: "mm", step: 0.5) }
            LabeledContent("Tegnavstand") { NumberField(value: store.binding(\.letterSpacing, fallback: 0), unit: "mm", step: 0.1) }
            HStack {
                Toggle(isOn: store.binding(\.bold, fallback: true)) { Image(systemName: "bold") }.toggleStyle(.button)
                Toggle(isOn: store.binding(\.italic, fallback: false)) { Image(systemName: "italic") }.toggleStyle(.button)
                Toggle("Tilpass automatisk", isOn: store.binding(\.autoFit, fallback: true))
            }
        }
    }

    private var geometry: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow {
                Text("X"); NumberField(value: store.binding(\.x, fallback: 0), unit: "mm", step: 0.5)
            }
            GridRow {
                Text("Y"); NumberField(value: store.binding(\.y, fallback: 0), unit: "mm", step: 0.5)
            }
            GridRow {
                Text("Bredde"); NumberField(value: store.binding(\.width, fallback: 10), unit: "mm", step: 0.5)
            }
            GridRow {
                Text("Høyde"); NumberField(value: store.binding(\.height, fallback: 10), unit: "mm", step: 0.5)
            }
            GridRow {
                Text("Rotasjon"); NumberField(value: store.binding(\.rotation, fallback: 0), unit: "°", step: 15)
            }
            GridRow {
                Text("Speilvend")
                HStack {
                    Toggle("Vannrett", isOn: store.binding(\.flipH, fallback: false))
                    Toggle("Loddrett", isOn: store.binding(\.flipV, fallback: false))
                }
            }
            GridRow {
                Text("")
                Toggle("Lås plassering", isOn: store.binding(\.locked, fallback: false))
            }
        }
    }

    private var arrange: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { store.centerSelected(horizontal: true) } label: { Label("Midtstill vannrett", systemImage: "align.horizontal.center") }
                Button { store.centerSelected(horizontal: false) } label: { Image(systemName: "align.vertical.center") }
                    .help("Midtstill loddrett")
            }
            HStack {
                Button { store.moveSelected(toFront: true) } label: { Label("Fremst", systemImage: "square.3.layers.3d.top.filled") }
                Button { store.moveSelected(toFront: false) } label: { Label("Bakerst", systemImage: "square.3.layers.3d.bottom.filled") }
            }
        }
    }

    private var layers: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !store.document.elements.isEmpty {
                SectionTitle(tr("Elementer")).padding(.top, 6)
            }
            ForEach(store.document.elements.reversed()) { el in
                Button {
                    store.select(el.id)
                } label: {
                    HStack(spacing: 6) {
                        Text(el.displayName).fixedSize()
                        if !el.text.isEmpty {
                            Text(el.text.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
