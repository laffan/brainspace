import Foundation

public enum Family: String, CaseIterable, Identifiable, Codable, Hashable {
    case claude = "Claude", chatGPT = "ChatGPT", gemini = "Gemini"
    public var id: String { rawValue }

    var identifiers: [String] {
        switch self {
        case .claude: return ["com.anthropic.claudefordesktop", "com.anthropic.aibo.macOS", "com.anthropic.claude"]
        case .chatGPT: return ["com.openai.chat", "com.openai.chatgpt", "com.openai.codex", "com.openai.dot", "com.openai.sky.CUAService"]
        case .gemini: return ["com.google.GeminiMacOS", "com.google.gemini"]
        }
    }

    var homes: [String] {
        switch self {
        case .claude:
            return [".claude", ".claude.json", ".cache/claude", ".config/claude",
                    ".local/share/claude", ".local/state/claude", ".local/bin/claude"]
        case .chatGPT: return [".codex", ".cache/codex", ".config/codex"]
        case .gemini: return [".gemini", ".cache/gemini"]
        }
    }

    var supportNames: [String] {
        switch self {
        case .claude: return ["Claude", "Claude Code", "Claude Duet", "claude-cli-nodejs"]
        case .chatGPT: return ["ChatGPT", "ChatGPTHelper", "Codex", "OpenAI/Codex", "OpenAI/Dot", "ChatGPT Dot"]
        case .gemini: return ["Gemini", "Google/Gemini"]
        }
    }

    var packages: (cask: String, npm: String) {
        switch self {
        case .claude: return ("claude-code", "@anthropic-ai/claude-code")
        case .chatGPT: return ("codex", "@openai/codex")
        case .gemini: return ("gemini-cli", "@google/gemini-cli")
        }
    }

    func owns(_ identifier: String) -> Bool {
        let name = identifier.lowercased()
        return identifiers.contains { name == $0.lowercased() || name.hasPrefix($0.lowercased() + ".") }
    }
}

struct Root {
    let url: URL
    let label: String
}

struct Catalog {
    let home: URL
    let system: URL
    private let libraryFolders = [
        "Application Support", "Caches", "Logs", "Containers", "Group Containers",
        "Application Scripts", "HTTPStorages", "WebKit", "Preferences", "Cookies",
        "Saved Application State"
    ]

    func roots(for family: Family, incomplete: inout Bool) -> [Root] {
        var roots = family.homes.map { Root(url: home.appendingPathComponent($0), label: "Agent data") }
        func add(_ base: URL, _ path: String, _ label: String) {
            roots.append(Root(url: base.appendingPathComponent(path), label: label))
        }
        func children(_ directory: URL) -> [URL] {
            do {
                return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            } catch CocoaError.fileReadNoSuchFile {
                return []
            } catch {
                incomplete = true
                return []
            }
        }

        var ids = family.identifiers
        for base in [system, home] {
            for app in children(base.appendingPathComponent("Applications")) where app.pathExtension == "app" {
                guard let id = Bundle(url: app)?.bundleIdentifier else { continue }
                let dot = ["dot", "openai dot", "chatgpt dot"].contains(app.deletingPathExtension().lastPathComponent.lowercased())
                guard family.owns(id) || (family == .chatGPT && dot && id.lowercased().hasPrefix("com.openai.")) else { continue }
                ids.append(id)
                roots.append(Root(url: app, label: "Application"))
            }
        }
        for prefix in ["opt/homebrew", "usr/local"] {
            add(system, "\(prefix)/Caskroom/\(family.packages.cask)", "CLI")
            add(system, "\(prefix)/Cellar/\(family.packages.cask)", "CLI")
            add(system, "\(prefix)/lib/node_modules/\(family.packages.npm)", "CLI")
        }
        if family == .chatGPT {
            add(system, "Library/Application Support/CodexComputerUseAuthorizationPlugin", "Helper")
        }

        let library = home.appendingPathComponent("Library")
        for folder in libraryFolders {
            let directory = library.appendingPathComponent(folder)
            for url in children(directory) {
                let name = url.lastPathComponent
                // Shared containers may start with a team ID or "group.".
                let suffix = name.split(separator: ".", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
                if family.owns(name) || ids.contains(name) ||
                    (["Group Containers", "Application Scripts"].contains(folder) && family.owns(suffix)) {
                    roots.append(Root(url: url, label: folder))
                }
            }
            if ["Application Support", "Caches", "Logs"].contains(folder) {
                for name in family.supportNames {
                    add(directory, name, folder)
                }
            }
        }
        return roots
    }
}
