import MufflrCore
import SwiftUI

struct HomeView: View {
    @Environment(HeadphonesController.self) private var controller
    var state: DeviceState
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            hero
            if state.modes != nil || state.volume != nil {
                Tile(padding: EdgeInsets(top: 0, leading: 0, bottom: 10, trailing: 0)) {
                    if let modes = state.modes { ModesStrip(modes: modes, navigate: navigate) }
                    if let volume = state.volume {
                        CapsuleSlider(
                            value: volume.value, range: volume.range, systemImage: "speaker.wave.2.fill",
                            label: "Volume", onChange: controller.setVolume
                        )
                        .padding(.horizontal, 8)
                        .padding(.top, 10)
                    }
                }
            }
            VStack(spacing: 0) {
                if let equalizer = state.equalizer {
                    NavigationRow(
                        title: "Equalizer", systemImage: "waveform.path",
                        value: equalizer.isFlat ? "Flat" : equalizer.matchingPreset?.name ?? "Custom"
                    ) { navigate.push(.equalizer) }
                }
                if let devices = state.sourceDevices, !devices.isEmpty {
                    NavigationRow(
                        title: "Devices", systemImage: "laptopcomputer.and.iphone",
                        value: devicesSummary(devices)
                    ) { navigate.push(.devices) }
                } else if let source = controller.sourceName {
                    HStack(spacing: 10) {
                        Image(systemName: "laptopcomputer").frame(width: 20)
                        Text("Playing From")
                        Spacer()
                        Text(source).foregroundStyle(.secondary).font(.system(size: 12))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                }
            }
            .padding(.top, 6)
            PanelFooter(navigate: navigate)
        }
    }

    /// "Playing from Pixel", or how many devices are connected when nothing is playing.
    private func devicesSummary(_ devices: [SourceDevice]) -> String {
        if let playing = devices.first(where: { $0.address == state.activeSource?.address }) {
            return playing.isThisDevice ? "Playing from this Mac" : "Playing from \(playing.name)"
        }
        let count = devices.filter(\.isConnected).count
        return count == 1 ? "1 connected" : "\(count) connected"
    }

    private var hero: some View {
        VStack(spacing: 0) {
            BatteryRing(level: state.battery.map { Double($0.percent) / 100 })
                .padding(.bottom, 8)
            Text(state.info.name).font(.system(size: 16, weight: .semibold))
            HStack(spacing: 5) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text(state.battery.map { "Connected · \($0.percent)%" } ?? "Connected")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.top, 3)
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
    }
}

/// "MODES" header with the edit button, and a button per mode.
private struct ModesStrip: View {
    @Environment(HeadphonesController.self) private var controller
    @Namespace private var selection
    var modes: ListeningModes
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("MODES")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
                Spacer()
                if modes.slots.contains(where: \.isEditable) {
                    Button {
                        navigate.push(.modes)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 13))
                            .frame(width: 28, height: 28)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Edit modes")
                    .accessibilityLabel("Edit modes")
                    .padding(.trailing, -6)
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 20)
            .padding(.top, 6)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(modes.filledSlots) { slot in
                        if let mode = slot.mode {
                            ModeButton(
                                mode: mode, isSelected: modes.currentSlot == slot.id, selection: selection
                            ) {
                                controller.selectMode(slot: slot.id)
                            }
                        }
                    }
                }
                .animation(.smooth(duration: 0.3), value: modes.currentSlot)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
        }
    }
}

/// A mode in the strip. The selected one sits on a tinted glass card, which morphs
/// between modes as the selection changes.
private struct ModeButton: View {
    var mode: ListeningMode
    var isSelected: Bool
    var selection: Namespace.ID
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                    .frame(height: 26)
                Text(mode.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .contentShape(.rect(cornerRadius: 14))
            .glassEffect(
                isSelected ? .regular.tint(.accentColor.opacity(0.6)).interactive() : .identity,
                in: .rect(cornerRadius: 14)
            )
            .glassEffectID(isSelected ? "selection" : mode.name, in: selection)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
