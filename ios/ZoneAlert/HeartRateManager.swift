import Foundation
import CoreBluetooth
import UserNotifications
import AVFoundation

/// A nearby heart-rate sensor found during a compatibility scan.
struct CompatDevice: Identifiable {
    let id: UUID
    var name: String
    var rssi: Int
    var rrSupported: Bool? = nil   // nil = not yet tested
    var testing: Bool = false
}

/// Connects to a standard BLE heart-rate strap (service 0x180D), streams BPM,
/// and fires local notifications when the wearer leaves their target band —
/// below `floorBpm` (too easy) or above `ceilingBpm` (too hard) — continuing to
/// work while the app is backgrounded or the screen is locked.
final class HeartRateManager: NSObject, ObservableObject {

    @Published var bpm: Int? = nil
    @Published var connected = false
    @Published var statusText = "Idle"
    @Published var deviceName: String? = nil
    @Published var bluetoothReady = false
    /// The strap we're locked to. Once paired, we ignore every other HR device.
    @Published private(set) var pinnedID: String?
    @Published private(set) var pinnedName: String?
    /// True once the pinned strap has been confirmed to send R-R (HRV) data.
    @Published private(set) var pinnedRRSupported = false

    /// Alert band, in bpm. Set from the view model based on Max HR + chosen zones.
    var floorBpm: Int = 0          // never drop below this
    var ceilingBpm: Int = 1000     // never go above this
    var alertsEnabled = false   // only true while a workout is actively running
    var alertsUserEnabled = true   // Settings toggle: zone alert notifications (buzz + banner)
    var voiceEnabled = false
    var voiceIdentifier = ""        // chosen AVSpeechSynthesisVoice identifier ("" = system default)
    private let speaker = AVSpeechSynthesizer()

    private func speak(_ text: String) {
        guard voiceEnabled else { return }
        say(text)
    }

