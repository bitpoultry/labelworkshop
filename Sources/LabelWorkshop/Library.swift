import Foundation

/// The filter row of the Print tab. Each part is nil for "All".
struct LibraryFilter: Codable, Equatable {
    var style: SpiceStyle? = nil
    var language: SpiceLanguage? = nil
    var size: LabelSize? = nil

    var isActive: Bool { style != nil || language != nil || size != nil }
}

/// One concrete way to draw a library label. Built-in spice labels exist in every style, label
/// language and size; built-in general templates in every size; the user's own labels in one.
struct LabelVariant: Codable, Hashable {
    var style: SpiceStyle
    var language: SpiceLanguage
    var size: LabelSize
    /// The user's own design, drawn exactly as it was saved.
    var isOwn = false

    /// Tells the variants of one label apart (the user's own label has only one).
    var key: String { isOwn ? "own" : "\(style.rawValue)|\(language.rawValue)|\(size.id)" }

    /// What built-in labels look like when the filter says "All".
    static var standard: LabelVariant { LabelVariant(style: .classic, language: .standard, size: LabelCatalog.standard) }
}

/// One label in the library: a reference to a built-in spice label, a reference to a built-in general
/// template, or a design of the user's own.
struct LibraryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Norwegian name of a built-in spice (`Spice.id`). Only set on built-in labels.
    var spice: String? = nil
    /// Identifier of a built-in general template (`LabelTemplate.id`). Only set on built-in labels.
    var template: String? = nil
    /// The user's own design, with its own dimensions (and, when it comes from a spice label, its own
    /// style and label language in `document.source`).
    var document: LabelDocument? = nil
    /// The user's own name for a built-in label; nil shows the built-in name.
    var name: String? = nil
    /// Bumped on every save, so cached thumbnails know when to redraw.
    var revision: Int? = nil

    var isCustom: Bool { document != nil }
    /// A built-in label exactly as shipped (not renamed, not edited).
    var isPristine: Bool { document == nil && name == nil }

    var builtInSpice: Spice? { spice.flatMap(SpiceLibrary.find) }
    var builtInTemplate: LabelTemplate? { template.flatMap { id in TemplateLibrary.all.first { $0.id == id } } }
    /// "spice:Karri" / "template:…" for a built-in label, nil for the user's own.
    var builtInKey: String? {
        guard document == nil else { return nil }
        return spice.map { "spice:" + $0 } ?? template.map { "template:" + $0 }
    }

    var displayName: String {
        if let document { return document.title }
        if let name { return name }
        return builtInSpice?.displayName ?? builtInTemplate?.displayName ?? tr("Uten navn")
    }

    /// Lower-case text the search field matches against (both languages for spices).
    var searchText: String {
        let spice = builtInSpice ?? document?.source.flatMap { SpiceLibrary.find($0.spice) }
        return ([displayName] + (spice.map { [$0.name, $0.english] } ?? [])).joined(separator: " ").lowercased()
    }

    /// The user's own labels are shown only when they match the filter: the size always counts, style
    /// and label language only for labels that have them. Built-in labels match everything.
    func matches(_ filter: LibraryFilter) -> Bool {
        guard let document else { return true }
        if let size = filter.size, !document.size.samePaper(as: size) { return false }
        if let style = filter.style, let own = document.lookStyle, own != style { return false }
        if let language = filter.language, let own = document.lookLanguage, own != language { return false }
        return true
    }

    /// The variant the Print tab shows and queues under this filter; nil when the label is filtered out.
    func variant(for filter: LibraryFilter) -> LabelVariant? {
        let standard = LabelVariant.standard
        if let document {
            guard matches(filter) else { return nil }
            return LabelVariant(style: document.lookStyle ?? .classic, language: document.lookLanguage ?? .norwegian,
                                size: document.size, isOwn: true)
        }
        let size = filter.size ?? standard.size
        if spice != nil {
            return LabelVariant(style: filter.style ?? standard.style, language: filter.language ?? standard.language, size: size)
        }
        // General templates have no style or label language.
        return LabelVariant(style: .classic, language: .norwegian, size: size)
    }

    /// The label drawn as one of its variants.
    func makeDocument(_ variant: LabelVariant) -> LabelDocument {
        if let document { return document }
        if let spice = builtInSpice {
            // A renamed spice label prints its new name and keeps the artwork.
            return SpiceTemplates.make(spice, name: name, size: variant.size, style: variant.style, language: variant.language)
        }
        if let template = builtInTemplate {
            var doc = template.make(for: variant.size)
            if let name { doc.title = name }
            return doc
        }
        return LabelDocument(title: displayName, size: variant.size)
    }
}

