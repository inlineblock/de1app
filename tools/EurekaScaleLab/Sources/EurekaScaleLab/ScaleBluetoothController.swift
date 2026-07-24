import Combine
import CoreBluetooth
import Foundation

struct DiscoveredScale: Identifiable, Hashable {
    let id: UUID
    var name: String
    var rssi: Int

    var isLikelyScale: Bool {
        let upper = name.uppercased()
        return upper.hasPrefix("CFS-9002")
            || upper.hasPrefix("LSJ-001")
            || upper.contains("EUREKA")
            || upper.contains("PRECISA")
    }
}

enum ExperimentPattern: String, CaseIterable, Identifiable {
    case tareOnly
    case currentApp
    case app2023
    case settledWrite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tareOnly:
            return "Tare only"
        case .currentApp:
            return "Current app"
        case .app2023:
            return "2023 app"
        case .settledWrite:
            return "Settled write"
        }
    }

    var shortLabel: String {
        switch self {
        case .tareOnly:
            return "One clean command"
        case .currentApp:
            return "1,000 ms holdoff"
        case .app2023:
            return "200 ms retries"
        case .settledWrite:
            return "400 ms reset gap"
        }
    }

    var detail: String {
        switch self {
        case .tareOnly:
            return "Sends AA 02 31 31 once, without a timer reset. This isolates the command and characteristic."
        case .currentApp:
            return "Resets the timer, waits for the next weight packet, then sends one tare. A 900 ms pre-flow window models the current 1,000 ms holdoff."
        case .app2023:
            return "Resets the timer and tares on the next weight packet, retrying every 200 ms for the same 900 ms pre-flow window."
        case .settledWrite:
            return "Resets the timer, waits 400 ms for the scale command buffer to settle, then sends one tare."
        }
    }
}

struct TrialResult: Identifiable {
    let id = UUID()
    let time: Date
    let pattern: ExperimentPattern
    let baseline: Double
    let passed: Bool
    let attempts: Int
    let elapsed: TimeInterval
}

final class ScaleBluetoothController: NSObject, ObservableObject {
    static let serviceUUID = CBUUID(string: "FFF0")
    static let statusUUID = CBUUID(string: "FFF1")
    static let commandUUID = CBUUID(string: "FFF2")

    @Published private(set) var bluetoothState = "Starting Bluetooth…"
    @Published private(set) var connectionState = "Not connected"
    @Published private(set) var isScanning = false
    @Published private(set) var discoveredScales: [DiscoveredScale] = []
    @Published private(set) var connectedDeviceID: UUID?
    @Published private(set) var connectedName: String?
    @Published private(set) var commandReady = false

    @Published private(set) var weight: Double?
    @Published private(set) var scaleTimerSeconds: Int?
    @Published private(set) var scaleTimerRunning = false
    @Published private(set) var lastPacketHex = "—"
    @Published private(set) var packetCount = 0
    @Published private(set) var lastUpdateAt: Date?

    @Published var selectedPattern: ExperimentPattern = .currentApp
    @Published var repeatCount = 8
    @Published private(set) var experimentStatus = "Connect a scale to begin."
    @Published private(set) var isExperimentRunning = false
    @Published private(set) var isGuidedRun = false
    @Published private(set) var guidedCompleted = 0
    @Published private(set) var guidedPassed = 0
    @Published private(set) var guidedFailed = 0
    @Published private(set) var recentResults: [TrialResult] = []
    @Published private(set) var logLines: [String] = []

    private var centralManager: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var statusCharacteristic: CBCharacteristic?

    private var trialID: UUID?
    private var trialPattern: ExperimentPattern?
    private var trialBaseline = 0.0
    private var trialAttempts = 0
    private var trialZeroSamples = 0
    private var trialStartedAt: Date?
    private var trialFirstTareAt: Date?
    private var trialWaitingForWeightPacket = false
    private var trialWorkItems: [DispatchWorkItem] = []

    private var guidedRemaining = 0
    private var guidedNeedsPhysicalChange = false
    private var guidedLastBaseline = 0.0
    private var armCandidateWeight: Double?
    private var armCandidateSince: Date?

