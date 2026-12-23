import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// Floating, non-activating panel: stays above full-screen apps and never steals focus from them.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
final class PanelController: ObservableObject {
    /// Bumped on every show so views can re-focus their input field.
    @Published private(set) var showCount = 0

    private let store: VaultStore
    private var panel: FloatingPanel?

    init(store: VaultStore) { self.store = store }

    func start() {
        HotKeys.register(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            Task { @MainActor in self?.toggle() }
        }
        show()
    }

    func toggle() { panel?.isVisible == true ? hide() : show() }

    func hide() { panel?.orderOut(nil) }

    func show() {
        let panel = self.panel ?? makePanel()
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) { place(panel) }
        panel.orderFrontRegardless()
        panel.makeKey()
        showCount += 1
    }

    /// Types into the app behind the panel. Returns false when Accessibility permission is missing.
    func type(_ parts: [Typer.Part]) -> Bool {
        guard Typer.trusted else { Typer.requestTrust(); return false }
        guard let panel else { return false }
        panel.orderOut(nil)  // hand key focus back to the browser before sending keys
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            Typer.send(parts)
            panel.orderFrontRegardless()
        }
        return true
    }

    private func makePanel() -> FloatingPanel {
        let size = NSSize(width: 340, height: 480)
        let panel = FloatingPanel(size: size)
        let root = RootView().environmentObject(store).environmentObject(self)
        let host = NSHostingView(rootView: root)
        host.wantsLayer = true
        host.layer?.cornerRadius = 12
        host.layer?.masksToBounds = true
        panel.contentView = host
        let hadSavedFrame = UserDefaults.standard.string(forKey: "NSWindow Frame YanKeyPanel") != nil
        panel.setFrameAutosaveName("YanKeyPanel")
        if !hadSavedFrame { place(panel) }
        self.panel = panel
        return panel
    }

    private func place(_ panel: NSPanel) {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let f = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 24, y: f.maxY - panel.frame.height - 24))
    }
}

// MARK: - global hotkey (Carbon; needs no extra permission)

private var hotKeyAction: (() -> Void)?

enum HotKeys {
    private static var ref: EventHotKeyRef?

    static func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        hotKeyAction = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in hotKeyAction?(); return noErr }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x594B_4559), id: 1)
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}

// MARK: - keystroke injection (needs Accessibility permission)

enum Typer {
    enum Part { case text(String), tab }

    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func send(_ parts: [Part]) {
        let src = CGEventSource(stateID: .combinedSessionState)
        func post(_ make: (Bool) -> CGEvent?) {
            for down in [true, false] {
                guard let ev = make(down) else { continue }
                ev.flags = []
                ev.post(tap: .cghidEventTap)
            }
            usleep(3000)
        }
        for part in parts {
            switch part {
            case .tab:
                post { CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Tab), keyDown: $0) }
            case .text(let s):
                for ch in s {
                    let units = Array(String(ch).utf16)
                    post { down in
                        let ev = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
                        ev?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                        return ev
                    }
                }
            }
        }
    }
}