    /// Speak unconditionally (used by the interval timer cues and the voice preview).
    func say(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.rate = 0.5
        if !voiceIdentifier.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voiceIdentifier) {
            u.voice = v
        }
        speaker.speak(u)
    }

    // Compatibility scan (list nearby HR sensors without auto-connecting)
    @Published var compatDevices: [CompatDevice] = []
    private enum ScanMode { case normal, compat }
    private var scanMode: ScanMode = .normal
    private var compatPeripherals: [UUID: CBPeripheral] = [:]
    private var testingID: UUID?

    /// Called on every heart-rate reading (used by the workout view model).
    var onReading: ((Int) -> Void)?
    var onNoReading: (() -> Void)?   // strap connected but not delivering a usable heart rate
    /// Called with any R-R intervals (in milliseconds) included in a reading — used
    /// for HRV / OwnZone-style aerobic-threshold detection.
    var onRR: (([Double]) -> Void)?
    /// Called when the strap drops the connection (may auto-reconnect after).
    var onDisconnect: (() -> Void)?
    /// Called when the strap (re)connects.
    var onReconnect: (() -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private let hrService = CBUUID(string: "180D")
    private let hrMeasurement = CBUUID(string: "2A37")
    private let restoreID = "com.pimpcats.zonealert.central"
    private var lastLowNotify = Date.distantPast
    private var lastHighNotify = Date.distantPast
    private let keepAlive = KeepAlive()
    private var rescanWork: DispatchWorkItem?
    private var dataWatchdog: DispatchWorkItem?
    private var lastPacket = Date.distantPast

    override init() {
        super.init()
        pinnedID = UserDefaults.standard.string(forKey: "pinnedStrapID")
        pinnedName = UserDefaults.standard.string(forKey: "pinnedStrapName")
        pinnedRRSupported = UserDefaults.standard.bool(forKey: "pinnedRRSupported")
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [CBCentralManagerOptionRestoreIdentifierKey: restoreID]
        )
    }

    /// Auto-reconnect to the saved strap (on launch / when returning to the app), as long
    /// as one is already paired. Does nothing if no strap is paired yet, or already connected.
    func autoConnectIfPinned() {
        guard pinnedID != nil, !connected, central.state == .poweredOn else { return }
        startScanning()
    }

    /// Forget the paired strap so the next connect pairs a fresh one.
    func forgetDevice() {
        pinnedID = nil
        pinnedName = nil
        pinnedRRSupported = false
        UserDefaults.standard.removeObject(forKey: "pinnedStrapID")
        UserDefaults.standard.removeObject(forKey: "pinnedStrapName")
        UserDefaults.standard.removeObject(forKey: "pinnedRRSupported")
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        connected = false
        invalidateReading()
        statusText = "Strap forgotten — tap Connect to pair a new one"
    }

    // MARK: - Controls

    func startScanning() {
        guard central.state == .poweredOn else {
            statusText = "Turn on Bluetooth to connect"
            return
        }
        statusText = pinnedName != nil ? "Searching for \(pinnedName!)…" : "Searching for your strap…"
        // Fast path: ask iOS to connect directly to a known / already-connected strap.
        if let pid = pinnedID, let uuid = UUID(uuidString: pid),
           let known = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            peripheral = known; known.delegate = self
            central.connect(known, options: nil)
        } else if pinnedID == nil,
                  let conn = central.retrieveConnectedPeripherals(withServices: [hrService]).first {
            pinIfNeeded(conn)
            peripheral = conn; conn.delegate = self
            central.connect(conn, options: nil)
        }
        // Always ALSO scan in parallel — catches a strap that isn't advertising yet,
        // instead of just waiting on a pending connect.
        central.scanForPeripherals(withServices: [hrService], options: nil)
        scheduleReScan()
    }

    /// Re-kick the scan periodically until connected (some straps are slow to advertise).
    private func scheduleReScan() {
        rescanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.connected, self.central.state == .poweredOn else { return }
            self.central.scanForPeripherals(withServices: [self.hrService], options: nil)
            self.scheduleReScan()
        }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func cancelReScan() {
        rescanWork?.cancel()
        rescanWork = nil
    }

    private func pinIfNeeded(_ peripheral: CBPeripheral) {
        guard pinnedID == nil else { return }
        pinnedID = peripheral.identifier.uuidString
        pinnedName = peripheral.name ?? "Heart rate strap"
        UserDefaults.standard.set(pinnedID, forKey: "pinnedStrapID")
        UserDefaults.standard.set(pinnedName, forKey: "pinnedStrapName")
    }

    private func connectTo(_ peripheral: CBPeripheral) {
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        deviceName = peripheral.name ?? pinnedName ?? "Heart rate strap"
        statusText = "Connecting to \(deviceName ?? "strap")…"
        keepAlive.start()      // keep alerts firing while backgrounded / screen locked
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        cancelReScan()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        central.stopScan()
        connected = false
        invalidateReading()
        statusText = "Disconnected"
        keepAlive.stop()
    }

    // MARK: - Compatibility scan

    func startCompatScan() {
        guard central.state == .poweredOn else { statusText = "Turn on Bluetooth"; return }
        scanMode = .compat
        compatDevices = []
        compatPeripherals = [:]
        central.scanForPeripherals(withServices: [hrService], options: nil)
    }

    func stopCompatScan() {
        guard scanMode == .compat else { return }
        central.stopScan()
        scanMode = .normal
        if let id = testingID, let p = compatPeripherals[id], p != peripheral {
            central.cancelPeripheralConnection(p)
        }
        testingID = nil
        // The compat scan replaced any in-progress search; resume it for the paired strap.
        if !connected && !demoMode && pinnedID != nil { startScanning() }
    }

    /// Pair the strap picked in the compatibility list and connect to it.
    func pair(id: UUID) {
        guard let p = compatPeripherals[id] else { return }
        central.stopScan()
        scanMode = .normal
        testingID = nil
        if let old = peripheral, old.identifier != id { central.cancelPeripheralConnection(old) }
        pinnedID = nil
        pinIfNeeded(p)
        let rr = compatDevices.first(where: { $0.id == id })?.rrSupported ?? false
        pinnedRRSupported = rr
        UserDefaults.standard.set(rr, forKey: "pinnedRRSupported")
        connectTo(p)
        scheduleReScan()
    }

    /// Briefly connect to a discovered device to confirm it streams R-R (HRV) data.
    /// Straps often need several seconds of skin contact before R-R appears, so wait 20s.
    func testRR(id: UUID) {
        guard let p = compatPeripherals[id] else { return }
        central.stopScan()
        testingID = id
        if let i = compatDevices.firstIndex(where: { $0.id == id }) { compatDevices[i].testing = true }
        if p == peripheral && connected {
            if pinnedRRSupported { finishTest(id: id, rr: true); return }
        } else {
            p.delegate = self
            central.connect(p, options: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self = self, self.testingID == id else { return }
            self.finishTest(id: id, rr: false)
        }
    }

    private func finishTest(id: UUID, rr: Bool) {
        if let i = compatDevices.firstIndex(where: { $0.id == id }) {
            compatDevices[i].rrSupported = rr
            compatDevices[i].testing = false
        }
        if pinnedID == id.uuidString {       // tested our own strap → record the badge
            pinnedRRSupported = rr
            UserDefaults.standard.set(rr, forKey: "pinnedRRSupported")
        }
        if let p = compatPeripherals[id], p != peripheral { central.cancelPeripheralConnection(p) }
        if testingID == id { testingID = nil }
        if scanMode == .compat { central.scanForPeripherals(withServices: [hrService], options: nil) }
    }

    // MARK: - Demo mode (simulated sensor — works with no hardware)

    @Published private(set) var demoMode = false
    private var demoTimer: Timer?
    private var demoStart = Date()

    func startDemo() {
        stopCompatScan()
        invalidateReading()
        demoMode = true
        connected = true
        bluetoothReady = true
        deviceName = "Demo sensor"
        statusText = "Demo sensor (simulated)"
        demoStart = Date()
        keepAlive.start()      // lets demo run (and alert) in the background too
        demoTimer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.demoTick() }
        RunLoop.main.add(t, forMode: .common)
        demoTimer = t
    }

    func stopDemo() {
        demoMode = false
        demoTimer?.invalidate()
        demoTimer = nil
        connected = false
        invalidateReading()
        statusText = "Demo stopped"
        keepAlive.stop()
    }

    private func demoTick() {
        let elapsed = Date().timeIntervalSince(demoStart)
        let base = 120.0 + 30.0 * sin(elapsed / 45.0)               // drift 90–150
        let value = max(55, Int(base) + Int.random(in: -3...3))
        // HRV shrinks as effort rises (so the threshold test can react)
        let hrv = max(2.0, 55.0 * (1.0 - Double(value - 70) / 95.0))
        let mean = 60000.0 / Double(value)
        let rr = [mean + Double.random(in: -hrv...hrv), mean + Double.random(in: -hrv...hrv)]
        onRR?(rr)
        bpm = value
        evaluate(value)
        onReading?(value)
    }

    func sendTestAlert() {
        notify(title: "🔔 Zone Alert test",
               body: "Alerts are working. You'll be buzzed if you drop below \(floorBpm) or go above \(ceilingBpm) bpm.")
    }

    /// Schedules a test alert a few seconds out so you can lock the screen and confirm
    /// the banner appears while the app is in the background.
    func scheduleBackgroundTest() {
        let content = UNMutableNotificationContent()
        content.title = "🔔 Background alert works"
        content.body = "If you can see this on your lock screen, zone alerts will reach you in the background."
        content.sound = .default
        if #available(iOS 15.0, *) { content.interruptionLevel = .timeSensitive }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 6, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
    }

    // MARK: - Alert evaluation

    private func evaluate(_ value: Int) {
        guard alertsEnabled && alertsUserEnabled else { return }
        let now = Date()
        if value < floorBpm {
            if now.timeIntervalSince(lastLowNotify) > 25 {
                lastLowNotify = now
                notify(title: "⬇️ Heart rate too low",
                       body: "\(value) bpm — below your target floor of \(floorBpm). Check your effort.",
                       kind: "zone")
                speak("Below your target. Check your effort.")
            }
            lastHighNotify = .distantPast
        } else if value > ceilingBpm {
            if now.timeIntervalSince(lastHighNotify) > 25 {
                lastHighNotify = now
                notify(title: "⬆️ Heart rate too high",
                       body: "\(value) bpm — above your target ceiling of \(ceilingBpm). Ease off.",
                       kind: "zone")
                speak("Heart rate high. Ease off.")
            }
            lastLowNotify = .distantPast
        } else {
            lastLowNotify = .distantPast
            lastHighNotify = .distantPast
        }
    }

    private func notify(title: String, body: String, kind: String = "general") {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["kind": kind]
        if #available(iOS 15.0, *) { content.interruptionLevel = .timeSensitive }
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    private var filter = HeartFilter()
    private var expiration: DispatchWorkItem?

    private func invalidateReading(reset: Bool = true) {
        expiration?.cancel()
        if reset { filter = HeartFilter() }
        bpm = nil
        onNoReading?()
    }

    // CoreBluetooth delivers on the main queue. Validate before any UI,
    // voice alert, HRV window or recorder can consume the measurement.
    private func publish(_ packet: HeartPacket) {
        let now = ProcessInfo.processInfo.systemUptime
        guard filter.accept(packet.bpm, at: now) else {
            invalidateReading(reset: false)
            statusText = "Checking signal — keep the strap snug"
            return
        }
        expiration?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, !self.demoMode else { return }
            self.invalidateReading()
            self.statusText = "Waiting for a fresh heart rate"
        }
        expiration = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + HRAccumulator.measuredMaxGap + 0.1, execute: timeout)
        bpm = packet.bpm
        onReading?(packet.bpm)
        if !packet.rr.isEmpty { onRR?(packet.rr) }
        evaluate(packet.bpm)
    }
}

