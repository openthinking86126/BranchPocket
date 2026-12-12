import SwiftUI

struct GitOperationAvailability {
    let detail: RepositoryDetail
    var stagedCount: Int { detail.files.filter { $0.kind == "staged" }.count }

    func reason(for action: String) -> String? {
        if detail.writable == false { return "设备只读，请在 Mac 上允许写入后刷新。" }
        guard detail.revision != nil else { return "请更新 Mac 服务后使用 Git 操作。" }
        if action == "fetch" { return nil }
        if action == "commit" {
            if detail.files.contains(where: { $0.kind == "conflict" }) { return "请先在 Mac 解决冲突。" }
            return stagedCount == 0 ? "先点击文件旁的加号，将要提交的改动加入暂存区。" : nil
        }
        guard detail.branch != nil, detail.upstream != nil else { return "请先在 Mac 为当前分支设置上游。" }
        if action == "pull" {
            if !detail.files.isEmpty { return "拉取前请先提交或在 Mac 处理工作区改动。" }
            if detail.ahead > 0 && detail.behind > 0 { return "分支已分叉，请在 Mac 合并或变基。" }
        }
        if action == "push" && detail.behind > 0 { return "推送前请先处理落后的远程提交。" }
        return nil
    }

    enum NextAction: Equatable { case resolveConflicts, commit(Int), organize, publish, pull(Int), push(Int) }

    /// The one thing the repository needs next, in workflow order; nil when there is nothing to do.
    var nextAction: NextAction? {
        guard detail.revision != nil else { return nil }
        if detail.files.contains(where: { $0.kind == "conflict" }) { return .resolveConflicts }
        if stagedCount > 0 { return .commit(stagedCount) }
        if !detail.files.isEmpty { return .organize }
        if detail.branch != nil, detail.upstream == nil, !(detail.remotes ?? []).isEmpty,
           detail.branchOperations == true { return .publish }
        if detail.behind > 0 { return .pull(detail.behind) }
        if detail.ahead > 0 { return .push(detail.ahead) }
        return nil
    }
}

struct CommitDraft: Identifiable {
    let id = UUID()
    let branch: String
    let revision: String
    let files: [FileChange]
}

struct CommitComposer: View {
    let draft: CommitDraft
    @Binding var message: String
    /// Drafts a message from the staged diff on the Mac; nil when the Mac has no AI key.
    var generate: (() async throws -> String)? = nil
    let submit: () async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var submitting = false
    @State private var failed = false
    @State private var generating = false
    @State private var generateError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(draft.branch, systemImage: "arrow.triangle.branch")
                    TextField("简要说明这次改动", text: $message, axis: .vertical)
                        .lineLimit(4...8)
                        .accessibilityIdentifier("commit-message")
                    if generate != nil {
                        Button { Task { await draftWithAI() } } label: {
                            HStack {
                                Label(generating ? "AI 正在生成…" : "AI 生成", systemImage: "sparkles")
                                Spacer()
                                if generating { ProgressView() }
                            }
                        }
                        .disabled(generating)
                        .accessibilityLabel("用 AI 根据已暂存改动生成提交说明")
                        if let generateError {
                            Label(generateError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                        }
                    }
                } header: { Text("提交说明") } footer: {
                    Text("提交只保存到本地仓库，不会自动推送。最多 4000 字。")
                }
                Section("本次提交 · \(draft.files.count) 个已暂存文件") {
                    ForEach(draft.files) { file in FileRow(file: file) }
                }
                if failed {
                    Section {
                        Label("提交未确认成功。请返回查看操作结果和最新状态，避免重复提交。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    Button {
                        submitting = true
                        Task {
                            let success = await submit()
                            submitting = false
                            if success { dismiss() } else { failed = true }
                        }
                    } label: {
                        HStack {
                            Text("确认提交到本地")
                            Spacer()
                            if submitting { ProgressView() }
                        }
                    }
                    .disabled(submitting || failed || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message.count > 4000)
                }
            }
            .disabled(submitting || generating)
            .navigationTitle("提交改动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(failed ? "返回检查" : "取消") { dismiss() }.disabled(submitting)
                }
            }
        }
        .interactiveDismissDisabled(submitting)
        // AI first: an empty message gets a draft right away; the user only edits and confirms.
    }

    @MainActor private func draftWithAI() async {
        guard let generate, !generating else { return }
        generating = true
        generateError = nil
        do { message = try await generate() } catch is CancellationError {
        } catch { generateError = error.localizedDescription }
        generating = false
    }
}
