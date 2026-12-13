import AppKit
import MufflrCore
import SwiftUI

/// Pages of the menu bar panel.
enum Page: Hashable {
    case home
    case equalizer
    case settings
    case modes
    case devices
    case addMode(slot: Int)
}

/// The menu bar panel: a small stack of pages.
struct PanelView: View {
    @Environment(HeadphonesController.self) private var controller
    @State private var path: [Page]

    init(initialPath: [Page] = []) {
        _path = State(initialValue: initialPath)
    }

    private var page: Page { path.last ?? .home }

    var body: some View {
        VStack(spacing: 0) {
            content
                .id(page)
                .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .opacity))

            if let message = controller.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .padding(12)
        .frame(width: Metrics.panelWidth)
        .animation(.snappy(duration: 0.2), value: path)
        .animation(.default, value: controller.errorMessage)
        .onAppear { controller.isPanelVisible = true }
        .onDisappear {
            controller.isPanelVisible = false
            path = []
        }
        .onChange(of: controller.phase) { _, phase in
            // Device pages make no sense once the headphones are gone.
            if phase != .connected { path.removeAll { $0 != .settings } }
        }
    }

    @ViewBuilder private var content: some View {
        let navigate = Navigator(push: { path.append($0) }, pop: { _ = path.popLast() })
        switch page {
        case .home:
            if controller.phase == .connected, let state = controller.state {
                HomeView(state: state, navigate: navigate)
            } else {
                DisconnectedView(navigate: navigate)
            }
        case .equalizer:
            EqualizerView(navigate: navigate)
        case .settings:
            SettingsView(navigate: navigate)
        case .modes:
            ModesView(navigate: navigate)
        case .devices:
            DevicesView(navigate: navigate)
        case .addMode(let slot):
            AddModeView(slot: slot, navigate: navigate)
        }
    }
}

/// Lets pages move between each other.
struct Navigator {
    var push: (Page) -> Void
    var pop: () -> Void
}

/// Settings…, About and Quit, at the bottom of the home page.
struct PanelFooter: View {
    var navigate: Navigator

    var body: some View {
        VStack(spacing: 0) {
            Divider().padding(.bottom, 6)
            HStack(spacing: 14) {
                Button("Settings…") { navigate.push(.settings) }
                    .keyboardShortcut(",")
                Button("About") {
                    NSApp.activate()
                    NSApp.orderFrontStandardAboutPanel(nil)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
            .padding(.horizontal, 4)
        }
        .padding(.top, 6)
    }
}