// MARK: - CBCentralManagerDelegate

extension HeartRateManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DispatchQueue.main.async { self.bluetoothReady = (central.state == .poweredOn) }
        switch central.state {
        case .poweredOn:
            // Auto-reconnect to your already-paired strap the moment Bluetooth is ready —
            // no manual Connect needed. Only your pinned strap; never a random device.
            if pinnedID != nil {
                startScanning()
            } else if let p = peripheral {
                central.connect(p, options: nil)
            }
        case .poweredOff:
            invalidateReading()
            DispatchQueue.main.async { self.statusText = "Bluetooth is off"; self.connected = false }
        case .unauthorized:
            DispatchQueue.main.async { self.statusText = "Bluetooth permission denied" }
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
           let p = peripherals.first {
            peripheral = p
            p.delegate = self
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        // Compatibility scan: just list devices, don't connect.
        if scanMode == .compat {
            let id = peripheral.identifier
            compatPeripherals[id] = peripheral
            if let i = compatDevices.firstIndex(where: { $0.id == id }) {
                compatDevices[i].rssi = RSSI.intValue
            } else {
                compatDevices.append(CompatDevice(id: id,
                                                  name: peripheral.name ?? "Unknown HR device",
                                                  rssi: RSSI.intValue))
            }
            return
        }
        // Normal: if already paired to a specific strap, ignore every other one.
        if let pid = pinnedID, pid != peripheral.identifier.uuidString { return }
        pinIfNeeded(peripheral)
        connectTo(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if peripheral.identifier == testingID && peripheral != self.peripheral {   // R-R test connection
            peripheral.discoverServices([hrService])
            return
        }
        cancelReScan()
        central.stopScan()
        DispatchQueue.main.async {
            self.connected = true
            self.statusText = "Connected to \(peripheral.name ?? "strap")"
            self.onReconnect?()
        }
        lastPacket = Date()
        peripheral.discoverServices([hrService])
        startDataWatchdog(peripheral)
    }

    /// While connected, make sure heart-rate readings actually arrive. If they stop,
    /// say why in the status line and re-subscribe — a strap can hold the connection
    /// open without sending anything (no skin contact, weak battery, stale subscription).
    private func startDataWatchdog(_ p: CBPeripheral) {
        dataWatchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.connected, p == self.peripheral else { return }
            if Date().timeIntervalSince(self.lastPacket) > 7 {
                self.invalidateReading()
                self.statusText = "Connected, but no heart-rate data — wet the strap contacts and wear it snugly"
                p.discoverServices([self.hrService])   // re-subscribe in case notifications dropped
            }
            self.startDataWatchdog(p)
        }
        dataWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if peripheral.identifier == testingID && peripheral != self.peripheral { return }   // test connection closing
        guard peripheral == self.peripheral else { return } // ignore non-primary devices
        DispatchQueue.main.async {
            self.connected = false
            self.invalidateReading()
            self.statusText = "Strap disconnected — retrying…"
            self.onDisconnect?()
        }
        dataWatchdog?.cancel()
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripheral.identifier == testingID && peripheral != self.peripheral { finishTest(id: peripheral.identifier, rr: false); return }
        guard peripheral == self.peripheral else { return }
        DispatchQueue.main.async { self.statusText = "Connection failed — retrying…" }
        central.connect(peripheral, options: nil)
    }
}

