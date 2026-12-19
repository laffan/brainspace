#if os(macOS)
import SwiftUI
import Storage

@main
@MainActor struct BrainspaceApp: App {
    @StateObject private var model = Inventory()

    var body: some Scene {
        MenuBarExtra("Brainspace", systemImage: "brain") {
            Summary(model: model)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Brainspace", for: Family.self) { $family in
            if let family {
                Breakdown(model: model, family: family)
            }
        }
        .defaultSize(width: 610, height: 510)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

private extension Report {
    var total: String {
        if incomplete && bytes == 0 { return "Unknown" }
        let amount = bytes > 0 && bytes < 10_000_000
            ? "<0.01 GB" : String(format: "%.2f GB", Double(bytes) / 1e9)
        return incomplete ? amount + " *" : amount
    }
}

struct Summary: View {
    @ObservedObject var model: Inventory
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Family.allCases) { family in
                Button {
                    dismiss()
                    openWindow(value: family)
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Text(family.rawValue).fontWeight(.medium)
                        Spacer()
                        Text(model.reports[family]?.total ?? "Scanning…")
                            .monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                    .padding(8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider()
            HStack {
                Button("Refresh") { model.refresh(force: true) }
                    .disabled(model.scanning)
                    .keyboardShortcut("r")
                if model.scanning { ProgressView().controlSize(.small) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
        .padding(6).frame(width: 256)
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
    }
}

struct Breakdown: View {
    @ObservedObject var model: Inventory
    let family: Family
    @State private var history = false

    var body: some View {
        let report = model.reports[family]
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(family.rawValue).font(.title.bold())
                Spacer()
                Text(report?.total ?? "Scanning…").font(.title.monospacedDigit())
            }
            Picker("View", selection: $history) {
                Text("Storage").tag(false)
                Text("Command History").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented)
            if history {
                HistoryView(family: family, revision: model.revision)
            } else {
                if !model.watching && !model.scanning {
                    Text("Live updates unavailable. Refreshing every 15 seconds while open.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if report?.incomplete == true {
                    Label("Partial scan. Some locations couldn’t be read.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if let report, !report.locations.isEmpty {
                    Text("Select a location to open it in Finder. Each row excludes items listed separately.")
                        .foregroundStyle(.secondary)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(report.locations) { item in
                                LocationRow(item: item)
                                Divider()
                            }
                        }
                    }
                } else {
                    VStack {
                        if report == nil { ProgressView() }
                        else { Text("No accessible locations found.").foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 280)
        .toolbar {
            Button { model.refresh(force: true) } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }.disabled(model.scanning)
        }
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
    }
}

struct LocationRow: View {
    let item: Location
    @State private var hovered = false

    var body: some View {
        Button {
            let workspace = NSWorkspace.shared
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: item.url.path, isDirectory: &directory) else { return }
            if directory.boolValue && !workspace.isFilePackage(atPath: item.url.path) {
                workspace.open(item.url)
            } else {
                workspace.activateFileViewerSelecting([item.url])
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label).fontWeight(.medium)
                    Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .decimal))
                    .monospacedDigit().fixedSize()
            }
            .padding(10)
            .background(Color.accentColor.opacity(hovered ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(item.url.path)
    }
}
#else
@main enum Unsupported { static func main() {} }
#endif
