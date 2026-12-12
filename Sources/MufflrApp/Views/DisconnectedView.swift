import AppKit
import SwiftUI

/// Shown when no headphones are connected. Static on purpose: no spinners or disabled controls.
struct DisconnectedView: View {
    @Environment(HeadphonesController.self) private var controller
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                BatteryRing(level: nil).padding(.bottom, 8)
                Text(controller.deviceName ?? "No Headphones").font(.system(size: 16, weight: .semibold))
                Text(status).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 3)
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                button.padding(.top, 12)
            }
            .padding(.top, 6)
            .padding(.bottom, 16)
            PanelFooter(navigate: navigate)
        }
    }

    private var status: String {
        switch controller.phase {
        case .notPaired: "Not set up"
        case .connecting: "Connecting…"
        case .disconnected, .connected: "Not connected"
        }
    }

    private var hint: String {
        switch controller.phase {
        case .notPaired: "Pair supported headphones in Bluetooth settings."
        default: "Turn on your headphones, then click Connect."
        }
    }

    @ViewBuilder private var button: some View {
        if controller.phase == .notPaired {
            Button("Open Bluetooth Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.glassProminent)
        } else {
            Button("Connect") { Task { await controller.connect() } }
                .buttonStyle(.glassProminent)
                .disabled(controller.phase == .connecting)
        }
    }
}
