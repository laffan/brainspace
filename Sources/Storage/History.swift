import Foundation

public struct HistoryPage {
    public let commands: [Command]
    public let partial: Bool
}

// Release temporary Foundation JSON objects after each record on macOS.
private func withPool<T>(_ work: () -> T) -> T {
    #if os(macOS)
    return autoreleasepool(invoking: work)
    #else
    return work()
    #endif
}

private struct Log {
    let url: URL
    let modified: Date
}

private struct Cursor {
    var transcript = Transcript()
    var offset: UInt64 = 0
    var size: UInt64 = 0
    var inode: ino_t = 0
    var modified = Date.distantPast
    var partial = false

    mutating func read(_ log: Log, family: Family) throws {
        let fd = open(log.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw CocoaError(.fileReadUnknown)
        }
        let length = UInt64(info.st_size)
        if inode == info.st_ino && size == length && modified == log.modified { return }
        let legacy = log.url.pathExtension == "json"
        if legacy || inode != info.st_ino || length <= size { self = Cursor() }
        inode = info.st_ino
        modified = log.modified
        size = length

        let limit: UInt64 = legacy ? 4_194_304 : 2_097_152
        if length - offset > limit {
            partial = true
            if legacy { return }
            offset = length - limit
            try file.seek(toOffset: offset - 1)
            let tail = try file.read(upToCount: Int(limit) + 1) ?? Data()
            guard let newline = tail.firstIndex(of: 10) else { return }
            offset += UInt64(newline)
        }
        try file.seek(toOffset: offset)
        guard length > offset, let bytes = try file.read(upToCount: Int(length - offset)) else { return }
        var parsed = 0
        while parsed < bytes.count {
            let end = legacy ? bytes.endIndex : bytes[parsed...].firstIndex(of: 10) ?? bytes.endIndex
            let terminated = end < bytes.endIndex
            if parsed < end {
                let line = bytes[parsed..<end]
                let valid = withPool {
                    guard let json = try? JSONSerialization.jsonObject(with: line) as? Object else { return false }
                    transcript.parse(json, family: family, source: log.url.path)
                    return true
                }
                if !valid {
                    // A writer may still be appending this line. Retry from its start.
                    if !terminated && !legacy { break }
                    partial = true
                }
            }
            parsed = end + (terminated ? 1 : 0)
        }
        offset += UInt64(parsed)
    }
}

// One instance per open history tab. No transcript data is persisted by Brainspace.
public actor History {
    private var cursors: [URL: Cursor] = [:]
    private let home: URL
    private let family: Family

    public init(_ family: Family, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.family = family
        self.home = home
    }

    public func load() -> HistoryPage {
        let root = home.appendingPathComponent(family.logs)
        var partial = false
        var recent: [Log] = []
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles], errorHandler: { _, error in
                if (error as NSError).code != NSFileReadNoSuchFileError { partial = true }
                return true
            })
        while let url = files?.nextObject() as? URL {
            if Task.isCancelled { return HistoryPage(commands: [], partial: true) }
            switch family {
            case .claude: guard url.pathExtension == "jsonl" else { continue }
            case .chatGPT: guard url.pathExtension == "jsonl", url.lastPathComponent.hasPrefix("rollout-") else { continue }
            case .gemini:
                guard ["json", "jsonl"].contains(url.pathExtension),
                      url.pathComponents.dropFirst(root.pathComponents.count).contains("chats") else { continue }
            }
            guard let meta = try? url.resourceValues(forKeys: keys), meta.isRegularFile == true,
                  meta.isSymbolicLink != true, let date = meta.contentModificationDate else { continue }
            if recent.count == 32 && date < recent.last!.modified { continue }
            recent.append(Log(url: url, modified: date))
            recent.sort { $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified > $1.modified }
            if recent.count > 32 { recent.removeLast() }
        }
        var next: [URL: Cursor] = [:]
        for log in recent {
            if Task.isCancelled { return HistoryPage(commands: [], partial: true) }
            var cursor = cursors[log.url] ?? Cursor()
            do {
                try cursor.read(log, family: family)
                partial = partial || cursor.partial
                next[log.url] = cursor
            } catch { partial = true }
        }
        cursors = next
        let sorted = next.values.flatMap { $0.transcript.commands }.sorted {
            ($0.time ?? .distantPast) > ($1.time ?? .distantPast)
        }
        return HistoryPage(commands: Array(sorted.prefix(500)), partial: partial)
    }
}
