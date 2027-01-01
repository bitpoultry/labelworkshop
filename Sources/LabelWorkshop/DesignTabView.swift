import SwiftUI

/// Design tab: toolbox on the left, canvas with the action row in the middle, properties on the right.
struct DesignTabView: View {
    @ObservedObject var store: EditorStore

    var body: some View {
        HStack(spacing: 0) {
            ToolboxView(store: store)
                .frame(width: Theme.sidePanelWidth)
            Divider()
            VStack(spacing: 0) {
                DesignActionRow(store: store)
                Divider()
                DesignCanvasArea(store: store)
            }
            Divider()
            InspectorView(store: store)
                .frame(width: 264)
                .background(Theme.panel)
        }
    }
}

// MARK: - Action row

/// Always visible above the canvas: Open, name, category, Save, Save as New, Undo, Redo, Delete and New.
/// Labels that come from a built-in spice get a second bar with their style and label language.
struct DesignActionRow: View {
    @ObservedObject var store: EditorStore
    @ViewState private var showsOpen = false

    /// Stands for "New category…" in the category menu.
    private static let newCategoryTag = UUID()

    /// The canvas belongs to one of the user's own labels (Save updates it).
    private var isOwn: Bool { store.editingItem != nil }
    /// The canvas was opened from a built-in label, which Save never overwrites.
    private var isBuiltIn: Bool { !isOwn && store.originItem != nil }
    private var canSave: Bool { store.hasContent && store.hasUnsavedChanges }

    private var title: Binding<String> {
        // The field also reports when it merely loses the keyboard; that must not leave an undo step.
        Binding(get: { store.document.title }, set: { value in
            guard value != store.document.title else { return }
            store.checkpoint("title")
            store.document.title = value
        })
    }

    private var category: Binding<UUID?> {
        Binding(get: { store.currentCategoryID }, set: { value in
            if value == Self.newCategoryTag {
                // Let the menu close before the question appears.
                DispatchQueue.main.async {
                    if let created = store.askNewCategory() { store.currentCategoryID = created }
                }
            } else {
                store.currentCategoryID = value
            }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button { showsOpen = true } label: { Label(tr("Åpne …"), systemImage: "folder") }
                        .help(tr("Åpne en etikett fra biblioteket for å endre den eller lage en ny ut fra den"))
                        .popover(isPresented: $showsOpen, arrowEdge: .bottom) {
                            OpenLabelPopover(store: store) { showsOpen = false }
                        }
                    TextField(tr("Navn på etiketten"), text: title)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 100, maxWidth: 220)
                        .help(tr("Navnet etiketten har i biblioteket"))
                    Picker(tr("Kategori"), selection: category) {
                        ForEach(store.library.categories) { Text($0.displayName).tag(Optional($0.id)) }
                        Divider()
                        Text(tr("Ny kategori …")).tag(Optional(Self.newCategoryTag))
                    }
                    .frame(minWidth: 150, maxWidth: 230)
                    .help(tr("Kategorien etiketten ligger i under Utskriftskø"))
                    Spacer(minLength: 0)
                    status
                }
                ViewThatFits(in: .horizontal) {
                    buttons(compact: false)
                    buttons(compact: true)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
            Divider()
            lookRow
        }
        .background(Theme.panel)
    }

