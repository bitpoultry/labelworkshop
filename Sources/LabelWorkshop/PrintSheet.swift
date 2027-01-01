import SwiftUI
import UniformTypeIdentifiers

/// The print window: preview on the paper, printer choice and print settings.
struct PrintSheet: View {
    let request: PrintRequest
    @ObservedObject var store: EditorStore
    @ObservedObject var printer: PrinterManager
    @Environment(\.dismiss) private var dismiss

    @ViewState private var copies = 1
    @ViewState private var previewIndex = 0
    @ViewState private var errorMessage: String? = nil
    @ViewState private var task: Task<Void, Never>? = nil
    @ViewState private var serialStart = 1
    @ViewState private var useData = true
    @ViewState private var previewImage: CGImage? = nil

    private var documents: [LabelDocument] { request.items.map(\.document) }
    private var usesSerial: Bool { documents.contains { $0.uses("nr") } }
    /// Imported rows only multiply labels that have a column from the file on them.
    private func usesData(_ doc: LabelDocument) -> Bool {
        store.data.columns.contains { doc.uses($0.lowercased()) }
    }
    private var anyUsesData: Bool { !store.data.rows.isEmpty && documents.contains(where: usesData) }
    private func dataRows(for doc: LabelDocument) -> [[String: String]] {
        useData && !store.data.rows.isEmpty && usesData(doc) ? store.data.rows : [[:]]
    }

    /// Every label that will be printed, with the placeholder values it gets.
    private func plan(_ items: [PrintItem], copies: Int) -> [(doc: LabelDocument, values: [String: String])] {
        var out: [(LabelDocument, [String: String])] = []
        var serial = serialStart
        for item in items {
            for row in dataRows(for: item.document) {
                for _ in 0..<(max(item.quantity, 1) * copies) {
                    out.append((item.document, Placeholders.standard(serial: String(serial)).merging(row) { _, r in r }))
                    serial += 1
                }
            }
        }
        return out
    }

