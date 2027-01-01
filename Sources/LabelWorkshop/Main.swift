import AppKit
import SwiftUI

@main
enum Main {
    static func main() {
        AppLanguage.activate()
        if CLI.handle(CommandLine.arguments) { return }
        DebugHooks.configure()
        // Debug aid: after a crash macOS asks whether to reopen the windows, which would block an
        // unattended run. LABELWORKSHOP_DISMISS_MODAL answers any such question at launch.
        if ProcessInfo.processInfo.environment["LABELWORKSHOP_DISMISS_MODAL"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if NSApp.modalWindow != nil { NSApp.abortModal() }
            }
        }
        LabelWorkshopApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when the binary is started outside an .app bundle (swift run).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Debug aids: fixed appearance and window size for screenshots.
        switch ProcessInfo.processInfo.environment["LABELWORKSHOP_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        let wanted = (ProcessInfo.processInfo.environment["LABELWORKSHOP_WINDOW"] ?? "").split(separator: "x").compactMap { Double($0) }
        if wanted.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                for window in NSApp.windows where window.isVisible {
                    window.setContentSize(NSSize(width: wanted[0], height: wanted[1]))
                }
            }
        }
        if let input = ProcessInfo.processInfo.environment["LABELWORKSHOP_CLICK"] { Self.synthesizeInput(input) }
        if let path = ProcessInfo.processInfo.environment["LABELWORKSHOP_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(ProcessInfo.processInfo.environment["LABELWORKSHOP_SNAPSHOT_DELAY"] ?? "") ?? 3)) { Self.snapshotWindows(to: path) }
        }
    }

    /// Debug aid: writes every visible window to <path>-<n>.png and quits (no screen-recording permission needed).
    private static func snapshotWindows(to path: String) {
        for (index, window) in NSApp.windows.filter({ $0.isVisible }).enumerated() {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: "\(path)-\(index).png"))
            }
        }
        // Menu titles cannot be captured as a picture without opening the menus, so list them as text.
        func titles(_ menu: NSMenu?, _ indent: String) -> [String] {
            (menu?.items ?? []).filter { !$0.isSeparatorItem }.flatMap { [indent + $0.title] + titles($0.submenu, indent + "  ") }
        }
        try? titles(NSApp.mainMenu, "").joined(separator: "\n").write(toFile: "\(path)-menu.txt", atomically: true, encoding: .utf8)
        if let store = EditorStore.current {
            try? DebugHooks.stateReport(store).write(toFile: "\(path)-state.txt", atomically: true, encoding: .utf8)
        }
        // Leave at once: a busy Bluetooth scan behind the print sheet can hold back a regular terminate for minutes.
        exit(0)
    }

    /// Quitting with unsaved changes on the canvas asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = EditorStore.current else { return .terminateNow }
        guard store.confirmLeavingCanvas() else { return .terminateCancel }
        store.flushLibrary()
        return .terminateNow
    }

    /// Debug aid: LABELWORKSHOP_CLICK="x,y;x,y,2;key:51;shift:36;type:abc" sends clicks (or double-clicks) at
    /// window points measured from the top-left corner, as in the snapshots, key presses by key code
    /// and typed text, 0.9 seconds apart. The events go through the app's event queue like real ones.
    private static func synthesizeInput(_ spec: String) {
        var events: [(delay: Double, make: (NSWindow) -> NSEvent?)] = []
        for (index, token) in spec.split(separator: ";").map(String.init).enumerated() {
            let start = 1.2 + Double(index) * 0.9
            func key(_ code: UInt16, _ characters: String, at delay: Double, flags: NSEvent.ModifierFlags = []) {
                for (type, offset) in [(NSEvent.EventType.keyDown, 0.0), (.keyUp, 0.04)] {
                    events.append((delay + offset, { window in
                        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window.windowNumber, context: nil, characters: characters,
                                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
                    }))
                }
            }
            if token.hasPrefix("key:") || token.hasPrefix("shift:"), let code = UInt16(token.split(separator: ":").last ?? "") {
                let characters: [UInt16: String] = [51: "\u{7f}", 117: "\u{f728}", 36: "\r", 53: "\u{1b}", 123: "\u{f702}", 124: "\u{f703}"]
                key(code, characters[code] ?? "", at: start, flags: token.hasPrefix("shift:") ? .shift : [])
            } else if token.hasPrefix("type:") {
                for (n, character) in token.dropFirst(5).enumerated() { key(0, String(character), at: start + Double(n) * 0.1) }
            } else {
                let click = token.split(separator: ",").compactMap { Double($0) }
                guard click.count >= 2 else { continue }
                // Mouse-down and mouse-up are sent a little apart, as a hand would.
                for count in 1...(click.count > 2 ? Int(click[2]) : 1) {
                    let offset = start + Double(count - 1) * 0.16
                    for (type, extra) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseUp, 0.06)] {
                        events.append((offset + extra, { window in
                            guard let frame = (window.contentView?.superview ?? window.contentView)?.bounds else { return nil }
                            return NSEvent.mouseEvent(with: type, location: NSPoint(x: click[0], y: frame.height - click[1]), modifierFlags: [],
                                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                      eventNumber: 0, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0)
                        }))
                    }
                }
            }
        }
        for item in events {
            DispatchQueue.main.asyncAfter(deadline: .now() + item.delay) {
                guard let window = NSApp.windows.first(where: { $0.isVisible && $0.attachedSheet == nil && $0.isKeyWindow })
                        ?? NSApp.windows.first(where: { $0.isVisible && $0.attachedSheet == nil }) ?? NSApp.windows.first(where: { $0.isVisible }),
                      let event = item.make(window) else { return }
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct LabelWorkshopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = EditorStore()
    @StateObject private var printer = PrinterManager()
    @AppStorage(AppLanguage.preferenceKey) private var languageChoice = AppLanguage.systemChoice

    var body: some Scene {
        Window("Label Workshop", id: "main") {
            ContentView(store: store, printer: printer)
        }
        .commands {
            CommandGroup(after: .appSettings) {
                // Language names are shown in their own language whatever the interface language is.
                Picker(selection: Binding(get: { languageChoice }, set: { AppLanguage.setPreference($0); languageChoice = AppLanguage.preference })) {
                    Text("System").tag(AppLanguage.systemChoice)
                    Text(verbatim: "Norsk").tag(AppLanguage.norwegian)
                    Text(verbatim: "English").tag(AppLanguage.english)
                } label: {
                    Text(verbatim: "Språk / Language")
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Ny etikett") { store.newDocument() }.keyboardShortcut("n")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Lagre i biblioteket") { store.saveLabel() }.keyboardShortcut("s")
                    .disabled(!store.hasContent || !store.hasUnsavedChanges)
                Button("Lagre som ny etikett …") { store.saveLabelAsNew() }.keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(!store.hasContent || (store.editingItem == nil && store.originItem == nil))
                Divider()
                Button("Importer etikettfil …") { store.importLabelFile() }.keyboardShortcut("o")
                Button("Eksporter etikettfil …") { store.exportLabelFile() }.disabled(!store.hasContent)
                Button("Eksporter PNG …") { store.exportPNG() }.keyboardShortcut("e").disabled(!store.hasContent)
            }
            CommandGroup(replacing: .printItem) {
                Button("Skriv ut …") { store.requestPrint() }.keyboardShortcut("p")
                Button("Skriv ut PDF / bilder …") { store.importDocumentsForPrint() }
                Divider()
                Button("Importer Excel / CSV …") { store.importData() }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Angre") { store.undo() }.keyboardShortcut("z").disabled(!store.canUndo)
                Button("Gjør om") { store.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!store.canRedo)
            }
            CommandGroup(after: .toolbar) {
                ForEach(AppTab.allCases) { tab in
                    Button(tab == .dimensions ? trf("Mål (%@)", store.document.size.shortName) : tab.displayName) { store.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character(String(tab.rawValue + 1))), modifiers: .command)
                }
                Divider()
            }
            // There is no sidebar to toggle, and no help book: Help opens the guide instead.
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .help) {
                Button("Brukerveiledning") {
                    if let url = URL(string: "https://github.com/bitpoultry/labelworkshop/blob/main/docs/guide.md") { NSWorkspace.shared.open(url) }
                }
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Dupliser element") { store.duplicateSelected() }.keyboardShortcut("d").disabled(store.selection == nil || store.tab != .design)
                Button("Slett element") { store.deleteSelected() }.disabled(store.selection == nil || store.tab != .design)
            }
        }
    }
}
