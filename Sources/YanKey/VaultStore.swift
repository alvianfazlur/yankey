import AppKit
import CryptoKit
import Foundation

@MainActor
final class VaultStore: ObservableObject {
    enum State { case noVault, locked, unlocked }

    @Published private(set) var state: State
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var touchIDEnabled = KeyVault.exists

    static let idleLimit: TimeInterval = 300

    private let url: URL
    private var key: SymmetricKey?
    private var header: VaultFile?
    private var idleTimer: Timer?

    nonisolated static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YanKey/vault.yankey")
    }

    init(url: URL = VaultStore.defaultURL) {
        self.url = url
        state = FileManager.default.fileExists(atPath: url.path) ? .locked : .noVault
        observeSystemLock()
    }

    // MARK: lifecycle

    func create(master: String) async throws {
        let salt = VaultCrypto.randomSalt()
        let iterations = VaultCrypto.defaultIterations
        let key = try await Self.derive(master, salt, iterations)
        self.key = key
        header = VaultFile(iterations: iterations, salt: salt, sealed: Data())
        entries = []
        try save()
        setTouchIDStored(false)
        state = .unlocked
        touch()
    }

    func unlock(master: String) async throws {
        let file = try VaultCrypto.decode(Data(contentsOf: url))
        let key = try await Self.derive(master, file.salt, file.iterations)
        finishUnlock(key: key, file: file, entries: try VaultCrypto.open(file, key: key))
    }

    func unlockWithTouchID() async throws {
        guard await Biometric.authenticate(reason: "Buka vault YanKey") else { throw VaultError.biometricFailed }
        guard let raw = KeyVault.load() else { setTouchIDStored(false); throw VaultError.biometricFailed }
        let file = try VaultCrypto.decode(Data(contentsOf: url))
        let key = SymmetricKey(data: raw)
        do {
            finishUnlock(key: key, file: file, entries: try VaultCrypto.open(file, key: key))
        } catch {
            setTouchIDStored(false)  // stored key is stale; fall back to master password
            throw error
        }
    }

    func changeMaster(current: String, new: String) async throws {
        guard let oldKey = key, let oldHeader = header else { return }
        let check = try await Self.derive(current, oldHeader.salt, oldHeader.iterations)
        guard check == oldKey else { throw VaultError.wrongCurrentPassword }
        let salt = VaultCrypto.randomSalt()
        let iterations = VaultCrypto.defaultIterations
        let newKey = try await Self.derive(new, salt, iterations)
        guard key != nil else { throw VaultError.biometricFailed }  // locked while deriving
        key = newKey
        header = VaultFile(iterations: iterations, salt: salt, sealed: Data())
        do { try save() } catch { key = oldKey; header = oldHeader; throw error }
        if touchIDEnabled { try? KeyVault.store(Self.raw(newKey)) }
        touch()
    }

    func setTouchID(_ on: Bool) async throws {
        if on {
            guard let key else { return }
            guard await Biometric.authenticate(reason: "Aktifkan Touch ID untuk YanKey") else { throw VaultError.biometricFailed }
            try KeyVault.store(Self.raw(key))
            touchIDEnabled = true
        } else {
            setTouchIDStored(false)
        }
    }

    func lock() {
        key = nil
        header = nil
        entries = []
        idleTimer?.invalidate()
        if state == .unlocked { state = .locked }
    }

    // MARK: entries

    func upsert(_ entry: Entry) throws {
        var e = entry
        e.updatedAt = Date()
        if let i = entries.firstIndex(where: { $0.id == e.id }) { entries[i] = e } else { entries.append(e) }
        try save()
        touch()
    }

    func delete(_ id: Entry.ID) throws {
        entries.removeAll { $0.id == id }
        try save()
        touch()
    }

    /// Adds entries not already present. Returns how many were added.
    func importEntries(_ new: [Entry]) throws -> Int {
        func sig(_ e: Entry) -> [String] { [e.title, e.username, e.password, e.url] }
        var seen = Set(entries.map(sig))
        let fresh = new.filter { seen.insert(sig($0)).inserted }
        guard !fresh.isEmpty else { return 0 }
        entries.append(contentsOf: fresh)
        try save()
        touch()
        return fresh.count
    }

    /// Call on any user activity to restart the auto-lock countdown.
    func touch() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idleLimit, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.lock() }
        }
    }

    // MARK: private

    private nonisolated static func derive(_ master: String, _ salt: Data, _ iterations: Int) async throws -> SymmetricKey {
        try await Task.detached { try VaultCrypto.deriveKey(password: master, salt: salt, iterations: iterations) }.value
    }

    private func finishUnlock(key: SymmetricKey, file: VaultFile, entries: [Entry]) {
        self.key = key
        header = file
        self.entries = entries
        state = .unlocked
        touch()
    }

    private func setTouchIDStored(_ on: Bool) {
        if !on { KeyVault.remove() }
        touchIDEnabled = on
    }

    private nonisolated static func raw(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    private func save() throws {
        guard let key, let header else { return }
        let file = try VaultCrypto.seal(entries, key: key, salt: header.salt, iterations: header.iterations)
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try VaultCrypto.encode(file).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func observeSystemLock() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.lock() } }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.lock() } }
    }
}

enum Clipboard {
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// Copies as concealed (skipped by clipboard managers) and clears after `seconds` if untouched.
    static func copy(_ text: String, clearAfter seconds: TimeInterval = 30) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        pb.setString("", forType: concealed)
        let count = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if pb.changeCount == count { pb.clearContents() }
        }
    }
}
