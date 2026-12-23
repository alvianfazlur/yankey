import CryptoKit
import Foundation
import Testing
@testable import YanKey

@Suite struct VaultCryptoTests {
    let iterations = 10_000
    let sample = [Entry(title: "GitHub", username: "me", password: "s3cret!", url: "https://github.com", notes: "n")]

    private func sealed() throws -> (VaultFile, SymmetricKey, Data) {
        let salt = VaultCrypto.randomSalt()
        let key = try VaultCrypto.deriveKey(password: "master", salt: salt, iterations: iterations)
        return (try VaultCrypto.seal(sample, key: key, salt: salt, iterations: iterations), key, salt)
    }

    @Test func roundTrip() throws {
        let (file, key, _) = try sealed()
        let decoded = try VaultCrypto.decode(VaultCrypto.encode(file))
        #expect(try VaultCrypto.open(decoded, key: key).map(\.password) == ["s3cret!"])
    }

    @Test func fileHasNoPlaintext() throws {
        let (file, _, _) = try sealed()
        let text = String(decoding: try VaultCrypto.encode(file), as: UTF8.self)
        #expect(!text.contains("s3cret"))
        #expect(!text.contains("GitHub"))
    }

    @Test func wrongPasswordFails() throws {
        let (file, _, salt) = try sealed()
        let bad = try VaultCrypto.deriveKey(password: "wrong", salt: salt, iterations: iterations)
        #expect(throws: VaultError.self) { try VaultCrypto.open(file, key: bad) }
    }

    @Test func tamperedHeaderFails() throws {
        var (file, key, _) = try sealed()
        file.iterations += 1
        #expect(throws: VaultError.self) { try VaultCrypto.open(file, key: key) }
    }

    @Test func nonceFreshPerSeal() throws {
        let (a, key, salt) = try sealed()
        let b = try VaultCrypto.seal(sample, key: key, salt: salt, iterations: iterations)
        #expect(a.sealed != b.sealed)
    }

    @Test func decodeRejectsBadIterations() {
        let json = #"{"version":1,"iterations":1,"salt":"AAAA","sealed":"AAAA"}"#
        #expect(throws: VaultError.self) { try VaultCrypto.decode(Data(json.utf8)) }
    }

    @Test func generatorHasAllClasses() {
        let pw = PasswordGenerator.make(length: 20)
        #expect(pw.count == 20)
        #expect(pw.contains { $0.isLowercase } && pw.contains { $0.isUppercase } && pw.contains { $0.isNumber })
    }
}

@Suite struct CSVTests {
    @Test func roundTripWithSpecialCharacters() throws {
        let e = Entry(title: "A, \"B\"", username: "u", password: "p\nq", url: "https://x", notes: "line1\r\nline2")
        let back = try CSV.entries(from: CSV.export([e]))
        #expect(back.count == 1)
        #expect(back[0].title == e.title)
        #expect(back[0].password == "p\nq")
        #expect(back[0].notes == "line1\r\nline2")
    }

    @Test func importsBitwardenStyleHeader() throws {
        let csv = "folder,name,login_uri,login_username,login_password,notes\n,Site,https://s.com,bob,pw1,hi\n"
        let e = try CSV.entries(from: csv)
        #expect(e.count == 1)
        #expect(e[0].title == "Site" && e[0].username == "bob" && e[0].password == "pw1" && e[0].url == "https://s.com")
    }

    @Test func importsChromeStyleWithBOM() throws {
        let csv = "\u{FEFF}name,url,username,password,note\nGH,https://github.com,me,pw,\n"
        let e = try CSV.entries(from: csv)
        #expect(e.first?.title == "GH" && e.first?.password == "pw")
    }

    @Test func rejectsUnknownColumns() {
        #expect(throws: VaultError.self) { try CSV.entries(from: "foo,bar\n1,2\n") }
    }
}
