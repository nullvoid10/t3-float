import AppKit
import FloatCore
import ServiceManagement
import SwiftUI

/// Floats over every app, Space and full-screen video, and never takes focus from any of them.
final class FloatPanel: NSPanel {
    var onDragBegan: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onMenu: ((NSEvent) -> Void)?

    private var press: (pointer: NSPoint, origin: NSPoint)?
    private(set) var isDragging = false

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        level = .statusBar
        collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
        ]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        title = "T3 Float"
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Its own docking math keeps it on screen, dragging included.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    // The whole widget is both a button and a handle: a press that moves becomes a drag.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where event.modifierFlags.contains(.control): onMenu?(event)
        case .rightMouseDown: onMenu?(event)
        case .leftMouseDown:
            press = (NSEvent.mouseLocation, frame.origin)
            super.sendEvent(event)
        case .leftMouseDragged:
            guard let press else { return super.sendEvent(event) }
            let pointer = NSEvent.mouseLocation
            let offset = CGSize(
                width: pointer.x - press.pointer.x, height: pointer.y - press.pointer.y)
            if !isDragging {
                guard hypot(offset.width, offset.height) > 4 else { return }
                isDragging = true
                releaseButton(event)
                onDragBegan?()
            }
            setFrameOrigin(
                NSPoint(x: press.origin.x + offset.width, y: press.origin.y + offset.height))
        case .leftMouseUp:
            press = nil
            guard isDragging else { return super.sendEvent(event) }
            isDragging = false
            onDragEnded?()
        default: super.sendEvent(event)
        }
    }

    /// Ends the press outside the button under the pointer, so letting go of a drag clicks nothing.
    private func releaseButton(_ event: NSEvent) {
        guard
            let away = NSEvent.mouseEvent(
                with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                eventNumber: event.eventNumber, clickCount: 1, pressure: 0)
        else { return }
        super.sendEvent(away)
    }
}

private final class HostingView: NSHostingView<RootView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PanelController: NSObject {
    private let store: Store
    private let panel = FloatPanel()

    init(store: Store) {
        self.store = store
        super.init()
        let content = HostingView(rootView: RootView(store: store))
        content.sizingOptions = []
        panel.contentView = content
        store.side = Preferences.dock.side
        store.onLayoutChange = { [weak self] in self?.layout(animated: true) }
        panel.onDragBegan = { [weak self] in self?.store.isDragging = true }
        panel.onDragEnded = { [weak self] in self?.drop() }
        panel.onMenu = { [weak self] in self?.showMenu($0) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        layout(animated: false)
        panel.orderFrontRegardless()
    }

    @objc private func screensChanged() { layout(animated: false) }

    private func layout(animated: Bool) {
        // A thread finishing mid-drag must not pull the widget out from under the pointer.
        guard !panel.isDragging, let screen = dockedScreen else { return }
        let frame = Preferences.dock.frame(size: Metrics.size(for: store), in: screen.visibleFrame)
        guard frame != panel.frame else { return }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func drop() {
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let screen =
            NSScreen.screens.first { $0.frame.contains(center) } ?? panel.screen ?? dockedScreen
        guard let screen else { return }
        let dock = Dock(droppedAt: panel.frame, in: screen.visibleFrame)
        Preferences.dock = dock
        Preferences.screen = screen.identifier
        store.side = dock.side
        store.isDragging = false
        layout(animated: true)
    }

    private var dockedScreen: NSScreen? {
        NSScreen.screens.first { $0.identifier == Preferences.screen } ?? NSScreen.screens.first
    }

    // MARK: Right-click menu

    private func showMenu(_ event: NSEvent) {
        guard let view = panel.contentView else { return }
        let menu = NSMenu()
        add("Open T3 Code", #selector(openT3Code), to: menu)
        menu.addItem(.separator())
        add("Chime when something finishes", #selector(toggleSound), to: menu, isOn: Preferences.playsSound)
        add("Open at login", #selector(toggleLogin), to: menu, isOn: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit T3 Float", #selector(quit), to: menu)
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func add(_ title: String, _ action: Selector, to menu: NSMenu, isOn: Bool = false) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        menu.addItem(item)
    }

    @objc private func openT3Code() { store.openT3Code() }

    @objc private func toggleSound() {
        Preferences.playsSound.toggle()
        if Preferences.playsSound { NSSound(named: "Glass")?.play() }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

extension NSScreen {
    var identifier: String? {
        guard
            let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
