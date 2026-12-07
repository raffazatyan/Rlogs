import SwiftUI

struct ProjectsSheet: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var baseURLs = ""

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 14) {
            Text("Projects").font(.title2.bold())
            Text("Requests whose URL starts with a project's base URL are grouped under it. Separate several base URLs with commas.")
                .font(DT.ui).foregroundStyle(DT.dim)

            VStack(spacing: 0) {
                if store.projectList.isEmpty {
                    Text("No projects yet").foregroundStyle(DT.dim).font(DT.ui)
                        .frame(maxWidth: .infinity).padding(20)
                }
                ForEach($store.projectList) { $p in
                    HStack(spacing: 8) {
                        TextField("Name", text: $p.name)
                            .textFieldStyle(.roundedBorder).frame(width: 140)
                        TextField("https://api.example.com", text: $p.baseURLs)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            store.projectList.removeAll { $0.id == p.id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).foregroundStyle(DT.err)
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))

            HStack(spacing: 8) {
                TextField("Name (e.g. My App)", text: $name)
                    .textFieldStyle(.roundedBorder).frame(width: 140)
                TextField("Base URL(s), e.g. https://api.example.com", text: $baseURLs)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || baseURLs.isEmpty)
            }

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Seen hosts").font(.caption).foregroundStyle(DT.dim)
                    FlowRow(items: suggestions) { host in
                        Button(host) {
                            baseURLs = baseURLs.isEmpty ? host : baseURLs + ", " + host
                        }
                        .buttonStyle(.borderless).font(.caption)
                    }
                }
            }

            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(20)
        .frame(width: 640)
    }

    /// Hosts that appeared in traffic but aren't covered by any project yet.
    private var suggestions: [String] {
        let hosts = Set(store.entries.map(\.host)).filter { !$0.isEmpty }
        return hosts.filter { h in !store.projectList.contains { $0.matches("https://\(h)/") } }.sorted()
    }

    private func add() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !baseURLs.isEmpty else { return }
        store.projectList.append(Project(name: n, baseURLs: baseURLs))
        name = ""; baseURLs = ""
    }
}

struct ConnectSheet: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var uri = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect to app").font(.title3.bold())
            Text("Apps are found automatically. If one isn't, paste the URL from `flutter run` output:\n“A Dart VM Service … is available at: http://127.0.0.1:XXXX/TOKEN=/”")
                .font(DT.ui).foregroundStyle(DT.dim)
            TextField("http://127.0.0.1:12345/abcDEF=/", text: $uri)
                .textFieldStyle(.roundedBorder)
                .onSubmit(connect)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Connect", action: connect).keyboardShortcut(.defaultAction).disabled(uri.isEmpty)
            }
        }
        .padding(20).frame(width: 520)
    }

    private func connect() {
        store.connect(uri: uri)
        dismiss()
    }
}

/// Simple wrapping row of small views.
struct FlowRow<Item: Hashable, V: View>: View {
    let items: [Item]
    let content: (Item) -> V
    var body: some View {
        ViewThatFits {
            HStack { ForEach(items, id: \.self, content: content) }
            VStack(alignment: .leading) { ForEach(items, id: \.self, content: content) }
        }
    }
}
