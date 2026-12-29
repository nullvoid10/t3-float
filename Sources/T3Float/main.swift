import AppKit
import FloatCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let scene = ProcessInfo.processInfo.environment["T3_FLOAT_DEMO"] {
            let store = Store(feed: nil)
            controller = PanelController(store: store)
            Demo.play(scene, on: store)
        } else {
            controller = PanelController(store: Store(feed: Feed()))
        }
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
