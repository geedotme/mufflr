#if DEBUG
    import AppKit
    import MufflrCore
    import SwiftUI

    /// Renders each panel page with the demo driver, in light and dark appearance.
    ///
    /// Used to check layout and to make screenshots without opening the menu bar panel:
    /// `make snapshots`.
    @MainActor
    enum SnapshotRenderer {
        static func run(outputDirectory: URL) -> Never {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

            let controller = HeadphonesController(registry: DriverRegistry([]), isDemo: true)
            controller.start()
            let pages: [(String, [Page])] = [
                ("home", []), ("equalizer", [.equalizer]), ("settings", [.settings]),
                ("modes", [.modes]), ("add-mode", [.modes, .addMode(slot: 3)]), ("devices", [.devices]),
            ]

            Task { @MainActor in
                // Let the demo driver load its state.
                try? await Task.sleep(for: .milliseconds(300))
                for (name, path) in pages {
                    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                        let view = PanelView(initialPath: path)
                            .environment(controller)
                            .environment(LaunchAtLogin())
                            .background(.regularMaterial)
                        let suffix = appearance == .aqua ? "light" : "dark"
                        render(
                            view, appearance: appearance, to: outputDirectory.appending(path: "\(name)-\(suffix).png"))
                    }
                }
                exit(0)
            }
            app.run()
            exit(0)
        }

        /// Uses `ImageRenderer`, so AppKit-backed controls (switches, pop-up menus) and Liquid Glass
        /// are drawn as placeholders. Good enough to check layout.
        private static func render(_ view: some View, appearance: NSAppearance.Name, to url: URL) {
            let scheme: ColorScheme = appearance == .aqua ? .light : .dark
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
            renderer.scale = 2
            guard let image = renderer.cgImage else { return }
            let bitmap = NSBitmapImageRep(cgImage: image)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
#endif
