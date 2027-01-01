import AppKit

/// Small modal questions: a name to type, or a confirmation before something is deleted.
enum Dialogs {
    enum SaveChoice { case save, discard, cancel }

    /// Asks for a line of text. Returns nil when cancelled or left empty.
    static func askText(title: String, message: String = "", value: String = "", confirm: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: tr("Avbryt"))
        let field = NSTextField(string: value)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Asks before something is removed. Returns true when the user goes ahead.
    static func confirm(title: String, message: String, confirm: String, cancel: String? = nil, destructive: Bool = true) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = destructive ? .warning : .informational
        alert.messageText = title
        alert.informativeText = message
        let button = alert.addButton(withTitle: confirm)
        button.hasDestructiveAction = destructive
        alert.addButton(withTitle: cancel ?? tr("Avbryt"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Asks what to do with unsaved changes on the canvas.
    static func saveChanges(to name: String) -> SaveChoice {
        let alert = NSAlert()
        alert.messageText = trf("Vil du lagre endringene i «%@»?", name)
        alert.informativeText = tr("Endringene går tapt hvis du ikke lagrer dem.")
        alert.addButton(withTitle: tr("Lagre"))
        alert.addButton(withTitle: tr("Ikke lagre"))
        alert.addButton(withTitle: tr("Avbryt"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }
}

/// Library actions that ask the user something first.
extension EditorStore {
    func askNewCategory() -> UUID? {
        guard let name = Dialogs.askText(title: tr("Ny kategori"), message: tr("Gi kategorien et navn."), confirm: tr("Opprett")) else { return nil }
        return library.addCategory(named: name)
    }

    func askRenameCategory(_ category: LibraryCategory) {
        guard let name = Dialogs.askText(title: tr("Gi kategorien nytt navn"), value: category.displayName, confirm: tr("Endre navn")) else { return }
        library.renameCategory(category.id, to: name)
    }

    func askDeleteCategory(_ category: LibraryCategory) {
        let message = category.items.isEmpty
            ? tr("Kategorien er tom.")
            : trf("De %lld etikettene i kategorien slettes også. Innebygde etiketter kan hentes tilbake med «Gjenopprett standard …».", category.items.count)
        guard Dialogs.confirm(title: trf("Slette kategorien «%@»?", category.displayName), message: message, confirm: tr("Slett")) else { return }
        deleteCategory(category.id)
    }

    func askRenameItem(_ item: LibraryItem) {
        let message = item.spice != nil && !item.isCustom ? tr("Navnet er også teksten som skrives på etiketten.") : ""
        guard let name = Dialogs.askText(title: tr("Gi etiketten nytt navn"), message: message, value: item.displayName, confirm: tr("Endre navn")) else { return }
        library.renameItem(item.id, to: name)
        // Keep the canvas in step when the renamed label is the one being edited.
        if item.id == editingItemID, item.isCustom, let doc = library.item(item.id)?.document {
            if hasUnsavedChanges {
                // Unsaved changes stay on the canvas; only the name follows, so that Save keeps it.
                renameOnCanvas(to: doc.title)
            } else {
                showOnCanvas(doc, item: item.id)
            }
        }
    }

    func duplicateItem(_ item: LibraryItem) {
        let name = trf("%@ kopi", item.displayName)
        // A built-in label prints its name: the copy becomes an own label, so that "… kopi" is only
        // what it is called in the library, not what is printed.
        if !item.isCustom, let variant = variant(for: item) ?? item.variant(for: LibraryFilter()) {
            var doc = item.makeDocument(variant)
            doc.title = name
            library.save(doc, in: library.category(of: item.id)?.id)
            return
        }
        library.duplicateItem(item.id, name: name)
    }

    func askDeleteItem(_ item: LibraryItem) {
        let message = item.isCustom
            ? tr("Etiketten er din egen og kan ikke hentes tilbake.")
            : tr("Innebygde etiketter kan hentes tilbake med «Gjenopprett standard …».")
        guard Dialogs.confirm(title: trf("Slette etiketten «%@»?", item.displayName), message: message, confirm: tr("Slett")) else { return }
        deleteItem(item.id)
    }

    func moveItemToNewCategory(_ item: LibraryItem) {
        guard let id = askNewCategory() else { return }
        library.moveItem(item.id, to: id)
    }

    func askRestoreDefaults() {
        guard Dialogs.confirm(title: tr("Gjenopprette standardinnholdet?"),
                              message: tr("De innebygde kategoriene og etikettene kommer tilbake med sine opprinnelige navn og plasser. Dine egne kategorier og etiketter beholdes."),
                              confirm: tr("Gjenopprett"), destructive: false) else { return }
        restoreDefaults()
    }
}

/// Debug aids for unattended screenshots (see README, "Screenshots").
///
/// `LABELWORKSHOP_SNAPSHOT=<prefix>` writes every window to `<prefix>-<n>.png`, the menus to
/// `<prefix>-menu.txt` and the state of the editor to `<prefix>-state.txt`, then quits; while it is set
/// nothing is stored (settings, library). The other variables put the window in a given state:
/// `LABELWORKSHOP_TAB=0|1|2`, `LABELWORKSHOP_PAPER=round:50|40x60|…` and `LABELWORKSHOP_LANDSCAPE=1`
/// (dimensions of the label in Design), `LABELWORKSHOP_FILTER=style=banner,language=english,size=40x60`,
/// `LABELWORKSHOP_APPEARANCE=light|dark`, `LABELWORKSHOP_WINDOW=<width>x<height>` and
/// `LABELWORKSHOP_SHOW=` a comma-separated list of: `queue`, `sizes`, `collapse`, `edit`, `own`, `copy`,
/// `select`, `textedit`, `table`, `dirty`, `tagged`, `saved`, `savenew`, `save`, `custom`, `longnames`, `print`.
/// `LABELWORKSHOP_CLICK` sends clicks and keys (see `AppDelegate.synthesizeInput`).
enum DebugHooks {
    static let environment = ProcessInfo.processInfo.environment
    static var snapshotPrefix: String? { environment["LABELWORKSHOP_SNAPSHOT"] }
    static var show: Set<String> { Set((environment["LABELWORKSHOP_SHOW"] ?? "").split(separator: ",").map(String.init)) }

    /// Call before anything is loaded: debug runs must not change what the user has stored.
    static func configure() {
        guard snapshotPrefix != nil else { return }
        PrintSettings.persistenceDisabled = true
        LibraryStore.persistenceDisabled = true
    }

    static func paper(named text: String, rotated: Bool) -> LabelSize? {
        if text.hasPrefix("round:"), let d = Double(text.dropFirst(6)) {
            if d == 50 { return LabelCatalog.round50 }
            return LabelSize.make(shape: .round, paperWidth: d, paperHeight: d)
        }
        let parts = text.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return LabelSize.make(shape: .rectangle, paperWidth: parts[0], paperHeight: parts[1], rotated: rotated)
    }

    static func apply(to store: EditorStore) {
        if let tab = Int(environment["LABELWORKSHOP_TAB"] ?? "").flatMap(AppTab.init(rawValue:)) { store.tab = tab }
        let show = self.show
        var filter = LibraryFilter()
        for part in (environment["LABELWORKSHOP_FILTER"] ?? "").split(separator: ",") {
            let pair = part.split(separator: "=").map(String.init)
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "style": filter.style = SpiceStyle(rawValue: pair[1])
            case "language": filter.language = SpiceLanguage(rawValue: pair[1])
            case "size": filter.size = paper(named: pair[1], rotated: false)
            default: break
            }
        }
        if environment["LABELWORKSHOP_FILTER"] != nil { store.filter = filter }

        func item(_ spice: String) -> LibraryItem? { store.library.allItems.first { $0.spice == spice } }
        func queue(_ spice: String, _ quantity: Int, style: SpiceStyle? = nil, language: SpiceLanguage? = nil, size: LabelSize? = nil) {
            guard let item = item(spice), var variant = store.variant(for: item) else { return }
            if let style { variant.style = style }
            if let language { variant.language = language }
            if let size { variant.size = size }
            store.queue.append(QueueEntry(itemID: item.id, variant: variant, quantity: quantity))
        }
        if show.contains("longnames") {
            var library = store.library
            let id = library.addCategory(named: "A category with a remarkably long name that has to be cut off somewhere")
            var doc = SpiceTemplates.make(SpiceLibrary.find("Karri") ?? SpiceLibrary.all[0], size: LabelCatalog.standard, style: .banner, language: .english)
            doc.title = "A label with a very long name that does not fit"
            let own = library.save(doc, in: id)
            library.categories.insert(library.categories.removeLast(), at: 1)
            store.library = library
            if let item = store.library.item(own), let variant = store.variant(for: item) {
                store.queue.append(QueueEntry(itemID: own, variant: variant, quantity: 12))
            }
        }
        if show.contains("queue") {
            queue("Sort pepper", 1)
            queue("Karri", 3)
            queue("Karri", 2, style: .banner, language: .both)
            queue("Basilikum", 2)
            queue("Pommes frites-krydder", 1)
        }
        if show.contains("sizes") {
            let tall = LabelSize.make(shape: .rectangle, paperWidth: 40, paperHeight: 60)
            queue("Kanel", 4, size: tall)
            queue("Chili de árbol", 1, style: .textOnly, size: tall.rotated(true))
            queue("Oregano", 2, size: LabelSize.make(shape: .rectangle, paperWidth: 50, paperHeight: 30))
        }
        if show.contains("collapse") {
            for index in store.library.categories.indices where index == 0 || index == 2 || index == 3 {
                store.library.categories[index].collapsed = true
            }
        }
        if let sample = environment["LABELWORKSHOP_TEMPLATE"], let template = TemplateLibrary.all.first(where: { $0.name == sample }) {
            store.showOnCanvas(template.make(for: store.settings.currentPaper))
        }
        if !show.isDisjoint(with: ["edit", "own", "copy", "select", "textedit", "table", "dirty", "saved", "savenew", "latesave", "save"]), !store.hasContent,
           let pepper = item("Sort pepper") {
            if show.contains("own") {
                // One of the user's own labels, made from a built-in one.
                let id = store.library.save(pepper.makeDocument(.standard))
                store.edit(id)
            } else {
                store.edit(pepper.id, asCopy: show.contains("copy"))
            }
            if let tab = Int(environment["LABELWORKSHOP_TAB"] ?? "").flatMap(AppTab.init(rawValue:)) { store.tab = tab }
        }
        if let wanted = environment["LABELWORKSHOP_PAPER"], let size = paper(named: wanted, rotated: environment["LABELWORKSHOP_LANDSCAPE"] != nil) {
            store.setSize(size)
            store.customSizeSelected = LabelCatalog.shopSize(matching: size) == nil
        } else if environment["LABELWORKSHOP_LANDSCAPE"] != nil {
            store.setSize(store.document.size.rotated(true))
        }
        if show.contains("custom") { store.customSizeSelected = true }
        if show.contains("select") || show.contains("textedit") {
            store.selection = store.document.elements.last { $0.kind == .text || $0.kind == .arcText }?.id ?? store.document.elements.last?.id
        }
        if show.contains("textedit"), let id = store.selection { store.beginTextEditing(id) }
        if show.contains("table") { store.addTable(); store.setFrame(.double) }
        if show.contains("dirty") { store.addText(); store.selection = nil }
        if show.contains("tagged") { store.setLabelTags(style: .some(.banner), language: .some(.english)) }
        if show.contains("saved") { store.saveLabel() }
        if show.contains("savenew") {
            // The whole "open a label, change it, save it as a new one" flow, ending in the Print Queue tab.
            store.completeSave(name: "Saved as new", categoryID: store.currentCategoryID, newCategoryName: nil)
            store.tab = .print
        }
        if show.contains("lateedit"), let id = store.editingItemID, let item = store.library.item(id), let variant = store.variant(for: item) {
            // One of the user's own labels, chosen for printing, then changed and saved while it is on screen.
            store.queue.append(QueueEntry(itemID: id, variant: variant, quantity: 2))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                store.addTable(); store.setFrame(.double)
                store.saveLabel()
            }
        }
        if show.contains("latesave") {
            // A label saved while the Print Queue tab is on screen must show up there by itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                store.completeSave(name: "Saved late", categoryID: store.library.myLabelsID, newCategoryName: nil)
            }
        }
        if show.contains("save") { store.saveRequest = SaveRequest(asNew: true) }
        if show.contains("print") { store.requestPrint() }
    }

    /// What the editor holds right now, as text, for checks that a picture cannot show.
    static func stateReport(_ store: EditorStore) -> String {
        let responder = (NSApp.mainWindow ?? NSApp.windows.first)?.firstResponder
        var lines = [
            "tab=\(store.tab)",
            "title=\(store.document.title)",
            "size=\(store.document.size.id)",
            "elements=\(store.document.elements.count)",
            "texts=\(store.document.elements.filter { $0.kind == .text || $0.kind == .arcText }.map { $0.text.replacingOccurrences(of: "\n", with: "/") }.joined(separator: " | "))",
            "selection=\(store.selectedElement.map { "\($0.kind.rawValue):\($0.text.replacingOccurrences(of: "\n", with: "/"))" } ?? "none")",
            "editingText=\(store.editingTextID != nil)",
            "firstResponder=\(responder.map { String(describing: type(of: $0)) } ?? "none")",
            "unsaved=\(store.hasUnsavedChanges) own=\(store.editingItem != nil) builtIn=\(store.originItem != nil)",
            "source=\(store.document.source.map { "\($0.spice) \($0.style.rawValue) \($0.language.rawValue)" } ?? "none")",
            "canUndo=\(store.canUndo) undoSteps=\(store.undoDepth)",
            "tags=\(store.document.styleTag?.rawValue ?? "none") \(store.document.languageTag?.rawValue ?? "none")",
            "caret=\(store.editSelection.location)+\(store.editSelection.length)",
            "filter=\(store.filter.style?.rawValue ?? "all") \(store.filter.language?.rawValue ?? "all") \(store.filter.size?.id ?? "all")",
        ]
        for group in store.queueGroups {
            lines.append("queue \(group.paper.id): " + group.labels.map { "\($0.entry.quantity)x \($0.item.displayName) [\($0.entry.variant.key)]" }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
