import SwiftUI

struct FileRow: View {
    let file: FileChange

    var body: some View {
        HStack(spacing: 10) {
            StatusBadge(status: file.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.fileName).font(.subheadline).lineLimit(1).truncationMode(.middle)
                if let oldPath = file.oldPath {
                    Text("由 \(oldPath) 重命名").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.head)
                } else if !file.directory.isEmpty {
                    Text(file.directory).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 4)
            LineCounts(additions: file.additions, deletions: file.deletions, binary: file.status != "?" && file.kind != "conflict")
        }
        .accessibilityElement(children: .combine)
    }
}

struct StatusBadge: View {
    let status: String

    var body: some View {
        Text(status == "?" ? "U" : status)
            .font(.caption.monospaced().bold())
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(color.opacity(0.15)))
            .accessibilityLabel(description)
    }

    private var color: Color {
        switch status {
        case "A", "?": return .green
        case "D": return .red
        case "R", "C": return .blue
        case "U": return .purple
        default: return .orange
        }
    }

    private var description: String {
        switch status {
        case "A": return "新增"
        case "?": return "未跟踪"
        case "D": return "删除"
        case "R": return "重命名"
        case "C": return "复制"
        case "U": return "冲突"
        case "T": return "类型变更"
        default: return "修改"
        }
    }
}

struct LineCounts: View {
    let additions: Int?
    let deletions: Int?
    var binary = false

