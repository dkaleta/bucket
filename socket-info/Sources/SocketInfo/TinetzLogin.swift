import Foundation
import Security
import CryptoKit
import BigInt

struct TinetzLogin: Codable, Sendable {
    let email: String
    let password: String
    let link: MeterLink
    var seriesID: String?
    var revision = UUID()
}

/// The only persistent copy of a login. One atomic item keeps meter selection and credentials together.
enum TinetzKeychain {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.socketinfo.tinetz",
         kSecAttrAccount: "netzkundenportal.tinetz.at", kSecAttrSynchronizable: true,
         kSecUseDataProtectionKeychain: true]
    }

    private static func failure(_ status: OSStatus) -> DiagnosticError {
        DiagnosticError("Keychain unavailable (\(status)). Unlock this device and try again.")
    }

    static func read() throws -> TinetzLogin? {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw failure(status) }
        guard let login = try? JSONDecoder().decode(TinetzLogin.self, from: data) else {
            throw DiagnosticError("Unreadable TINETZ login. Sign in to replace it.")
        }
        return login
    }

    static func save(_ login: TinetzLogin) throws {
        let data = try JSONEncoder().encode(login)
        let changes: [CFString: Any] = [kSecValueData: data, kSecAttrLabel: "Energy · TINETZ",
                                        kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked]
        var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(changes) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw failure(status) }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }
}

/// Cognito USER_SRP_AUTH. RFC 3526 group 15 with Cognito's signed-byte padding and HKDF.
struct TinetzSRP: Sendable {
    private static let modulus = BigUInt("""
    FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD1
    29024E088A67CC74020BBEA63B139B22514A08798E3404DD
    EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245
    E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED
    EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3D
    C2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F
    83655D23DCA3AD961C62F356208552BB9ED529077096966D
    670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B
    E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9
    DE2BCBF6955817183995497CEA956AE515D2261898FA0510
    15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64
    ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7
    ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6B
    F12FFA06D98A0864D87602733EC86A64521F2B18177B200C
    BBE117577A615D6C770988C0BAD946E208E24FA074E5AB31
    43DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF
    """.replacingOccurrences(of: "\n", with: ""), radix: 16)!
    private let secret: BigUInt
    private let publicKey: BigUInt
    var publicHex: String { String(publicKey, radix: 16) }

    init(random: Data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) {
        secret = BigUInt(random)
        publicKey = BigUInt(2).power(secret, modulus: Self.modulus)
    }

    private func padded(_ n: BigUInt) -> Data {
        let bytes = n.serialize()
        return (bytes.first ?? 128) >= 128 ? Data([0]) + bytes : bytes
    }

    private func hash(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    func proof(_ params: [String: String], pool: String, password: String, now: Date = .now) throws -> [String: String] {
        let invalid = DiagnosticError("TINETZ returned an invalid sign-in challenge.")
        let n = Self.modulus
        guard let user = params["USER_ID_FOR_SRP"], !user.isEmpty,
              let hex = params["SRP_B"], hex.count <= 770, let b = BigUInt(hex, radix: 16), b > 0, b < n,
              let saltHex = params["SALT"], saltHex.count <= 128, let salt = BigUInt(saltHex, radix: 16),
              let block = params["SECRET_BLOCK"], let bytes = Data(base64Encoded: block), !bytes.isEmpty else { throw invalid }
        let u = BigUInt(hash(padded(publicKey) + padded(b)))
        let k = BigUInt(hash(padded(n) + padded(2)))
        let identity = Data((pool + user).utf8)
        let x = BigUInt(hash(padded(salt) + hash(identity + Data((":" + password).utf8))))
        let base = (b + n - (k * BigUInt(2).power(x, modulus: n)) % n) % n
        guard !u.isZero, !base.isZero else { throw invalid }
        let shared = base.power(secret + u * x, modulus: n)
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: padded(shared)),
                                         salt: padded(u), info: Data("Caldera Derived Key".utf8), outputByteCount: 16)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE MMM d HH:mm:ss 'UTC' yyyy"
        let stamp = formatter.string(from: now)
        let signature = HMAC<SHA256>.authenticationCode(for: identity + bytes + Data(stamp.utf8), using: key)
        return ["USERNAME": user, "PASSWORD_CLAIM_SECRET_BLOCK": block, "TIMESTAMP": stamp,
                "PASSWORD_CLAIM_SIGNATURE": Data(signature).base64EncodedString()]
    }
}