// MARK: - CBPeripheralDelegate

extension HeartRateManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for s in services where s.uuid == hrService {
            peripheral.discoverCharacteristics([hrMeasurement], for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == hrMeasurement, peripheral == self.peripheral, let error = error else { return }
        DispatchQueue.main.async {
            self.statusText = "Couldn't read heart rate (\(error.localizedDescription)) — try Forget / re-pair strap"
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars where c.uuid == hrMeasurement {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == hrMeasurement else { return }
        guard error == nil, let data = characteristic.value, data.count >= 2 else {
            if peripheral == self.peripheral && !demoMode { invalidateReading() }
            return
        }
        let bytes = [UInt8](data)
        let flags = bytes[0]

        // Compatibility R-R test: report whether this device includes R-R data.
        if peripheral.identifier == testingID {
            if flags & 0x10 != 0 { finishTest(id: peripheral.identifier, rr: true) }
            if peripheral != self.peripheral { return }   // testing the live strap: keep streaming
        }

        guard peripheral == self.peripheral, !demoMode, connected else { return }
        lastPacket = Date()
        guard let packet = HeartPacket.decode(bytes) else {
            invalidateReading()
            statusText = flags & 0x06 == 0x04
                ? "No skin contact — wet the strap contacts and tighten it"
                : "Waiting for a valid heartbeat"
            return
        }
        if !packet.rr.isEmpty && !pinnedRRSupported {
            pinnedRRSupported = true
            UserDefaults.standard.set(true, forKey: "pinnedRRSupported")
        }
        let message = "Connected to \(peripheral.name ?? "strap")"
        if statusText != message { statusText = message }
        publish(packet)
    }
}
