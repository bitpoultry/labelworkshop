import Foundation
import CoreBluetooth
import Darwin

enum PrinterError: LocalizedError {
    case noPrinterSelected
    case bluetoothUnavailable(String)
    case deviceNotFound
    case timeout(String)
    case noWriteCharacteristic
    case io(String)
    /// The printer reported a fault in the middle of a run; `printed` labels came out before it.
    case fault(String, printed: Int, total: Int)

    var errorDescription: String? {
        switch self {
        case .noPrinterSelected: return tr("Ingen skriver er valgt.")
        case .bluetoothUnavailable(let why): return trf("Bluetooth er ikke tilgjengelig: %@", why)
        case .deviceNotFound: return tr("Fant ikke skriveren. Er den slått på?")
        case .timeout(let what): return trf("Tidsavbrudd (%@). Sjekk at skriveren er på og i nærheten.", what)
        case .noWriteCharacteristic: return tr("Enheten ser ikke ut til å være en Phomemo-skriver (fant ingen skrivekanal).")
        case .io(let message): return message
        case .fault(let what, let printed, let total):
            return trf("%@ Utskriften ble stoppet etter %lld av %lld etiketter.", what, printed, total)
        }
    }
}

struct PrinterDevice: Identifiable, Hashable {
    enum Kind: String { case bluetooth, serial, cups }
    let id: String
    let name: String
    let kind: Kind
    var rssi: Int? = nil
    var likely: Bool = false

    var kindLabel: String {
        switch kind {
        case .bluetooth: return "Bluetooth"
        case .serial: return "USB"
        case .cups: return tr("Systemskriver (rå)")
        }
    }
}

/// One-shot async wait that can be completed from a delegate callback or time out.
private final class Waiter {
    private var continuation: CheckedContinuation<Void, Error>?
    private var generation = 0

    func wait(timeout: Double, label: String) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            // Only one wait at a time: an earlier one that is still pending fails instead of hanging for ever.
            if let pending = continuation {
                continuation = nil
                pending.resume(throwing: PrinterError.timeout(label))
            }
            generation += 1
            let mine = generation
            continuation = c
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, self.generation == mine else { return }
                self.finish(.failure(PrinterError.timeout(label)))
            }
        }
    }

    func finish(_ result: Result<Void, Error> = .success(())) {
        guard let c = continuation else { return }
        continuation = nil
        generation += 1
        c.resume(with: result)
    }
}

