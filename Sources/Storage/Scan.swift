import Foundation

public struct Location: Identifiable {
    public let url: URL
    public let label: String
    public var bytes: Int64 = 0
    public var id: URL { url }
}

public struct Report {
    public var locations: [Location] = []
    public var roots: Set<String> = []
    public var incomplete = false
    public var bytes: Int64 { locations.reduce(0) { $0 + $1.bytes } }
}

private struct FileID: Hashable {
    let device: dev_t
    let inode: ino_t
}

private struct Measurement {
    var rows: [URL: Location] = [:]
    var incomplete = false
    var hasLinks = false
}

public struct Scanner {
    private let catalog: Catalog

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                system: URL = URL(fileURLWithPath: "/")) {
        catalog = Catalog(home: home, system: system)
    }

    public func scan(_ family: Family) -> Report {
        var cache = ScanCache()
        return scan(family, cache: &cache, changed: nil)
    }

    fileprivate func scan(_ family: Family, cache: inout ScanCache, changed: Set<String>?) -> Report {
        var report = Report()
        let roots = catalog.roots(for: family, incomplete: &report.incomplete)
        let previous = cache.values[family] ?? [:]
        var current: [FileID: Measurement] = [:]
        var seen = Set<FileID>()
        for root in roots {
            var info = stat()
            guard lstat(root.url.path, &info) == 0 else {
                if errno != ENOENT { report.incomplete = true }
                continue
            }
            let id = FileID(device: info.st_dev, inode: info.st_ino)
            guard current[id] == nil else { continue }
            let result: Measurement
            if let changed, let old = previous[id], old.rows[root.url] != nil,
               !old.incomplete, !old.hasLinks, !changed.contains(root.url.path) {
                result = old
            } else {
                result = measure(root, seen: &seen)
            }
            current[id] = result
            if !result.rows.isEmpty { report.roots.insert(root.url.path) }
            report.incomplete = report.incomplete || result.incomplete
            report.locations.append(contentsOf: result.rows.values)
        }
        cache.values[family] = current
        report.locations.sort {
            $0.bytes == $1.bytes ? $0.url.path < $1.url.path : $0.bytes > $1.bytes
        }
        return report
    }

    private func measure(_ root: Root, seen: inout Set<FileID>) -> Measurement {
        var result = Measurement()
        func walk(_ url: URL, group: Root, depth: Int) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                if errno != ENOENT { result.incomplete = true }
                return
            }
            let kind = info.st_mode & mode_t(S_IFMT)
            guard kind == mode_t(S_IFREG) || kind == mode_t(S_IFDIR) else { return }
            // Revisit roots with hard links together to preserve cross-root deduplication.
            if kind == mode_t(S_IFREG) && info.st_nlink > 1 { result.hasLinks = true }
            if info.st_nlink > 1 && kind == mode_t(S_IFREG) {
                guard seen.insert(FileID(device: info.st_dev, inode: info.st_ino)).inserted else { return }
            }

            var bucket = group
            if depth > 0 && group.label != "Application" && group.label != "Virtual machine" {
                let name = url.lastPathComponent.lowercased()
                if ["vm_bundles", "vms", "virtual machines", "vm", "vm-bundles"].contains(name)
                    || ["sparsebundle", "sparseimage", "qcow2", "vmdk", "raw", "img"].contains(url.pathExtension.lowercased()) {
                    bucket = Root(url: url, label: "Virtual machine")
                } else if depth == 1 &&
                            ["cache", "code cache", "gpucache", "caches", "logs"].contains(name) {
                    bucket = Root(url: url, label: url.lastPathComponent)
                }
            }
            // st_blocks uses 512-byte units even on volumes with larger block sizes.
            result.rows[bucket.url, default: Location(url: bucket.url, label: bucket.label)].bytes += Int64(info.st_blocks) * 512
            guard kind == mode_t(S_IFDIR) else { return }
            do {
                for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                    walk(child, group: bucket, depth: depth + 1)
                }
            } catch {
                result.incomplete = true
            }
        }
        walk(root.url, group: root, depth: 0)
        return result
    }
}

private struct ScanCache {
    var values: [Family: [FileID: Measurement]] = [:]
}

public actor StorageIndex {
    private var cache = ScanCache()
    private let scanner: Scanner

    public init(scanner: Scanner = Scanner()) { self.scanner = scanner }

    public func update(changed: Set<String>?) -> [Family: Report] {
        var reports: [Family: Report] = [:]
        for family in Family.allCases {
            reports[family] = scanner.scan(family, cache: &cache, changed: changed)
        }
        return reports
    }
}
