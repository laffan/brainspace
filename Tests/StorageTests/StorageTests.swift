import Foundation
import XCTest
@testable import Storage

final class StorageTests: XCTestCase {
    private var base: URL!
    private var scanner: Storage.Scanner!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        scanner = Storage.Scanner(home: base, system: base)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: base)
    }

    @discardableResult
    func file(_ path: String) throws -> URL {
        let url = base.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 42, count: 16384).write(to: url)
        return url
    }

    func testEmpty() {
        for family in Family.allCases {
            let report = scanner.scan(family)
            XCTAssertFalse(report.incomplete)
            XCTAssertTrue(report.locations.isEmpty)
        }
    }

    func testRenamedAppAndDotIdentity() throws {
        for (name, id) in [("Dot", "org.example.calendar"), ("OpenAI Dot", "com.openai.example"),
                           ("Renamed", "com.google.GeminiMacOS"), ("Aibo", "com.anthropic.aibo.macOS")] {
            let plist = try file("Applications/\(name).app/Contents/Info.plist")
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"],
                                               format: .xml, options: 0).write(to: plist)
        }
        XCTAssertEqual(scanner.scan(.chatGPT).locations.map { $0.url.lastPathComponent }, ["OpenAI Dot.app"])
        XCTAssertEqual(scanner.scan(.gemini).locations.map { $0.url.lastPathComponent }, ["Renamed.app"])
        XCTAssertEqual(scanner.scan(.claude).locations.map { $0.url.lastPathComponent }, ["Aibo.app"])
    }

    func testGrouping() throws {
        try file("Library/Group Containers/Q6L2SF6YDW.com.anthropic.aibo.macOS.v2/data")
        try file(".claude/sessions/log")
        try file("Library/Caches/com.openai.chat/data")
        try file("Library/Application Support/Codex/log")
        try file(".codex/state")
        try file("Library/Group Containers/group.com.google.gemini/data")
        try file("Library/Caches/com.google.GeminiMacOS.launcher/data")
        try file("Library/Caches/com.google.Chrome/data")
        try file("Library/Application Support/Dot/data")
        try file("Library/Caches/com.openai.chatty/data")
        XCTAssertEqual(scanner.scan(.claude).locations.count, 2)
        XCTAssertEqual(scanner.scan(.chatGPT).locations.count, 3)
        XCTAssertEqual(scanner.scan(.gemini).locations.count, 2)
    }

    func testSparseVMAndLinks() throws {
        let path = "Library/Application Support/Claude"
        let image = try file(path + "/vm_bundles/test/disk.img")
        let handle = try FileHandle(forWritingTo: image)
        try handle.truncate(atOffset: 1 << 34)
        try handle.close()
        let cache = try file(path + "/Cache/chunk")
        let before = scanner.scan(.claude)
        XCTAssertEqual(Set(before.locations.map(\.label)), ["Application Support", "Virtual machine", "Cache"])
        XCTAssertGreaterThan(before.bytes, 0)
        XCTAssertLessThan(before.bytes, 1 << 20)
        try FileManager.default.linkItem(at: cache, to: cache.appendingPathExtension("copy"))
        try FileManager.default.createSymbolicLink(at: base.appendingPathComponent(".claude"), withDestinationURL: base)
        XCTAssertEqual(scanner.scan(.claude).bytes, before.bytes)
    }
}