/// Finds and talks to the M110 over Bluetooth LE, USB serial or a raw CUPS queue.
/// All CoreBluetooth callbacks are delivered on the main queue.
final class PrinterManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var devices: [PrinterDevice] = []
    /// Other Bluetooth devices and serial ports are hidden unless asked for.
    @Published var showAllDevices = false { didSet { rebuildDeviceList() } }
    @Published var selectedID: String? {
        didSet { UserDefaults.standard.set(selectedID, forKey: "selectedPrinter") }
    }
    @Published var bluetoothMessage: String = ""
    @Published var statusLine: String = ""
    @Published var battery: Int? = nil
    @Published var paperOut: Bool = false
    @Published var coverOpen: Bool = false
    @Published var overheated: Bool = false
    /// True while the app is asking the printer for its status outside a print job.
    @Published var isCheckingStatus = false
    /// Firmware version as reported by the printer ("1.2.3"), when asked for.
    @Published var firmware: String? = nil
    /// Number of "print complete" messages seen; a job waits for this to pass the value it started with,
    /// so a late message from the previous label can never stand in for the current one.
    private(set) var completions = 0
    /// Media type the printer last stored (reply to `1f 11 19`): 0a gap, 0b continuous, 26 black mark.
    private(set) var storedMedia: UInt8? = nil
    /// Fault reported by the printer while a run is being sent (paper out, cover open, too hot, cancelled).
    private var runFault: String? = nil
    private var runActive = false
    @Published var isPrinting = false
    @Published var progress: Double = 0

    /// Diagnostics hook (command line / log file).
    var log: ((String) -> Void)?
    /// A few seconds after a print the battery is read again and the Bluetooth connection let go, so
    /// that the printer is free to go to sleep (and for other apps) while this app stays open.
    var releasesAfterPrint = true
    private var releaseTask: Task<Void, Never>?
    private var releasing = false
    /// Force acknowledged writes even when the characteristic allows unacknowledged ones.
    var forceWithResponse = false
    var skipStatusQueries = false

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var bleDevices: [UUID: PrinterDevice] = [:]
    private var active: CBPeripheral?
    /// True while a Bluetooth connection to the printer is open.
    var isConnected: Bool { active?.state == .connected }
    private var writeChar: CBCharacteristic?
    private var pendingServices = 0
    /// Flow control announced by the printer on FF03: `01 n` grants n packets, `02 lo hi` sets the packet size.
    private var credits = 0
    private var usesCredits = false
    private var packetSize = 128
    private let readyWaiter = Waiter()
    private let writeWaiter = Waiter()
    private let completeWaiter = Waiter()

    private static let preferredServices = ["FF00", "FFE0", "AE30", "49535343-FE7D-4AE5-8FA9-9FAFD205E455"]
    private static let preferredWrite = ["FF02", "FFE1", "AE01", "49535343-8841-43F4-A8D4-ECBE34729BB3"]

    override init() {
        super.init()
        selectedID = UserDefaults.standard.string(forKey: "selectedPrinter")
        refreshWiredDevices()
    }

    var selectedDevice: PrinterDevice? { devices.first { $0.id == selectedID } }

    // MARK: Discovery

    static func looksLikePrinter(_ name: String) -> Bool {
        let n = name.uppercased()
        if PrinterModel.current.nameHints.contains(where: { n.contains($0) }) || n.hasPrefix("MR.IN") { return true }
        // Newer units advertise their serial number as the name: Q199 followed by letters and digits
        return n.range(of: #"^Q\d{3}[A-Z]\w{6,}$"#, options: .regularExpression) != nil
    }

    func startScan() {
        refreshWiredDevices()
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            beginScan()
        }
    }

    func stopScan() {
        if central?.state == .poweredOn { central?.stopScan() }
    }

    private func beginScan() {
        guard let central else { return }
        bluetoothMessage = tr("Søker etter skrivere …")
        for p in central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "FF00")]) {
            register(p, name: p.name, rssi: nil)
        }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func register(_ peripheral: CBPeripheral, name: String?, rssi: Int?) {
        guard let name, !name.isEmpty else { return }
        peripherals[peripheral.identifier] = peripheral
        bleDevices[peripheral.identifier] = PrinterDevice(id: "ble:\(peripheral.identifier.uuidString)", name: name,
                                                          kind: .bluetooth, rssi: rssi, likely: Self.looksLikePrinter(name))
        scheduleRebuild()
    }

    /// Bluetooth discoveries arrive in bursts; publishing each one redraws the whole print sheet.
    private var rebuildPending = false
    private func scheduleRebuild() {
        guard !rebuildPending else { return }
        rebuildPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.rebuildPending = false
            self?.rebuildDeviceList()
        }
    }

    func refreshWiredDevices() {
        rebuildDeviceList()
    }

    private func wiredDevices() -> [PrinterDevice] {
        var list: [PrinterDevice] = []
        let ports = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        for port in ports.sorted() where port.hasPrefix("cu.") {
            if port.contains("Bluetooth-Incoming") || port.contains("debug-console") { continue }
            let likely = port.contains("usbmodem") || Self.looksLikePrinter(String(port.dropFirst(3)))
            list.append(PrinterDevice(id: "serial:/dev/\(port)", name: String(port.dropFirst(3)), kind: .serial, likely: likely))
        }
        if let output = Self.run("/usr/bin/lpstat", ["-e"]) {
            // Only queues that look like the label printer: raw M110 data must never reach an office printer.
            for queue in output.split(separator: "\n").map(String.init) where Self.looksLikePrinter(queue) {
                list.append(PrinterDevice(id: "cups:\(queue)", name: queue, kind: .cups, likely: true))
            }
        }
        return list
    }

    private func rebuildDeviceList() {
        let ble = bleDevices.values.sorted {
            if $0.likely != $1.likely { return $0.likely }
            return ($0.rssi ?? -200) > ($1.rssi ?? -200)
        }
        let wired = wiredDevices()
        var list = wired.filter(\.likely) + ble.filter(\.likely)
        if showAllDevices { list += wired.filter { !$0.likely } + ble.filter { !$0.likely } }
        if list.map(\.id) != devices.map(\.id) || list.map(\.rssi) != devices.map(\.rssi) { devices = list }
        if selectedID == nil || !devices.contains(where: { $0.id == selectedID }) {
            if let first = devices.first(where: \.likely) { selectedID = first.id }
        }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: beginScan()
        case .poweredOff: bluetoothMessage = tr("Bluetooth er slått av.")
        case .unauthorized: bluetoothMessage = tr("Appen har ikke tilgang til Bluetooth (Systeminnstillinger → Personvern og sikkerhet → Bluetooth).")
        case .unsupported: bluetoothMessage = tr("Denne maskinen støtter ikke Bluetooth LE.")
        default: bluetoothMessage = tr("Venter på Bluetooth …")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        register(peripheral, name: name, rssi: RSSI.intValue)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log?("connected")
        peripheral.delegate = self
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        readyWaiter.finish(.failure(PrinterError.io(error?.localizedDescription ?? tr("Kunne ikke koble til skriveren."))))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log?("disconnected: \(error?.localizedDescription ?? "clean")")
        if peripheral === active {
            writeChar = nil
            // Letting go on purpose after a print or a battery check is nothing to tell the user about.
            if !releasing { statusLine = tr("Frakoblet") }
            releasing = false
            let failure = PrinterError.io(tr("Skriveren koblet fra."))
            readyWaiter.finish(.failure(failure))
            writeWaiter.finish(.failure(failure))
            completeWaiter.finish()
        }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        guard !services.isEmpty else {
            readyWaiter.finish(.failure(PrinterError.noWriteCharacteristic))
            return
        }
        pendingServices = services.count
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        pendingServices -= 1
        guard pendingServices <= 0 else { return }
        // All services explored: pick the best write characteristic.
        let all = (peripheral.services ?? []).flatMap { s in (s.characteristics ?? []).map { (s, $0) } }
        func writable(_ c: CBCharacteristic) -> Bool {
            c.properties.contains(.writeWithoutResponse) || c.properties.contains(.write)
        }
        var chosen: (CBService, CBCharacteristic)? = nil
        for id in Self.preferredWrite {
            if let hit = all.first(where: { $0.1.uuid == CBUUID(string: id) && writable($0.1) }) { chosen = hit; break }
        }
        if chosen == nil {
            for id in Self.preferredServices {
                if let hit = all.first(where: { $0.0.uuid == CBUUID(string: id) && writable($0.1) }) { chosen = hit; break }
            }
        }
        guard let (service, characteristic) = chosen else {
            readyWaiter.finish(.failure(PrinterError.noWriteCharacteristic))
            return
        }
        writeChar = characteristic
        for (s, c) in all {
            log?("service \(s.uuid.uuidString) char \(c.uuid.uuidString) props=\(Self.describe(c.properties))")
        }
        log?("using \(characteristic.uuid.uuidString) in service \(service.uuid.uuidString), mtu(noResp)=\(peripheral.maximumWriteValueLength(for: .withoutResponse)) mtu(resp)=\(peripheral.maximumWriteValueLength(for: .withResponse))")
        for c in service.characteristics ?? [] where c.properties.contains(.notify) || c.properties.contains(.indicate) {
            peripheral.setNotifyValue(true, for: c)
        }
        readyWaiter.finish()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        log?("notify \(characteristic.uuid.uuidString) enabled=\(characteristic.isNotifying) error=\(error?.localizedDescription ?? "none")")
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        log?("write ack error=\(error?.localizedDescription ?? "none")")
        if let error {
            writeWaiter.finish(.failure(PrinterError.io(error.localizedDescription)))
        } else {
            writeWaiter.finish()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        log?(String(format: "%.2f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + "printer says (\(characteristic.uuid.uuidString)): " + data.map { String(format: "%02x", $0) }.joined(separator: " "))
        parseStatus([UInt8](data))
    }

    func parseStatus(_ bytes: [UInt8]) {
        if bytes.count == 2, bytes[0] == 0x01 {
            usesCredits = true
            credits += Int(bytes[1])
            return
        }
        if bytes.count == 3, bytes[0] == 0x02 {
            let size = Int(bytes[1]) | Int(bytes[2]) << 8
            if size >= 20 { packetSize = size }
            return
        }
        var i = 0
        while i + 2 < bytes.count {
            guard bytes[i] == 0x1a else { i += 1; continue }
            let type = bytes[i + 1], value = bytes[i + 2]
            // Replies are 1A <type> followed by one value byte, except the few longer ones below.
            var length = 3
            switch type {
            case 0x03:
                overheated = value == 0xa9
                if overheated { reportFault(tr("Skriveren er for varm.")) }
            case 0x04:
                switch value {
                case 0...100: battery = Int(value)
                case 0xa1: battery = 10      // low-battery warnings
                case 0xa2: battery = 5
                case 0xa3: battery = 3
                default: break
                }
            case 0x05:
                coverOpen = value == 0x99
                if coverOpen { reportFault(tr("Lokket er åpent.")) }
            case 0x06:
                paperOut = value == 0x88
                if paperOut { reportFault(tr("Skriveren er tom for etiketter.")) }
            case 0x07:
                length = 5
                if i + 4 < bytes.count { firmware = "\(bytes[i + 2]).\(bytes[i + 3]).\(bytes[i + 4])" }
            case 0x08: length = 17               // serial number, 15 characters
            case 0x3b: length = 6                // capability bits
            case 0x0c:
                storedMedia = value
            case 0x0b:
                if value == 0xb8 { reportFault(tr("Utskriften ble avbrutt på skriveren.")) }
            case 0x0f:
                if value == 0x0c {
                    completions += 1
                    completeWaiter.finish()
                }
            default: break
            }
            i += length
        }
    }

    /// Remembers a fault that arrives while labels are being sent, so the rest of the run is not sent.
    private func reportFault(_ message: String) {
        guard runActive, runFault == nil else { return }
        runFault = message
        log?("fault during run: \(message)")
    }

    // MARK: Printing

    /// Prints the jobs in order on the selected device.
    @MainActor
    func print(_ jobs: [PrintJob]) async throws {
        guard let device = selectedDevice else { throw PrinterError.noPrinterSelected }
        // One print at a time, and never in the middle of the battery check: both write to the printer.
        guard !isPrinting else { return }
        var waited = 0.0
        while isCheckingStatus, waited < 20 {
            try await Task.sleep(nanoseconds: 200_000_000)
            waited += 0.2
        }
        guard !isPrinting else { return }
        releaseTask?.cancel()
        isPrinting = true
        progress = 0
        defer {
            isPrinting = false
            if device.kind == .bluetooth, releasesAfterPrint { scheduleRelease() }
        }
        switch device.kind {
        case .bluetooth: try await printBLE(jobs, device: device)
        case .serial:
            let path = String(device.id.dropFirst("serial:".count))
            statusLine = trf("Sender til %@ …", device.name)
            for (index, job) in jobs.enumerated() {
                try Task.checkCancellation()
                let data = job.flattened
                try await Task.detached { try Self.writeSerial(path: path, data: data) }.value
                progress = Double(index + 1) / Double(jobs.count)
            }
        case .cups:
            let queue = String(device.id.dropFirst("cups:".count))
            statusLine = trf("Sender til %@ …", device.name)
            for (index, job) in jobs.enumerated() {
                try Task.checkCancellation()
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("label-\(UUID().uuidString).bin")
                try job.flattened.write(to: file)
                defer { try? FileManager.default.removeItem(at: file) }
                guard Self.run("/usr/bin/lp", ["-d", queue, "-o", "raw", file.path]) != nil else {
                    throw PrinterError.io(trf("lp avviste jobben for køen «%@».", queue))
                }
                progress = Double(index + 1) / Double(jobs.count)
            }
        }
        statusLine = jobs.count == 1 ? tr("Ferdig – 1 etikett sendt") : trf("Ferdig – %lld etiketter sendt", jobs.count)
    }

    @MainActor
    private func connectBLE(_ device: PrinterDevice) async throws -> CBPeripheral {
        guard let central else { throw PrinterError.bluetoothUnavailable(tr("ikke startet")) }
        guard central.state == .poweredOn else { throw PrinterError.bluetoothUnavailable(bluetoothMessage) }
        guard let uuid = UUID(uuidString: String(device.id.dropFirst("ble:".count))) else { throw PrinterError.deviceNotFound }
        guard let peripheral = peripherals[uuid] ?? central.retrievePeripherals(withIdentifiers: [uuid]).first else {
            throw PrinterError.deviceNotFound
        }
        peripherals[uuid] = peripheral
        // A connection that is just being let go must be gone before a new one is opened, or its
        // late "disconnected" would be taken for the new connection failing.
        var lettingGo = 0.0
        while peripheral.state == .disconnecting, lettingGo < 3 {
            try await Task.sleep(nanoseconds: 100_000_000)
            lettingGo += 0.1
        }
        if peripheral === active, peripheral.state == .connected, writeChar != nil { return peripheral }
        if let old = active, old !== peripheral, old.state != .disconnected { central.cancelPeripheralConnection(old) }
        active = peripheral
        writeChar = nil
        credits = 0
        usesCredits = false
        packetSize = 128
        statusLine = trf("Kobler til %@ …", device.name)
        if peripheral.state == .connected {
            peripheral.delegate = self
            peripheral.discoverServices(nil)
        } else {
            central.connect(peripheral, options: nil)
        }
        do {
            try await readyWaiter.wait(timeout: 15, label: tr("tilkobling"))
        } catch {
            central.cancelPeripheralConnection(peripheral)
            throw error
        }
        // The printer ignores everything sent before it has announced its flow-control window.
        var waited = 0
        while !usesCredits && waited < 300 {
            try await Task.sleep(nanoseconds: 10_000_000)
            waited += 1
        }
        if !usesCredits { try await Task.sleep(nanoseconds: 300_000_000) }
        log?("ready: credits=\(credits) packetSize=\(packetSize) flowControl=\(usesCredits)")
        return peripheral
    }

    @MainActor
    private func bleWrite(_ data: Data, to peripheral: CBPeripheral, onChunk: ((Int) -> Void)? = nil) async throws {
        guard let ch = writeChar else { throw PrinterError.noWriteCharacteristic }
        let noResponse = ch.properties.contains(.writeWithoutResponse) && !(forceWithResponse && ch.properties.contains(.write))
        let type: CBCharacteristicWriteType = noResponse ? .withoutResponse : .withResponse
        let chunkSize = max(20, min(128, packetSize, peripheral.maximumWriteValueLength(for: type)))
        var offset = 0
        while offset < data.count {
            try Task.checkCancellation()
            guard peripheral.state == .connected else { throw PrinterError.io(tr("Skriveren koblet fra under utskrift.")) }
            let chunk = Data(data[(data.startIndex + offset)..<(data.startIndex + min(offset + chunkSize, data.count))])
            if usesCredits {
                // Wait until the printer has room for another packet.
                var waited = 0
                while credits <= 0 {
                    if waited >= 1000 { throw PrinterError.timeout(tr("skriveren tar ikke imot data")) }
                    try await Task.sleep(nanoseconds: 5_000_000)
                    waited += 1
                }
                credits -= 1
            }
            if noResponse {
                var waited = 0
                while !peripheral.canSendWriteWithoutResponse && waited < 400 {
                    try await Task.sleep(nanoseconds: 5_000_000)
                    waited += 1
                }
                peripheral.writeValue(chunk, for: ch, type: .withoutResponse)
                if !usesCredits { try await Task.sleep(nanoseconds: 20_000_000) }
            } else {
                peripheral.writeValue(chunk, for: ch, type: .withResponse)
                try await writeWaiter.wait(timeout: 8, label: tr("skriving"))
            }
            offset += chunk.count
            onChunk?(chunk.count)
        }
    }

    @MainActor
    private func printBLE(_ jobs: [PrintJob], device: PrinterDevice) async throws {
        let peripheral = try await connectBLE(device)
        // Ask for status; the answers arrive as notifications and are purely informational.
        if !skipStatusQueries {
            storedMedia = nil
            for query in [M110Protocol.queryBattery, M110Protocol.queryPaper, M110Protocol.queryCover, M110Protocol.queryMedia] {
                try await bleWrite(query, to: peripheral)
                try await Task.sleep(nanoseconds: 150_000_000)
            }
            try await Task.sleep(nanoseconds: 250_000_000)
            // The first label after the paper type changes is unreliable: seen on paper both fed blank and
            // printed out of place. Feed one blank label in the new mode first (the vendor's own feed
            // command), so the printer has found the label start before the real labels go out.
            if let stored = storedMedia, let wanted = jobs.first?.media, wanted != MediaType.continuous.rawValue, stored != wanted {
                log?(String(format: "printer is set to media %02x, labels need %02x; feeding one label first", stored, wanted))
                statusLine = tr("Stiller skriveren inn på papirtypen …")
                let before = completions
                for command in M110Protocol.feedOneLabel(media: wanted) {
                    try await bleWrite(command, to: peripheral)
                    try await Task.sleep(nanoseconds: 30_000_000)
                }
                let started = Date()
                while completions == before, Date().timeIntervalSince(started) < 5 {
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                try await Task.sleep(nanoseconds: 1_000_000_000)
                storedMedia = wanted
            }
        }
        log?("sending \(jobs.count) job(s)")
        // Status bytes differ between firmware versions, so they are shown as hints and never block a print.

        let totalBytes = max(1, jobs.reduce(0) { $0 + $1.raster.count })
        var sent = 0
        // Faults reported from here on stop the run. What the status queries above answered stays a hint,
        // as before, so a misleading reply cannot block printing altogether.
        runFault = nil
        runActive = true
        defer { runActive = false }
        var index = 0
        var resent = false
        while index < jobs.count {
            let job = jobs[index]
            try Task.checkCancellation()
            if let fault = runFault { throw PrinterError.fault(fault, printed: index, total: jobs.count) }
            let completionsBefore = completions
            let sentBefore = sent
            statusLine = trf("Skriver ut %lld av %lld …", index + 1, jobs.count)
            for command in job.header {
                try await bleWrite(command, to: peripheral)
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            // The raster command goes in its own packet, the pixel data follows in small chunks.
            try await bleWrite(job.raster.prefix(8), to: peripheral)
            try await bleWrite(job.raster.dropFirst(8), to: peripheral) { [weak self] count in
                sent += count
                self?.progress = Double(sent) / Double(totalBytes)
            }
            try await Task.sleep(nanoseconds: 300_000_000)
            // A "complete" that is in before the job has ended says nothing about how long this label took.
            let completedWhileSending = completions > completionsBefore
            try await bleWrite(job.footer, to: peripheral)
            // Wait for "print complete" (1A 0F 0C); fall back to an estimate when the printer stays silent.
            let started = Date()
            let estimate = 2.5 + Double(job.heightDots) / 8 / 15
            // Only a completion counted after this label was started counts; one that arrived while the
            // data was still going out is picked up here as well.
            var finished = completions > completionsBefore
            while !finished, runFault == nil, Date().timeIntervalSince(started) < estimate {
                try await Task.sleep(nanoseconds: 50_000_000)
                finished = completions > completionsBefore
            }
            log?(finished ? String(format: "printer reported completion after %.2f s", Date().timeIntervalSince(started))
                 : "no completion message within \(estimate) s")
            if let fault = runFault {
                throw PrinterError.fault(fault, printed: finished ? index + 1 : index, total: jobs.count)
            }
            // A completion this early means the printer only fed the paper and threw the picture away.
            // Seen on paper: the first job after the paper type changes (1.1 s against 2.6 s or more for
            // a printed label). The same label is sent once more.
            if finished, !resent, !completedWhileSending, Date().timeIntervalSince(started) < Self.droppedJobSeconds(rows: job.heightDots) {
                resent = true
                sent = sentBefore
                log?("completion came too early for a printed label; sending the label again")
                try await Task.sleep(nanoseconds: 800_000_000)
                continue
            }
            // The message can arrive before the label has left the printer, and dropping the
            // connection too early aborts the print. Stay connected for the whole feed.
            let feedTime = 1.5 + Double(job.heightDots) / 8 / 15
            let remaining = feedTime - Date().timeIntervalSince(started)
            if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
            // Let the printer settle before the next label; a new job that arrives while it is still
            // finishing the previous one can be fed without being printed.
            if index + 1 < jobs.count { try await Task.sleep(nanoseconds: 500_000_000) }
            index += 1
            resent = false
        }
    }

    /// Longest wait for "print complete" that still means the printer dropped the job and only fed the
    /// paper. Seen on paper: 1.1 s for a dropped 30 mm label and 1.65 s for a 50 mm one, against 1.8 s
    /// or more for a printed 40 mm label and 3.2 s for a printed 50 mm one.
    /// The speed setting does not bring a printed label near the limit: a 50 mm label reported after
    /// 3.7 s at speed 1 and 4, and 4.5 s at speed 5.
    static func droppedJobSeconds(rows: Int) -> Double { 0.53 + 0.0265 * Double(rows) / 8 }

    private static func describe(_ p: CBCharacteristicProperties) -> String {
        var parts: [String] = []
        if p.contains(.read) { parts.append("read") }
        if p.contains(.write) { parts.append("write") }
        if p.contains(.writeWithoutResponse) { parts.append("writeNoResp") }
        if p.contains(.notify) { parts.append("notify") }
        if p.contains(.indicate) { parts.append("indicate") }
        return parts.joined(separator: ",")
    }

    @MainActor
    private func scheduleRelease() {
        releaseTask?.cancel()
        releaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled, !self.isPrinting else { return }
            self.log?("print finished: reading the battery and releasing the connection")
            // What the print ended with ("done", or nothing) stays on screen.
            let shown = self.statusLine
            await self.refreshStatus()
            if !self.isPrinting { self.statusLine = shown }
        }
    }

    /// Charging cannot be seen: with the charger connected (M110 Q199, firmware 2.2.6) the printer sends
    /// nothing on its own, the battery reply looks the same, and the read-only characteristic is empty.
    /// Finds the selected Bluetooth printer, reads battery and status, and lets go of the connection again
    /// so the printer can go to sleep. Does nothing while a print is running; failures are silent.
    @MainActor
    func refreshStatus() async {
        guard !isPrinting, !isCheckingStatus else { return }
        isCheckingStatus = true
        defer { isCheckingStatus = false }
        startScan()
        var waited = 0.0
        while selectedDevice?.kind != .bluetooth, waited < 8 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 0.25
        }
        guard selectedDevice?.kind == .bluetooth, !isPrinting else { return }
        do {
            try await queryStatus()
        } catch {
            log?("status check failed: \(error.localizedDescription)")
        }
        if !isPrinting, let peripheral = active, peripheral.state == .connected {
            releasing = true
            central?.cancelPeripheralConnection(peripheral)
            log?("connection released")
        }
        if !isPrinting { statusLine = "" }
    }

    /// Connects and asks for battery/paper/cover status without printing anything.
    @MainActor
    func queryStatus() async throws {
        guard let device = selectedDevice, device.kind == .bluetooth else { throw PrinterError.noPrinterSelected }
        let peripheral = try await connectBLE(device)
        // Diagnostics: the service also has a read-only characteristic; its value shows up in the log.
        if log != nil {
            for service in peripheral.services ?? [] {
                for c in service.characteristics ?? [] where c.properties.contains(.read) { peripheral.readValue(for: c) }
            }
        }
        for query in [M110Protocol.queryBattery, M110Protocol.queryPaper, M110Protocol.queryCover, Data([0x1f, 0x11, 0x07]), Data([0x1f, 0x11, 0x19]), Data([0x1f, 0x11, 0x13])] {
            try await bleWrite(query, to: peripheral)
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        try await Task.sleep(nanoseconds: 1_000_000_000)
    }

    // MARK: Wired transports

    private static func writeSerial(path: String, data: Data) throws {
        let fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw PrinterError.io(trf("Kunne ikke åpne %@: %@", path, String(cString: strerror(errno)))) }
        defer { close(fd) }
        var tio = termios()
        tcgetattr(fd, &tio)
        cfmakeraw(&tio)
        cfsetspeed(&tio, speed_t(B115200))
        tio.c_cflag |= tcflag_t(CLOCAL | CREAD)
        tcsetattr(fd, TCSANOW, &tio)
        // Back to blocking writes now that the port is open.
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < buffer.count {
                let n = write(fd, buffer.baseAddress!.advanced(by: offset), min(4096, buffer.count - offset))
                if n < 0 {
                    if errno == EINTR || errno == EAGAIN { usleep(2000); continue }
                    throw PrinterError.io(trf("Skrivefeil mot %@: %@", path, String(cString: strerror(errno))))
                }
                offset += n
            }
        }
        tcdrain(fd)
        // Closing the port straight after writing can make the printer drop the job.
        usleep(1_500_000)
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
