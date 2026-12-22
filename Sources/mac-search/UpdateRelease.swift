import CryptoKit
import Foundation

struct AppVersion: Comparable, Sendable {
    private let parts: [Int]

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(fields.count) else { return nil }
        var values: [Int] = []
        for field in fields {
            guard let number = Int(field), number >= 0, String(number) == field else { return nil }
            values.append(number)
        }
        parts = values.count == 2 ? values + [0] : values
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

struct UpdateRelease: Sendable {
    static let repository = URL(string: "https://github.com/levin-staudt/mac-search/releases")!
    static let endpoint = URL(string: "https://api.github.com/repos/levin-staudt/mac-search/releases/latest")!
    static let archiveName = "Mac-Search.zip"
    let tag: String
    var version: String { String(tag.dropFirst()) }
    var notes: URL { Self.repository.appending(path: "tag/\(tag)") }

    func asset(_ name: String) -> URL {
        Self.repository.appending(path: "download/\(tag)/\(name)")
    }

    private struct Response: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    // Only accept stable numeric tags. Never follow URLs supplied in release metadata.
    static func newer(in data: Data, than installed: String) throws -> Self? {
        let info = try JSONDecoder().decode(Response.self, from: data)
        guard !info.draft, !info.prerelease, info.tag_name.first == "v",
              let candidate = AppVersion(String(info.tag_name.dropFirst())),
              let current = AppVersion(installed) else { throw UpdateError.metadata }
        guard candidate > current else { return nil }
        let names = Set(info.assets.map(\.name))
        guard names.contains(archiveName), names.contains(archiveName + ".sig") else {
            throw UpdateError.incomplete
        }
        return Self(tag: info.tag_name)
    }

    static func verify(_ data: Data, signature: Data, publicKey: Data) throws {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              key.isValidSignature(signature, for: data) else { throw UpdateError.signature }
    }
}

enum UpdateError: LocalizedError {
    case inUse, metadata, incomplete, signature, invalidApp, notWritable, request(Int), restart, rollback(String)

    var errorDescription: String? {
        switch self {
        case .inUse: "Beende zuerst die Deinstallation oder schließe die Dateiauswahl."
        case .metadata: "Die Versionsangaben von GitHub sind ungültig."
        case .incomplete: "Das signierte Update ist noch nicht vollständig auf GitHub verfügbar."
        case .signature: "Die Update-Signatur ist ungültig. Die App wurde nicht ersetzt."
        case .invalidApp: "Die geladene App passt nicht zur Version oder die Systemanforderungen sind nicht erfüllt."
        case .notWritable: "Mac Search kann hier nicht aktualisiert werden. Öffne eine beschreibbare Kopie im Ordner „Programme“."
        case .request(403), .request(429): "GitHub begrenzt die Anfragen. Versuche es später erneut."
        case .request(let status): "GitHub konnte das Update nicht liefern (HTTP \(status))."
        case .restart: "Der Neustart ist fehlgeschlagen. Die bisherige Version wurde wiederhergestellt."
        case .rollback(let path): "Die bisherige Version konnte nicht zurückgelegt werden. Du findest sie unter \(path)."
        }
    }
}