    /// Style and label language, always in the same place. On a label that comes from a built-in spice
    /// they draw the layout again; on any other label they are the label's own marks, which the filter
    /// in the Print tab matches on, and nothing is drawn again.
    private var lookRow: some View {
        let source = store.document.source
        let isSpice = source != nil
        let style = Binding<SpiceStyle?>(get: { store.document.lookStyle }, set: { value in
            if isSpice { if let value { store.setSpiceLook(style: value) } } else { store.setLabelTags(style: .some(value)) }
        })
        let language = Binding<SpiceLanguage?>(get: { store.document.lookLanguage }, set: { value in
            if isSpice { if let value { store.setSpiceLook(language: value) } } else { store.setLabelTags(language: .some(value)) }
        })
        let explanation = isSpice
            ? tr("Krydderetikett: stil og språk tegner etiketten på nytt. Det kan angres.")
            : tr("Eget design: stil og språk er merker som filteret under Utskriftskø bruker. Designet endres ikke.")
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Picker(tr("Stil"), selection: style) {
                    if !isSpice {
                        Text(tr("Ikke satt")).tag(SpiceStyle?.none)
                        Divider()
                    }
                    ForEach(SpiceStyle.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                .frame(maxWidth: 200)
                Picker(tr("Språk på etiketten"), selection: language) {
                    if !isSpice {
                        Text(tr("Ikke satt")).tag(SpiceLanguage?.none)
                        Divider()
                    }
                    ForEach(SpiceLanguage.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                .frame(maxWidth: 260)
                Spacer(minLength: 0)
            }
            Label(explanation, systemImage: isSpice ? "leaf" : "tag")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 7)
        .help(isSpice
              ? tr("Denne etiketten er laget av en innebygd krydderetikett. Velger du en annen stil eller et annet språk, tegnes oppsettet på nytt (du blir spurt først hvis du har endret noe for hånd).")
              : tr("Velg hvilken stil og hvilket språk denne etiketten hører til. Under Utskriftskø vises den da bare når filteret passer. «Ikke satt» betyr at den vises uansett filter. Selve designet blir ikke tegnet på nytt."))
    }

    /// Tells whether the canvas matches what is stored in the library.
    @ViewBuilder
    private var status: some View {
        if !store.hasContent && !isOwn {
            EmptyView()
        } else if isOwn {
            if store.hasUnsavedChanges {
                badge(tr("Ulagrede endringer"), "circle.fill", .orange, tr("Endringene er ikke lagret ennå. Trykk Lagre."))
            } else {
                badge(tr("Lagret"), "checkmark.circle.fill", .green, tr("Etiketten er lagret i biblioteket."))
            }
        } else if isBuiltIn && !store.hasUnsavedChanges {
            badge(tr("Innebygd etikett"), "lock.fill", .secondary, tr("Innebygde etiketter blir ikke endret. Det du lagrer herfra, blir din egen etikett ved siden av den innebygde."))
        } else {
            badge(tr("Ikke lagret"), "circle.fill", .orange,
                  isBuiltIn ? tr("Endringene er ikke lagret. Lagre legger dem i biblioteket som din egen etikett; den innebygde blir som den var.")
                      : tr("Etiketten ligger ikke i biblioteket ennå. Trykk Lagre."))
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color, _ help: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: symbol == "circle.fill" ? 8 : 11)).foregroundStyle(color)
            Text(text).font(.callout.weight(.medium)).lineLimit(1)
        }
        .fixedSize()
        .help(help)
    }

