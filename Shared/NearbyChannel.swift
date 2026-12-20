import Foundation
import Network
import Security
import CryptoKit
import CommonCrypto

/// The short code authenticates only one short-lived invitation. A fresh
/// key agreement inside that channel yields the key for subsequent sessions.
struct NearbyPair: Codable, Equatable {
    let library: String
    let id: String
    var key: String { "nearby-v1-" + id }
    var service: String { "fg-link-" + id }
}

enum NearbySecurity {
    static let service = "_shijing._tcp"
    static let invitation = "fg-join-"
    static let suite = tls_ciphersuite_t(rawValue: 0x00a8)! // TLS_PSK_WITH_AES_128_GCM_SHA256

    static func isCode(_ text: String) -> Bool {
        text.utf8.count == 6 && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func invitationKey(code: String, name: String) throws -> Data {
        guard isCode(code), name.hasPrefix(invitation), name.utf8.count <= 63 else {
            throw SyncFailure("请输入相同的六位数字。")
        }
        let salt = Array(("focus-garden-invite-v1/" + name).utf8)
        var result = [UInt8](repeating: 0, count: 32)
        let status = code.withCString { pass in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass, 6, salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 310_000, &result, 32)
        }
        guard status == kCCSuccess else { throw SyncFailure("无法创建连接。") }
        return Data(result)
    }

    static func parameters(key: Data) -> NWParameters {
        let options = NWProtocolTLS.Options()
        let tls = options.securityProtocolOptions
        let identity = Data("focus-garden-v1".utf8)
        let psk = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let label = identity.withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls, psk as __DispatchData, label as __DispatchData)
        sec_protocol_options_set_min_tls_protocol_version(tls, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(tls, .TLSv12)
        sec_protocol_options_append_tls_ciphersuite(tls, suite)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 4
        tcp.keepaliveCount = 3
        let params = NWParameters(tls: options, tcp: tcp)
        params.includePeerToPeer = false
        params.prohibitedInterfaceTypes = [.cellular, .other]
        return params
    }

    static func validate(_ connection: NWConnection) -> Bool {
        guard let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return false }
        return sec_protocol_metadata_get_negotiated_tls_ciphersuite(metadata.securityProtocolMetadata) == suite
    }

    static func linkKey(_ local: Curve25519.KeyAgreement.PrivateKey, peer: Data, name: String) throws -> Data {
        let secret = try local.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: peer))
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(name.utf8),
            sharedInfo: Data("focus-garden-resume-v1".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
    }
}

/// Single-reader transport. Frames before authorization are limited to the
/// public key exchange, never a snapshot or a file.
@MainActor final class NearbyChannel {
    let connection: NWConnection
    init(_ connection: NWConnection) { self.connection = connection }

    func send(_ bytes: Data) async throws {
        guard !bytes.isEmpty, bytes.count <= 32 * 1024 * 1024 else { throw SyncFailure("同步数据超出单次传输限制。") }
        var count = UInt32(bytes.count).bigEndian
        let frame = withUnsafeBytes(of: &count) { Data($0) } + bytes
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    private func read(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { bytes, _, _, error in
                if let bytes, bytes.count == count { done.resume(returning: bytes) }
                else { done.resume(throwing: error ?? NWError.posix(.ECONNRESET)) }
            }
        }
    }

    func receive(limit: Int) async throws -> Data {
        let header = try await read(4)
        let length = header.reduce(0) { ($0 << 8) | Int($1) }
        guard (1...limit).contains(length) else { throw SyncFailure("同步消息长度异常。") }
        return try await read(length)
    }
}
