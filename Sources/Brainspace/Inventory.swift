#if os(macOS)
import SwiftUI
import CoreServices
import Storage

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
