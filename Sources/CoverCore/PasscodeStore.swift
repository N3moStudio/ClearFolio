import CryptoKit
import Foundation
#if canImport(Security)
import Security
#endif

public protocol SecretStorage {
    func read(account: String) -> Data?
    func write(_ data: Data, account: String) -> Bool
    func delete(account: String)
}

#if canImport(Security)
public final class KeychainSecretStorage: SecretStorage {
    private let service: String

    public init(service: String = "com.clearfolio.cover.auth") {
        self.service = service
    }

    public func read(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    public func write(_ data: Data, account: String) -> Bool {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
#endif

public enum PasscodeError: Error, Equatable {
    case tooShort(minimumLength: Int)
    case mismatch
    case storageFailed
}

/// Stores and verifies a salted SHA-256 passcode record (no plaintext persisted).
public final class PasscodeStore {
    private struct Record: Codable {
        let salt: Data
        let digest: Data
        let rounds: Int
    }

    private let storage: SecretStorage
    private let account = "passcode_record_v1"
    private let rounds = 12_000
    public let minimumLength = 4

    #if canImport(Security)
    public convenience init(service: String = "com.clearfolio.cover.auth") {
        self.init(storage: KeychainSecretStorage(service: service))
    }
    #endif

    public init(storage: SecretStorage) {
        self.storage = storage
    }

    public var hasPasscode: Bool {
        loadRecord() != nil
    }

    public func setPasscode(_ passcode: String, confirm: String? = nil) throws {
        let trimmed = passcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumLength else {
            throw PasscodeError.tooShort(minimumLength: minimumLength)
        }
        if let confirm, trimmed != confirm.trimmingCharacters(in: .whitespacesAndNewlines) {
            throw PasscodeError.mismatch
        }

        let salt = makeRandomSalt(length: 16)
        let digest = deriveDigest(passcode: trimmed, salt: salt, rounds: rounds)
        let record = Record(salt: salt, digest: digest, rounds: rounds)
        guard let encoded = try? JSONEncoder().encode(record),
              storage.write(encoded, account: account) else {
            throw PasscodeError.storageFailed
        }
    }

    public func verify(_ candidate: String) -> Bool {
        guard let record = loadRecord() else { return false }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = deriveDigest(passcode: trimmed, salt: record.salt, rounds: record.rounds)
        return constantTimeEqual(expected, record.digest)
    }

    public func clearPasscode() {
        storage.delete(account: account)
    }

    private func loadRecord() -> Record? {
        guard let data = storage.read(account: account) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private func makeRandomSalt(length: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: length)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
        #if canImport(Security)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        #endif
        return Data(bytes)
    }

    private func deriveDigest(passcode: String, salt: Data, rounds: Int) -> Data {
        var hash = Data()
        hash.append(salt)
        hash.append(Data(passcode.utf8))
        var current = Data(SHA256.hash(data: hash))
        for _ in 0..<max(1, rounds) {
            var next = Data()
            next.append(current)
            next.append(salt)
            current = Data(SHA256.hash(data: next))
        }
        return current
    }

    private func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for index in 0..<lhs.count {
            diff |= lhs[index] ^ rhs[index]
        }
        return diff == 0
    }
}
