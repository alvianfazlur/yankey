import Foundation

/// Minimal RFC 4180 CSV for import/export. Understands common Bitwarden/Chrome/1Password headers.
enum CSV {
    static let header = ["title", "username", "password", "url", "notes"]

    private static let aliases: [String: [String]] = [
        "title": ["title", "name", "account", "site"],
        "username": ["username", "login_username", "user", "login", "email"],
        "password": ["password", "login_password", "pass"],
        "url": ["url", "login_uri", "website", "uri", "web site"],
        "notes": ["notes", "note", "extra", "comments"],
    ]

    static func parse(_ input: String) -> [[String]] {
        var text = input
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var rows = [[String]](), row = [String](), field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n", "\r": row.append(field); field = ""; rows.append(row); row = []
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { $0 != [""] }
    }

    static func encode(_ rows: [[String]]) -> String {
        func quote(_ f: String) -> String {
            f.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
                ? "\"" + f.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : f
        }
        return rows.map { $0.map(quote).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func export(_ entries: [Entry]) -> String {
        encode([header] + entries.map { [$0.title, $0.username, $0.password, $0.url, $0.notes] })
    }

    static func entries(from text: String) throws -> [Entry] {
        let rows = parse(text)
        guard let head = rows.first else { throw VaultError.unrecognizedCSV }
        let names = head.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        func column(_ key: String) -> Int? { names.firstIndex { aliases[key]!.contains($0) } }
        let cols = Dictionary(uniqueKeysWithValues: header.compactMap { k in column(k).map { (k, $0) } })
        guard cols["password"] != nil || cols["title"] != nil else { throw VaultError.unrecognizedCSV }

        return rows.dropFirst().compactMap { r in
            func value(_ key: String) -> String { cols[key].flatMap { $0 < r.count ? r[$0] : nil } ?? "" }
            var e = Entry(title: value("title"), username: value("username"), password: value("password"),
                          url: value("url"), notes: value("notes"))
            if e.title.isEmpty { e.title = !e.url.isEmpty ? e.url : e.username }
            return e.title.isEmpty && e.password.isEmpty ? nil : e
        }
    }
}