    private var currentIndex: Int { min(previewIndex, request.items.count - 1) }
    private var current: LabelDocument { request.items[currentIndex].document }
    private var total: Int { plan(request.items, copies: copies).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(total == 1 ? trf("Skriv ut «%@»", current.title) : trf("Skriv ut %lld etiketter", total))
                .font(.title3.bold())
                .lineLimit(1)
            if request.stepCount > 1 {
                // The chosen labels need several papers: this window prints one of them.
                Label(trf("Rull %lld av %lld: sjekk at %@ ligger i skriveren. Når du er ferdig her, velger du «Neste rull …» – da spør appen om neste rull før noe skrives ut.",
                          request.step, request.stepCount, current.size.paper.standardName),
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.14)))
            }
            HStack(alignment: .top, spacing: 18) {
                preview
                VStack(alignment: .leading, spacing: 12) {
                    deviceList
                    options
                }
                .frame(width: 330)
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if printer.isPrinting {
                ProgressView(value: printer.progress)
            }
            HStack {
                Text(printer.statusLine).font(.caption).foregroundStyle(.secondary)
                if let battery = printer.battery {
                    Label(String(battery) + " %", systemImage: "battery.75").font(.caption).foregroundStyle(.secondary)
                }
                if printer.paperOut {
                    Label("Skriveren melder tomt for etiketter", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                if printer.coverOpen {
                    Label("Skriveren melder åpent lokk", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                Menu("Mer") {
                    Button("Testutskrift for kalibrering") { start([PrintItem(document: SpiceTemplates.calibration(for: current.size.paper))], copies: 1) }
                        .disabled(printer.isPrinting || printer.selectedDevice == nil)
                    Button("Lagre forhåndsvisning som PNG …") { exportPreview() }
                    Button("Lagre rådata (.bin) …") { exportRaw() }
                }
                .fixedSize()
                Button(printer.isPrinting ? tr("Stopp") : (request.step < request.stepCount ? tr("Neste rull …") : tr("Lukk"))) {
                    if printer.isPrinting { task?.cancel() } else { dismiss() }
                }
                .keyboardShortcut(.cancelAction)
                Button("Skriv ut") { start(request.items, copies: copies) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(printer.isPrinting || printer.selectedDevice == nil)
            }
        }
        .padding(20)
        .frame(width: 720)
        .onAppear {
            // The label type last used with the paper about to be printed, not the one chosen last.
            store.settings.recallLabelType(for: current.size)
            printer.startScan()
            // Debug aid: press "Skriv ut" automatically so the window's print path can be tested unattended.
            if ProcessInfo.processInfo.environment["LABELWORKSHOP_AUTOPRINT"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { start(request.items, copies: copies) }
            }
        }
        .onDisappear { printer.stopScan() }
    }

    private struct PreviewKey: Equatable {
        var doc: LabelDocument
        var values: [String: String]
    }

    /// Fine adjustment for the label size being printed (each size keeps its own).
    private func offsetBinding(x: Bool) -> Binding<Double> {
        Binding(
            get: { let o = store.settings.offset(for: current.size); return x ? o.x : o.y },
            set: { value in
                if x { store.settings.setOffset(x: value, for: current.size) } else { store.settings.setOffset(y: value, for: current.size) }
            }
        )
    }

    /// The label on its backing paper as it will look when printed, drawn to the paper in the printer
    /// (a rotated design lies turned on it). The built-in calibration is not shown: 0/0 means centred.
    private var preview: some View {
        VStack(spacing: 8) {
            let values = Placeholders.standard(serial: String(serialStart)).merging(dataRows(for: current).first ?? [:]) { _, r in r }
            let design = current.size
            let size = design.paper
            let continuous = size.media == .continuous
            // A label on a larger sheet: the sheet is drawn around it and sets the distance to its neighbours.
            let sheet = size.sheetMargin
            let linerMargin = continuous ? 0.0 : 1.5 + sheet, gap = continuous ? 0.0 : 3.0 + 2 * sheet
            let boxW: CGFloat = 310, boxH: CGFloat = 320
            let scale = CGFloat(min(Double(boxW - 30) / (size.widthMM + 2 * linerMargin), Double(boxH - 50) / size.heightMM))
            let w = CGFloat(size.widthMM) * scale, h = CGFloat(size.heightMM) * scale
            let own = store.settings.offset(for: design)
            let left = store.settings.labelLeftMM(for: design)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.16))
                // Backing paper running through the printer.
                Rectangle()
                    .fill(Color(white: store.settings.transparentLabels ? 0.86 : 0.8))
                    .frame(width: w + CGFloat(2 * linerMargin) * scale, height: boxH)
                // Neighbouring labels on the roll.
                if sheet > 0 {
                    ForEach([-1, 0, 1], id: \.self) { n in
                        RoundedRectangle(cornerRadius: 1.5 * scale)
                            .fill(Color.white.opacity(0.55))
                            .frame(width: w + CGFloat(2 * sheet) * scale, height: h + CGFloat(2 * sheet) * scale)
                            .offset(y: CGFloat(n) * (h + CGFloat(gap) * scale))
                    }
                }
                if !continuous {
                    ForEach([-1, 1], id: \.self) { n in
                        LabelOutline(size: size, zoom: scale)
                            .fill(Color.white.opacity(0.7))
                            .frame(width: w, height: h)
                            .offset(y: CGFloat(n) * (h + CGFloat(gap) * scale))
                    }
                }
                ZStack(alignment: .topLeading) {
                    Color.white
                    if let previewImage {
                        // Mirroring flips the design as it is read: top to bottom on the paper when it is rotated.
                        Image(decorative: previewImage, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: w, height: h)
                            .scaleEffect(x: store.settings.mirror && !design.isRotated ? -1 : 1, y: store.settings.mirror && design.isRotated ? -1 : 1)
                            .rotationEffect(.degrees(store.settings.rotate180 ? 180 : 0))
                            .offset(x: CGFloat(own.x) * scale, y: CGFloat(own.y) * scale)
                    }
                    // Parts of the paper the 48 mm print head cannot reach.
                    if let margin = store.settings.blankMarginMM(for: design), margin > 0 {
                        // Shown as it prints: nothing there. Marked red only when it is worth a warning.
                        let strip = CGFloat(margin) * scale
                        let tint = store.settings.headMisses(design) ? Color(red: 1, green: 0.82, blue: 0.82) : Color.white
                        tint.frame(width: strip, height: h)
                        tint.frame(width: strip, height: h).offset(x: w - strip)
                    } else if left < -1 {
                        Color.red.opacity(0.22).frame(width: CGFloat(-left) * scale, height: h)
                    } else if left + size.widthMM > 49 {
                        let over = CGFloat(left + size.widthMM - 48) * scale
                        Color.red.opacity(0.22).frame(width: over, height: h).offset(x: w - over)
                    }
                }
                .frame(width: w, height: h)
                .clipShape(LabelOutline(size: size, zoom: scale))
                .overlay(LabelOutline(size: size, zoom: scale).stroke(Color.black.opacity(0.3), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
            }
            .frame(width: boxW, height: boxH)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .task(id: PreviewKey(doc: current, values: values)) {
                previewImage = LabelRenderer.previewImage(for: current, values: values)
            }
            Text(verbatim: paperLine(design))
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Slik blir etiketten på papiret (svart/hvitt, 203 dpi)")
                .font(.caption).foregroundStyle(.secondary)
            if request.items.count > 1 {
                HStack {
                    Button { previewIndex = max(0, previewIndex - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(currentIndex == 0)
                    Text(verbatim: "\(currentIndex + 1) / \(request.items.count) – \(itemCaption)")
                        .font(.caption).lineLimit(1).truncationMode(.middle).frame(width: 200)
                    Button { previewIndex = min(request.items.count - 1, previewIndex + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(currentIndex == request.items.count - 1)
                }
            }
            if store.settings.headMisses(design) {
                Text("Det røde feltet kan ikke skrives ut: skrivehodet er 48 mm bredt.")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 320)
    }

    /// "3 × Curry" when the quantity was chosen in the Print tab.
    private var itemCaption: String {
        let quantity = request.items[currentIndex].quantity
        return quantity > 1 ? "\(quantity) × \(current.title)" : current.title
    }

    /// The paper in the printer, its material and whether the design is turned on it.
    private func paperLine(_ design: LabelSize) -> String {
        let material = store.settings.transparentLabels ? tr("gjennomsiktige etiketter") : tr("hvite etiketter")
        let paper = design.shape == .round ? design.standardName : trf("Papir %@ mm", design.paperDimensionText)
        return paper + " · " + material + (design.isRotated ? "\n" + trf("Etiketten (%@ mm) skrives ut rotert 90°", design.dimensionText) : "")
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Skriver").font(.headline)
                Spacer()
                Button { printer.startScan() } label: { Image(systemName: "arrow.clockwise") }.help("Søk på nytt")
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(printer.devices) { device in
                        Button {
                            printer.selectedID = device.id
                        } label: {
                            HStack {
                                Image(systemName: device.id == printer.selectedID ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(device.id == printer.selectedID ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(device.name).fontWeight(device.likely ? .semibold : .regular)
                                    Text(device.kindLabel + (device.likely ? tr(" · trolig M110") : ""))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let rssi = device.rssi { Text(verbatim: "\(rssi) dBm").font(.caption2).foregroundStyle(.secondary) }
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 130)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.1)))
            .overlay {
                if printer.devices.isEmpty {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Ingen skrivere funnet ennå. Slå på M110 (Bluetooth) eller koble til med USB.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                }
            }
            HStack {
                Text(printer.bluetoothMessage).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Toggle("Vis alle enheter", isOn: $printer.showAllDevices).font(.caption).toggleStyle(.checkbox)
            }
        }
    }

    private var options: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            if !request.fixedQuantities {
                GridRow {
                    Text("Kopier")
                    Stepper(String(copies), value: $copies, in: 1...50)
                }
            }
            if usesSerial {
                GridRow {
                    Text("Serienr. fra")
                    Stepper(String(serialStart), value: $serialStart, in: 0...999_999)
                }
            }
            if anyUsesData {
                GridRow {
                    Text("Data")
                    Toggle(trf("Én etikett per rad (%lld rader)", store.data.rows.count), isOn: $useData)
                }
            }
            if current.size.media != .continuous {
                GridRow {
                    Text("Etikettype")
                    Picker("", selection: Binding(get: { store.settings.transparentLabels },
                                                  set: { store.settings.transparentLabels = $0; store.settings.rememberLabelType(for: current.size) })) {
                        Text(tr("Gjennomsiktige")).tag(true)
                        Text(tr("Hvite")).tag(false)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .help(tr("Gjennomsiktige etiketter har et merke på bærepapiret, hvite har mellomrom mellom etikettene. Med feil type mater skriveren feil. Valget huskes for hver papirstørrelse."))
                }
            }
            GridRow {
                Text("Sverting")
                HStack {
                    Slider(value: Binding(get: { Double(store.settings.density) }, set: { store.settings.density = Int($0.rounded()) }), in: 1...15, step: 1)
                    Text(verbatim: String(store.settings.density)).monospacedDigit().frame(width: 22)
                }
            }
            GridRow {
                Text("Hastighet")
                Picker("", selection: $store.settings.speed) {
                    ForEach(1...5, id: \.self) { Text(verbatim: String($0)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            GridRow {
                Text("Forskyvning høyre/venstre")
                NumberField(value: offsetBinding(x: true), unit: "mm", step: 0.25)
            }
            GridRow {
                Text("Forskyvning ned/opp")
                NumberField(value: offsetBinding(x: false), unit: "mm", step: 0.25)
            }
            GridRow {
                Text("")
                Toggle("Roter 180°", isOn: $store.settings.rotate180)
            }
            GridRow {
                Text("")
                Toggle("Speilvendt utskrift", isOn: $store.settings.mirror)
            }
        }
    }

    private func jobs(for items: [PrintItem], copies: Int) -> [PrintJob] {
        plan(items, copies: copies).map { M110Protocol.job(for: $0.doc, settings: store.settings, values: $0.values) }
    }

    private func start(_ items: [PrintItem], copies: Int) {
        guard !printer.isPrinting else { return }
        errorMessage = nil
        let list = jobs(for: items, copies: copies)
        let docs = items.map(\.document)
        task = Task { @MainActor in
            do {
                try await printer.print(list)
                if docs.first?.title != SpiceTemplates.calibrationTitle {
                    LabelLibrary.addToHistory(docs)
                }
            } catch is CancellationError {
                printer.statusLine = tr("Avbrutt")
            } catch {
                errorMessage = error.localizedDescription
                printer.statusLine = ""
            }
        }
    }

    private func exportPreview() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = current.title + tr("-utskrift")
        guard panel.runModal() == .OK, let url = panel.url,
              let image = LabelRenderer.monoBitmap(for: current, settings: store.settings).cgImage() else { return }
        CLI.writePNG(image, to: url.path)
    }

    private func exportRaw() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.data]
        panel.nameFieldStringValue = current.title + ".bin"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var data = Data()
        jobs(for: request.items, copies: copies).forEach { data.append($0.flattened) }
        try? data.write(to: url)
    }
}
