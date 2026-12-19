import Foundation
import XCTest
@testable import Storage
#if os(macOS)
import CoreServices
#endif

final class HistoryTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    @discardableResult
    private func write(_ path: String, _ text: String) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testClaudeAppendAndReplacement() async throws {
        let log = try write(".claude/projects/demo/log.jsonl", """
        {"timestamp":"2025-05-01T01:23:45.300Z","cwd":"/demo","message":{"content":[{"type":"tool_use","name":"Bash","id":"1","input":{"command":"swift test"}}]}}
        {"message":{"content":[{"type":"tool_result",
        """)
        let history = History(.claude, home: home)
        let first = await history.load()
        XCTAssertEqual(first.commands.first?.status, "Unconfirmed")
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#""tool_use_id":"1","is_error":true}]}"#.appending("}\n").utf8))
        try handle.close()
        let page = await history.load()
        XCTAssertEqual(page.commands.map(\.text), ["swift test"])
        XCTAssertNotNil(page.commands.first?.time)
        XCTAssertEqual(page.commands.first?.status, "Error")
        XCTAssertEqual(page.commands.first?.directory, "/demo")
        try Data("{}".utf8).write(to: log, options: .atomic)
        let replaced = await history.load()
        XCTAssertTrue(replaced.commands.isEmpty)
    }

    func testCodexPairingAndPrivacy() async throws {
        try write(".codex/sessions/year/rollout-test.jsonl", #"""
        {"type":"session_meta","payload":{"cwd":"/work"}}
        {"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"git status\"}","call_id":"a"}}
        {"type":"response_item","payload":{"type":"function_call_output","call_id":"a","output":"Process exited with code 1\nOutput: private data"}}
        {"type":"event_msg","payload":{"type":"exec_command_end","call_id":"a","command":["sh","-c","git status"],"exit_code":1}}
        {"type":"response_item","payload":{"type":"function_call","name":"shell_command","arguments":"{\"command\":\"demo --token confidential\"}","call_id":"b"}}
        {"type":"response_item","payload":{"type":"function_call","name":"apply_patch","arguments":"{}","call_id":"c"}}
        """#)
        let page = await History(.chatGPT, home: home).load()
        XCTAssertEqual(page.commands.count, 2)
        let git = page.commands.first { $0.text == "git status" }
        XCTAssertEqual(git?.status, "Exit 1")
        XCTAssertEqual(git?.directory, "/work")
        XCTAssertTrue(page.commands.contains { $0.text.hasPrefix("[Hidden") })
    }

    func testGeminiFormats() async throws {
        let record = #"{"type":"gemini","toolCalls":[{"id":"x","name":"run_shell_command","args":{"command":"pwd","dir_path":"src"},"status":"success"}]}"#
        try write(".gemini/tmp/repo/chats/session-old.json", "{\"messages\":[" + record + "]}")
        try write(".gemini/tmp/repo/chats/session-new.jsonl", record + "\n" + record)
        try write(".gemini/tmp/unrelated.json", record)
        let page = await History(.gemini, home: home).load()
        XCTAssertEqual(page.commands.map(\.text), ["pwd", "pwd"])
        XCTAssertEqual(page.commands.first?.status, "Completed")
    }

    func testStorageInvalidation() async throws {
        let file = try write(".codex/data", "hello")
        let index = StorageIndex(scanner: Storage.Scanner(home: home, system: home))
        let before = await index.update(changed: nil)
        try Data(repeating: 82, count: 131072).write(to: file)
        let cached = await index.update(changed: [])
        XCTAssertEqual(before[.chatGPT]?.bytes, cached[.chatGPT]?.bytes)
        let changed = await index.update(changed: before[.chatGPT]?.roots)
        XCTAssertGreaterThan(changed[.chatGPT]!.bytes, before[.chatGPT]!.bytes)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
        let removed = await index.update(changed: [])
        XCTAssertEqual(removed[.chatGPT]?.bytes, 0)
    }

    #if os(macOS)
    @MainActor func testFSEvents() async throws {
        let observed = expectation(description: "Changed root delivered")
        let watcher = Watcher.shared
        // FSEvents can exclude the system temporary directory from its journal.
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.resolvingSymlinksInPath().path
        watcher.notify = { paths in
            if paths?.contains(path) == true {
                watcher.notify = nil
                observed.fulfill()
            }
        }
        defer {
            watcher.notify = nil
            _ = watcher.watch([], since: FSEventsGetCurrentEventId())
        }
        XCTAssertTrue(watcher.watch([path], since: FSEventsGetCurrentEventId()))
        try await Task.sleep(for: .milliseconds(500))
        try Data("update".utf8).write(to: directory.appendingPathComponent("log"))
        await fulfillment(of: [observed], timeout: 12)
    }
    #endif
}
