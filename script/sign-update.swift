import CryptoKit
import Foundation
import Security

// Run from the repository root. The private key never leaves the signing Mac.
let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "de.levin.MacSearch.release-signing",
    kSecAttrAccount as String: "Ed25519"
]

func key(create: Bool) throws -> Curve25519.Signing.PrivateKey {
    var result: CFTypeRef?
    var lookup = query
    lookup[kSecReturnData as String] = true
    let status = SecItemCopyMatching(lookup as CFDictionary, &result)
    if status == errSecSuccess, let bytes = result as? Data {
        return try Curve25519.Signing.PrivateKey(rawRepresentation: bytes)
    }
    guard create, status == errSecItemNotFound else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    let generated = Curve25519.Signing.PrivateKey()
    var item = query
    item[kSecValueData as String] = generated.rawRepresentation
    item[kSecAttrLabel as String] = "Mac Search – Update-Signatur"
    let added = SecItemAdd(item as CFDictionary, nil)
    guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
    return generated
}

do {
    let setup = CommandLine.arguments.dropFirst() == ["--setup"]
    let signer = try key(create: setup)
    let publicKey = signer.publicKey.rawRepresentation.base64EncodedString()
    if setup {
        print(publicKey)
    } else {
        let pinned = try String(contentsOfFile: "Resources/UpdatePublicKey.txt", encoding: .utf8)
        guard pinned.trimmingCharacters(in: .whitespacesAndNewlines) == publicKey else {
            print("Der Schlüssel passt nicht zum öffentlichen Update-Schlüssel.")
            exit(1)
        }
        let archive = URL(fileURLWithPath: "dist/Mac-Search.zip")
        let data = try Data(contentsOf: archive)
        let signature = try signer.signature(for: data)
        try signature.write(to: archive.appendingPathExtension("sig"), options: .atomic)
        print("Update signiert: Mac-Search.zip.sig")
    }
} catch {
    print("Signieren fehlgeschlagen: \(error.localizedDescription)")
    exit(1)
}
