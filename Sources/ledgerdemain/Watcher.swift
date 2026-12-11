#if canImport(CoreServices)
import CoreServices
import Foundation

/// Calls `onChange` when a `ledger.md` directly inside a repo folder under
/// one of `roots` is created, changed, renamed or deleted. Uses one
/// FSEvents stream, which follows paths rather than open files, so atomic
/// saves and new repos are seen. Events are coalesced for `latency`
/// seconds.
final class LedgerWatcher {
    private var stream: FSEventStreamRef?
    private let roots: [String]
    private let onChange: () -> Void

    init(roots: [String], latency: TimeInterval = 2, queue: DispatchQueue, onChange: @escaping () -> Void) {
        self.roots = roots.map { ($0 as NSString).resolvingSymlinksInPath }
        self.onChange = onChange
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<LedgerWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            if list.prefix(count).contains(where: watcher.isLedger) { watcher.onChange() }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        stream = FSEventStreamCreate(nil, callback, &context, self.roots as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        if let stream {
            FSEventStreamSetDispatchQueue(stream, queue)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    /// True for `<root>/<repo>/ledger.md`.
    private func isLedger(_ path: String) -> Bool {
        guard (path as NSString).lastPathComponent == "ledger.md" else { return false }
        let repo = (path as NSString).deletingLastPathComponent
        let root = (repo as NSString).deletingLastPathComponent
        return roots.contains(root)
    }
}
#endif