    private func buttons(compact: Bool) -> some View {
        HStack(spacing: 6) {
            saveButton
            Button { store.saveLabelAsNew() } label: { Label(tr("Lagre som ny …"), systemImage: "plus.square.on.square") }
                .disabled(!store.hasContent || !(isOwn || isBuiltIn))
                .help(isOwn ? tr("Lagre det du ser nå som en ny etikett. Originalen blir som den var sist den ble lagret (⇧⌘S)")
                      : tr("Lagre det du ser nå som en ny etikett i biblioteket (⇧⌘S)"))
            Group {
                Button { store.undo() } label: { Label(tr("Angre"), systemImage: "arrow.uturn.backward") }
                    .disabled(!store.canUndo)
                    .help(tr("Angre siste endring (⌘Z)"))
                    .padding(.leading, 8)
                Button { store.redo() } label: { Label(tr("Gjør om"), systemImage: "arrow.uturn.forward") }
                    .disabled(!store.canRedo)
                    .help(tr("Gjør om det du angret (⇧⌘Z)"))
                Button(role: .destructive) { store.deleteSelected() } label: { Label(tr("Slett element"), systemImage: "trash") }
                    .disabled(store.selection == nil)
                    .help(tr("Slett det valgte elementet (slettetasten)"))
                    .padding(.leading, 8)
            }
            .labelStyle(AdaptiveLabelStyle(iconOnly: compact))
            Spacer(minLength: 8)
            Menu {
                Button(tr("Tom etikett")) { store.newDocument() }
                Button(tr("Fra en etikett i biblioteket …")) { showsOpen = true }
            } label: {
                Label(tr("Ny etikett"), systemImage: "plus")
            } primaryAction: {
                store.newDocument()
            }
            .menuStyle(.borderedButton)
            .fixedSize()
            .help(tr("Start på en tom etikett (⌘N). Pilen: start fra en etikett i biblioteket."))
        }
        .labelStyle(.titleAndIcon)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var saveButton: some View {
        let button = Button { store.saveLabel() } label: { Label(tr("Lagre"), systemImage: "square.and.arrow.down") }
            .disabled(!canSave)
            .help(isOwn ? tr("Lagre endringene i denne etiketten (⌘S)")
                  : (isBuiltIn ? tr("Lagre som din egen etikett – du velger navn og kategori. Den innebygde blir ikke endret (⌘S)")
                     : tr("Lagre etiketten i biblioteket – du velger navn og kategori (⌘S)")))
        if canSave {
            button.buttonStyle(.borderedProminent)
        } else {
            button
        }
    }
}

/// Lists every label in the library, with a search field. A click opens the label in Design; the
/// copy button opens a copy, so the original cannot be changed by accident.
struct OpenLabelPopover: View {
    @ObservedObject var store: EditorStore
    let close: () -> Void
    @ViewState private var search = ""

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                PanelTitle(title: tr("Åpne en etikett"),
                           subtitle: tr("Klikk for å åpne etiketten. Kopi-knappen åpner en kopi, så originalen ikke kan endres."))
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(tr("Søk i etiketter"), text: $search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            }
            .padding(Theme.padding)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let categories = store.library.categories.map { category in
                        (category, category.items.filter { query.isEmpty || $0.searchText.contains(query) })
                    }.filter { !$0.1.isEmpty }
                    if categories.isEmpty {
                        Text(query.isEmpty ? tr("Biblioteket er tomt.") : trf("Ingen etiketter passer med «%@».", search))
                            .font(.callout).foregroundStyle(.secondary).padding(8)
                    }
                    ForEach(categories, id: \.0.id) { category, items in
                        SectionTitle(category.displayName).padding(.top, 8).padding(.horizontal, 4)
                        ForEach(items) { item in
                            row(item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .frame(width: 360, height: 460)
    }

    private func row(_ item: LibraryItem) -> some View {
        // Labels the Print tab's filter hides can still be opened, as they are.
        let variant = store.variant(for: item) ?? item.variant(for: LibraryFilter()) ?? .standard
        return HStack(spacing: 8) {
            Button {
                close()
                store.edit(item.id, variant: variant)
            } label: {
                HStack(spacing: 8) {
                    LabelThumbnail(key: store.thumbnailKey(item, variant), side: 30) { item.makeDocument(variant) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.displayName).lineLimit(1).truncationMode(.tail)
                        Text(item.isCustom ? trf("Din egen · %@", variant.size.shortName) : tr("Innebygd"))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Åpne etiketten i Design"))
            Button {
                close()
                store.edit(item.id, variant: variant, asCopy: true)
            } label: {
                Image(systemName: "plus.square.on.square")
            }
            .buttonStyle(.borderless)
            .help(tr("Åpne en kopi i Design og lagre den som en ny etikett. Originalen røres ikke."))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
    }
}

/// Title and icon, or the icon alone when the row is short of space.
struct AdaptiveLabelStyle: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            if !iconOnly { configuration.title }
        }
    }
}

// MARK: - Canvas

struct DesignCanvasArea: View {
    @ObservedObject var store: EditorStore
    @ViewState private var available = CGSize.zero

    /// Largest zoom that shows the whole label with room for the rulers.
    private func fit() {
        guard available.width > 0 else { return }
        let size = store.document.size
        let zoom = min((available.width - 110) / size.widthMM, (available.height - 130) / size.heightMM)
        store.zoom = min(max(zoom.rounded(.down), 3), 12)
        store.zoomFittedSize = size
    }

    /// Fits once per label size, so a zoom the user chose survives a visit to another tab.
    private func fitIfNeeded() {
        if store.zoomFittedSize != store.document.size { fit() }
    }

    private var canvas: some View {
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 22) {
                    CanvasView(store: store)
                    if !store.hasContent {
                        Text(tr("Etiketten er tom. Legg til tekst, ikoner eller bilder fra panelet til venstre – eller trykk Åpne … for å ta utgangspunkt i en etikett fra biblioteket."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 360)
                    }
                }
                .padding(40)
                .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                // A click beside the label deselects and takes the keyboard away from text fields.
                .background(ClickCatcher { store.select(nil) })
            }
            .onAppear { available = geo.size; fitIfNeeded() }
            .onChange(of: geo.size) { size in
                available = size
                fitIfNeeded()
            }
            .onChange(of: store.document.size) { _ in fit() }
        }
        .background(Theme.workArea)
    }

    var body: some View {
        VStack(spacing: 0) {
            canvas
            Divider()
            bottomStrip
        }
    }

