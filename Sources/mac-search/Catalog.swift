import CoreServices
import Foundation
import LauncherCore

@MainActor
final class Catalog {
    private var stream: FSEventStreamRef?
    private var scan: Task<Void, Never>?
    private var snapshot: CatalogSnapshot?
    private var pendingFullScan: Bool?
    var onChange: ([Application], Bool) -> Void = { _, _ in }

    func start() {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let flags = UnsafeBufferPointer(start: flags, count: count)
            let full = flags.contains { $0 & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
            let directories = Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
            guard full || directories.contains(where: {
                guard let path = $0 as? String else { return true }
                return CatalogSnapshot.affectsCatalog(path)
            }) else { return }
            MainActor.assumeIsolated {
                Unmanaged<Catalog>.fromOpaque(info).takeUnretainedValue().refresh(full: full)
            }
        }
        let paths = AppIndex.installationDirectories.map(\.path) as CFArray
        stream = FSEventStreamCreate(nil, callback, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                     1.0, FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
        refresh()
    }

    func stop() {
        scan?.cancel()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    func refresh(full: Bool = true) {
        guard scan == nil else {
            // Coalesce bursts without losing a manual refresh or a dropped-event recovery.
            pendingFullScan = full || pendingFullScan == true
            return
        }
        let ownID = Bundle.main.bundleIdentifier
        let previous = full ? nil : snapshot
        scan = Task {
            let updated = await Task.detached(priority: .userInitiated) {
                CatalogSnapshot(excluding: ownID, reusingSystemFrom: previous)
            }.value
            guard !Task.isCancelled else { return }
            snapshot = updated
            onChange(updated.apps, full)
            scan = nil
            if let pending = pendingFullScan {
                pendingFullScan = nil
                refresh(full: pending)
            }
        }
    }
}
