#if os(macOS)
import Foundation
import CoreServices

// The stream and its context live for the lifetime of the menu bar app.
public final class Watcher {
    private init() {}
    public static let shared = Watcher()
    private var stream: FSEventStreamRef?
    private var roots = Set<String>()
    public var notify: ((Set<String>?) -> Void)?

    public func watch(_ paths: Set<String>, since: FSEventStreamEventId) -> Bool {
        if paths == roots && stream != nil { return true }
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        roots = paths
        guard !paths.isEmpty else { return false }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        guard let created = FSEventStreamCreate(nil, { _, _, count, raw, flags, _ in
            let names = raw.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            let watcher = Watcher.shared
            var touched = Set<String>()
            for i in 0..<count {
                if flags[i] & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged) != 0 {
                    watcher.notify?(nil)
                    return
                }
                let path = String(cString: names[i])
                for root in watcher.roots where path == root || path.hasPrefix(root + "/") || root.hasPrefix(path + "/") {
                    touched.insert(root)
                }
            }
            if !touched.isEmpty { watcher.notify?(touched) }
        }, nil, Array(paths) as CFArray, since, 1, UInt32(flags)) else { return false }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }
}

#endif
