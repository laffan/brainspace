# Brainspace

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

The first scan starts when you open the menu. Reopening after a minute refreshes the totals. Use Refresh to rescan sooner. An asterisk or “Unknown” means the scan encountered a read error. macOS may ask for permission to access another app’s data.

## What counts

| Menu item | Locations checked |
| --- | --- |
| Claude | Claude Desktop, Duet (Aibo), Claude Code, including `~/.claude`, native CLI versions, and VM bundles under `~/Library/Application Support/Claude` |
| ChatGPT | ChatGPT, Classic, Codex, `~/.codex`, computer-use helpers and OpenAI Dot matches |
| Gemini | Google Gemini, its launcher, widgets, shared container and `~/.gemini` |

Brainspace looks for bundle identifiers in /Applications and ~/Applications, related folders in the user's Library, and common native, Homebrew and npm paths. The [catalog](Sources/Storage/Catalog.swift) uses public Homebrew manifests for [Claude](https://formulae.brew.sh/api/cask/claude.json), [Duet](https://formulae.brew.sh/api/cask/claude-duet.json), [Claude Code](https://formulae.brew.sh/api/cask/claude-code.json), [ChatGPT](https://formulae.brew.sh/api/cask/chatgpt.json), [Classic](https://formulae.brew.sh/api/cask/chatgpt-classic.json), [Codex](https://formulae.brew.sh/api/cask/codex-app.json) and [Google Gemini](https://formulae.brew.sh/api/cask/google-gemini.json), plus additional candidate paths. Dot detection is provisional. It checks for `com.openai.dot`, OpenAI-specific data paths and Dot app names with an OpenAI identifier. A generic Dot folder could belong to unrelated software.

Sizes use allocated blocks and decimal GB. A sparse disk image only contributes the blocks it occupies. VM and cache rows are subtracted from their parent row. Hard links count once per provider and symbolic links are skipped. APFS clones can share blocks, so totals may exceed the space recovered by deleting files.

This is a local, read-only inventory. It does not collect command histories, identify running VMs, or inspect shared Docker stores, arbitrary project folders, custom agent homes or other users’ files. VM files stored outside recognized locations may be missed. No data is sent anywhere.

Run `swift test` to check the scanner against temporary fixtures.
