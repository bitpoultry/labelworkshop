import SwiftUI

/// "1 label" / "7 labels".
func labelCountText(_ count: Int) -> String {
    count == 1 ? tr("1 etikett") : trf("%lld etiketter", count)
}

/// Print tab: the library on the left, the labels chosen for printing on the right.
struct PrintTabView: View {
    @ObservedObject var store: EditorStore
    @ObservedObject var printer: PrinterManager

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                LibraryPanel(store: store)
                    .frame(width: min(max(geo.size.width * 0.5, 440), 720))
                Divider()
                QueuePanel(store: store, printer: printer)
            }
        }
    }
}

// MARK: - Library

/// Categories of labels. A click chooses a label for printing; editing is a separate action.
struct LibraryPanel: View {
    @ObservedObject var store: EditorStore
    @ViewState private var search = ""

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    /// A label together with the variant the filter shows it in.
    private struct Shown: Identifiable {
        let item: LibraryItem
        let variant: LabelVariant
        var id: UUID { item.id }
    }

    /// The labels of a category that pass the filter and the search.
    private func shown(_ category: LibraryCategory) -> [Shown] {
        category.items.compactMap { item in
            guard let variant = store.variant(for: item), query.isEmpty || item.searchText.contains(query) else { return nil }
            return Shown(item: item, variant: variant)
        }
    }