    override init() {
        super.init()
        appendLog("Eureka protocol: service FFF0, status FFF1, command FFF2.")

        // SwiftUI creates StateObject instances while its App scene is still
        // being assembled. Defer CoreBluetooth by one main-run-loop turn so
        // macOS has an active application bundle for privacy authorization.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if CBManager.authorization == .notDetermined {
                self.bluetoothState = "Allow Bluetooth access…"
                self.appendLog("Waiting for macOS Bluetooth permission.")
            }
            self.centralManager = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionShowPowerAlertKey: true]
            )
            self.appendLog("CoreBluetooth manager created.")
        }
    }

    var canRunExperiment: Bool {
        commandReady && weight != nil && !isExperimentRunning
    }

    var formattedWeight: String {
        guard let weight else { return "—" }
        return String(format: "%.1f g", weight)
    }

    var formattedTimer: String {
        guard let scaleTimerSeconds else { return "—" }
        let minutes = scaleTimerSeconds / 60
        let seconds = scaleTimerSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    func startScan() {
        guard centralManager.state == .poweredOn else {
            bluetoothState = stateDescription(centralManager.state)
            return
        }

        discoveredScales.removeAll()
        peripherals.removeAll()
        isScanning = true
        connectionState = connectedPeripheral == nil ? "Scanning…" : connectionState
        appendLog("Scanning for nearby Bluetooth LE devices.")
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.isScanning else { return }
            self.stopScan()
        }
    }

    func stopScan() {
        centralManager.stopScan()
        isScanning = false
        if connectedPeripheral == nil {
            connectionState = discoveredScales.isEmpty ? "No devices found" : "Choose a device"
        }
        appendLog("Bluetooth scan stopped.")
    }

    func connect(to device: DiscoveredScale) {
        guard let peripheral = peripherals[device.id] else { return }
        stopScan()
        cancelExperiment()

        if let connectedPeripheral, connectedPeripheral.identifier != peripheral.identifier {
            centralManager.cancelPeripheralConnection(connectedPeripheral)
        }

        connectionState = "Connecting to \(device.name)…"
        appendLog("Connecting to \(device.name) [\(device.id.uuidString)].")
        centralManager.connect(peripheral, options: nil)
    }

    func disconnect() {
        cancelExperiment()
        guard let connectedPeripheral else { return }
        appendLog("Disconnecting from \(connectedPeripheral.name ?? "scale").")
        centralManager.cancelPeripheralConnection(connectedPeripheral)
    }

    func sendManualTare() {
        sendCommand(EurekaProtocol.tareCommand, named: "manual tare")
    }

    func sendManualResetTimer() {
        sendCommand(EurekaProtocol.resetTimerCommand, named: "manual timer reset")
    }

    func sendManualStartTimer() {
        sendCommand(EurekaProtocol.startTimerCommand, named: "manual timer start")
    }

    func sendManualStopTimer() {
        sendCommand(EurekaProtocol.stopTimerCommand, named: "manual timer stop")
    }

    func runOnce(_ pattern: ExperimentPattern) {
        guard beginTrial(pattern) else { return }
        experimentStatus = "\(pattern.title): trial running…"
    }

    func startGuidedRun() {
        guard commandReady, weight != nil else {
            experimentStatus = "Connect the scale and wait for a live weight first."
            return
        }

        cancelTrialOnly()
        isGuidedRun = true
        guidedRemaining = max(1, repeatCount)
        guidedCompleted = 0
        guidedPassed = 0
        guidedFailed = 0
        guidedNeedsPhysicalChange = false
        armCandidateWeight = nil
        armCandidateSince = nil
        experimentStatus = "Guided run: place or remove at least 1 g and hold it steady."
        appendLog("Started \(selectedPattern.title) guided run with \(guidedRemaining) trials.")

        if let weight {
            considerGuidedArm(weight)
        }
    }

    func cancelExperiment() {
        let wasActive = isExperimentRunning || isGuidedRun
        cancelTrialOnly()
        isGuidedRun = false
        guidedRemaining = 0
        armCandidateWeight = nil
        armCandidateSince = nil
        if wasActive {
            experimentStatus = commandReady ? "Experiment cancelled." : "Connect a scale to begin."
            appendLog("Experiment cancelled.")
        }
    }

    private func beginTrial(_ pattern: ExperimentPattern) -> Bool {
        guard commandReady, let baseline = weight else {
            experimentStatus = "No writable command characteristic or live weight."
            return false
        }

        cancelTrialOnly()
        let id = UUID()
        trialID = id
        trialPattern = pattern
        trialBaseline = baseline
        trialAttempts = 0
        trialZeroSamples = 0
        trialStartedAt = Date()
        trialFirstTareAt = nil
        trialWaitingForWeightPacket = false
        isExperimentRunning = true

        appendLog(
            String(
                format: "Trial %@ started at %.1f g.",
                pattern.title,
                baseline
            )
        )

        switch pattern {
        case .tareOnly:
            issueTrialTare(id: id, reason: "isolated")

        case .currentApp, .app2023:
            sendCommand(EurekaProtocol.resetTimerCommand, named: "\(pattern.title) timer reset")
            trialWaitingForWeightPacket = true
            experimentStatus = "\(pattern.title): waiting for the next weight packet…"

            schedule(after: 1.0, trialID: id) { [weak self] in
                guard let self, self.trialWaitingForWeightPacket else { return }
                self.appendLog("Trial failed: no fresh weight notification after timer reset.")
                self.finishTrial(passed: false)
            }

        case .settledWrite:
            sendCommand(EurekaProtocol.resetTimerCommand, named: "settled timer reset")
            schedule(after: 0.4, trialID: id) { [weak self] in
                self?.issueTrialTare(id: id, reason: "after 400 ms settle")
            }
        }

        return true
    }

    private func beginPacketTriggeredSequence(id: UUID) {
        guard trialID == id, let pattern = trialPattern, trialWaitingForWeightPacket else { return }
        trialWaitingForWeightPacket = false
        issueTrialTare(id: id, reason: "next weight packet")

        guard pattern == .app2023 else { return }

        // The old app accepted another tare every 200 ms while the scale was
        // nonzero and espresso remained in its pre-flow phase. Model a common
        // 900 ms pre-flow window for a directly comparable experiment.
        for delay in [0.2, 0.4, 0.6, 0.8] {
            schedule(after: delay, trialID: id) { [weak self] in
                guard let self, let weight = self.weight, abs(weight) > 0.05 else { return }
                self.issueTrialTare(id: id, reason: String(format: "%.0f ms retry", delay * 1_000))
            }
        }
    }

    private func issueTrialTare(id: UUID, reason: String) {
        guard trialID == id else { return }
        trialAttempts += 1
        appendLog("Trial tare #\(trialAttempts) (\(reason)).")
        sendCommand(EurekaProtocol.tareCommand, named: "trial tare #\(trialAttempts)")

        if trialFirstTareAt == nil {
            trialFirstTareAt = Date()
            schedule(after: 1.5, trialID: id) { [weak self] in
                self?.finishTrial(passed: false)
            }
        }
    }

    private func finishTrial(passed: Bool) {
        guard let id = trialID, let pattern = trialPattern else { return }
        let elapsed = Date().timeIntervalSince(trialFirstTareAt ?? trialStartedAt ?? Date())
        let result = TrialResult(
            time: Date(),
            pattern: pattern,
            baseline: trialBaseline,
            passed: passed,
            attempts: trialAttempts,
            elapsed: max(0, elapsed)
        )

        recentResults.insert(result, at: 0)
        if recentResults.count > 20 {
            recentResults.removeLast(recentResults.count - 20)
        }

        appendLog(
            String(
                format: "Trial %@: %@ after %d write%@ (%.0f ms).",
                pattern.title,
                passed ? "PASS" : "FAIL",
                trialAttempts,
                trialAttempts == 1 ? "" : "s",
                result.elapsed * 1_000
            )
        )

        trialWorkItems.forEach { $0.cancel() }
        trialWorkItems.removeAll()
        trialID = nil
        trialPattern = nil
        trialWaitingForWeightPacket = false
        isExperimentRunning = false

        guard isGuidedRun else {
            experimentStatus = passed
                ? "\(pattern.title) passed in \(trialAttempts) write\(trialAttempts == 1 ? "" : "s")."
                : "\(pattern.title) failed to reach stable zero."
            return
        }

        guidedCompleted += 1
        guidedRemaining -= 1
        if passed {
            guidedPassed += 1
        } else {
            guidedFailed += 1
        }

        if guidedRemaining <= 0 {
            isGuidedRun = false
            experimentStatus = "Guided run complete: \(guidedPassed) passed, \(guidedFailed) failed."
            appendLog("Guided run complete.")
            return
        }

        guidedNeedsPhysicalChange = true
        guidedLastBaseline = result.baseline
        armCandidateWeight = nil
        armCandidateSince = nil
        experimentStatus = "Trial \(guidedCompleted)/\(repeatCount) complete. Change the load for the next trial."

        // Make the stale completion closure harmless if a cancelled work item fires.
        _ = id
    }

    private func cancelTrialOnly() {
        trialWorkItems.forEach { $0.cancel() }
        trialWorkItems.removeAll()
        trialID = nil
        trialPattern = nil
        trialWaitingForWeightPacket = false
        isExperimentRunning = false
    }

    private func schedule(after delay: TimeInterval, trialID id: UUID, action: @escaping () -> Void) {
        let item = DispatchWorkItem { [weak self] in
            guard self?.trialID == id else { return }
            action()
        }
        trialWorkItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func considerGuidedArm(_ newWeight: Double) {
        guard isGuidedRun, !isExperimentRunning, guidedRemaining > 0 else { return }
        let minimumLoad = 1.0

        if guidedNeedsPhysicalChange {
            let requiredChange = max(1.0, abs(guidedLastBaseline) * 0.25)
            guard abs(newWeight - guidedLastBaseline) >= requiredChange else {
                armCandidateWeight = nil
                armCandidateSince = nil
                return
            }
        }

        guard abs(newWeight) >= minimumLoad else {
            armCandidateWeight = nil
            armCandidateSince = nil
            return
        }

        if let candidate = armCandidateWeight, abs(candidate - newWeight) <= 0.2 {
            guard let since = armCandidateSince, Date().timeIntervalSince(since) >= 0.4 else {
                experimentStatus = "Hold \(String(format: "%.1f", newWeight)) g steady to arm trial \(guidedCompleted + 1)…"
                return
            }

            guidedNeedsPhysicalChange = false
            armCandidateWeight = nil
            armCandidateSince = nil
            experimentStatus = "Running trial \(guidedCompleted + 1) of \(repeatCount)…"
            _ = beginTrial(selectedPattern)
        } else {
            armCandidateWeight = newWeight
            armCandidateSince = Date()
            experimentStatus = "Hold \(String(format: "%.1f", newWeight)) g steady to arm trial \(guidedCompleted + 1)…"
        }
    }

    private func processScalePacket(_ data: Data) {
        let bytes = [UInt8](data)
        lastPacketHex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        packetCount += 1
        lastUpdateAt = Date()

        guard bytes.count >= 9 else {
            appendLog("Ignored short status packet: \(lastPacketHex).")
            return
        }

        guard let packet = EurekaProtocol.parseStatus(data) else {
            appendLog("Ignored unrecognized status packet: \(lastPacketHex).")
            return
        }

        scaleTimerRunning = packet.timerRunning
        scaleTimerSeconds = packet.timerSeconds
        let newWeight = packet.weight
        weight = newWeight

        if let id = trialID {
            if trialWaitingForWeightPacket {
                beginPacketTriggeredSequence(id: id)
            } else if trialFirstTareAt != nil {
                if abs(newWeight) <= 0.05 {
                    trialZeroSamples += 1
                    if trialZeroSamples >= 2 {
                        finishTrial(passed: true)
                    }
                } else {
                    trialZeroSamples = 0
                }
            }
        }

        considerGuidedArm(newWeight)
    }

    private func sendCommand(_ data: Data, named name: String) {
        guard let connectedPeripheral, let commandCharacteristic else {
            experimentStatus = "Command channel FFF2 is not ready."
            appendLog("Could not send \(name): FFF2 is unavailable.")
            return
        }

        let writeType: CBCharacteristicWriteType
        if commandCharacteristic.properties.contains(.write) {
            writeType = .withResponse
        } else if commandCharacteristic.properties.contains(.writeWithoutResponse) {
            writeType = .withoutResponse
        } else {
            experimentStatus = "FFF2 does not advertise a writable property."
            appendLog("Could not send \(name): FFF2 is not writable.")
            return
        }

        let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        appendLog("TX \(name): \(hex) [\(writeType == .withResponse ? "with response" : "without response")].")
        connectedPeripheral.writeValue(data, for: commandCharacteristic, type: writeType)
    }

    private func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        logLines.append("\(formatter.string(from: Date()))  \(message)")
        if logLines.count > 250 {
            logLines.removeFirst(logLines.count - 250)
        }
    }

    private func resetConnectionState() {
        commandReady = false
        commandCharacteristic = nil
        statusCharacteristic = nil
        connectedPeripheral = nil
        connectedDeviceID = nil
        connectedName = nil
        weight = nil
        scaleTimerSeconds = nil
        scaleTimerRunning = false
        lastPacketHex = "—"
        packetCount = 0
        lastUpdateAt = nil
    }

    private func stateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .unknown:
            return "Bluetooth state unknown"
        case .resetting:
            return "Bluetooth resetting"
        case .unsupported:
            return "Bluetooth unsupported"
        case .unauthorized:
            return "Bluetooth permission denied"
        case .poweredOff:
            return "Bluetooth is off"
        case .poweredOn:
            return "Bluetooth ready"
        @unknown default:
            return "Bluetooth unavailable"
        }
    }
}

