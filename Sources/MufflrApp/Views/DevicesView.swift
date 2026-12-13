import MufflrCore
import SwiftUI

/// Devices paired with the headphones, with Connect and Disconnect like the phone app.
struct DevicesView: View {
    @Environment(HeadphonesController.self) private var controller
    var navigate: Navigator

    var body: some View {
        let devices = controller.state?.sourceDevices ?? []
        let connected = devices.filter(\.isConnected)
        let paired = devices.filter { !$0.isConnected }
        VStack(spacing: 0) {
            PageHeader(title: "Devices", back: navigate.pop)
            Tile {
                if !connected.isEmpty {
                    SectionLabel(title: "Connected")
                    ForEach(connected) { row(for: $0) }
                }
                if !paired.isEmpty {
                    if !connected.isEmpty {
                        Divider().padding(.horizontal, Metrics.rowInset).padding(.vertical, 4)
                    }
                    SectionLabel(title: "Paired")
                    ForEach(paired) { row(for: $0) }
                }
            }
        }
    }

    private func row(for device: SourceDevice) -> some View {
        SourceDeviceRow(
            device: device,
            isPlaying: controller.state?.activeSource?.address == device.address,
            isBusy: controller.busySources.contains(device.address),
            connect: { controller.connectSource(device.address) },
            disconnect: {
                // The Mac is disconnected by macOS itself; asking the headphones would cut Mufflr off mid-reply.
                if device.isThisDevice {
                    controller.disconnectFromMac()
                } else {
                    controller.disconnectSource(device.address)
                }
            }
        )
    }
}

private struct SourceDeviceRow: View {
    var device: SourceDevice
    var isPlaying: Bool
    var isBusy: Bool
    var connect: () -> Void
    var disconnect: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SymbolCircle(systemImage: device.isThisDevice ? "laptopcomputer" : "smartphone")
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).lineLimit(1)
                HStack(spacing: 4) {
                    if isPlaying { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint) }
                    Text(status)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, Metrics.rowInset)
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        var parts: [String] = []
        if device.isThisDevice { parts.append("This Mac") }
        if isPlaying {
            parts.append("Playing")
        } else {
            parts.append(device.isConnected ? "Connected" : "Not connected")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var action: some View {
        if isBusy {
            ProgressView().controlSize(.small)
        } else if !device.isConnected {
            Button("Connect", action: connect)
                .buttonStyle(.glass)
                .controlSize(.small)
        } else {
            Button("Disconnect", action: disconnect)
                .buttonStyle(.glass)
                .controlSize(.small)
        }
    }
}
