#if os(macOS)
import SwiftUI
import CoreServices
import Storage

// The stream and its context live for the lifetime of the menu bar app.
private final class Watcher {
    static let shared = Watcher()
    private var stream: FSEventStreamRef?
    private var roots = Set<String>()
    var notify: ((Set<String>?) -> Void)?

    func watch(_ paths: Set<String>, since: FSEventStreamEventId) -> Bool {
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

@MainActor
final class Inventory: ObservableObject {
    @Published var reports: [Family: Report] = [:]
    @Published var scanning = false
    @Published var revision = 0
    @Published var watching = false
    private let index = StorageIndex()
    private var dirty = Set<String>()
    private var full = true
    private var pending = false
    private var visible = 0
    private var scheduled: Task<Void, Never>?
    private var last = Date.distantPast

    init() {
        Watcher.shared.notify = { [weak self] paths in
            guard let self else { return }
            if let paths { dirty.formUnion(paths) } else { full = true }
            schedule()
        }
        Task { [weak self] in
            self?.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1800))
                self?.refresh(force: true)
            }
        }
    }

    func appear() {
        visible += 1
        refresh()
    }

    func disappear() { visible = max(0, visible - 1) }

    private func schedule() {
        guard visible > 0, scheduled == nil, !scanning else { return }
        let delay = watching ? max(5, 15 - Date().timeIntervalSince(last)) : 15
        scheduled = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.scheduled = nil
            if let self, self.visible > 0 { self.refresh() }
        }
    }

    func refresh(force: Bool = false) {
        full = full || force || !watching
        if scanning { pending = true; return }
        scheduled?.cancel()
        scheduled = nil
        scanning = true
        let start = FSEventsGetCurrentEventId()
        let changes = full ? nil : dirty
        dirty.removeAll()
        full = false
        Task {
            reports = await index.update(changed: changes)
            watching = Watcher.shared.watch(Set(reports.values.flatMap(\.roots)), since: start)
            revision += 1
            last = Date()
            scanning = false
            if pending {
                pending = false
                refresh()
            } else if full || !dirty.isEmpty || !watching {
                schedule()
            }
        }
    }
}
#endif