    var body: some View {
        if let additions, let deletions {
            HStack(spacing: 4) {
                if additions > 0 { Text("+\(additions)").foregroundStyle(.green) }
                if deletions > 0 { Text("−\(deletions)").foregroundStyle(.red) }
            }
            .font(.caption.monospacedDigit())
        } else if binary {
            Text("二进制").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct CommitDetailView: View {
    let connection: Connection
    let repository: Repository
    let commit: Commit
    var aiEnabled = false
    @State private var detail: CommitDetail?
    @State private var error: String?
    @State private var expanded = false
    @State private var explaining = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(commit.subject).font(.headline).textSelection(.enabled)
                    if let body = messageBody {
                        // Long bodies would push the changed files off a small screen.
                        Text(body).font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(expanded ? nil : 4).textSelection(.enabled)
                        if body.split(separator: "\n").count > 4 || body.count > 160 {
                            Button(expanded ? "收起" : "展开全文") { expanded.toggle() }
                                .font(.subheadline).buttonStyle(.borderless)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(commit.author).lineLimit(1)
                        if let date = commit.date {
                            Text("·")
                            Text(date, format: .dateTime.year().month().day().hour().minute())
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text(commit.hash).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
            if let detail {
                Section("改动的文件 · \(detail.files.count)") {
                    ForEach(detail.files) { file in
                        NavigationLink {
                            FileDiffView(connection: connection, repository: repository, file: file, commit: commit.hash, aiEnabled: aiEnabled)
                        } label: { FileRow(file: file) }
                        .accessibilityIdentifier("file-row")
                    }
                }
            } else if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            } else {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            }
        }
        .navigationTitle(commit.shortHash)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if aiEnabled {
                Button("AI 解释", systemImage: "sparkles") { explaining = true }
                    .accessibilityLabel("用 AI 解释这个提交")
            }
        }
        .sheet(isPresented: $explaining) {
            AIExplainSheet(connection: connection, repositoryID: repository.id, request: AIExplainRequest(commit: commit.hash))
        }
        .task {
            guard detail == nil else { return }
            do {
                detail = try await connection.client().get("v1/repositories/\(repository.id)/commits/\(commit.hash)")
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription }
        }
    }

    /// Message minus the subject line, which is already shown as the title.
    private var messageBody: String? {
        guard let message = detail?.message else { return nil }
        let body = message.drop { $0 != "\n" }.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }
}

struct FileDiffView: View {
    let connection: Connection
    let repository: Repository
    let file: FileChange
    let commit: String?
    var aiEnabled = false
    @State private var explaining = false
    @State private var lines: [DiffLine]?
    @State private var error: String?
    @AppStorage("diffWrapsLines") private var wraps = true

    private static let lineLimit = 5000

    var body: some View {
        Group {
            if let lines {
                if lines.isEmpty {
                    ContentUnavailableView("没有可显示的文本差异", systemImage: "doc",
                                           description: Text("可能只修改了文件权限。"))
                } else {
                    ScrollView(wraps ? .vertical : [.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines.prefix(Self.lineLimit)) { DiffLineView(line: $0, wraps: wraps) }
                            if lines.count > Self.lineLimit {
                                Text("仅显示前 \(Self.lineLimit) 行，共 \(lines.count) 行")
                                    .font(.footnote).foregroundStyle(.secondary).padding()
                            }
                        }
                        .textSelection(.enabled)
                    }
                }
            } else if let error {
                ContentUnavailableView("无法读取差异", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text(file.path).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.head)
                Spacer(minLength: 8)
                LineCounts(additions: file.additions, deletions: file.deletions)
            }
            .padding(.horizontal).padding(.vertical, 6)
            .background(.bar)
        }
        .navigationTitle(file.fileName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(wraps ? "不换行" : "自动换行",
                   systemImage: wraps ? "arrow.left.and.right.text.vertical" : "text.alignleft") { wraps.toggle() }
            if aiEnabled {
                Button("AI 解释", systemImage: "sparkles") { explaining = true }
                    .accessibilityLabel("用 AI 解释这个文件的改动")
            }
        }
        .sheet(isPresented: $explaining) {
            AIExplainSheet(connection: connection, repositoryID: repository.id, request: AIExplainRequest(
                commit: commit, path: file.path, oldPath: file.oldPath, staged: commit == nil ? file.kind == "staged" : nil))
        }
        .task {
            guard lines == nil else { return }
            var query = ["path": file.path]
            if let oldPath = file.oldPath { query["oldPath"] = oldPath }
            if let commit { query["commit"] = commit }
            if file.kind == "staged" { query["staged"] = "1" }
            do {
                let response: DiffResponse = try await connection.client()
                    .get("v1/repositories/\(repository.id)/diff", query: query)
                lines = DiffLine.parse(response.diff)
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct DiffLine: Identifiable {
    enum Kind { case hunk, added, removed, context, note }
    let id: Int
    let kind: Kind
    let text: String
    let old: Int?
    let new: Int?

    /// Unified diff for one file → display lines with old/new line numbers; file headers are dropped.
    static func parse(_ diff: String) -> [DiffLine] {
        var result: [DiffLine] = []
        var old = 0, new = 0, inHunk = false
        func add(_ kind: Kind, _ text: some StringProtocol, old: Int? = nil, new: Int? = nil) {
            result.append(DiffLine(id: result.count, kind: kind, text: String(text), old: old, new: new))
        }
        var rows = diff.split(separator: "\n", omittingEmptySubsequences: false)
        if rows.last?.isEmpty == true { rows.removeLast() }
        for row in rows {
            if row.hasPrefix("diff --git ") {
                inHunk = false
            } else if let match = row.firstMatch(of: /^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@ ?(.*)/) {
                old = Int(match.1) ?? 0
                new = Int(match.2) ?? 0
                inHunk = true
                add(.hunk, match.3.isEmpty ? "···" : match.3)
            } else if !inHunk {
                if row.hasPrefix("Binary files") { add(.note, "二进制文件，无法显示文本差异") }
                else if row.hasPrefix("[Output truncated") { add(.note, "输出超过 2 MiB，已截断") }
            } else if row.hasPrefix("+") {
                add(.added, row.dropFirst(), new: new); new += 1
            } else if row.hasPrefix("-") {
                add(.removed, row.dropFirst(), old: old); old += 1
            } else if row.hasPrefix("\\") {
                add(.note, "文件末尾没有换行")
            } else if row.hasPrefix("[Output truncated") {
                add(.note, "输出超过 2 MiB，已截断")
            } else {
                add(.context, row.dropFirst(), old: old, new: new); old += 1; new += 1
            }
        }
        return result
    }
}

struct DiffLineView: View {
    let line: DiffLine
    let wraps: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if line.kind == .hunk || line.kind == .note {
                Text(line.text)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
            } else {
                Text(line.old.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                Text(line.new.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                Text(marker).frame(width: 16)
                    .foregroundStyle(line.kind == .added ? .green : line.kind == .removed ? .red : .secondary)
                Text(line.text.isEmpty ? " " : line.text)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: !wraps, vertical: true)
                    .padding(.trailing, 8)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.secondary)
        .frame(maxWidth: wraps ? .infinity : nil, alignment: .leading)
        .background(background)
    }

    private var marker: String {
        switch line.kind {
        case .added: return "+"
        case .removed: return "−"
        default: return ""
        }
    }

    private var background: Color {
        switch line.kind {
        case .added: return .green.opacity(0.14)
        case .removed: return .red.opacity(0.14)
        case .hunk: return .blue.opacity(0.08)
        default: return .clear
        }
    }
}
