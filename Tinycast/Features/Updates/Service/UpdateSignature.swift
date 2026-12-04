import CryptoKit
import Foundation

/// Tinycast's own release keys (Ed25519 + optional hybrid post-quantum ML-DSA-65):
/// the trust that survives a change of signing identity.
enum UpdateSignature {
    private static let publicKeyInfoKey = "TinycastUpdatePublicKey"
    private static let pqPublicKeyInfoKey = "TinycastUpdatePQPublicKey"

    static func isSigned(_ archive: URL, by signature: Data) -> Bool {
        guard let key = bundledKey,
            let data = try? Data(contentsOf: archive, options: .mappedIfSafe)
        else { return false }
        return isSigned(data, by: signature, key: key, pqKey: bundledPQKey)
    }

    static func isSigned(
        _ data: Data,
        by signature: Data,
        key: Curve25519.Signing.PublicKey,
        pqKey: MLDSA65.PublicKey? = nil
    ) -> Bool {
        guard let text = String(bytes: signature, encoding: .utf8) else { return false }
        let parsed = parseSignatures(text)
        guard let edRaw = parsed.ed25519, key.isValidSignature(edRaw, for: data) else {
            return false
        }
        if let pqKey {
            guard let pqRaw = parsed.mldsa65 else { return false }
            return pqKey.isValidSignature(pqRaw, for: data)
        }
        return true
    }

    private static func parseSignatures(_ text: String) -> (ed25519: Data?, mldsa65: Data?) {
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return (nil, nil) }

        if lines.count == 1, !lines[0].contains(":") {
            return (Data(base64Encoded: lines[0]), nil)
        }

        var ed25519: Data?
        var mldsa65: Data?
        for line in lines {
            if let rest = line.split(separator: ":", maxSplits: 1).dropFirst().first {
                let value = String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
                if line.hasPrefix("ed25519:") {
                    ed25519 = Data(base64Encoded: value)
                } else if line.hasPrefix("mldsa65:") {
                    mldsa65 = Data(base64Encoded: value)
                }
            }
        }
        return (ed25519, mldsa65)
    }

    private static var bundledKey: Curve25519.Signing.PublicKey? {
        guard let encoded = Bundle.main.object(forInfoDictionaryKey: publicKeyInfoKey) as? String,
            let raw = Data(base64Encoded: encoded)
        else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    private static var bundledPQKey: MLDSA65.PublicKey? {
        guard let encoded = Bundle.main.object(forInfoDictionaryKey: pqPublicKeyInfoKey) as? String,
            !encoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let raw = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return try? MLDSA65.PublicKey(rawRepresentation: raw)
    }
}
