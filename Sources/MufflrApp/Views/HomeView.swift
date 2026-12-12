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
                if let source = controller.sourceName {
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
                HStack(spacing: 0) {
                    ForEach(modes.filledSlots) { slot in
                        if let mode = slot.mode {
                            ModeButton(mode: mode, isSelected: modes.currentSlot == slot.id) {
                                controller.selectMode(slot: slot.id)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
        }
    }
}

private struct ModeButton: View {
    var mode: ListeningMode
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .frame(width: 42, height: 42)
                    .glassEffect(
                        isSelected ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .circle)
                Text(mode.name)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
