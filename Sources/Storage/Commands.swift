import Foundation

typealias Object = [String: Any]

public extension Family {
    var agent: String {
        switch self {
        case .claude: return "Claude Code"
        case .chatGPT: return "Codex"
        case .gemini: return "Gemini CLI"
        }
    }

    var logs: String {
        switch self {
        case .claude: return ".claude/projects"
        case .chatGPT: return ".codex/sessions"
        case .gemini: return ".gemini/tmp"
        }
    }
}

public struct Command: Identifiable {
    public let id: String
    public let time: Date?
    public let text: String
    public let directory: String?
    public internal(set) var status: String
}

private let sensitive = try! NSRegularExpression(
    pattern: #"(?i)(password|passwd|secret|token|api[_-]?key|authorization|bearer\s|private.key|cookie|--user\b|\s-u\s|://[^/\s]+:[^/\s]+@|sk-[a-z0-9_-]{12}|gh[pousr]_|github_pat_|AKIA[A-Z0-9]{16}|\b[A-Z_][A-Z_0-9]*=)"#
)

struct Transcript {
    var commands: [Command] = []
    private var cwd: String?
    private let date = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions.insert(.withFractionalSeconds)
        return value
    }()

    mutating func parse(_ record: Object, family: Family, source: String) {
        let timestamp = record["timestamp"] as? String ?? ""
        let time = fractional.date(from: timestamp) ?? date.date(from: timestamp)
        func safe(_ text: String) -> String {
            if sensitive.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                return "[Hidden · possible sensitive value]"
            }
            return String(text.prefix(2048))
        }
        func add(_ id: Any?, _ value: Any?, _ path: Any?, _ status: String = "Unconfirmed") {
            guard let key = id as? String, !key.isEmpty, key.utf8.count < 512,
                  let line = value as? String, !line.isEmpty else { return }
            let uid = source + "#" + key
            if let i = commands.lastIndex(where: { $0.id == uid }) {
                if status != "Unconfirmed" { commands[i].status = status }
                return
            }
            let directory = ((path as? String) ?? cwd).map(safe)
            commands.append(Command(id: uid, time: time, text: safe(line), directory: directory, status: status))
            if commands.count > 100 { commands.removeFirst() }
        }
        func finish(_ id: Any?, _ status: String) {
            guard let key = id as? String,
                  let i = commands.lastIndex(where: { $0.id == source + "#" + key }) else { return }
            commands[i].status = status
        }
        switch family {
        case .claude:
            guard let message = record["message"] as? Object,
                  let blocks = message["content"] as? [Object] else { return }
            for block in blocks {
                if block["type"] as? String == "tool_use", block["name"] as? String == "Bash",
                   let input = block["input"] as? Object {
                    add(block["id"], input["command"], record["cwd"])
                } else if block["type"] as? String == "tool_result" {
                    finish(block["tool_use_id"], block["is_error"] as? Bool == true ? "Error" : "Completed")
                }
            }
        case .chatGPT:
            guard let payload = record["payload"] as? Object else { return }
            if let path = payload["cwd"] as? String { cwd = String(path.prefix(1024)) }
            let id = payload["call_id"]
            switch payload["type"] as? String {
            case "function_call":
                guard let name = payload["name"] as? String,
                      ["exec_command", "shell_command", "shell"].contains(name),
                      let raw = payload["arguments"] as? String,
                      let args = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Object else { return }
                let line = (args["command"] as? [String])?.joined(separator: " ") ?? (args["command"] as? String) ?? (args["cmd"] as? String)
                add(id, line, args["workdir"] ?? args["cwd"])
            case "exec_command_end":
                let code = payload["exit_code"] as? Int
                let status = code.map { $0 == 0 ? "Completed" : "Exit " + String($0) } ?? "Result"
                if let argv = payload["command"] as? [String] {
                    add(id, argv.joined(separator: " "), payload["cwd"], status)
                } else { finish(id, status) }
            case "function_call_output":
                guard let output = payload["output"] as? String else { return }
                let header = String(output.prefix(512))
                if let range = header.range(of: #"(?m)^Process exited with code -?\d+"#, options: .regularExpression),
                   let code = header[range].split(separator: " ").last {
                    finish(id, code == "0" ? "Completed" : "Exit " + code)
                } else if header.contains("Process running with session ID") {
                    finish(id, "Started")
                }
            default: break
            }
        case .gemini:
            if let messages = record["messages"] as? [Object] {
                for message in messages { parse(message, family: family, source: source) }
                return
            }
            for tool in record["toolCalls"] as? [Object] ?? [] {
                guard tool["name"] as? String == "run_shell_command",
                      let args = tool["args"] as? Object else { continue }
                let status: String
                switch tool["status"] as? String {
                case "success": status = "Completed"
                case "error": status = "Error"
                case "cancelled": status = "Cancelled"
                default: status = "Unconfirmed"
                }
                add(tool["id"], args["command"], args["dir_path"] ?? args["directory"], status)
            }
        }
    }
}