struct LibraryCategory: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Norwegian name of a built-in category (a localization key); nil for the user's own categories.
    var builtIn: String? = nil
    /// The user's own name; nil shows the built-in name.
    var name: String? = nil
    var collapsed: Bool? = nil
    var items: [LibraryItem] = []

    var isCollapsed: Bool { collapsed == true }
    var displayName: String { name ?? builtIn.map(tr) ?? tr("Uten navn") }
}

/// Everything the Print tab shows: categories of labels, plus the filter chosen there.
/// The built-in content is only a starting point: it can be renamed, moved and deleted, and
/// `restoreDefaults` brings it back.
struct Library: Codable, Equatable {
    static let currentVersion = 2

    var version: Int? = Library.currentVersion
    var categories: [LibraryCategory] = []
    /// The filter row of the Print tab; nil shows everything.
    var filter: LibraryFilter? = nil
    /// Every built-in label this library has been offered (`LibraryItem.builtInKey`). Built-in labels
    /// that are not listed are new in this version of the app and are added on load; listed ones that
    /// are missing were deleted by the user and stay away.
    var knownBuiltIns: [String]? = nil
    /// Version 1 only: the one style and label language shared by every built-in label. Read so that
    /// `upgrade` can turn them into the filter.
    var style: String? = nil
    var language: String? = nil

    /// Built-in category that receives the user's own labels.
    static let myLabelsKey = "Mine etiketter"

    // MARK: Built-in content

    /// The built-in categories in their original order, each with its original items.
    private static var defaults: [(key: String, items: [LibraryItem])] {
        var out: [(String, [LibraryItem])] = [(myLabelsKey, [])]
        for category in SpiceLibrary.categories {
            out.append((category, SpiceLibrary.all.filter { $0.category == category }.map { LibraryItem(spice: $0.id) }))
        }
        for category in TemplateLibrary.categories {
            out.append((category, TemplateLibrary.all.filter { $0.category == category }.map { LibraryItem(template: $0.id) }))
        }
        return out
    }

    private static var allBuiltInKeys: [String] {
        defaults.flatMap { $0.items.compactMap(\.builtInKey) }.sorted()
    }

    /// A new library: the built-in content, with previously saved labels in "My labels".
    static func seeded(saved: [LabelDocument] = []) -> Library {
        var library = Library()
        library.categories = defaults.map { LibraryCategory(builtIn: $0.key, items: $0.items) }
        library.categories[0].items = saved.map { LibraryItem(document: $0, revision: 0) }
        library.knownBuiltIns = allBuiltInKeys
        return library
    }

    /// Brings every built-in category and label back to where it started, under its original name.
    /// The user's own categories and labels (including renamed built-in ones) are kept.
    mutating func restoreDefaults() {
        func key(_ item: LibraryItem) -> String? { item.isPristine ? item.builtInKey : nil }
        // Pristine built-in items keep their identity (and with it their place in the print selection).
        var existing: [String: LibraryItem] = [:]
        for item in categories.flatMap(\.items) {
            if let key = key(item), existing[key] == nil { existing[key] = item }
        }
        for index in categories.indices { categories[index].items.removeAll { key($0) != nil } }
        for (position, entry) in Self.defaults.enumerated() {
            let items = entry.items.map { existing[key($0) ?? ""] ?? $0 }
            if let index = categories.firstIndex(where: { $0.builtIn == entry.key }) {
                categories[index].name = nil
                categories[index].items = items + categories[index].items
            } else {
                categories.insert(LibraryCategory(builtIn: entry.key, items: items), at: min(position, categories.count))
            }
        }
        knownBuiltIns = Self.allBuiltInKeys
    }

    // MARK: Upgrading a stored library

