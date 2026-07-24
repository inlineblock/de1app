import SwiftUI

struct ContentView: View {
    @ObservedObject var controller: ScaleBluetoothController

    private let accent = Color(red: 0.18, green: 0.55, blue: 0.49)
    private let panel = Color(nsColor: .controlBackgroundColor)

    var body: some View {
        HStack(spacing: 0) {
            deviceSidebar
                .frame(width: 290)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    liveReading
                    manualControls
                    experimentPatterns
                    guidedRunner
                    activityLog
                }
                .padding(24)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var deviceSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Eureka")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Scale Lab")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
            }

            statusBadge(
                controller.bluetoothState,
                color: controller.bluetoothState == "Bluetooth ready" ? accent : .orange
            )

            HStack {
                Text("NEARBY DEVICES")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if controller.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if controller.discoveredScales.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text(controller.isScanning ? "Looking for your scale…" : "No Bluetooth devices found")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(controller.discoveredScales) { device in
                            deviceRow(device)
                        }
                    }
                }
            }

            Spacer(minLength: 12)

            if controller.connectedDeviceID != nil {
                Button("Disconnect") {
                    controller.disconnect()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }

            Button {
                controller.isScanning ? controller.stopScan() : controller.startScan()
            } label: {
                Label(
                    controller.isScanning ? "Stop scanning" : "Scan again",
                    systemImage: controller.isScanning ? "stop.fill" : "arrow.clockwise"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
        }
        .padding(20)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func deviceRow(_ device: DiscoveredScale) -> some View {
        Button {
            controller.connect(to: device)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(device.isLikelyScale ? accent.opacity(0.16) : Color.secondary.opacity(0.10))
                        .frame(width: 38, height: 38)
                    Image(systemName: "scalemass")
                        .foregroundStyle(device.isLikelyScale ? accent : .secondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(device.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(device.isLikelyScale ? "Eureka-compatible" : "Other BLE device")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if controller.connectedDeviceID == device.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(accent)
                } else {
                    Text("\(device.rssi)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(controller.connectedDeviceID == device.id ? accent.opacity(0.11) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Bluetooth command bench")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("Compare tare timing against the live FFF1 weight stream.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusBadge(
                controller.connectionState,
                color: controller.connectionState == "Connected" ? accent : .secondary
            )
        }
    }

    private var liveReading: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label("LIVE WEIGHT", systemImage: "waveform.path.ecg")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(controller.formattedWeight)
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(controller.weight == nil ? Color.secondary : Color.primary)
                Text(controller.lastUpdateAt == nil ? "Waiting for FFF1 notifications" : "\(controller.packetCount) packets received")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 90)

            VStack(alignment: .leading, spacing: 8) {
                Text("SCALE TIMER")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(controller.formattedTimer)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Label(
                    controller.scaleTimerRunning ? "Running" : "Stopped",
                    systemImage: controller.scaleTimerRunning ? "play.circle.fill" : "pause.circle"
                )
                .font(.caption)
                .foregroundStyle(controller.scaleTimerRunning ? accent : .secondary)
            }
            .frame(width: 150, alignment: .leading)

            Divider()
                .frame(height: 90)

            VStack(alignment: .leading, spacing: 8) {
                Text("LAST PACKET")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(controller.lastPacketHex)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(3)
                Text("AA 09 41 · little-endian weight")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 225, alignment: .leading)
        }
        .padding(20)
        .background(cardBackground)
    }

    private var manualControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Manual controls", subtitle: "Raw protocol commands for isolating scale behavior.")

            HStack(spacing: 10) {
                commandButton("Tare now", icon: "scalemass.fill", prominent: true) {
                    controller.sendManualTare()
                }
                commandButton("Reset timer", icon: "arrow.counterclockwise") {
                    controller.sendManualResetTimer()
                }
                commandButton("Start timer", icon: "play.fill") {
                    controller.sendManualStartTimer()
                }
                commandButton("Stop timer", icon: "stop.fill") {
                    controller.sendManualStopTimer()
                }
            }
            .disabled(!controller.commandReady)
        }
        .padding(18)
        .background(cardBackground)
    }

    private var experimentPatterns: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(
                "One-shot experiments",
                subtitle: "A pass requires two consecutive 0.0 g notifications within 1.5 seconds."
            )

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(ExperimentPattern.allCases) { pattern in
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pattern.title)
                                    .font(.headline)
                                Text(pattern.shortLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
                            }
                            Spacer()
                            Button("Run") {
                                controller.runOnce(pattern)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!controller.canRunExperiment)
                        }

                        Text(pattern.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.55))
                    )
                }
            }

            HStack {
                if controller.isExperimentRunning {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(controller.experimentStatus)
                    .font(.callout.weight(.medium))
                Spacer()
                if controller.isExperimentRunning || controller.isGuidedRun {
                    Button("Cancel") {
                        controller.cancelExperiment()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, 2)
        }
        .padding(18)
        .background(cardBackground)
    }

    private var guidedRunner: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(
                "Guided repeatability run",
                subtitle: "Toggle a weight on and off. The lab waits for a stable nonzero reading, runs a trial, scores it, then waits for the next physical change."
            )

            HStack(spacing: 14) {
                Picker("Pattern", selection: $controller.selectedPattern) {
                    ForEach(ExperimentPattern.allCases) { pattern in
                        Text(pattern.title).tag(pattern)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 230)

                Stepper("Trials: \(controller.repeatCount)", value: $controller.repeatCount, in: 2...30)
                    .frame(width: 145)

                Spacer()

                Button {
                    controller.startGuidedRun()
                } label: {
                    Label("Start guided run", systemImage: "repeat")
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .disabled(!controller.commandReady || controller.isGuidedRun)
            }

            HStack(spacing: 10) {
                scoreCell("Completed", value: controller.guidedCompleted, color: .secondary)
                scoreCell("Passed", value: controller.guidedPassed, color: accent)
                scoreCell("Failed", value: controller.guidedFailed, color: .red)

                Spacer()

                if controller.guidedCompleted > 0 {
                    let rate = 100 * Double(controller.guidedPassed) / Double(controller.guidedCompleted)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.0f%%", rate))
                            .font(.title2.bold().monospacedDigit())
                        Text("success rate")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !controller.recentResults.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    ForEach(controller.recentResults.prefix(5)) { result in
                        HStack {
                            Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(result.passed ? accent : .red)
                            Text(result.pattern.title)
                                .font(.callout.weight(.medium))
                            Text(String(format: "%.1f g baseline", result.baseline))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(result.attempts) write\(result.attempts == 1 ? "" : "s")")
                                .font(.caption.monospacedDigit())
                            Text(String(format: "%.0f ms", result.elapsed * 1_000))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 65, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private var activityLog: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Activity log", subtitle: "CoreBluetooth discovery, writes, acknowledgements, and trial decisions.")

            ScrollView {
                Text(controller.logLines.suffix(100).joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 180)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
        }
        .padding(18)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(panel)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    @ViewBuilder
    private func commandButton(
        _ title: String,
        icon: String,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        if prominent {
            Button(action: action) {
                Label(title, systemImage: icon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
        } else {
            Button(action: action) {
                Label(title, systemImage: icon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func scoreCell(_ title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 82, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(color.opacity(0.08))
        )
    }
}
