import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The three parts of the window. The selected tab decides what the whole window shows.
enum AppTab: Int, CaseIterable, Identifiable {
    case design, print, dimensions
    var id: Int { rawValue }
    /// Norwegian name, used as the localization key.
    var nameKey: String {
        switch self {
        case .print: return "Utskriftskø"
        case .design: return "Design"
        case .dimensions: return "Mål"
        }
    }
    var displayName: String { tr(nameKey) }
}

/// A label chosen for printing in the Print tab: which label, drawn as which variant, how many.
/// The same label can be chosen in several variants (say, Classic and Banner).
struct QueueEntry: Identifiable, Equatable {
    let itemID: UUID
    let variant: LabelVariant
    var quantity: Int = 1
    var id: String { itemID.uuidString + "|" + variant.key }
}

/// A queue entry together with the label it stands for, as it will be printed.
struct QueuedLabel: Identifiable {
    let entry: QueueEntry
    let item: LibraryItem
    let document: LabelDocument
    var id: String { entry.id }
}

/// The chosen labels that go on the same paper. Only one paper fits in the printer at a time.
struct QueueGroup: Identifiable {
    /// The paper as it lies in the printer.
    let paper: LabelSize
    var labels: [QueuedLabel]
    var id: String { paper.paperKey }
    var total: Int { labels.reduce(0) { $0 + $1.entry.quantity } }
}

extension QueueGroup {
    /// The entries whose label still exists, each drawn as the variant it was chosen in.
    static func labels(of entries: [QueueEntry], in library: Library) -> [QueuedLabel] {
        entries.compactMap { entry in
            guard let item = library.item(entry.itemID), item.isCustom == entry.variant.isOwn else { return nil }
            return QueuedLabel(entry: entry, item: item, document: item.makeDocument(entry.variant))
        }
    }

    /// The entries by the paper they need, in the order the papers were first chosen. Portrait and
    /// landscape designs on the same paper print together.
    static func groups(of entries: [QueueEntry], in library: Library) -> [QueueGroup] {
        var groups: [QueueGroup] = []
        for label in labels(of: entries, in: library) {
            let paper = label.document.size.paper
            if let index = groups.firstIndex(where: { $0.paper.samePaper(as: paper) }) {
                groups[index].labels.append(label)
            } else {
                groups.append(QueueGroup(paper: paper, labels: [label]))
            }
        }
        return groups
    }
}

struct PrintItem {
    var document: LabelDocument
    var quantity: Int = 1
}

/// What the print window is asked to print.
struct PrintRequest: Identifiable {
    let id = UUID()
    var items: [PrintItem]
    /// The quantities were chosen in the Print tab, so the window does not ask for copies again.
    var fixedQuantities = false
    /// Set when the labels chosen for printing need several papers: this window prints paper
    /// number `step` (from 1) of `stepCount`.
    var step = 1
    var stepCount = 1
}

/// Asks for a name and a category before a label is stored in the library.
struct SaveRequest: Identifiable {
    let id = UUID()
    /// Store a copy instead of replacing the label being edited.
    var asNew = false
}

final class EditorStore: ObservableObject {
    @Published var tab: AppTab = .design
    /// The label on the canvas of the Design tab. Its size is the label's own.
    @Published var document: LabelDocument
    @Published var selection: UUID? = nil {
        didSet { if editingTextID != nil, editingTextID != selection { editingTextID = nil } }
    }
    /// The text element being typed into on the canvas; nil when no text is being edited there.
    @Published var editingTextID: UUID? = nil
    /// Caret (length 0) or selection in the text being typed into, in UTF-16 units as a text view counts.
    @Published var editSelection = NSRange(location: 0, length: 0)
    /// The text as it was when typing began (Esc brings it back).
    private var editOriginalText = ""
    /// The current typing session has recorded its one undo step.
    private var editRecordedUndo = false
    /// Screen points per millimetre.
    @Published var zoom: Double = 9
    /// The label size the zoom was last fitted to the window for.
    var zoomFittedSize: LabelSize? = nil
    @Published var settings: PrintSettings = .load() {
        didSet {
            settings.save()
            PrinterModel.current = PrinterModel.named(settings.printerModel)
        }
    }
    /// Categories and labels shown in the Print tab (stored in library.json).
    @Published var library: Library {
        didSet { scheduleLibrarySave() }
    }
    /// Labels chosen for printing, in the order they were clicked.
    @Published var queue: [QueueEntry] = []
    /// Non-nil while the print window is open.
    @Published var printRequest: PrintRequest? = nil
    /// Non-nil while the "save label" window is open.
    @Published var saveRequest: SaveRequest? = nil
    /// Imported CSV/Excel data; each row can become one printed label.
    @Published var data = DataTable()
    /// The user's own library label the canvas was opened from; Save updates it.
    @Published var editingItemID: UUID? = nil
    /// The built-in label the canvas was opened from. Built-in labels are never overwritten: Save
    /// stores the canvas as a label of the user's own.
    @Published var originItemID: UUID? = nil
    /// The canvas as it was last saved or opened; a difference means unsaved changes.
    @Published private(set) var savedDocument: LabelDocument
    /// Category chosen for a label that has not been saved yet.
    @Published var draftCategoryID: UUID? = nil
    /// The Dimensions tab shows the custom entry instead of one of the shop sizes.
    @Published var customSizeSelected = false

