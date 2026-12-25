import Foundation
import Security

public enum Validation {
    public static func feed(_ info: [String: Any]) -> URL? {
        guard let raw = info["SUFeedURL"] as? String, let url = URL(string: raw),
              raw.hasPrefix("https://"), !raw.contains(where: { $0.isWhitespace }),
              let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              host.contains("."), ![".local", ".invalid", ".test", ".example"].contains(where: host.hasSuffix),
              !["example.com", "example.org", "example.net"].contains(where: { host == $0 || host.hasSuffix("." + $0) }),
              url.user == nil, url.password == nil, url.fragment == nil, url.query == nil,
              !url.path.isEmpty, url.path != "/", (1...65535).contains(url.port ?? 443),
              let key = info["SUPublicEDKey"] as? String, let decoded = Data(base64Encoded: key), decoded.count == 32, decoded.contains(where: { $0 != 0 }) else { return nil }
        return url
    }

    public static func signature(at url: URL, id: String) -> Data? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures), nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let fields = info as? [String:Any],
              fields[kSecCodeInfoIdentifier as String] as? String == id else { return nil }
        return fields[kSecCodeInfoUnique as String] as? Data
    }
}