    /// Brings a stored library up to this version of the app without losing anything in it:
    /// - spices that changed name keep working (their earlier names are aliases),
    /// - built-in labels that are new in this version are added to their category,
    /// - a version 1 library (one shared style, label language and paper) keeps showing what it showed:
    ///   the shared choices become the filter, and built-in labels the user left where they were
    ///   move to the categories of this version. Labels the user deleted stay away; renamed, moved and
    ///   own labels stay where they are.
    /// `sharedPaper` is the one paper version 1 used for every label. Returns true when anything changed.
    @discardableResult
    mutating func upgrade(sharedPaper: LabelSize? = nil) -> Bool {
        let before = self
        let fromVersion1 = (version ?? 1) < 2

        // Earlier names of spices → current names.
        for c in categories.indices {
            for i in categories[c].items.indices {
                if let id = categories[c].items[i].spice, let spice = SpiceLibrary.find(id) { categories[c].items[i].spice = spice.id }
            }
        }

        // A built-in spice that no longer exists (taken out or replaced in a later version) leaves nothing
        // to draw; its entry goes away, and the label that replaced it is added below like any new one.
        for c in categories.indices {
            categories[c].items.removeAll { $0.document == nil && $0.spice != nil && $0.builtInSpice == nil }
        }

        // Labels made for "Ø 50 mm" before its real diameter (48 mm on a 50 mm sheet) was known.
        for c in categories.indices {
            for i in categories[c].items.indices {
                if let doc = categories[c].items[i].document, LabelCatalog.isLegacyRound50(doc.size) {
                    categories[c].items[i].document = doc.scaled(to: LabelCatalog.round50)
                }
            }
        }
        if let size = filter?.size, LabelCatalog.isLegacyRound50(size) { filter?.size = LabelCatalog.round50 }

        var known = Set(knownBuiltIns ?? [])
        var oldHomes: [String: String] = [:]
        if fromVersion1 {
            for (category, names) in SpiceLibrary.version1 {
                for name in names {
                    let key = "spice:" + (SpiceLibrary.find(name)?.id ?? name)
                    known.insert(key)
                    if oldHomes[key] == nil { oldHomes[key] = category }
                }
            }
            known.formUnion(TemplateLibrary.all.map { "template:" + $0.id })
            var shown = LibraryFilter()
            if let style = style.flatMap(SpiceStyle.init(rawValue:)), style != .classic { shown.style = style }
            if let language = language.flatMap(SpiceLanguage.init(rawValue:)), language != .standard { shown.language = language }
            if let sharedPaper, sharedPaper != LabelCatalog.standard { shown.size = sharedPaper }
            filter = shown.isActive ? shown : nil
            style = nil
            language = nil
        } else if knownBuiltIns == nil {
            known = Set(Self.allBuiltInKeys)
        }

        // Version 1 only: built-in labels the user never touched are taken out and put back in the
        // layout of this version (which also drops the doubles that came from renamed spices).
        var untouched: [String: LibraryItem] = [:]
        if fromVersion1 {
            for c in categories.indices {
                guard let home = categories[c].builtIn else { continue }
                categories[c].items.removeAll { item in
                    guard item.isPristine, let key = item.builtInKey, oldHomes[key] == home else { return false }
                    if untouched[key] == nil { untouched[key] = item }
                    return true
                }
            }
        }

        var previous: String? = nil
        for entry in Self.defaults {
            let arriving: [LibraryItem] = entry.items.compactMap { item in
                guard let key = item.builtInKey else { return nil }
                if let kept = untouched[key] { return kept }
                return known.contains(key) ? nil : item
            }
            if let index = categories.firstIndex(where: { $0.builtIn == entry.key }) {
                // After the move the built-in layout comes first; later additions go to the end.
                categories[index].items = fromVersion1 ? arriving + categories[index].items : categories[index].items + arriving
            } else if !arriving.isEmpty {
                let after = previous.flatMap { key in categories.firstIndex { $0.builtIn == key } }
                categories.insert(LibraryCategory(builtIn: entry.key, items: arriving), at: after.map { $0 + 1 } ?? 0)
            }
            if categories.contains(where: { $0.builtIn == entry.key }) { previous = entry.key }
        }

        version = Self.currentVersion
        knownBuiltIns = Self.allBuiltInKeys
        return self != before
    }

    // MARK: Lookup

    var allItems: [LibraryItem] { categories.flatMap(\.items) }

    func location(of itemID: UUID) -> (category: Int, item: Int)? {
        for (c, category) in categories.enumerated() {
            if let i = category.items.firstIndex(where: { $0.id == itemID }) { return (c, i) }
        }
        return nil
    }

    func item(_ itemID: UUID) -> LibraryItem? {
        location(of: itemID).map { categories[$0.category].items[$0.item] }
    }

    func category(of itemID: UUID) -> LibraryCategory? {
        location(of: itemID).map { categories[$0.category] }
    }

    /// "My labels", if the user has not deleted it.
    var myLabelsID: UUID? { categories.first { $0.builtIn == Self.myLabelsKey }?.id }

    private func cleaned(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Categories

    @discardableResult
    mutating func addCategory(named name: String) -> UUID? {
        guard let name = cleaned(name) else { return nil }
        let category = LibraryCategory(name: name)
        categories.append(category)
        return category.id
    }

    mutating func renameCategory(_ id: UUID, to name: String) {
        guard let name = cleaned(name), let index = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[index].name = name
    }

    /// Deletes the category together with the labels in it.
    mutating func deleteCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
    }

    mutating func setCollapsed(_ collapsed: Bool, category id: UUID? = nil) {
        for index in categories.indices where id == nil || categories[index].id == id {
            categories[index].collapsed = collapsed ? true : nil
        }
    }

    /// The category to save into: the wanted one, else "My labels" (recreated if it was deleted).
    private mutating func targetCategory(_ wanted: UUID?) -> Int {
        if let index = categories.firstIndex(where: { $0.id == wanted }) { return index }
        if let index = categories.firstIndex(where: { $0.builtIn == Self.myLabelsKey }) { return index }
        categories.insert(LibraryCategory(builtIn: Self.myLabelsKey), at: 0)
        return 0
    }