    private var undoStack: [LabelDocument] = []
    private var redoStack: [LabelDocument] = []
    private var lastCheckpointKey: String? = nil
    private var lastCheckpointTime = Date.distantPast
    private var pendingLibrarySave: DispatchWorkItem? = nil
    /// The last click on a label in the Print tab, with the print selection before it (see `tileClicked`).
    private var lastTileClick: (itemID: UUID, time: Date, queueBefore: [QueueEntry])? = nil
    /// Papers still to print after the print window that is open now (see `printQueue`).
    private var pendingGroups: [QueueGroup] = []
    private var printStepCount = 1
    /// The store of the running app, for the quit question.
    static weak var current: EditorStore?
    private var terminationObserver: NSObjectProtocol? = nil

    init() {
        let initial = PrintSettings.load()
        PrinterModel.current = PrinterModel.named(initial.printerModel)
        let blank = LabelDocument(size: initial.currentPaper)
        document = blank
        savedDocument = blank
        library = LibraryStore.load()
        customSizeSelected = LabelCatalog.shopSize(matching: initial.currentPaper) == nil
        // Start with the size filter on the paper that was in the printer last: the size chosen in the
        // filter itself if there is one, otherwise the size last chosen for a label.
        var startFilter = library.filter ?? LibraryFilter()
        if startFilter.size == nil { startFilter.size = initial.currentPaper }
        library.filter = startFilter
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flushLibrary()
        }
        Self.current = self
        DebugHooks.apply(to: self)
    }

    // MARK: Paper in the printer (remembered between launches)

    /// The size filter of the Print tab says which paper is in the printer. It is remembered, new labels
    /// start with that size, and the label type last used with that paper comes back.
    func setPaperFilter(_ size: LabelSize?) {
        filter.size = size
        guard let size else { return }
        settings.paperSize = size
        settings.recallLabelType(for: size)
    }

    /// Transparent or white labels; remembered for the paper that is chosen now.
    func setTransparentLabels(_ transparent: Bool) {
        settings.transparentLabels = transparent
        settings.rememberLabelType(for: document.size)
    }

    // MARK: Dimensions (every label has its own)

    /// Changes the dimensions of the label on the canvas (undoable). An untouched spice label is laid
    /// out again for the new size; anything else is scaled to fit. New labels start with this size.
    func setSize(_ size: LabelSize) {
        guard size != document.size else { return }
        checkpoint("size")
        document = document.resized(to: size)
        settings.paperSize = size
        // The Print tab follows the paper chosen here: its size filter shows labels for that paper.
        filter.size = size
        settings.recallLabelType(for: size)
        // An empty label that is not in the library has nothing to lose.
        if !hasContent && editingItem == nil { savedDocument = document }
        fixSelection()
    }

    // MARK: Style and label language (labels that come from a built-in spice)

    /// Draws the spice label on the canvas again in another style or label language (undoable).
    /// Asks first when that would replace changes made by hand.
    func setSpiceLook(style: SpiceStyle? = nil, language: SpiceLanguage? = nil) {
        guard let source = document.source, style ?? source.style != source.style || language ?? source.language != source.language,
              let fresh = document.regenerated(style: style, language: language) else { return }
        if !document.isUntouchedSpiceDesign,
           !Dialogs.confirm(title: tr("Tegne etiketten på nytt?"),
                            message: tr("Ny stil eller nytt språk tegner etiketten på nytt. Det du har flyttet, endret eller lagt til for hånd, blir erstattet. Du kan angre etterpå."),
                            confirm: tr("Tegn på nytt"), destructive: false) { return }
        checkpoint()
        document = fresh
        fixSelection()
    }

    /// Style and label language of a label that is not a spice layout: marks for the filter in the
    /// Print tab. Nothing is drawn again. (The outer optional means "leave as it is".)
    func setLabelTags(style: SpiceStyle?? = nil, language: SpiceLanguage?? = nil) {
        guard document.source == nil else { return }
        let newStyle = style ?? document.styleTag, newLanguage = language ?? document.languageTag
        guard newStyle != document.styleTag || newLanguage != document.languageTag else { return }
        checkpoint()
        document.styleTag = newStyle
        document.languageTag = newLanguage
    }

    // MARK: Library

    private func scheduleLibrarySave() {
        pendingLibrarySave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            LibraryStore.save(self.library)
        }
        pendingLibrarySave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes pending library changes at once (the app is about to quit).
    func flushLibrary() {
        guard let work = pendingLibrarySave, !work.isCancelled else { return }
        work.cancel()
        pendingLibrarySave = nil
        LibraryStore.save(library)
    }

    /// The filter row of the Print tab (stored with the library).
    var filter: LibraryFilter {
        get { library.filter ?? LibraryFilter() }
        set { library.filter = newValue.isActive ? newValue : nil }
    }

    /// The variant of the label the Print tab shows now; nil when the filter hides it.
    func variant(for item: LibraryItem) -> LabelVariant? { item.variant(for: filter) }

    /// Changes whenever the picture of the label changes.
    func thumbnailKey(_ item: LibraryItem, _ variant: LabelVariant) -> String {
        "\(item.id.uuidString)|\(item.revision ?? 0)|\(item.name ?? "")|\(variant.key)"
    }

    /// Sizes the size filter offers: the shop sizes, then any other paper the user's own labels use.
    var filterSizes: [LabelSize] {
        var sizes = LabelCatalog.all
        let others = library.allItems.compactMap { $0.document?.size.paper }
        for size in others where !sizes.contains(where: { $0.samePaper(as: size) }) { sizes.append(size) }
        // A filter left by version 1 may be a shop paper with the design turned on it.
        if let chosen = filter.size, !sizes.contains(chosen) { sizes.append(chosen) }
        return sizes
    }

    func restoreDefaults() {
        library.restoreDefaults()
    }

    func deleteItem(_ itemID: UUID) {
        library.deleteItem(itemID)
        queue.removeAll { $0.itemID == itemID }
        if originItemID == itemID { originItemID = nil }
    }

    func deleteCategory(_ categoryID: UUID) {
        let gone = Set(library.categories.first { $0.id == categoryID }?.items.map(\.id) ?? [])
        library.deleteCategory(categoryID)
        queue.removeAll { gone.contains($0.itemID) }
        if draftCategoryID == categoryID { draftCategoryID = nil }
    }

    // MARK: Print selection

    func quantity(of itemID: UUID, _ variant: LabelVariant) -> Int {
        queue.first { $0.itemID == itemID && $0.variant.key == variant.key }?.quantity ?? 0
    }
    var queueTotal: Int { queuedLabels.reduce(0) { $0 + $1.entry.quantity } }

    /// Chooses a variant of a label for printing, or takes it out again.
    func toggleQueued(_ itemID: UUID, _ variant: LabelVariant) {
        if let index = queue.firstIndex(where: { $0.itemID == itemID && $0.variant.key == variant.key }) {
            queue.remove(at: index)
        } else {
            queue.append(QueueEntry(itemID: itemID, variant: variant))
        }
    }

    /// A label in the Print tab was clicked. One click chooses it for printing (or takes it out again).
    /// A second click right after the first makes it a double click: the label opens in Design and the
    /// selection goes back to what it was before the first click.
    func tileClicked(_ item: LibraryItem) {
        guard let variant = variant(for: item) else { return }
        let now = Date()
        if let last = lastTileClick, last.itemID == item.id, now.timeIntervalSince(last.time) < NSEvent.doubleClickInterval {
            lastTileClick = nil
            queue = last.queueBefore
            edit(item.id, variant: variant)
        } else {
            lastTileClick = (item.id, now, queue)
            toggleQueued(item.id, variant)
        }
    }

    func setQuantity(_ quantity: Int, of entryID: String) {
        guard let index = queue.firstIndex(where: { $0.id == entryID }) else { return }
        queue[index].quantity = min(max(quantity, 1), 99)
    }

    func removeQueued(_ entryID: String) {
        queue.removeAll { $0.id == entryID }
    }

    /// Chooses every one of these labels as shown now, or takes them all out.
    func setQueued(_ queued: Bool, items: [LibraryItem]) {
        for item in items {
            guard let variant = variant(for: item) else { continue }
            if queued != (quantity(of: item.id, variant) > 0) { toggleQueued(item.id, variant) }
        }
    }

    /// The chosen labels that still exist, each as it will be printed.
    var queuedLabels: [QueuedLabel] { QueueGroup.labels(of: queue, in: library) }

    /// The chosen labels by the paper they need, in the order the papers were first chosen.
    var queueGroups: [QueueGroup] { QueueGroup.groups(of: queue, in: library) }

    // MARK: Printing

    /// Prints everything chosen in the Print tab. Labels for different papers are printed one paper
    /// at a time: after each print window the user is asked to load the next paper.
    func printQueue() {
        startPrinting(queueGroups)
    }

    /// Prints only the labels for one paper.
    func printGroup(_ group: QueueGroup) {
        startPrinting([group])
    }

    private func startPrinting(_ groups: [QueueGroup]) {
        guard let first = groups.first else { return }
        pendingGroups = Array(groups.dropFirst())
        printStepCount = groups.count
        open(first, step: 1)
    }

    private func open(_ group: QueueGroup, step: Int) {
        printRequest = PrintRequest(items: group.labels.map { PrintItem(document: $0.document, quantity: $0.entry.quantity) },
                                    fixedQuantities: true, step: step, stepCount: printStepCount)
    }

    /// The print window was closed. When more papers are waiting, asks the user to load the next one.
    func printWindowClosed() {
        guard let next = pendingGroups.first else { return }
        let step = printStepCount - pendingGroups.count + 1
        // Let the window finish closing before the question appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.printRequest == nil, self.pendingGroups.first?.id == next.id else { return }
            let goOn = Dialogs.confirm(
                title: trf("Neste rull: %@", next.paper.standardName),
                message: trf("%@ skal skrives ut på %@ (rull %lld av %lld). Legg denne rullen i skriveren, og trykk så Fortsett. «Stopp her» avslutter uten å skrive ut resten.",
                             labelCountText(next.total), next.paper.standardName, step, self.printStepCount),
                confirm: tr("Fortsett"), cancel: tr("Stopp her"), destructive: false)
            guard goOn else { self.pendingGroups = []; return }
            self.pendingGroups.removeFirst()
            self.open(next, step: step)
        }
    }

    func printCurrentDesign() {
        pendingGroups = []
        printRequest = PrintRequest(items: [PrintItem(document: document)])
    }

    /// Opens the print window for what the user is looking at: the label on the canvas in the Design
    /// tab, otherwise the labels chosen in the Print tab. With nothing to print it offers a test label,
    /// so the printer can still be found and checked.
    func requestPrint() {
        if tab == .design, hasContent {
            printCurrentDesign()
        } else if !queuedLabels.isEmpty {
            printQueue()
        } else if hasContent {
            printCurrentDesign()
        } else {
            pendingGroups = []
            printRequest = PrintRequest(items: [PrintItem(document: SpiceTemplates.calibration(for: (filter.size ?? document.size).paper))])
        }
    }

    // MARK: Editing session (which library label the canvas belongs to)

    var hasContent: Bool { !document.elements.isEmpty }
    /// The user's own label being edited; nil for built-in labels and labels not saved yet.
    var editingItem: LibraryItem? { editingItemID.flatMap { library.item($0) } }
    /// The built-in label the canvas was opened from, if it still exists.
    var originItem: LibraryItem? { originItemID.flatMap { library.item($0) } }
    /// The canvas differs from what is stored in the library (or from the label as it was opened).
    var hasUnsavedChanges: Bool { document != savedDocument }

    /// Category of the label on the canvas (or the one chosen for a label not saved yet).
    var currentCategoryID: UUID? {
        get { editingItemID.flatMap { library.category(of: $0)?.id } ?? draftCategoryID ?? library.myLabelsID ?? library.categories.first?.id }
        set {
            guard let newValue else { return }
            if let id = editingItemID, library.item(id) != nil { library.moveItem(id, to: newValue) } else { draftCategoryID = newValue }
        }
    }

    /// Puts a label on the canvas as a new editing session (the undo history starts over).
    private func beginSession(_ doc: LabelDocument, item: UUID?, origin: UUID? = nil, saved: Bool) {
        document = doc
        savedDocument = saved ? doc : LabelDocument(size: doc.size)
        editingItemID = item
        originItemID = origin
        draftCategoryID = origin.flatMap { library.category(of: $0)?.id }
        selection = nil
        editingTextID = nil
        undoStack.removeAll()
        redoStack.removeAll()
        lastCheckpointKey = nil
        customSizeSelected = LabelCatalog.shopSize(matching: doc.size) == nil
        // Transparent or white follows the paper of the label that is open.
        settings.recallLabelType(for: doc.size)
    }

    /// Opens a library label in the Design tab. `variant` says which variant of a built-in label to
    /// open (default: the one the Print tab shows now). With `asCopy` the label opens as a new, unsaved
    /// label, so that saving cannot touch the original.
    func edit(_ itemID: UUID, variant: LabelVariant? = nil, asCopy: Bool = false) {
        guard let item = library.item(itemID),
              let variant = variant ?? self.variant(for: item) ?? item.variant(for: LibraryFilter()) else { return }
        var doc = item.makeDocument(variant)
        if asCopy {
            guard confirmLeavingCanvas() else { return }
            // Saving in that question may have changed the label the copy is made from.
            if let fresh = library.item(itemID) { doc = fresh.makeDocument(variant) }
            doc.title = trf("%@ kopi", doc.title)
            beginSession(doc, item: nil, saved: false)
            draftCategoryID = library.category(of: itemID)?.id
        } else if item.isCustom {
            if itemID != editingItemID || !hasUnsavedChanges {
                guard confirmLeavingCanvas() else { return }
                beginSession(doc, item: itemID, saved: true)
            }
        } else {
            // A built-in label with unsaved changes stays as it is when the same variant is opened again.
            let sameVariant = originItemID == itemID && editingItem == nil && document.size == doc.size && document.source?.style == doc.source?.style
                && document.source?.language == doc.source?.language
            if !(sameVariant && hasUnsavedChanges) {
                guard confirmLeavingCanvas() else { return }
                beginSession(doc, item: nil, origin: itemID, saved: true)
            }
        }
        tab = .design
    }

    func newDocument() {
        guard confirmLeavingCanvas() else { return }
        beginSession(LabelDocument(size: settings.currentPaper), item: nil, saved: true)
        tab = .design
    }

    /// Asks what to do with unsaved changes before the canvas is replaced or the app quits. False = stay.
    func confirmLeavingCanvas() -> Bool {
        guard hasUnsavedChanges, hasContent || editingItem != nil else { return true }
        switch Dialogs.saveChanges(to: document.title) {
        case .save:
            if editingItem != nil { saveLabel(); return true }
            tab = .design
            saveRequest = SaveRequest()
            return false
        case .discard: return true
        case .cancel: return false
        }
    }

    /// Save: updates the user's own label being edited. A label that is not in the library yet, or
    /// that was opened from a built-in label, is stored as a new label: asks for name and category.
    func saveLabel() {
        if let id = editingItemID, library.item(id)?.isCustom == true {
            library.save(document, as: id)
            savedDocument = document
            showInPrintQueue(id)
        } else {
            saveRequest = SaveRequest()
        }
    }

    /// Gives the label on the canvas a new name without touching its unsaved changes or the undo history.
    func renameOnCanvas(to title: String) {
        document.title = title
        savedDocument.title = title
        for index in undoStack.indices { undoStack[index].title = title }
        for index in redoStack.indices { redoStack[index].title = title }
    }

    func saveLabelAsNew() {
        saveRequest = SaveRequest(asNew: true)
    }

    /// Called by the save window: stores the canvas as a new library label and keeps editing that one.
    func completeSave(name: String, categoryID: UUID?, newCategoryName: String?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            document.title = trimmed
            // The name is not part of the undo history: undoing a change must not bring the old name back.
            for index in undoStack.indices { undoStack[index].title = trimmed }
            for index in redoStack.indices { redoStack[index].title = trimmed }
        }
        var target = categoryID
        if let newCategoryName, let created = library.addCategory(named: newCategoryName) { target = created }
        let builtInOrigin = editingItemID == nil ? originItemID : nil
        let saved = library.save(document, in: target)
        editingItemID = saved
        originItemID = nil
        savedDocument = document
        draftCategoryID = nil
        // A built-in label that was chosen for printing, then changed and saved: the print selection
        // follows the changed label (the variant that was opened, with its quantity).
        if let builtInOrigin, let item = library.item(saved), let own = item.variant(for: LibraryFilter()),
           let index = queue.firstIndex(where: { entry in
               entry.itemID == builtInOrigin && entry.variant.size == document.size
                   && (document.source == nil || (entry.variant.style == document.source?.style && entry.variant.language == document.source?.language))
           }) {
            let quantity = queue[index].quantity
            queue.remove(at: index)
            if !queue.contains(where: { $0.itemID == saved }) {
                queue.insert(QueueEntry(itemID: saved, variant: own, quantity: quantity), at: min(index, queue.count))
            }
        }
        showInPrintQueue(saved)
    }

    /// A label that was just saved must be there to find in the Print Queue tab: the parts of the
    /// filter that would hide it are opened up (the size filter follows the label, style and label
    /// language go back to "All").
    private func showInPrintQueue(_ itemID: UUID) {
        guard let item = library.item(itemID), let doc = item.document, !item.matches(filter) else { return }
        var opened = filter
        if let size = opened.size, !doc.size.samePaper(as: size) { opened.size = doc.size.paper }
        if let style = opened.style, let own = doc.lookStyle, own != style { opened.style = nil }
        if let language = opened.language, let own = doc.lookLanguage, own != language { opened.language = nil }
        filter = opened
    }

    // MARK: Keyboard focus and typing on the canvas

    /// Takes the keyboard away from whatever text field has it and gives it to the canvas, so that
    /// Backspace, Delete and the arrow keys act on the selected element.
    func focusCanvas() {
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow, window.attachedSheet == nil else { return }
        if let canvas = CanvasMouseView.current, canvas.window === window {
            if window.firstResponder !== canvas { window.makeFirstResponder(canvas) }
        } else {
            window.makeFirstResponder(nil)
        }
    }

    /// Selects an element (from the canvas or the element list) and gives the canvas the keyboard.
    func select(_ id: UUID?) {
        if editingTextID != nil, editingTextID != id { editingTextID = nil }
        selection = id
        focusCanvas()
    }

    /// Starts typing into a text element on the canvas.
    func beginTextEditing(_ id: UUID) {
        guard let element = document.elements.first(where: { $0.id == id }), element.kind == .text || element.kind == .arcText else { return }
        guard editingTextID != id else { return }
        selection = id
        editOriginalText = element.text
        editRecordedUndo = false
        // Everything is selected at first, so typing replaces the text; an arrow key or a click places the caret.
        editSelection = NSRange(location: 0, length: (element.text as NSString).length)
        editingTextID = id
    }

    /// Text typed on the canvas. A whole typing session is one undo step.
    func setEditedText(_ text: String) {
        guard let id = editingTextID, let index = document.elements.firstIndex(where: { $0.id == id }),
              document.elements[index].text != text else { return }
        if !editRecordedUndo {
            checkpoint()
            editRecordedUndo = true
        }
        document.elements[index].text = text
    }

    /// Ends typing and keeps the text.
    func endTextEditing() {
        guard editingTextID != nil else { return }
        editingTextID = nil
        focusCanvas()
    }

    /// Ends typing and brings back the text as it was before (Esc).
    func cancelTextEditing() {
        guard let id = editingTextID else { return }
        if let index = document.elements.firstIndex(where: { $0.id == id }), document.elements[index].text != editOriginalText {
            document.elements[index].text = editOriginalText
        }
        // Nothing changed after all: the session's undo step goes too.
        if editRecordedUndo, !undoStack.isEmpty { undoStack.removeLast() }
        editRecordedUndo = false
        editingTextID = nil
        focusCanvas()
    }

    // MARK: Frame

    /// The label has one frame at most; nil removes it.
    func setFrame(_ style: BorderStyle?) {
        guard style != document.frameStyle else { return }
        checkpoint()
        document.setFrame(style)
        fixSelection()
    }

    // MARK: Undo

    /// Saves the current state for undo. Calls with the same key within a second are merged (typing, dragging).
    func checkpoint(_ key: String? = nil) {
        let now = Date()
        if let key, key == lastCheckpointKey, now.timeIntervalSince(lastCheckpointTime) < 1.0 {
            lastCheckpointTime = now
            return
        }
        lastCheckpointKey = key
        lastCheckpointTime = now
        undoStack.append(document)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    /// Number of steps Undo can take back (for the state report of snapshot runs).
    var undoDepth: Int { undoStack.count }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        document = previous
        lastCheckpointKey = nil
        editRecordedUndo = false
        fixSelection()
        customSizeSelected = LabelCatalog.shopSize(matching: document.size) == nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        document = next
        lastCheckpointKey = nil
        editRecordedUndo = false
        fixSelection()
        customSizeSelected = LabelCatalog.shopSize(matching: document.size) == nil
    }

    private func fixSelection() {
        if let selection, !document.elements.contains(where: { $0.id == selection }) { self.selection = nil }
    }

    // MARK: Elements

    var selectedIndex: Int? { document.elements.firstIndex { $0.id == selection } }
    var selectedElement: LabelElement? { selectedIndex.map { document.elements[$0] } }

    /// Binding used by the inspector; every edit is undoable.
    func binding<T>(_ keyPath: WritableKeyPath<LabelElement, T>, fallback: T) -> Binding<T> {
        Binding(
            get: { [weak self] in self?.selectedElement?[keyPath: keyPath] ?? fallback },
            set: { [weak self] value in
                guard let self, let index = self.selectedIndex else { return }
                self.checkpoint("edit-\(keyPath.hashValue)")
                self.document.elements[index][keyPath: keyPath] = value
            }
        )
    }

    func add(_ element: LabelElement) {
        checkpoint()
        document.elements.append(element)
        select(element.id)
    }

    private func centered(_ kind: ElementKind, width: Double, height: Double) -> LabelElement {
        let w = min(width, document.size.widthMM), h = min(height, document.size.heightMM)
        return LabelElement(kind: kind, x: (document.size.widthMM - w) / 2, y: (document.size.heightMM - h) / 2, width: w, height: h)
    }

    func addText() {
        var el = centered(.text, width: document.size.widthMM * 0.7, height: 8)
        el.text = tr("Tekst")
        el.fontSize = 5
        add(el)
    }

    func addArcText() {
        let d = min(document.size.printableRect.width, document.size.printableRect.height) - 4
        var el = centered(.arcText, width: d, height: d)
        el.text = tr("BUET TEKST")
        el.fontSize = max(3, d * 0.14)
        add(el)
    }

    func addShape(_ shape: ShapeKind) {
        var el = centered(.shape, width: document.size.widthMM * 0.6, height: shape == .line ? 2 : document.size.heightMM * 0.4)
        el.shape = shape
        add(el)
    }

    func addIcon(_ id: String) {
        let side = min(document.size.widthMM, document.size.heightMM) * 0.4
        var el = centered(.icon, width: side, height: side)
        el.iconID = id
        add(el)
    }

    func addBarcode() {
        var el = centered(.barcode, width: document.size.printableRect.width * 0.85, height: min(12, document.size.heightMM * 0.5))
        el.text = "1234567890"
        add(el)
    }

    func addQR() {
        let side = min(document.size.widthMM, document.size.heightMM) * 0.5
        var el = centered(.qr, width: side, height: side)
        el.text = "https://example.com"
        add(el)
    }

    func addTable() {
        var el = centered(.table, width: document.size.printableRect.width * 0.8, height: document.size.heightMM * 0.4)
        el.cells = ["A1", "B1", "A2", "B2"]
        el.fontSize = 3.5
        el.lineWidth = 0.25
        add(el)
    }

    func addDate() {
        var el = centered(.text, width: document.size.widthMM * 0.6, height: 6)
        el.text = "{{dato}}"
        el.fontSize = 4
        add(el)
    }

    func addSerial() {
        var el = centered(.text, width: document.size.widthMM * 0.5, height: 6)
        el.text = tr("Nr. {{nr}}")
        el.fontSize = 4
        add(el)
    }

    /// Appends a {{placeholder}} to the selected text-like element.
    func insertField(_ key: String) {
        guard let index = selectedIndex else { return }
        checkpoint()
        document.elements[index].text += "{{\(key)}}"
    }

    /// Reads barcodes and text from a picture and adds them to the label.
    func scanImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.message = tr("Velg et bilde med strekkode, QR-kode eller tekst")
        guard panel.runModal() == .OK, let url = panel.url, let data = DocumentImporter.pages(from: url, limit: 1).first,
              let cg = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let result = ImageScanner.scan(cg)
        if let code = result.codes.first {
            if code.symbology == .qr || code.symbology == .aztec || code.symbology == .dataMatrix || code.symbology == .pdf417 {
                addQR()
            } else {
                addBarcode()
                if let index = selectedIndex {
                    switch code.symbology {
                    case .ean13: document.elements[index].barcode = code.payload.hasPrefix("0") && code.payload.count == 13 ? .ean13 : .ean13
                    case .ean8: document.elements[index].barcode = .ean8
                    case .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum: document.elements[index].barcode = .code39
                    case .itf14, .i2of5, .i2of5Checksum: document.elements[index].barcode = .itf
                    default: document.elements[index].barcode = .code128
                    }
                }
            }
            if let index = selectedIndex { document.elements[index].text = code.payload }
        } else if !result.text.isEmpty {
            addText()
            if let index = selectedIndex {
                document.elements[index].text = result.text
                document.elements[index].height = min(document.size.heightMM * 0.7, 20)
                document.elements[index].y = (document.size.heightMM - document.elements[index].height) / 2
            }
        } else {
            let alert = NSAlert()
            alert.messageText = tr("Fant verken strekkode eller tekst i bildet.")
            alert.runModal()
        }
    }

    /// Prints PDF pages or pictures directly, one label per page.
    func importDocumentsForPrint() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .image]
        panel.allowsMultipleSelection = true
        let paper = filter.size ?? settings.currentPaper
        panel.message = trf("Velg PDF-filer eller bilder som skal skrives ut på %@", paper.standardName)
        guard panel.runModal() == .OK else { return }
        var docs: [LabelDocument] = []
        for url in panel.urls {
            let pages = DocumentImporter.pages(from: url)
            for (index, page) in pages.enumerated() {
                let name = url.deletingPathExtension().lastPathComponent
                let title = pages.count > 1 ? trf("%@ s. %lld", name, index + 1) : name
                docs.append(DocumentImporter.label(with: page, title: title, size: paper))
            }
        }
        if !docs.isEmpty {
            pendingGroups = []
            printRequest = PrintRequest(items: docs.map { PrintItem(document: $0) })
        }
    }

    func importData() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText, UTType(filenameExtension: "xlsx") ?? .data]
        panel.message = tr("Velg en Excel- eller CSV-fil. Første rad brukes som kolonnenavn.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            data = try DataTable.load(url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Values shown in the editor: the first data row plus today's date and serial number 1.
    var previewValues: [String: String] {
        Placeholders.standard().merging(data.rows.first ?? [:]) { _, row in row }
    }

    func addImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        // Store a size-limited PNG so documents stay small.
        var stored = data
        if let image = NSImage(data: data), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = min(1, 800 / Double(max(cg.width, cg.height)))
            let w = Int(Double(cg.width) * scale), h = Int(Double(cg.height) * scale)
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                if let out = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) {
                    stored = png
                }
            }
            let side = min(document.size.widthMM, document.size.heightMM) * 0.6
            let aspect = Double(cg.width) / Double(max(cg.height, 1))
            var el = centered(.image, width: aspect >= 1 ? side : side * aspect, height: aspect >= 1 ? side / aspect : side)
            el.imageData = stored
            add(el)
        }
    }

    func deleteSelected() {
        guard editingTextID == nil, let index = selectedIndex else { return }
        checkpoint()
        document.elements.remove(at: index)
        selection = nil
    }

    func duplicateSelected() {
        guard var copy = selectedElement else { return }
        checkpoint()
        copy.id = UUID()
        copy.x += 2
        copy.y += 2
        document.elements.append(copy)
        selection = copy.id
    }

    func moveSelected(toFront: Bool) {
        guard let index = selectedIndex else { return }
        checkpoint()
        let el = document.elements.remove(at: index)
        if toFront { document.elements.append(el) } else { document.elements.insert(el, at: 0) }
    }

    func centerSelected(horizontal: Bool) {
        guard let index = selectedIndex else { return }
        checkpoint()
        if horizontal {
            document.elements[index].x = (document.size.widthMM - document.elements[index].width) / 2
        } else {
            document.elements[index].y = (document.size.heightMM - document.elements[index].height) / 2
        }
    }

    func nudge(dx: Double, dy: Double) {
        guard let index = selectedIndex else { return }
        checkpoint("nudge")
        document.elements[index].x += dx
        document.elements[index].y += dy
    }

    // MARK: Files

    static let fileType = UTType(filenameExtension: "label") ?? .json

    /// Opens a `.label` file on the canvas at its own size. It is not in the library until saved.
    func importLabelFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.fileType, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let doc = try LabelDocument.load(Data(contentsOf: url))
            guard confirmLeavingCanvas() else { return }
            beginSession(doc, item: nil, saved: false)
            tab = .design
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func exportLabelFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.nameFieldStringValue = document.title
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try LabelLibrary.write(document, to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func exportPNG() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = document.title
        guard panel.runModal() == .OK, let url = panel.url,
              let image = LabelRenderer.image(for: document, pxPerMM: 24) else { return }
        CLI.writePNG(image, to: url.path)
    }

    // MARK: Canvas without questions

    /// Replaces the canvas without asking, as if the label had just been opened (debug aids, renames).
    func showOnCanvas(_ doc: LabelDocument, item: UUID? = nil) {
        beginSession(doc, item: item, saved: true)
    }
}
