import MufflrCore
import SwiftUI

struct SettingsView: View {
    @Environment(HeadphonesController.self) private var controller
    @Environment(LaunchAtLogin.self) private var launchAtLogin
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Settings", back: navigate.pop)
            Tile {
                if let settings = controller.state?.settings, !settings.isEmpty {
                    SectionLabel(title: "Headphones")
                    ForEach(settings) { setting in
                        SettingRow(title: setting.title, hint: setting.hint) {
                            control(for: setting)
                        }
                    }
                    Divider().padding(.horizontal, Metrics.rowInset).padding(.top, 6).padding(.bottom, 2)
                }
                SectionLabel(title: "App")
                SettingRow(title: "Launch at Login", hint: "Open Mufflr when you log in.") {
                    Toggle(
                        "Launch at Login",
                        isOn: Binding(get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) })
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                }
            }
        }
    }

    @ViewBuilder private func control(for setting: DeviceSetting) -> some View {
        switch setting.value {
        case .toggle(let isOn):
            Toggle(
                setting.title,
                isOn: Binding(get: { isOn }, set: { controller.setSetting(setting.id, to: .toggle($0)) })
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()

        case .choice(let selected, let options):
            Picker(
                setting.title,
                selection: Binding(
                    get: { selected },
                    set: { controller.setSetting(setting.id, to: .choice(selected: $0, options: options)) })
            ) {
                ForEach(options) { option in
                    Text(option.title).tag(option.id)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
        }
    }
}

/// A 34-point row: name, (i) hint, and a trailing control.
private struct SettingRow<Control: View>: View {
    var title: String
    var hint: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 0) {
            Text(title).lineLimit(1)
            InfoButton(hint: hint).padding(.leading, 5)
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, Metrics.rowInset)
        .frame(height: Metrics.rowHeight)
    }
}
