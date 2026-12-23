import CommonCrypto
import CryptoKit
import Foundation

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var username = ""
    var password = ""
    var url = ""
    var notes = ""
    var updatedAt = Date()
}

/// On-disk envelope. Header fields are bound to the ciphertext as AEAD associated data,
/// so tampering with iterations or salt makes decryption fail.
struct VaultFile: Codable {
    var version = 1
    var iterations: Int
    var salt: Data
    var sealed: Data
}

enum VaultError: LocalizedError {
    case wrongPasswordOrCorrupt
    case unsupportedFile
    case kdfFailed
    case wrongCurrentPassword
    case biometricFailed
    case unrecognizedCSV

    var errorDescription: String? {
        switch self {
        case .wrongCurrentPassword: return "Password saat ini salah."
        case .biometricFailed: return "Touch ID gagal atau dibatalkan."
        case .unrecognizedCSV: return "CSV tidak dikenali: kolom judul atau password tidak ditemukan."
        case .wrongPasswordOrCorrupt: return "Master password salah atau file vault rusak."
        case .unsupportedFile: return "Format file vault tidak didukung."
        case .kdfFailed: return "Gagal menurunkan key."
        }
    }
}

enum VaultCrypto {
    static let defaultIterations = 600_000
    static let iterationRange = 10_000...5_000_000

    static func randomSalt() -> Data {
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        return salt
    }

    /// PBKDF2-HMAC-SHA256 -> 256-bit key.
    static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let pwd = Array(password.precomposedStringWithCompatibilityMapping.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = pwd.withUnsafeBufferPointer { p in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    p.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: Int8.self) },
                    pwd.count,
                    s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived, derived.count)
            }
        }
        guard status == kCCSuccess else { throw VaultError.kdfFailed }
        defer { for i in derived.indices { derived[i] = 0 } }
        return SymmetricKey(data: derived)
    }

    private static func aad(version: Int, iterations: Int, salt: Data) -> Data {
        var d = Data("yankey".utf8)
        d.append(UInt8(version))
        withUnsafeBytes(of: UInt32(iterations).bigEndian) { d.append(contentsOf: $0) }
        d.append(salt)
        return d
    }

    static func seal(_ entries: [Entry], key: SymmetricKey, salt: Data, iterations: Int) throws -> VaultFile {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let plain = try enc.encode(entries)
        let box = try ChaChaPoly.seal(plain, using: key, authenticating: aad(version: 1, iterations: iterations, salt: salt))
        return VaultFile(iterations: iterations, salt: salt, sealed: box.combined)
    }

    static func open(_ file: VaultFile, key: SymmetricKey) throws -> [Entry] {
        do {
            let box = try ChaChaPoly.SealedBox(combined: file.sealed)
            let plain = try ChaChaPoly.open(box, using: key,
                                            authenticating: aad(version: file.version, iterations: file.iterations, salt: file.salt))
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            return try dec.decode([Entry].self, from: plain)
        } catch {
            throw VaultError.wrongPasswordOrCorrupt
        }
    }

    static func encode(_ file: VaultFile) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(file)
    }

    static func decode(_ data: Data) throws -> VaultFile {
        guard let file = try? JSONDecoder().decode(VaultFile.self, from: data),
              file.version == 1, iterationRange.contains(file.iterations) else {
            throw VaultError.unsupportedFile
        }
        return file
    }
}

enum PasswordGenerator {
    private static let classes = [
        Array("abcdefghijkmnopqrstuvwxyz"),
        Array("ABCDEFGHJKLMNPQRSTUVWXYZ"),
        Array("23456789"),
        Array("!@#$%^&*-_=+?"),
    ]

    static func make(length: Int = 20) -> String {
        let all = classes.flatMap { $0 }
        while true {
            let pw = String((0..<max(length, 8)).map { _ in all.randomElement()! })
            if classes.allSatisfy({ c in pw.contains(where: c.contains) }) { return pw }
        }
    }
}
