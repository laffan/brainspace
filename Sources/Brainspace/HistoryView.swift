#if os(macOS)
import SwiftUI
import Storage

struct HistoryView: View {
    let family: Family
    let revision: Int
    @State private var reader: History?
    @State private var page: HistoryPage?
    @State private var query = ""
    @State private var limit = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(family.agent).font(.headline)
                Spacer()
                TextField("Search commands or folders", text: $query)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 260)
            }
            if let page {
                let matches = page.commands.filter {
                    query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)
                        || ($0.directory?.localizedCaseInsensitiveContains(query) ?? false)
                }
                if page.partial {
                    Label("Some records were skipped or truncated.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if matches.isEmpty {
                    Text(query.isEmpty ? "No shell calls found in recent sessions under ~/\(family.logs)." : "No matches.")
                        .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(matches.prefix(limit)) { command in
                                CommandRow(command: command)
                                Divider()
                            }
                            if limit < matches.count {
                                Button("Show more") { limit += 50 }
                            }
                        }
                    }
                }
                Text("Up to 500 calls from 32 recent sessions. Tool results may include denied requests. Sensitive values may still appear.")
                    .foregroundStyle(.secondary).font(.caption)
            } else {
                ProgressView("Reading local history…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: revision) {
            let current = reader ?? History(family)
            reader = current
            let result = await current.load()
            if !Task.isCancelled { page = result }
        }
    }
}

private struct CommandRow: View {
    let command: Storage.Command
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if let time = command.time {
                    Text(time, format: .dateTime.month().day().year().hour().minute().second())
                } else { Text("Time unknown") }
                Spacer()
                Text(command.status).fontWeight(.medium)
                    .foregroundStyle(command.status == "Completed" ? Color.green : Color.secondary)
            }
            .font(.caption).foregroundStyle(.secondary)
            Text(command.text).font(.system(.body, design: .monospaced))
                .lineLimit(expanded ? nil : 2).textSelection(.enabled)
            if command.text.count > 55 || command.text.contains("\n") {
                Button(expanded ? "Collapse" : "Expand") { expanded.toggle() }
                    .buttonStyle(.link).font(.caption)
            }
            if let path = command.directory {
                Text(path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }
}
#endif
