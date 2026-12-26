import Foundation
import Security
import CryptoKit
import WebKit

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum AccessError: Error { case pairing, rejected, offline, hardware, storage, expired }

// Only the public key leaves this phone. A wrapped Secure Enclave key cannot be used on another device.
final class DeviceAccess {
    typealias Key = SecureEnclave.P256.Signing.PrivateKey
    private let client: URLSession
    private let origin: URL
    init(_ url: URL) {
        origin = url
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        client = URLSession(configuration: cfg, delegate: NoRedirect(), delegateQueue: nil)
    }
    private func loadKey() throws -> Key {
        guard SecureEnclave.isAvailable else { throw AccessError.hardware }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "HermesMobile.device.v21", kSecAttrAccount as String: origin.absoluteString]
        var lookup = query
        lookup[kSecReturnData as String] = true
        var data: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &data)
        if status == errSecSuccess, let raw = data as? Data { return try Key(dataRepresentation: raw) }
        guard status == errSecItemNotFound else { throw AccessError.storage }
        guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .privateKeyUsage, nil) else { throw AccessError.hardware }
        let key = try Key(accessControl: acl)
        var record = query
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        record[kSecValueData as String] = key.dataRepresentation
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw AccessError.storage }
        return key
    }
    private func post(_ path: String, _ fields: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: origin.appendingPathComponent(path))
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONEncoder().encode(fields)
        let (data,response) = try await client.data(for: r)
        guard let http = response as? HTTPURLResponse, http.url == r.url else { throw AccessError.offline }
        switch http.statusCode {
        case 200: return (data,http)
        case 401: throw AccessError.pairing
        case 403,429: throw AccessError.rejected
        default: throw AccessError.offline
        }
    }
    func authorize(code: String) async throws -> HTTPCookie {
        let key: Key
        do { key = try loadKey() } catch let error as AccessError { throw error } catch { throw AccessError.hardware }
        let (data,_) = try await post("_device/challenge", [:])
        guard let nonce = try JSONDecoder().decode([String:String].self,from:data)["nonce"], nonce.count == 43 else { throw AccessError.offline }
        let proof = Data("HM21\n\(origin.absoluteString)\n\(nonce)\n\(code)".utf8)
        let sig = try key.signature(for: proof).derRepresentation.base64EncodedString()
        let (_,http) = try await post("_device/open", ["nonce":nonce, "code":code, "key":key.publicKey.x963Representation.base64EncodedString(), "signature":sig])
        guard let field = http.value(forHTTPHeaderField:"Set-Cookie"),
              let cookie = HTTPCookie.cookies(withResponseHeaderFields:["Set-Cookie":field], for:origin).first,
              cookie.name == "__Host-HM21", cookie.isSecure, cookie.isHTTPOnly, cookie.path == "/", cookie.domain == origin.host else { throw AccessError.expired }
        return cookie
    }
}
