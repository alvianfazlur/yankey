import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var onReopen: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.onReopen?()
        return true
    }
}

@main
struct YanKeyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store: VaultStore
    private let panel: PanelController

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let store = VaultStore()
        let panel = PanelController(store: store)
        _store = StateObject(wrappedValue: store)
        self.panel = panel
        AppDelegate.onReopen = { panel.show() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { panel.start() }
    }

    var body: some Scene {
        MenuBarExtra("YanKey", systemImage: store.state == .unlocked ? "lock.open.fill" : "lock.fill") {
            Button("Tampilkan / sembunyikan  (⌃⌥Space)") { panel.toggle() }
            Button("Kunci") { store.lock() }.disabled(store.state != .unlocked)
            Divider()
            Button("Keluar") { NSApp.terminate(nil) }
        }
    }
}
