import MufflrCore
import SwiftUI

/// Lists the mode slots. Custom modes can be expanded to edit or delete them.
struct ModesView: View {
    @Environment(HeadphonesController.self) private var controller
    var navigate: Navigator
    @State private var expandedSlot: Int?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Modes", back: navigate.pop)
            if let modes = controller.state?.modes {
                Tile(padding: EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)) {
                    ForEach(Array(modes.slots.enumerated()), id: \.element.id) { index, slot in
                        if index > 0 { Divider().padding(.leading, 52) }
                        row(for: slot, modes: modes)
                        if expandedSlot == slot.id, let mode = slot.mode {
                            ModeEditor(mode: mode, range: modes.noiseCancellingRange) { updated in
                                controller.saveMode(updated, slot: slot.id)
                            } onDelete: {
                                expandedSlot = nil
                                controller.deleteMode(slot: slot.id)
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .animation(.snappy(duration: 0.2), value: expandedSlot)
                Text(note(for: modes))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.horizontal, 12)
            }
        }
    }

    @ViewBuilder private func row(for slot: ModeSlot, modes: ListeningModes) -> some View {
        if let mode = slot.mode {
            if slot.isEditable {
                Button {
                    expandedSlot = expandedSlot == slot.id ? nil : slot.id
                } label: {
                    ModeRow(symbol: mode.symbol, title: mode.name, subtitle: summary(of: mode)) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(expandedSlot == slot.id ? 90 : 0))
                    }
                }
                .buttonStyle(.plain)
            } else {
                ModeRow(symbol: mode.symbol, title: mode.name, subtitle: mode.summary ?? summary(of: mode)) {
                    Text("Built-in").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        } else if slot.isEditable {
            Button {
                navigate.push(.addMode(slot: slot.id))
            } label: {
                ModeRow(symbol: "plus", title: "Add Mode", subtitle: nil) { EmptyView() }
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .disabled(modes.availablePresets.isEmpty)
        }
    }

    private func summary(of mode: ListeningMode) -> String? {
        var parts: [String] = []
        if let level = mode.noiseCancelling { parts.append("Noise \(level)") }
        if let wind = mode.windBlock { parts.append("Wind Block \(wind ? "on" : "off")") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func note(for modes: ListeningModes) -> String {
        let custom = modes.slots.filter(\.isEditable).count
        let builtIn = modes.slots.filter { !$0.isEditable }.compactMap(\.mode?.name)
        let fixed = builtIn.isEmpty ? "" : " \(ListFormatter.localizedString(byJoining: builtIn)) can't be changed."
        return "Up to \(custom) custom modes.\(fixed)"
    }
}

/// Noise cancelling level, Wind Block and Delete for a custom mode.
private struct ModeEditor: View {
    var mode: ListeningMode
    var range: ClosedRange<Int>
    var onSave: (ListeningMode) -> Void
    var onDelete: () -> Void

    @State private var level: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if mode.noiseCancelling != nil {
                HStack {
                    Text("Noise cancelling")
                    Spacer()
                    Text("\(Int(level))").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                .frame(height: 22)
                Slider(
                    value: $level, in: Double(range.lowerBound)...Double(range.upperBound), step: 1
                ) {
                    Text("Noise cancelling")
                } minimumValueLabel: {
                    Text("Off")
                } maximumValueLabel: {
                    Text("Max")
                } onEditingChanged: { editing in
                    guard !editing else { return }
                    var updated = mode
                    updated.noiseCancelling = Int(level)
                    onSave(updated)
                }
                .labelsHidden()
                .font(.system(size: 10.5))
                .controlSize(.small)
            }
            if let windBlock = mode.windBlock {
                HStack(spacing: 0) {
                    Text("Wind Block")
                    InfoButton(hint: "Reduces wind noise outdoors.").padding(.leading, 5)
                    Spacer()
                    Toggle(
                        "Wind Block",
                        isOn: Binding(
                            get: { windBlock },
                            set: { isOn in
                                var updated = mode
                                updated.windBlock = isOn
                                onSave(updated)
                            })
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                }
                .font(.system(size: 12))
                .frame(height: 34)
                .padding(.top, 4)
            }
            Button("Delete Mode", role: .destructive, action: onDelete)
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .font(.system(size: 12))
                .padding(.top, 4)
        }
        .padding(.leading, 52)
        .padding(.trailing, 12)
        .padding(.bottom, 10)
        .onAppear { level = Double(mode.noiseCancelling ?? 0) }
        .onChange(of: mode.noiseCancelling) { _, value in level = Double(value ?? 0) }
    }
}

/// Picks a preset for an empty slot.
struct AddModeView: View {
    @Environment(HeadphonesController.self) private var controller
    var slot: Int
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Add Mode", back: navigate.pop)
            if let modes = controller.state?.modes {
                let available = Set(modes.availablePresets.map(\.id))
                Tile(padding: EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)) {
                    ForEach(Array(modes.catalog.enumerated()), id: \.element.id) { index, preset in
                        if index > 0 { Divider().padding(.leading, 52) }
                        let isAvailable = available.contains(preset.id)
                        Button {
                            let mode = ListeningMode(
                                presetID: preset.id, name: preset.name, symbol: preset.symbol,
                                noiseCancelling: modes.noiseCancellingRange.upperBound, windBlock: false)
                            controller.saveMode(mode, slot: slot)
                            navigate.pop()
                        } label: {
                            ModeRow(symbol: preset.symbol, title: preset.name, subtitle: nil) {
                                if isAvailable {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                } else {
                                    Text("In use").font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!isAvailable)
                        .opacity(isAvailable ? 1 : 0.45)
                    }
                }
            }
        }
    }
}

private struct ModeRow<Accessory: View>: View {
    var symbol: String
    var title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            SymbolCircle(systemImage: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            accessory
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .contentShape(.rect)
    }
}
