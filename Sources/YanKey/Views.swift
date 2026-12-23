import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject var store: VaultStore
    @EnvironmentObject var panel: PanelController

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: store.state == .unlocked ? "lock.open.fill" : "lock.fill").foregroundStyle(.tint)
                Text("YanKey").font(.headline)
                Spacer()
                Button { panel.hide() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Tutup (Esc)")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            switch store.state {
            case .noVault: PasswordGate(mode: .create)
            case .locked: PasswordGate(mode: .unlock)
            case .unlocked: EntriesView()
            }
        }
        .frame(width: 340, height: 480)
        .background(.regularMaterial)
    }
}

// MARK: - create / unlock

struct PasswordGate: View {
    enum Mode { case create, unlock }

    @EnvironmentObject var store: VaultStore
    @EnvironmentObject var panel: PanelController
    let mode: Mode
    @FocusState private var focused: Bool
    @State private var master = ""
    @State private var confirm = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "lock.shield.fill").font(.system(size: 40)).foregroundStyle(.tint)
            Text(mode == .create ? "Buat vault" : "YanKey terkunci").font(.headline)
            if mode == .create {
                Text("Master password tidak bisa dipulihkan. Lupa = data hilang.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            SecureField("Master password", text: $master).onSubmit(submit).focused($focused)
            if mode == .create {
                SecureField("Ulangi master password", text: $confirm).onSubmit(submit)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Button(action: submit) {
                if busy { ProgressView().controlSize(.small) } else { Text(mode == .create ? "Buat" : "Buka") }
            }
            .keyboardShortcut(.defaultAction).disabled(busy || master.isEmpty)
            if mode == .unlock && store.touchIDEnabled {
                Button { run { try await store.unlockWithTouchID() } } label: { Label("Touch ID", systemImage: "touchid") }
                    .disabled(busy)
            }
            Spacer()
            Button("Keluar") { NSApp.terminate(nil) }.buttonStyle(.link).font(.caption)
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
        .onAppear { focused = true }
        .onReceive(panel.$showCount) { _ in focused = true }
    }

    private func submit() {
        error = nil
        if mode == .create {
            guard master.count >= 8 else { error = "Minimal 8 karakter."; return }
            guard master == confirm else { error = "Password tidak sama."; return }
        }
        run {
            if mode == .create { try await store.create(master: master) } else { try await store.unlock(master: master) }
            master = ""; confirm = ""
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await action() } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - list

struct EntriesView: View {
    @EnvironmentObject var store: VaultStore
    @EnvironmentObject var panel: PanelController
    @AppStorage("typeMode") private var typeMode = false
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var editing: Entry?
    @State private var settings = false
    @State private var copied: String?

    private var filtered: [Entry] {
        let list = store.entries.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.username.localizedCaseInsensitiveContains(query)
                || $0.url.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        if let entry = editing {
            EditView(entry: entry, isNew: !store.entries.contains { $0.id == entry.id }) { editing = nil }
        } else if settings {
            SettingsView { settings = false }
        } else {
            VStack(spacing: 0) {
                TextField("Cari", text: $query).textFieldStyle(.roundedBorder).padding(10).focused($searchFocused)
                List(filtered) { e in row(e) }.listStyle(.plain)
                    .overlay { if store.entries.isEmpty { Text("Belum ada entry").foregroundStyle(.secondary) } }
                if let copied {
                    Text(copied).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.bottom, 6)
                }
                Divider()
                HStack {
                    Button { editing = Entry() } label: { Label("Tambah", systemImage: "plus") }
                    Spacer()
                    Button { settings = true } label: { Image(systemName: "gearshape") }.help("Pengaturan")
                    Button { store.lock() } label: { Image(systemName: "lock") }.help("Kunci")
                    Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help("Keluar")
                }
                .buttonStyle(.borderless).padding(10)
            }
            .onAppear { store.touch(); searchFocused = true }
            .onReceive(panel.$showCount) { _ in copied = nil; searchFocused = true }
        }
    }

    private func row(_ e: Entry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).fontWeight(.medium)
                if !e.username.isEmpty { Text(e.username).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            let verb = typeMode ? "Ketik" : "Salin"
            if !e.username.isEmpty {
                actionButton("person", "\(verb) username") { act("Username", copy: e.username, type: [.text(e.username)]) }
            }
            actionButton("key", "\(verb) password") { act("Password", copy: e.password, type: [.text(e.password)]) }
            if typeMode && !e.username.isEmpty {
                actionButton("arrow.right.to.line", "Ketik username, Tab, password") {
                    act("Password", copy: e.password, type: [.text(e.username), .tab, .text(e.password)])
                }
            }
            Button { editing = e } label: { Image(systemName: "pencil") }.help("Edit")
        }
        .buttonStyle(.borderless)
    }

    private func actionButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon) }.help(help)
    }

    /// Types into the app behind the panel in type mode; falls back to clipboard when not permitted.
    private func act(_ label: String, copy value: String, type parts: [Typer.Part]) {
        store.touch()
        if typeMode, panel.type(parts) { copied = nil; return }
        Clipboard.copy(value)
        copied = typeMode ? "\(label) disalin. Izinkan YanKey di Privacy > Accessibility untuk mengetik."
                          : "\(label) disalin. Tempel dengan ⌘V."
    }
}

