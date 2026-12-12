/// A simple headphone setting: an on/off switch or a choice from a list.
///
/// Drivers describe their settings with this type, so the app can show any device's
/// settings without knowing what they mean.
public struct DeviceSetting: Sendable, Equatable, Identifiable {
    /// Stable identifier, unique within a driver, e.g. `"autoOff"`.
    public var id: String
    public var title: String
    /// One short sentence shown on hover.
    public var hint: String
    public var value: SettingValue

    public init(id: String, title: String, hint: String, value: SettingValue) {
        self.id = id
        self.title = title
        self.hint = hint
        self.value = value
    }
}

public enum SettingValue: Sendable, Equatable {
    case toggle(Bool)
    case choice(selected: String, options: [SettingOption])

    public var isOn: Bool? {
        if case .toggle(let isOn) = self { return isOn }
        return nil
    }

    public var selectedOption: String? {
        if case .choice(let selected, _) = self { return selected }
        return nil
    }
}

public struct SettingOption: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}
