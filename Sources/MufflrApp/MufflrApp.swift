import MufflrCore
import SwiftUI

@main
struct MufflrApp: App {
    @State private var controller: HeadphonesController
    @State private var launchAtLogin = LaunchAtLogin()

    init() {
        // `--demo` runs the app against simulated headphones, for UI work without hardware.
        #if DEBUG
            // `--snapshots <dir>` renders every page to PNG files and quits.
            if let index = CommandLine.arguments.firstIndex(of: "--snapshots"),
                CommandLine.arguments.indices.contains(index + 1)
            {
                SnapshotRenderer.run(outputDirectory: URL(filePath: CommandLine.arguments[index + 1]))
            }
        #endif
        let isDemo = CommandLine.arguments.contains("--demo")
        let controller = HeadphonesController(registry: .mufflr, isDemo: isDemo)
        _controller = State(initialValue: controller)
        controller.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(controller)
                .environment(launchAtLogin)
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .accessibilityLabel("Mufflr")
        }
        .menuBarExtraStyle(.window)
    }
}