// MARK: - edit

struct EditView: View {
    @EnvironmentObject var store: VaultStore
    @State var entry: Entry
    let isNew: Bool
    let done: () -> Void
    @State private var reveal = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isNew ? "Entry baru" : "Edit entry").font(.headline)
            TextField("Judul", text: $entry.title)
            TextField("Username / email", text: $entry.username)
            HStack {
                Group {
                    if reveal { TextField("Password", text: $entry.password) } else { SecureField("Password", text: $entry.password) }
                }
                Button { reveal.toggle() } label: { Image(systemName: reveal ? "eye.slash" : "eye") }.help("Tampilkan")
                Button { entry.password = PasswordGenerator.make(); reveal = true } label: { Image(systemName: "dice") }.help("Generate")
            }
            TextField("URL", text: $entry.url)
            Text("Catatan").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $entry.notes).font(.body).frame(minHeight: 60)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Spacer(minLength: 0)
            HStack {
                if !isNew {
                    Button("Hapus", role: .destructive) { run { try store.delete(entry.id) } }
                }
                Spacer()
                Button("Batal", action: done)
                Button("Simpan") { run { try store.upsert(entry) } }
                    .keyboardShortcut(.defaultAction).disabled(entry.title.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .onAppear { store.touch() }
    }

    private func run(_ action: () throws -> Void) {
        do { try action(); done() } catch { self.error = error.localizedDescription }
    }
}

// MARK: - settings

struct SettingsView: View {
    @EnvironmentObject var store: VaultStore
    let done: () -> Void
    @AppStorage("typeMode") private var typeMode = false
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var message: String?
    @State private var isError = false
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button(action: done) { Label("Kembali", systemImage: "chevron.left") }.buttonStyle(.borderless)
                    Spacer()
                    Text("Pengaturan").font(.headline)
                    Spacer()
                }

                GroupBox("Ganti master password") {
                    VStack(spacing: 8) {
                        SecureField("Password saat ini", text: $current)
                        SecureField("Password baru", text: $new)
                        SecureField("Ulangi password baru", text: $confirm)
                        Button("Ganti", action: changeMaster).disabled(busy || current.isEmpty || new.isEmpty)
                    }.textFieldStyle(.roundedBorder).padding(.top, 4)
                }

                GroupBox("Panel melayang") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hotkey ⌃⌥Space menampilkan atau menyembunyikan panel, juga di atas Chrome fullscreen.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("Isi dengan mengetik (bukan salin)", isOn: Binding(
                            get: { typeMode },
                            set: { on in
                                typeMode = on
                                if on && !Typer.trusted { Typer.requestTrust() }
                            }))
                        Text("Mengetik ke field yang sedang fokus. Butuh izin Accessibility di System Settings > Privacy & Security.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 4)
                }

                if Biometric.isAvailable {
                    Toggle("Buka dengan Touch ID", isOn: Binding(
                        get: { store.touchIDEnabled },
                        set: { on in Task { await report { try await store.setTouchID(on) } } }))
                    Text("Key vault disimpan di Keychain login. Touch ID hanya gerbang di dalam app.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                GroupBox("Import / Export CSV") {
                    HStack {
                        Button("Import…", action: importCSV)
                        Button("Export…", action: exportCSV)
                    }.padding(.top, 4)
                }

                if let message { Text(message).font(.caption).foregroundStyle(isError ? .red : .green) }
            }
            .padding(14)
        }
        .onAppear { store.touch() }
    }

    private func report(_ action: () async throws -> Void) async {
        do { try await action(); isError = false } catch { message = error.localizedDescription; isError = true }
    }

    private func changeMaster() {
        message = nil
        guard new.count >= 8 else { message = "Minimal 8 karakter."; isError = true; return }
        guard new == confirm else { message = "Password baru tidak sama."; isError = true; return }
        busy = true
        Task {
            await report {
                try await store.changeMaster(current: current, new: new)
                current = ""; new = ""; confirm = ""
                message = "Master password diganti."
            }
            busy = false
        }
    }

    private func importCSV() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let parsed = try CSV.entries(from: String(contentsOf: url, encoding: .utf8))
            let added = try store.importEntries(parsed)
            message = "\(added) entry diimpor, \(parsed.count - added) dilewati (duplikat)."
            isError = false
        } catch {
            message = error.localizedDescription
            isError = true
        }
    }

    private func exportCSV() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Export berisi password tanpa enkripsi"
        alert.informativeText = "Simpan di tempat aman dan hapus setelah dipakai."
        alert.addButton(withTitle: "Lanjut")
        alert.addButton(withTitle: "Batal")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "yankey-export.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(CSV.export(store.entries).utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            message = "\(store.entries.count) entry diekspor."
            isError = false
        } catch {
            message = error.localizedDescription
            isError = true
        }
    }
}