    /// The user's own labels the filter hides.
    private var hiddenByFilter: Int {
        let filter = store.filter
        return filter.isActive ? store.library.allItems.filter { !$0.matches(filter) }.count : 0
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(Theme.padding)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    let categories = store.library.categories
                    let narrowed = !query.isEmpty || store.filter.isActive
                    let anyMatch = categories.contains { !shown($0).isEmpty }
                    if categories.isEmpty {
                        emptyNote(tr("Biblioteket er tomt. Velg «Gjenopprett standard …» i menyen øverst for å hente tilbake de innebygde etikettene."))
                    } else if narrowed && !anyMatch {
                        noMatch
                    }
                    ForEach(categories) { category in
                        let items = shown(category)
                        // While searching or filtering, categories without a match step aside.
                        if !items.isEmpty || (query.isEmpty && (category.items.isEmpty || !store.filter.isActive)) {
                            section(category, items: items)
                        }
                    }
                }
                .padding(Theme.padding)
            }
        }
        .background(Theme.panel)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                PanelTitle(title: tr("Etiketter"),
                           subtitle: tr("Klikk på en etikett for å velge den til utskrift. Dobbeltklikk for å redigere den."))
                Menu {
                    Button(tr("Ny kategori …")) { _ = store.askNewCategory() }
                    Divider()
                    Button(tr("Skjul alle kategorier")) { store.library.setCollapsed(true) }
                    Button(tr("Vis alle kategorier")) { store.library.setCollapsed(false) }
                    Divider()
                    Button(tr("Skriv ut PDF / bilder …")) { store.importDocumentsForPrint() }
                    Divider()
                    Button(tr("Gjenopprett standard …")) { store.askRestoreDefaults() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(tr("Kategorier og standardinnhold"))
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Søk i etiketter"), text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(tr("Tøm søket"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            filterRow
        }
    }

    // MARK: Filter

    private var styleFilter: Binding<SpiceStyle?> {
        Binding(get: { store.filter.style }, set: { store.filter.style = $0 })
    }
    private var languageFilter: Binding<SpiceLanguage?> {
        Binding(get: { store.filter.language }, set: { store.filter.language = $0 })
    }
    private var sizeFilter: Binding<LabelSize?> {
        Binding(get: { store.filter.size }, set: { store.setPaperFilter($0) })
    }

    /// Style, label language and size narrow down what is shown. Built-in spice labels exist in every
    /// combination, so for them the filter decides which variant is shown and chosen for printing.
    private var filterRow: some View {
        let filter = store.filter
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Label(tr("Filter"), systemImage: "line.3.horizontal.decrease.circle")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(filter.isActive ? Color.accentColor : Color.secondary)
                    .fixedSize()
                Picker(tr("Stil"), selection: styleFilter) {
                    Text(tr("Alle stiler")).tag(SpiceStyle?.none)
                    Divider()
                    ForEach(SpiceStyle.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                .help(tr("Vis bare denne stilen. Innebygde krydderetiketter finnes i alle stiler."))
                Picker(tr("Språk på etiketten"), selection: languageFilter) {
                    Text(tr("Alle språk")).tag(SpiceLanguage?.none)
                    Divider()
                    ForEach(SpiceLanguage.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                .help(tr("Vis bare etiketter med dette språket. Gjelder teksten på etiketten, ikke språket i appen."))
                Picker(tr("Størrelse"), selection: sizeFilter) {
                    Text(tr("Alle størrelser")).tag(LabelSize?.none)
                    Divider()
                    ForEach(store.filterSizes) { Text($0.standardName).tag(Optional($0)) }
                }
                .help(tr("Vis bare etiketter i denne størrelsen. Innebygde etiketter finnes i alle størrelser."))
                if filter.isActive {
                    Button { store.filter = LibraryFilter() } label: {
                        Label(tr("Nullstill"), systemImage: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help(tr("Fjern filteret og vis alle etiketter"))
                }
            }
            .labelsHidden()
            Text(filterNote)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Says in words what the filter does, including what built-in labels look like right now.
    private var filterNote: String {
        let look = EditorStore.describe(LabelVariant(style: store.filter.style ?? .classic, language: store.filter.language ?? .standard,
                                                     size: store.filter.size ?? LabelCatalog.standard))
        var note = trf("Innebygde etiketter vises og skrives ut som %@.", look)
        let hidden = hiddenByFilter
        if hidden == 1 { note += " " + tr("1 av dine egne etiketter passer ikke med filteret og er skjult.") }
        if hidden > 1 { note += " " + trf("%lld av dine egne etiketter passer ikke med filteret og er skjult.", hidden) }
        return note
    }

    private var noMatch: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(query.isEmpty ? tr("Ingen etiketter passer med filteret.")
                 : (store.filter.isActive ? trf("Ingen etiketter passer med «%@» og filteret.", search) : trf("Ingen etiketter passer med «%@».", search)))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if store.filter.isActive {
                    Button(tr("Nullstill filteret")) { store.filter = LibraryFilter() }
                }
                if !query.isEmpty {
                    Button(tr("Tøm søket")) { search = "" }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
    }

    @ViewBuilder
    private func section(_ category: LibraryCategory, items: [Shown]) -> some View {
        // A search opens every category that has a match.
        let expanded = !category.isCollapsed || !query.isEmpty
        let ids = Set(category.items.map(\.id))
        let chosen = store.queue.filter { ids.contains($0.itemID) }.count
        HStack(spacing: 6) {
            Button {
                store.library.setCollapsed(!category.isCollapsed, category: category.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                    Text(category.displayName).font(.headline).lineLimit(1).truncationMode(.tail)
                    Text(verbatim: String(items.count)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? tr("Skjul kategorien") : tr("Vis kategorien"))
            if chosen > 0 {
                Text(trf("%lld valgt", chosen)).font(.caption.weight(.medium)).foregroundStyle(Color.accentColor)
                    .fixedSize()
            }
            Menu {
                Button(tr("Velg alle til utskrift")) { store.setQueued(true, items: items.map(\.item)) }
                    .disabled(items.isEmpty)
                Button(tr("Fjern alle fra utskriften")) { store.queue.removeAll { ids.contains($0.itemID) } }
                    .disabled(chosen == 0)
                Divider()
                Button(tr("Gi nytt navn …")) { store.askRenameCategory(category) }
                Button(tr("Slett kategorien …")) { store.askDeleteCategory(category) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(tr("Handlinger for kategorien"))
        }
        .padding(.vertical, 5)
        .contextMenu {
            Button(tr("Gi nytt navn …")) { store.askRenameCategory(category) }
            Button(tr("Slett kategorien …")) { store.askDeleteCategory(category) }
        }
        if expanded {
            if items.isEmpty {
                emptyNote(category.builtIn == Library.myLabelsKey
                          ? tr("Etiketter du lagrer i Design, havner her.")
                          : tr("Ingen etiketter her ennå. Flytt en etikett hit med høyreklikk → «Flytt til»."))
                    .padding(.leading, 18)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 150), spacing: 6, alignment: .top)], spacing: 6) {
                    ForEach(items) { entry in
                        tile(entry.item, entry.variant)
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    private func tile(_ item: LibraryItem, _ variant: LabelVariant) -> some View {
        let quantity = store.quantity(of: item.id, variant)
        return Button {
            store.tileClicked(item)
        } label: {
            LibraryTile(name: item.displayName, quantity: quantity, own: item.isCustom, thumbnailKey: store.thumbnailKey(item, variant)) {
                item.makeDocument(variant)
            }
        }
        .buttonStyle(.plain)
        .help(quantity > 0 ? tr("Klikk for å fjerne fra utskriften. Dobbeltklikk for å redigere.") : tr("Klikk for å velge til utskrift. Dobbeltklikk for å redigere."))
        .contextMenu {
            Button(quantity > 0 ? tr("Fjern fra utskriften") : tr("Velg til utskrift")) { store.toggleQueued(item.id, variant) }
            Divider()
            Button(tr("Rediger i Design")) { store.edit(item.id, variant: variant) }
            Button(tr("Rediger en kopi")) { store.edit(item.id, variant: variant, asCopy: true) }
            Divider()
            Button(tr("Gi nytt navn …")) { store.askRenameItem(item) }
            Button(tr("Dupliser")) { store.duplicateItem(item) }
            Menu(tr("Flytt til")) {
                ForEach(store.library.categories) { category in
                    Button(category.displayName) { store.library.moveItem(item.id, to: category.id) }
                        .disabled(category.items.contains { $0.id == item.id })
                }
                Divider()
                Button(tr("Ny kategori …")) { store.moveItemToNewCategory(item) }
            }
            Divider()
            Button(tr("Slett …")) { store.askDeleteItem(item) }
        }
    }
}

/// One label in the library grid. Chosen labels are framed and show their quantity; the user's own
/// labels carry a small mark.
struct LibraryTile: View {
    let name: String
    let quantity: Int
    var own = false
    let thumbnailKey: String
    let document: () -> LabelDocument

    var body: some View {
        VStack(spacing: 4) {
            LabelThumbnail(key: thumbnailKey, side: 130, flexible: true, document: document)
                .padding(.horizontal, 6)
            HStack(spacing: 3) {
                if own {
                    Image(systemName: "person.fill").font(.system(size: 8)).foregroundStyle(.secondary)
                        .help(tr("Din egen etikett"))
                }
                Text(name).font(.system(size: 11)).lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(quantity > 0 ? Color.primary : Color.primary.opacity(0.85))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(quantity > 0 ? Color.accentColor.opacity(0.16) : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(quantity > 0 ? Color.accentColor : Color.clear, lineWidth: 2))
        )
        .overlay(alignment: .topTrailing) {
            if quantity > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy))
                    Text(verbatim: String(quantity)).font(.system(size: 10, weight: .bold)).monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor))
                .padding(4)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Print queue

/// The labels chosen for printing, grouped by the paper they need, each with its quantity, and the
/// one Print button.
struct QueuePanel: View {
    @ObservedObject var store: EditorStore
    @ObservedObject var printer: PrinterManager

    var body: some View {
        let groups = store.queueGroups
        let count = groups.reduce(0) { $0 + $1.labels.count }
        let total = groups.reduce(0) { $0 + $1.total }
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                PanelTitle(title: tr("Til utskrift"),
                           subtitle: groups.isEmpty ? tr("Ingen etiketter valgt ennå.")
                               : trf("%@, %lld ulike", labelCountText(total), count))
                Button(tr("Tøm")) { clear(count: count) }
                    .disabled(groups.isEmpty)
                    .help(tr("Fjern alle etikettene fra utskriften"))
            }
            .padding(Theme.padding)
            Divider()
            if groups.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if groups.count > 1 {
                            Label(trf("Etikettene har %lld ulike størrelser. Skriveren har én rull om gangen: utskriften tar én størrelse av gangen, og du får beskjed når du skal bytte rull.", groups.count),
                                  systemImage: "arrow.triangle.2.circlepath")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            section(group, number: index + 1, of: groups.count)
                        }
                    }
                    .padding(Theme.padding)
                }
            }
            Divider()
            footer(groups: groups, total: total)
        }
        .background(Theme.workArea)
    }

    private func clear(count: Int) {
        if count > 1, !Dialogs.confirm(title: tr("Fjerne alle etikettene fra utskriften?"),
                                       message: tr("Etikettene blir liggende i biblioteket."), confirm: tr("Tøm")) { return }
        store.queue.removeAll()
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "hand.tap")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text(tr("Velg etiketter til utskrift")).font(.title3.weight(.semibold))
            Text(tr("Klikk på etikettene til venstre for å legge dem til her. Du kan velge flere og sette antall for hver."))
                .foregroundStyle(.secondary)
            Text(tr("Vil du endre en etikett? Dobbeltklikk på den for å åpne den i Design."))
                .font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 360)
        .padding(Theme.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The labels for one paper, under a heading that names the paper.
    private func section(_ group: QueueGroup, number: Int, of count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "scroll").foregroundStyle(.secondary)
                Text(group.paper.standardName).font(.headline).lineLimit(1)
                Text(labelCountText(group.total)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if count > 1 {
                    Button(tr("Skriv ut denne størrelsen …")) { store.printGroup(group) }
                        .controlSize(.small)
                        .help(trf("Skriv bare ut etikettene for %@", group.paper.standardName))
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 210), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(group.labels) { label in
                    card(label)
                }
            }
        }
    }

    private func card(_ label: QueuedLabel) -> some View {
        VStack(spacing: 6) {
            LabelThumbnail(key: store.thumbnailKey(label.item, label.entry.variant), side: 100) { label.document }
            VStack(spacing: 1) {
                Text(label.item.displayName).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                // Built-in spice labels come in variants: say which one this is.
                Text(label.item.spice != nil ? EditorStore.describeLook(label.entry.variant) + (label.entry.variant.size.isRotated ? " · " + tr("liggende") : "") : " ")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            QuantityControl(quantity: label.entry.quantity) { store.setQuantity($0, of: label.entry.id) }
            HStack(spacing: 12) {
                Button(tr("Rediger")) { store.edit(label.item.id, variant: label.entry.variant) }
                    .help(label.item.isCustom ? tr("Åpne etiketten i Design") : tr("Åpne etiketten i Design. Den innebygde etiketten blir ikke endret: det du lagrer, blir din egen etikett."))
                Button(tr("Rediger en kopi")) { store.edit(label.item.id, variant: label.entry.variant, asCopy: true) }
                    .help(tr("Åpne en kopi i Design og lagre den som en ny etikett. Originalen røres ikke."))
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline))
        .overlay(alignment: .topTrailing) {
            Button { store.removeQueued(label.entry.id) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 15))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(7)
            .help(tr("Fjern fra utskriften"))
        }
    }

    private var printerModel: Binding<String> {
        Binding(get: { PrinterModel.named(store.settings.printerModel).id }, set: { store.settings.printerModel = $0 })
    }

    private func footer(groups: [QueueGroup], total: Int) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                PrinterIllustration().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    BatteryBadge(printer: printer)
                    Picker(tr("Skriver"), selection: printerModel) {
                        ForEach(PrinterModel.all) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .help(tr("Skrivermodellen etikettene tegnes og skrives ut for"))
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(groups.isEmpty ? tr("Ingenting valgt") : labelCountText(total)).font(.headline).lineLimit(1)
                if groups.count == 1 {
                    Text(groups[0].paper.standardName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if groups.count > 1 {
                    Text(trf("%lld ulike størrelser", groups.count)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .fixedSize()
            Button { store.printQueue() } label: {
                Label(tr("Skriv ut …"), systemImage: "printer.fill").padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(groups.isEmpty)
            .help(groups.isEmpty ? tr("Velg minst én etikett først")
                  : (groups.count > 1 ? tr("Skriv ut alle de valgte etikettene, én størrelse om gangen") : tr("Skriv ut alle de valgte etikettene")))
        }
        .padding(Theme.padding)
        .background(Theme.panel)
    }
}

/// Battery level of the printer. Read when the Print tab first appears, after every print, and on a click.
struct BatteryBadge: View {
    @ObservedObject var printer: PrinterManager

    private var symbol: String {
        guard let level = printer.battery else { return "arrow.clockwise" }
        switch level {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    private var help: String {
        var lines = [tr("Batterinivået i skriveren. Klikk for å lese det på nytt.")]
        if printer.battery == nil { lines.append(tr("Skriveren må være slått på og i nærheten.")) }
        if let firmware = printer.firmware { lines.append(trf("Fastvare %@", firmware)) }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Button {
            Task { await printer.refreshStatus() }
        } label: {
            HStack(spacing: 6) {
                if printer.isCheckingStatus {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle((printer.battery ?? 100) <= 10 ? Color.red : Color.secondary)
                }
                Text(printer.battery.map { "\($0) %" } ?? tr("Les batteri"))
                    .font(.title3.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(printer.battery == nil ? Color.secondary : Color.primary)
            }
            .fixedSize()
        }
        .buttonStyle(.borderless)
        .disabled(printer.isPrinting || printer.isCheckingStatus)
        .help(help)
        .task {
            // Not during unattended snapshots, which must not reach for the printer.
            let environment = ProcessInfo.processInfo.environment
            guard printer.battery == nil,
                  environment["LABELWORKSHOP_SNAPSHOT"] == nil || environment["LABELWORKSHOP_BATTERY"] != nil else { return }
            await printer.refreshStatus()
        }
    }
}

/// − n + for the number of copies of one label.
struct QuantityControl: View {
    let quantity: Int
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            step("minus", tr("Færre"), quantity - 1).disabled(quantity <= 1)
            Text(verbatim: String(quantity)).font(.body.weight(.semibold)).monospacedDigit().frame(minWidth: 30)
            step("plus", tr("Flere"), quantity + 1).disabled(quantity >= 99)
        }
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private func step(_ symbol: String, _ help: String, _ value: Int) -> some View {
        Button { change(value) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

extension EditorStore {
    /// "Round Ø 40 mm · transparent labels" for the label on the canvas.
    var labelSummary: String {
        document.size.standardName + " · " + (settings.transparentLabels ? tr("gjennomsiktige etiketter") : tr("hvite etiketter"))
    }

    /// "Banner · English": the look of a variant of a spice label.
    static func describeLook(_ variant: LabelVariant) -> String {
        variant.style.displayName + " · " + variant.language.displayName
    }

    /// "Banner · English · Ø 40 mm".
    static func describe(_ variant: LabelVariant) -> String {
        describeLook(variant) + " · " + variant.size.shortName
    }
}