    // MARK: Items

    mutating func moveItem(_ itemID: UUID, to categoryID: UUID) {
        guard let from = location(of: itemID), categories[from.category].id != categoryID,
              categories.contains(where: { $0.id == categoryID }) else { return }
        let item = categories[from.category].items.remove(at: from.item)
        categories[targetCategory(categoryID)].items.append(item)
    }

    /// Gives the label a new name. A spice label then prints the new name.
    mutating func renameItem(_ itemID: UUID, to name: String) {
        guard let name = cleaned(name), let at = location(of: itemID) else { return }
        var item = categories[at.category].items[at.item]
        if item.document != nil { item.document?.title = name } else { item.name = name }
        item.revision = (item.revision ?? 0) + 1
        categories[at.category].items[at.item] = item
    }

    /// Places a copy right after the original and returns its identifier.
    @discardableResult
    mutating func duplicateItem(_ itemID: UUID, name: String) -> UUID? {
        guard let at = location(of: itemID) else { return nil }
        var copy = categories[at.category].items[at.item]
        copy.id = UUID()
        categories[at.category].items.insert(copy, at: at.item + 1)
        renameItem(copy.id, to: name)
        return copy.id
    }

    mutating func deleteItem(_ itemID: UUID) {
        guard let at = location(of: itemID) else { return }
        categories[at.category].items.remove(at: at.item)
    }

    /// Stores a design. With `itemID` the user's own label is replaced in place; otherwise a new label
    /// is added to the category. Built-in labels are never overwritten. Returns the label's identifier.
    @discardableResult
    mutating func save(_ document: LabelDocument, as itemID: UUID? = nil, in categoryID: UUID? = nil) -> UUID {
        if let itemID, let at = location(of: itemID), categories[at.category].items[at.item].isCustom {
            var item = categories[at.category].items[at.item]
            item.document = document
            item.spice = nil
            item.template = nil
            item.name = nil
            item.revision = (item.revision ?? 0) + 1
            categories[at.category].items[at.item] = item
            if let categoryID { moveItem(itemID, to: categoryID) }
            return itemID
        }
        let item = LibraryItem(document: document, revision: 0)
        categories[targetCategory(categoryID)].items.append(item)
        return item.id
    }

    // MARK: Storage

    /// Reads a library file, filling in element properties added after it was written.
    static func decode(_ data: Data) throws -> Library {
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let categories = root["categories"] as? [[String: Any]] {
            root["categories"] = categories.map { category -> [String: Any] in
                var category = category
                if let items = category["items"] as? [[String: Any]] {
                    category["items"] = items.map { item -> [String: Any] in
                        var item = item
                        if let document = item["document"] as? [String: Any] { item["document"] = LabelDocument.upgrade(document) }
                        return item
                    }
                }
                return category
            }
        }
        return try JSONDecoder().decode(Library.self, from: JSONSerialization.data(withJSONObject: root))
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

/// Where the library lives on disk: `library.json` in the app's Application Support folder.
enum LibraryStore {
    /// Debug aid: another file for one run (LABELWORKSHOP_LIBRARY=<path>).
    static let environmentKey = "LABELWORKSHOP_LIBRARY"
    /// Set while taking debug snapshots, so that nothing a debug run changes is stored.
    static var persistenceDisabled = false

    static var fileURL: URL {
        if let path = ProcessInfo.processInfo.environment[environmentKey], !path.isEmpty { return URL(fileURLWithPath: path) }
        return LabelLibrary.baseFolder.appendingPathComponent("library.json")
    }

    /// The stored library, or a freshly seeded one that takes over the labels saved by earlier versions.
    static func load() -> Library {
        if let data = try? Data(contentsOf: fileURL) {
            if var library = try? Library.decode(data) {
                let stored = library.version ?? 1
                if library.upgrade(sharedPaper: PrintSettings.load().paperSize) {
                    // Keep the file of the earlier version next to the upgraded one.
                    let backup = fileURL.deletingPathExtension().appendingPathExtension("v\(stored)-backup.json")
                    if !persistenceDisabled, stored < Library.currentVersion, !FileManager.default.fileExists(atPath: backup.path) {
                        try? data.write(to: backup, options: .atomic)
                    }
                    save(library)
                }
                return library
            }
            // Never overwrite a file that cannot be read: keep it next to the new one.
            let backup = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            if !persistenceDisabled { try? FileManager.default.moveItem(at: fileURL, to: backup) }
        }
        let saved = LabelLibrary.entries(in: LabelLibrary.savedFolder).map(\.document)
        let library = Library.seeded(saved: saved.reversed())
        save(library)
        return library
    }

    static func save(_ library: Library) {
        guard !persistenceDisabled, let data = try? library.encoded() else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