extension ScaleBluetoothController: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = stateDescription(central.state)
        appendLog(bluetoothState + ".")

        if central.state == .poweredOn {
            startScan()
        } else {
            stopScan()
            cancelExperiment()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? "Unnamed BLE device"
        let device = DiscoveredScale(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
        peripherals[peripheral.identifier] = peripheral

        if let index = discoveredScales.firstIndex(where: { $0.id == device.id }) {
            discoveredScales[index] = device
        } else {
            discoveredScales.append(device)
        }

        discoveredScales.sort {
            if $0.isLikelyScale != $1.isLikelyScale {
                return $0.isLikelyScale && !$1.isLikelyScale
            }
            if $0.rssi != $1.rssi {
                return $0.rssi > $1.rssi
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        connectedDeviceID = peripheral.identifier
        connectedName = peripheral.name ?? discoveredScales.first(where: { $0.id == peripheral.identifier })?.name
        connectionState = "Discovering Eureka service…"
        peripheral.delegate = self
        appendLog("Connected. Discovering service FFF0.")
        peripheral.discoverServices([Self.serviceUUID])
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        connectionState = "Connection failed"
        appendLog("Connection failed: \(error?.localizedDescription ?? "unknown error").")
        resetConnectionState()
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        cancelExperiment()
        appendLog("Disconnected: \(error?.localizedDescription ?? "requested by user").")
        resetConnectionState()
        connectionState = "Disconnected"
    }
}

extension ScaleBluetoothController: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            connectionState = "Service discovery failed"
            appendLog("Service discovery failed: \(error.localizedDescription).")
            return
        }

        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            connectionState = "FFF0 service not found"
            appendLog("This device does not expose the Eureka FFF0 service.")
            return
        }

        connectionState = "Discovering scale channels…"
        appendLog("Found FFF0. Discovering FFF1 and FFF2.")
        peripheral.discoverCharacteristics([Self.statusUUID, Self.commandUUID], for: service)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            connectionState = "Channel discovery failed"
            appendLog("Characteristic discovery failed: \(error.localizedDescription).")
            return
        }

        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == Self.statusUUID {
                statusCharacteristic = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
                peripheral.readValue(for: characteristic)
                appendLog("Found FFF1 status channel; enabling notifications.")
            } else if characteristic.uuid == Self.commandUUID {
                commandCharacteristic = characteristic
                let properties = characteristic.properties
                commandReady = properties.contains(.write) || properties.contains(.writeWithoutResponse)
                appendLog("Found FFF2 command channel; writable=\(commandReady).")
            }
        }

        if statusCharacteristic != nil, commandReady {
            connectionState = "Connected"
            experimentStatus = "Scale connected. Place a load to run a trial."
        } else {
            connectionState = "Scale channels incomplete"
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            appendLog("Notification setup failed: \(error.localizedDescription).")
        } else {
            appendLog("FFF1 notifications \(characteristic.isNotifying ? "enabled" : "disabled").")
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            appendLog("Status read failed: \(error.localizedDescription).")
            return
        }
        guard characteristic.uuid == Self.statusUUID, let data = characteristic.value else { return }
        processScalePacket(data)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            appendLog("Write acknowledgement failed: \(error.localizedDescription).")
        } else {
            appendLog("FFF2 write acknowledged by CoreBluetooth.")
        }
    }
}
