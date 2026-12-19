# Brainspace 0.2.0

A native macOS menu bar app that estimates local disk usage for Claude, ChatGPT and Gemini. Click the brain icon for GB totals. Select a provider to see locations sorted by size. Click a folder to open it in Finder, or click an app or file to reveal it.

## Run on your Mac

Requires macOS 13 or later and Swift 5.9 or later (Xcode 15 or newer, or the corresponding Command Line Tools).

```sh
git clone https://github.com/laffan/brainspace.git
cd brainspace
./build.sh
open .build/Brainspace.app
```

For a persistent install, copy `.build/Brainspace.app` to Applications. The build uses local ad hoc signing. GitHub Actions also produces a test build for the runner’s architecture. It is not notarized.

## Storage updates

A background scan starts at launch. macOS FSEvents marks known storage locations as changed. Opening the menu checks for new locations and refreshes dirty totals. With a window or menu open, changes are batched for 5–15 seconds before rescanning. Closed windows leave changes queued for the next open. A full scan runs every 30 minutes, on Refresh, or after missed events. If monitoring fails, Brainspace rescans every 15 seconds while visible.

A new installation outside the watched locations may require reopening the menu or clicking Refresh. An asterisk or “Unknown” means the scan encountered a read error. macOS may ask for permission to access another app’s data.

## Command History

Select a provider and click **Command History** to read its local CLI session logs. Search commands or working directories, expand long commands, and use Show more for older entries.

| Provider | Source | Shell tools |
| --- | --- | --- |
| Claude | `~/.claude/projects/**/*.jsonl` | Claude Code Bash |
| ChatGPT | `~/.codex/sessions/**/rollout-*.jsonl` | Codex exec_command, shell_command, shell and recorded execution results |
| Gemini | `~/.gemini/tmp/**/chats/**` | Gemini CLI run_shell_command in JSON and JSONL |

History reflects reported tool calls. An unconfirmed call may never have run. Errors can include denied requests, and completion reflects what the tool reported. A session can refer to a sandbox or remote machine. Brainspace cannot verify host execution, recover deleted history or identify commands missing from the logs.

Brainspace reads history only while the tab is open and reuses file offsets for appended JSONL records. It searches the latest 500 calls across the 32 most recently modified files per provider, retaining up to 100 calls per file. Initial reads use up to the last 2 MiB per JSONL file. Larger legacy JSON files over 4 MiB are skipped. Displayed commands are limited to 2,048 characters. Common credential patterns hide the whole command, but secrets can still appear. Check before sharing screenshots. Brainspace does not save a separate history database, execute commands or display tool output.

## What counts

| Menu item | Locations checked |
| --- | --- |
| Claude | Claude Desktop, Duet (Aibo), Claude Code, including `~/.claude`, native CLI versions, and VM bundles under `~/Library/Application Support/Claude` |
| ChatGPT | ChatGPT, Classic, Codex, `~/.codex`, computer-use helpers and OpenAI Dot matches |
| Gemini | Google Gemini, its launcher, widgets, shared container and `~/.gemini` |

Brainspace looks for bundle identifiers in /Applications and ~/Applications, related folders in the user's Library, and common native, Homebrew and npm paths. The [catalog](Sources/Storage/Catalog.swift) uses public Homebrew manifests for [Claude](https://formulae.brew.sh/api/cask/claude.json), [Duet](https://formulae.brew.sh/api/cask/claude-duet.json), [Claude Code](https://formulae.brew.sh/api/cask/claude-code.json), [ChatGPT](https://formulae.brew.sh/api/cask/chatgpt.json), [Classic](https://formulae.brew.sh/api/cask/chatgpt-classic.json), [Codex](https://formulae.brew.sh/api/cask/codex-app.json) and [Google Gemini](https://formulae.brew.sh/api/cask/google-gemini.json), plus additional candidate paths. Dot detection is provisional. It checks for `com.openai.dot`, OpenAI-specific data paths and Dot app names with an OpenAI identifier. A generic Dot folder could belong to unrelated software.

Sizes use allocated blocks and decimal GB. A sparse disk image only contributes the blocks it occupies. VM and cache rows are subtracted from their parent row. Hard links count once per provider and symbolic links are skipped. APFS clones can share blocks, so totals may exceed the space recovered by deleting files.

This is a local, read-only inventory. It does not identify running VMs or inspect shared Docker stores, arbitrary project folders, custom agent homes or other users’ files. VM files stored outside recognized locations may be missed. No data is sent anywhere.

Run `swift test` to check the scanner against temporary fixtures.
