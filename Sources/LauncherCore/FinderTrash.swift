import AppKit
import Carbon

enum FinderTrash {
    enum Failure: LocalizedError {
        case accessDenied, cancelled, incomplete

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                "Erlaube Mac Search unter „Datenschutz & Sicherheit → Automation“ den Zugriff auf den Finder."
            case .cancelled: "Der Vorgang wurde abgebrochen."
            case .incomplete: "Der Finder hat das Verschieben nicht bestätigt. Prüfe den App-Ordner und den Papierkorb."
            }
        }
    }

    // Finder's 'core'/'delo' command moves an item to the Trash. Use a file
    // reference, never a script or the Finder's current selection.
    static func move(_ url: URL) throws {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEDelete),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder"),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        guard let ref = (url as NSURL).fileReferenceURL() else {
            throw Failure.incomplete
        }
        event.setParam(NSAppleEventDescriptor(fileURL: ref), forKeyword: keyDirectObject)
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 120)
        } catch {
            throw failure(for: (error as NSError).code)
        }
        if let code = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, code != 0 {
            throw failure(for: Int(code))
        }
        // Never start processing related data on a missing or ambiguous reply.
        var info = stat()
        guard reply.paramDescriptor(forKeyword: keyDirectObject) != nil,
              lstat(url.path, &info) == -1, errno == ENOENT else { throw Failure.incomplete }
    }

    static func failure(for code: Int) -> Failure {
        switch code {
        case Int(errAEEventNotPermitted), Int(errAEEventWouldRequireUserConsent): .accessDenied
        case Int(userCanceledErr): .cancelled
        default: .incomplete
        }
    }
}