    /// Under the canvas: the label's dimensions on the left, zoom and Print on the right.
    private var bottomStrip: some View {
        HStack(spacing: 12) {
            Button { store.tab = .dimensions } label: {
                Label(store.labelSummary, systemImage: "ruler").font(.callout).lineLimit(1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(tr("Målene til denne etiketten. Klikk for å endre dem."))
            Spacer(minLength: 8)
            zoomControl
            Button { store.requestPrint() } label: {
                Label(tr("Skriv ut …"), systemImage: "printer.fill").frame(minWidth: 84)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!store.hasContent)
            .help(tr("Skriv ut etiketten du ser nå (⌘P)"))
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 8)
        .background(Theme.panel)
    }

    private var zoomControl: some View {
        HStack(spacing: 2) {
            zoomButton("minus.magnifyingglass", tr("Zoom ut")) { store.zoom = max(3, store.zoom / 1.25) }
            Button { fit() } label: {
                Text(verbatim: "\(Int((store.zoom / 9 * 100).rounded())) %").font(.caption).monospacedDigit().frame(width: 46, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Tilpass til vinduet"))
            zoomButton("plus.magnifyingglass", tr("Zoom inn")) { store.zoom = min(40, store.zoom * 1.25) }
        }
        .padding(.horizontal, 4)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func zoomButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Toolbox

/// Everything that can be put on the label: elements, the frame, icons and data.
struct ToolboxView: View {
    @ObservedObject var store: EditorStore
    @ViewState private var symbolCategory = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PanelTitle(title: tr("Legg til"), subtitle: tr("Klikk for å legge et element på etiketten."))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    insertButton(tr("Tekst"), "textformat") { store.addText() }
                    insertButton(tr("Buet tekst"), "circle.dashed") { store.addArcText() }
                    insertButton(tr("Bilde …"), "photo") { store.addImage() }
                    insertButton(tr("Strekkode"), "barcode") { store.addBarcode() }
                    insertButton(tr("QR-kode"), "qrcode") { store.addQR() }
                    insertButton(tr("Tabell"), "tablecells") { store.addTable() }
                    insertButton(tr("Rektangel"), "rectangle") { store.addShape(.rectangle) }
                    insertButton(tr("Ellipse"), "circle") { store.addShape(.ellipse) }
                    insertButton(tr("Linje"), "line.diagonal") { store.addShape(.line) }
                    insertButton(tr("Dato / tid"), "calendar") { store.addDate() }
                    insertButton(tr("Serienummer"), "number") { store.addSerial() }
                    insertButton(tr("Skann bilde …"), "text.viewfinder") { store.scanImage() }
                }
                group(tr("Ramme")) {
                    FramePicker(store: store)
                }
                group(tr("Krydderikoner")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 38), spacing: 4)], spacing: 4) {
                        ForEach(SpiceIcons.all) { icon in
                            Button { store.addIcon("spice:\(icon.id)") } label: {
                                SpiceIconView(id: icon.id).frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                            .help(icon.displayName)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionTitle(tr("Ikoner"))
                        Picker("", selection: $symbolCategory) {
                            ForEach(SymbolCatalog.categories.indices, id: \.self) { Text(tr(SymbolCatalog.categories[$0].name)).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 38), spacing: 4)], spacing: 4) {
                        ForEach(SymbolCatalog.categories[symbolCategory].symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }, id: \.self) { name in
                            Button { store.addIcon("sf:\(name)") } label: {
                                Image(systemName: name).font(.system(size: 18)).frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                group(tr("Data fra regneark")) {
                    Button { store.importData() } label: {
                        Label(store.data.rows.isEmpty ? tr("Importer Excel / CSV …") : trf("Data: %lld rader – bytt fil …", store.data.rows.count),
                              systemImage: "tablecells.badge.ellipsis").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if store.data.columns.isEmpty {
                        Text(tr("Én etikett per rad: kolonnene kan settes inn som felt i tekst og koder."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(tr("Bruk kolonnene som felt i tekst og koder: ") + store.data.columns.map { "{{\($0)}}" }.joined(separator: " "))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(tr("Fjern data")) { store.data = DataTable() }.controlSize(.small)
                    }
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

    private func insertButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The label's one frame: none, or one of the line styles. Choosing replaces the current frame.
struct FramePicker: View {
    @ObservedObject var store: EditorStore

    var body: some View {
        let current = store.document.frameStyle
        let options: [BorderStyle?] = [nil] + BorderStyle.allCases.map { Optional($0) }
        HStack(spacing: 5) {
            ForEach(options, id: \.self) { option in
                Button { store.setFrame(option) } label: {
                    VStack(spacing: 4) {
                        FrameSwatch(style: option, round: store.document.size.shape == .round)
                            .frame(width: 30, height: 24)
                        Text(option?.displayName ?? tr("Ingen")).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(ChoiceBackground(selected: current == option, radius: 7))
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help(option == nil ? tr("Fjern rammen") : trf("Ramme: %@", option?.displayName ?? ""))
            }
        }
    }
}

/// Small picture of a frame style.
struct FrameSwatch: View {
    let style: BorderStyle?
    let round: Bool

    var body: some View {
        Canvas { context, size in
            func outline(_ inset: CGFloat) -> Path {
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset + (round ? (size.width - size.height) / 2 : 0), dy: inset)
                return round ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: max(1, 4 - inset))
            }
            let ink = GraphicsContext.Shading.color(.primary)
            switch style {
            case nil:
                context.stroke(outline(1.5), with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1))
                var slash = Path()
                slash.move(to: CGPoint(x: size.width * 0.28, y: size.height * 0.82))
                slash.addLine(to: CGPoint(x: size.width * 0.72, y: size.height * 0.18))
                context.stroke(slash, with: .color(.secondary), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            case .solid:
                context.stroke(outline(1.5), with: ink, style: StrokeStyle(lineWidth: 1.6))
            case .dashed:
                context.stroke(outline(1.5), with: ink, style: StrokeStyle(lineWidth: 1.6, dash: [5, 3]))
            case .dotted:
                context.stroke(outline(1.5), with: ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [0.01, 3.6]))
            case .double:
                context.stroke(outline(1), with: ink, style: StrokeStyle(lineWidth: 1.2))
                context.stroke(outline(4), with: ink, style: StrokeStyle(lineWidth: 1.2))
            }
        }
    }
}

// MARK: - Save window

/// Asks for name and category the first time a label is saved (and for "Save as new").
struct SaveLabelSheet: View {
    @ObservedObject var store: EditorStore
    let request: SaveRequest
    @Environment(\.dismiss) private var dismiss

    @ViewState private var name = ""
    @ViewState private var categoryID: UUID? = nil
    @ViewState private var newCategoryName = ""

    /// Stands for "New category…" in the category menu.
    private static let newCategoryTag = UUID()
    private var makesCategory: Bool { categoryID == Self.newCategoryTag }
    /// The label the canvas was opened from, which this save leaves untouched.
    private var original: LibraryItem? { request.asNew ? (store.editingItem ?? store.originItem) : (store.editingItem == nil ? store.originItem : nil) }
    private var explanation: String {
        let place = tr("Etiketten lagres i biblioteket. Du finner den igjen under Utskriftskø, i kategorien du velger.")
        guard let original else { return place }
        return (original.isCustom ? trf("Originalen «%@» blir ikke endret.", original.displayName)
                : trf("Den innebygde etiketten «%@» blir ikke endret.", original.displayName)) + " " + place
    }
    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (!makesCategory || !newCategoryName.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                LabelThumbnail(key: "save-\(request.id)", side: 72) { store.document }
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.asNew ? tr("Lagre som ny etikett") : (original != nil ? tr("Lagre som din egen etikett") : tr("Lagre etiketten"))).font(.title3.bold())
                    Text(explanation)
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text(tr("Navn")).gridColumnAlignment(.trailing)
                    TextField(tr("Navn på etiketten"), text: $name).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text(tr("Kategori"))
                    Picker("", selection: $categoryID) {
                        ForEach(store.library.categories) { Text($0.displayName).tag(Optional($0.id)) }
                        Divider()
                        Text(tr("Ny kategori …")).tag(Optional(Self.newCategoryTag))
                    }
                    .labelsHidden()
                }
                if makesCategory {
                    GridRow {
                        Text("")
                        TextField(tr("Navn på den nye kategorien"), text: $newCategoryName).textFieldStyle(.roundedBorder)
                    }
                }
            }
            HStack {
                Spacer()
                Button(tr("Avbryt")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Lagre")) {
                    store.completeSave(name: name, categoryID: makesCategory ? nil : categoryID, newCategoryName: makesCategory ? newCategoryName : nil)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            name = request.asNew && store.editingItem != nil ? trf("%@ kopi", store.document.title) : store.document.title
            categoryID = store.currentCategoryID
        }
    }
}
