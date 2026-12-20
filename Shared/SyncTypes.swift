import Foundation
import CryptoKit
import Security

struct LibraryIdentity: Codable, Equatable {
    let environment: String
    let accountID: String
    let libraryID: String
    let serverInstanceID: String
    var key: String {
        let fields = [environment, accountID, libraryID, serverInstanceID]
        return digest(Data(fields.map { "\($0.utf8.count):\($0)" }.joined().utf8))
    }
}

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

struct SyncIssue: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var key: String
    var reason: String
    var created: Double
    var operations: [Change]
    var remoteProject: Project?
    var remoteSession: FocusSession?
    var resolved: Double?
    var decision: String?
    var latest: Change? { operations.last }
}

struct SyncFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

extension Data.WritingOptions {
    static var privateLibrary: Self {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return .atomic
        #endif
    }
}

protocol DeviceSecrets {
    func read(_ key: String) throws -> String?
    func write(_ value: String, for key: String) throws
    func remove(_ key: String) throws
}

struct SecureDeviceSecrets: DeviceSecrets {
    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "studio.shijing") + ".pairing" + LibraryProfile.keychainDomain,
         kSecAttrAccount as String:key]
    }
    func read(_ key: String) throws -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data else { throw SyncFailure("设备钥匙串暂不可读（\(status)）") }
        return String(data: bytes, encoding: .utf8)
    }
    func write(_ value: String, for key: String) throws {
        let q = query(key)
        let attributes: [String:Any] = [kSecValueData as String:Data(value.utf8),
            kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(attributes) { _, v in v } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SyncFailure("设备凭据保存失败（\(status)）") }
    }
    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SyncFailure("设备钥匙串未能移除旧授权（\(status)）。")
        }
    }
}

#if ACCEPTANCE
// Isolated injected credentials for the headless simulator runtime, which has no keychain daemon.
struct AcceptanceSecrets: DeviceSecrets {
    var directory: URL
    func read(_ key: String) throws -> String? {
        let url = directory.appendingPathComponent(key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }
    func write(_ value: String, for key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent(key)
        try Data(value.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    func remove(_ key: String) throws {
        do { try FileManager.default.removeItem(at: directory.appendingPathComponent(key)) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }
    }
}
#endif

final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

struct ServerReply: Decodable {
    let identity: LibraryIdentity
    let serverTime: Double
    let ackID: String?
    let ackVersion: Int?
    let reason: String?
}
