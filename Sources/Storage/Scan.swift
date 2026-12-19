import Foundation

public struct Location: Identifiable {
    public let url: URL
    public let label: String
    public var bytes: Int64 = 0
    public var id: URL { url }
}

public struct Report {
    public var locations: [Location] = []
    public var incomplete = false
    public var bytes: Int64 { locations.reduce(0) { $0 + $1.bytes } }
}

private struct FileID: Hashable {
    let device: dev_t
    let inode: ino_t
}

public struct Scanner {
    private let catalog: Catalog

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                system: URL = URL(fileURLWithPath: "/")) {
        catalog = Catalog(home: home, system: system)
    }

    public func scan(_ family: Family) -> Report {
        var report = Report()
        let roots = catalog.roots(for: family, incomplete: &report.incomplete)
        var seen = Set<FileID>()
        var rows: [URL: Location] = [:]

        func walk(_ url: URL, group: Root, top: Bool) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                if errno != ENOENT { report.incomplete = true }
                return
            }
            let kind = info.st_mode & mode_t(S_IFMT)
            guard kind == mode_t(S_IFREG) || kind == mode_t(S_IFDIR) else { return }
            if kind == mode_t(S_IFDIR) || info.st_nlink > 1 {
                guard seen.insert(FileID(device: info.st_dev, inode: info.st_ino)).inserted else { return }
            }

            var bucket = group
            if !top && group.label != "Application" && group.label != "Virtual machine" {
                let name = url.lastPathComponent.lowercased()
                if ["vm_bundles", "vms", "virtual machines", "vm", "vm-bundles"].contains(name)
                    || ["sparsebundle", "sparseimage", "qcow2", "vmdk", "raw", "img"].contains(url.pathExtension.lowercased()) {
                    bucket = Root(url: url, label: "Virtual machine")
                } else if url.deletingLastPathComponent().path == group.url.path &&
                            ["cache", "code cache", "gpucache", "caches", "logs"].contains(name) {
                    bucket = Root(url: url, label: url.lastPathComponent)
                }
            }
            // st_blocks uses 512-byte units even on volumes with larger block sizes.
            rows[bucket.url, default: Location(url: bucket.url, label: bucket.label)].bytes += Int64(info.st_blocks) * 512
            guard kind == mode_t(S_IFDIR) else { return }
            do {
                for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                    walk(child, group: bucket, top: false)
                }
            } catch {
                report.incomplete = true
            }
        }
        for root in roots { walk(root.url, group: root, top: true) }
        report.locations = rows.values.sorted {
            $0.bytes == $1.bytes ? $0.url.path < $1.url.path : $0.bytes > $1.bytes
        }
        return report
    }
}
