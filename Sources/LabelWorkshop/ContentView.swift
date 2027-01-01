import SwiftUI

/// The window. The tab chosen in the toolbar decides everything below it.
struct ContentView: View {
    @ObservedObject var store: EditorStore
    @ObservedObject var printer: PrinterManager

    var body: some View {
        Group {
            switch store.tab {
            case .print: PrintTabView(store: store, printer: printer)
            case .design: DesignTabView(store: store)
            case .dimensions: DimensionsTabView(store: store)
            }
        }
        .frame(minWidth: 1220, minHeight: 700)
        .toolbar {
            ToolbarItem(placement: .principal) {
                // The third tab is named after the dimensions of the label open in Design.
                // (with the ruler in front, which a SwiftUI segmented picker cannot show next to a text).
                TabPicker(selection: $store.tab, dimensions: store.document.size.shortName)
                    .frame(width: 372, height: 24)
                .help(tr("Design: lag og endre etiketter. Utskriftskø: velg etiketter og skriv ut. Den tredje fanen viser og endrer målene til etiketten i Design."))
            }
        }
        .navigationTitle("Label Workshop")
        .onAppear { DeleteKeyMonitor.install(for: store) }
        .sheet(item: $store.printRequest, onDismiss: { store.printWindowClosed() }) { request in
            PrintSheet(request: request, store: store, printer: printer)
        }
        .sheet(item: $store.saveRequest) { request in
            SaveLabelSheet(store: store, request: request)
        }
    }
}

/// The three tabs as one segmented control. The third segment shows the ruler and the dimensions of
/// the label open in Design.
struct TabPicker: NSViewRepresentable {
    @Binding var selection: AppTab
    let dimensions: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: AppTab.allCases.map(\.displayName), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.segmentStyle = .automatic
        control.segmentDistribution = .fillEqually
        if let index = AppTab.allCases.firstIndex(of: .dimensions) {
            control.setImage(NSImage(systemSymbolName: "ruler", accessibilityDescription: nil), forSegment: index)
            control.setImageScaling(.scaleProportionallyDown, forSegment: index)
        }
        update(control)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        update(control)
    }

    private func update(_ control: NSSegmentedControl) {
        for (index, tab) in AppTab.allCases.enumerated() {
            let title = tab == .dimensions ? dimensions : tab.displayName
            if control.label(forSegment: index) != title { control.setLabel(title, forSegment: index) }
        }
        let selected = AppTab.allCases.firstIndex(of: selection) ?? 0
        if control.selectedSegment != selected { control.selectedSegment = selected }
    }

    final class Coordinator: NSObject {
        var parent: TabPicker
        init(_ parent: TabPicker) { self.parent = parent }

        @objc func changed(_ sender: NSSegmentedControl) {
            let tabs = AppTab.allCases
            guard tabs.indices.contains(sender.selectedSegment) else { return }
            parent.selection = tabs[sender.selectedSegment]
        }
    }
}

/// Backspace / Delete removes the selected element in the Design tab whenever the keyboard is not in
/// a text field. (A click on the canvas or on an element in the list takes the keyboard out of any
/// text field, see `EditorStore.focusCanvas`; the canvas itself handles the keys when it has them.)
enum DeleteKeyMonitor {
    private static var installed = false

    static func install(for store: EditorStore) {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak store] event in
            guard let store, event.keyCode == 51 || event.keyCode == 117,
                  event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                  store.tab == .design, store.editingTextID == nil,
                  let window = event.window ?? NSApp.keyWindow, window.attachedSheet == nil, window.sheetParent == nil,
                  !(window.firstResponder is NSText), !(window.firstResponder is CanvasMouseView),
                  store.selection != nil else { return event }
            store.deleteSelected()
            return nil
        }
    }
}
