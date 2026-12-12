import SwiftUI

struct RepositoryRow: View {
    let repository: Repository

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RepositoryAvatar(name: repository.name)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(repository.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 8)
                    if repository.summaryState == "cached" {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.caption2).foregroundStyle(.tertiary)
                            .accessibilityLabel("上次状态 · 待更新")
                            .accessibilityIdentifier("stale-summary")
                    }
                    if let date = repository.lastCommitDate {
                        Text(date, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(repository.parentLocation)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.head)
                status.padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var status: some View {
        if !repository.hasSummary {
            Pill(text: "状态待更新", icon: "clock")
        } else if repository.available {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { pills(branch: true) }
                VStack(alignment: .leading, spacing: 4) {
                    BranchLabel(name: repository.branch, behind: repository.behind ?? 0)
                    HStack(spacing: 6) { pills(branch: false) }
                }
            }
        } else {
            Pill(text: "无法读取此仓库", icon: "exclamationmark.triangle", color: .red)
        }
    }

    @ViewBuilder private func pills(branch: Bool) -> some View {
        if branch {
            // Ahead is shown as the "待推送" pill; behind stays on the branch.
            BranchLabel(name: repository.branch, behind: repository.behind ?? 0).layoutPriority(-1)
        }
        if repository.isDirty {
            Pill(text: "\(repository.changes ?? 0) 处改动", icon: "pencil", color: .orange)
        }
        if (repository.ahead ?? 0) > 0 {
            Pill(text: "\(repository.ahead ?? 0) 个待推送", icon: "arrow.up", color: Brand.indigo)
        }
        if repository.source == nil {
            Pill(text: "无远程", icon: "icloud.slash", color: .secondary).accessibilityLabel("没有远程备份")
        }
    }
}

struct BranchLabel: View {
    let name: String?
    var ahead = 0
    var behind = 0

    var body: some View {
        HStack(spacing: 6) {
            Label(name ?? "分离的 HEAD", systemImage: "arrow.triangle.branch")
                .lineLimit(1).truncationMode(.middle)
            if ahead > 0 { Text("↑\(ahead)").accessibilityLabel("领先 \(ahead) 个提交") }
            if behind > 0 { Text("↓\(behind)").accessibilityLabel("落后 \(behind) 个提交") }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

struct RepositoryDetailView: View {
    let connection: Connection
    let repository: Repository
    @Environment(Library.self) private var library
    @State private var picking: Repository?
    @State private var detail: RepositoryDetail?
    @State private var loadedRevision: UUID?
    @State private var error: String?
    @State private var loading = false
    @State private var loadID = UUID()
    @State private var tab = Tab.changes
    @State private var pendingOperation: String?
    @State private var operating = false
    @State private var operationMessage: String?
    @State private var commitMessage = ""
    @State private var commitDraft: CommitDraft?
    @State private var branchEditor: BranchEditorContext?
    /// Change kind whose full file list is pushed.
    @State private var fullList: String?
    @Environment(Assistant.self) private var assistant

    enum Tab { case changes, commits, branches }

    var body: some View {
        List {
            Section { header }
            if detail?.writable == false {
                Label("只读模式 · 在 Mac 上允许写入后刷新", systemImage: "lock")
                    .font(.callout).foregroundStyle(.secondary)
            }
            // AI first: what changed and what to do next, before the raw file list.
            if let detail, detail.ai == true, !detail.files.isEmpty {
                Section {
                    AIOverviewCard(connection: connection, repositoryID: repository.id, revision: detail.revision, ask: ask)
                        .id(detail.revision)
                }
            } else if let detail, detail.ai == false, !detail.files.isEmpty {
                Section {
                    Label("在 Mac 菜单栏 BranchPocket 填写 DeepSeek API Key，这里会显示改动的 AI 概览和下一步建议。",
                          systemImage: "sparkles")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            let children = library.children(of: repository)
            if !children.isEmpty {
                Section("包含的仓库 · \(children.count)") {
                    ForEach(children) { child in
                        NavigationLink(value: child) { RepositoryRow(repository: child) }
                    }
                }
            }
            if let detail {
                if operating || operationMessage != nil {
                    Section {
                        if operating { ProgressView("正在执行 Git 操作…") }
                        if let operationMessage { Text(operationMessage).font(.callout).textSelection(.enabled) }
                    }
                }
                Picker("内容", selection: $tab) {
                    Text("改动 \(Set(detail.files.map(\.path)).count)").tag(Tab.changes)
                    Text("提交").tag(Tab.commits)
                    Text("分支").tag(Tab.branches)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                switch tab {
                case .changes: changes(detail)
                case .commits: commits(detail)
                case .branches: branches(detail)
                }
            } else if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Button("重试") { Task { await load() } }
                }
            } else if loading {
                Section { HStack { Spacer(); ProgressView("读取 Git 状态…"); Spacer() } }
            }
        }
        .navigationTitle(repository.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let detail {
                Menu("同步", systemImage: "arrow.triangle.2.circlepath") {
                    ForEach(["pull", "push", "fetch"], id: \.self) { action in
                        let reason = syncReason(action, detail)
                        Button { startSync(action, detail) } label: {
                            Label(operationTitle(action), systemImage: action == "push" ? "arrow.up" : "arrow.down")
                            if let reason { Text(reason) }
                        }
                        .disabled(operating || loading || reason != nil)
                        .accessibilityIdentifier("sync-" + action)
                    }
                }
                .disabled(operating || loading)
            }
            let favorite = library.isFavorite(repository)
            Button(favorite ? "移出常用" : "加入常用", systemImage: favorite ? "star.fill" : "star") {
                Task { await library.toggleFavorite(repository) }
            }
            Button("添加到分组", systemImage: "folder.badge.plus") { picking = repository }
        }
        // The floating assistant works in the repository of the screen on top.
        .onAppear { assistant.repository = repository }
        .onChange(of: assistant.executions[repository.id]) { Task { await load() } }
        .navigationDestination(item: $fullList) { kind in
            FileListPage(title: Self.kinds.first { $0.0 == kind }?.1 ?? kind, kind: kind, detail: $detail,
                         operating: operating, message: operationMessage) { fileRow($0, detail: $1) }
                .refreshable { if !operating { await load() } }
        }
        .sheet(item: $picking) { repository in
            NavigationStack { GroupPicker(repository: repository) }
        }
        .sheet(item: $branchEditor) { context in
            BranchEditor(context: context, connection: connection, repository: repository) {
                await load()
                await library.refresh()
            }
        }
        .sheet(item: $commitDraft) { draft in
            CommitComposer(draft: draft, message: $commitMessage, generate: detail?.ai == true ? {
                let response: AICommitMessage = try await connection.client().post(
                    "v1/repositories/\(repository.id)/ai/commit-message", [String: String](), timeout: AI.timeout)
                return response.message
            } : nil) {
                await perform("commit", revision: draft.revision)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let detail { nextBar(detail) }
        }
        .task(id: connection.revision) {
            library.didVisit(repository)
            if loadedRevision != connection.revision { await load() }
        }
        .refreshable { if !operating { await load() } }
        .confirmationDialog("确认 Git 操作", isPresented: Binding(
            get: { pendingOperation != nil },
            set: { if !$0 { pendingOperation = nil } }
        ), titleVisibility: .visible) {
            if let action = pendingOperation {
                Button(operationTitle(action)) { Task { await perform(action) } }
            }
        } message: {
            Text(operationExplanation(pendingOperation ?? ""))
        }
    }

    private func operationTitle(_ action: String) -> String {
        ["fetch": "获取远程更新 (fetch)", "pull": "拉取 (pull)", "push": "推送 (push)",
         "commit": "提交 (commit)", "stage": "暂存", "unstage": "取消暂存"][action] ?? action
    }

    private func syncReason(_ action: String, _ detail: RepositoryDetail) -> String? {
        if action == "push", detail.branchOperations == true {
            return detail.branch == nil ? "请先切换到本地分支。" : ((detail.remotes ?? []).isEmpty ? "请先在 Mac 配置远程。" : nil)
        }
        return GitOperationAvailability(detail: detail).reason(for: action)
    }

    private func startSync(_ action: String, _ detail: RepositoryDetail) {
        if action == "push", detail.branchOperations == true {
            branchEditor = BranchEditorContext(action: .push, detail: detail, branch: detail.branch)
        } else { pendingOperation = action }
    }

    /// Opens the floating assistant on this repository with a request; it answers with a plan to confirm.
    private func ask(_ prompt: String) {
        assistant.present()
        Task { await assistant.conversation.send(prompt, connection: connection) }
    }

    private func operationExplanation(_ action: String) -> String {
        let target = detail?.upstream ?? "上游"
        switch action {
        case "fetch": return "获取所有远程的最新状态，不合并到当前工作分支。"
        case "pull": return "从 \(target) 拉取并快进合并到 \(detail?.branch ?? repository.name)。分叉时停止，不自动合并。"
        case "push": return "将当前分支的本地提交推送到 \(target)，不会强制覆盖远程历史。"
        default: return ""
        }
    }

    /// One primary action for where the repository stands, so the page leads with what to do next.
    @ViewBuilder private func nextBar(_ detail: RepositoryDetail) -> some View {
        if let next = GitOperationAvailability(detail: detail).nextAction {
            VStack(alignment: .leading, spacing: 8) {
                switch next {
                case .resolveConflicts:
                    Label("有冲突，请先在 Mac 解决后下拉刷新。", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                case .commit(let count):
                    primary("提交已暂存的 \(count) 个文件…",
                            icon: detail.ai == true ? "sparkles" : "checkmark.circle", id: "compose-commit",
                            note: "只提交暂存区；提交后再推送。") {
                        guard let revision = detail.revision else { return }
                        commitDraft = CommitDraft(branch: detail.branch ?? "分离的 HEAD", revision: revision,
                                                  files: detail.files.filter { $0.kind == "staged" })
                    }
                case .organize where detail.ai == true:
                    primary("让 AI 整理并提交", icon: "sparkles", id: "ai-organize",
                            note: "AI 给出暂存和提交计划，确认后才执行；也可点文件旁的加号手动暂存。") {
                        ask("查看当前所有未提交的改动，按主题分成一个或多个合适的提交，给出暂存和提交的计划，每个提交写好说明。")
                    }
                case .organize:
                    Text("点击文件旁的加号，把要提交的改动加入暂存区。").font(.caption).foregroundStyle(.secondary)
                case .publish:
                    primary("推送并建立跟踪", icon: "arrow.up", id: "next-push",
                            note: "当前分支还没有上游，可选择远程推送。", reason: syncReason("push", detail)) {
                        startSync("push", detail)
                    }
                case .pull(let count):
                    primary("拉取 \(count) 个提交", icon: "arrow.down", id: "next-pull",
                            note: operationExplanation("pull"), reason: syncReason("pull", detail)) {
                        startSync("pull", detail)
                    }
                case .push(let count):
                    primary("推送 \(count) 个提交", icon: "arrow.up", id: "next-push",
                            note: operationExplanation("push"), reason: syncReason("push", detail)) {
                        startSync("push", detail)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding().background(.regularMaterial)
        }
    }

    private func primary(_ title: String, icon: String, id: String, note: String, reason: String? = nil,
                         action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                Label(title, systemImage: icon).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(operating || loading || reason != nil)
            .accessibilityIdentifier(id)
            Text(reason ?? note).font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func perform(_ action: String, path: String? = nil, revision requestedRevision: String? = nil) async -> Bool {
        guard !operating, let revision = requestedRevision ?? detail?.revision else { return false }
        pendingOperation = nil
        operating = true
        operationMessage = nil
        defer { operating = false }
        var succeeded = false
        do {
            let result = try await connection.client().operate(repository.id, action: action,
                revision: revision, path: path, message: action == "commit" ? commitMessage : nil)
            operationMessage = operationTitle(action) + "：" + result.message
            succeeded = true
            if action == "commit" { commitMessage = "" }
        } catch {
            operationMessage = error.localizedDescription + "\n请检查刷新后的状态再重试。"
        }
        await load()
        await library.refresh()
        return succeeded
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
        RepositoryAvatar(name: repository.name, size: 44)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let detail {
                    BranchLabel(name: detail.branch, ahead: detail.ahead, behind: detail.behind)
                        .font(.subheadline).foregroundStyle(.primary)
                } else if repository.hasSummary {
                    BranchLabel(name: repository.branch, ahead: repository.ahead ?? 0, behind: repository.behind ?? 0)
                } else {
                    Text("正在读取分支…").font(.subheadline).foregroundStyle(.secondary)
                }
                if let upstream = detail != nil ? detail?.upstream : repository.upstream {
                    Text("→ \(upstream)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Text(repository.path)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.head).textSelection(.enabled)
            if let error, detail != nil {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
        }
        }
    }

    private static let kinds = [("conflict", "冲突"), ("staged", "已暂存"), ("unstaged", "未暂存"), ("untracked", "未跟踪")]

    @ViewBuilder private func changes(_ detail: RepositoryDetail) -> some View {
        if detail.files.isEmpty {
            Section {
                ContentUnavailableView {
                    AllCleanIllustration()
                    Text("工作区干净").font(.title3.weight(.bold))
                } description: {
                    Text("没有未提交的改动。")
                }
            }
        }
        ForEach(Self.kinds, id: \.0) { kind, title in
            let files = detail.files.filter { $0.kind == kind }
            if !files.isEmpty {
                Section {
                    // Long sections show a preview here; the full list is one level down.
                    ForEach(files.prefix(3)) { file in fileRow(file, detail: detail) }
                    if files.count > 3 {
                        // Pushed by state, not a NavigationLink, so the page stays open when staging there
                        // shrinks this section to 3 or fewer and the row disappears.
                        Button { fullList = kind } label: {
                            HStack {
                                Text("显示更多 · 共 \(files.count) 个").foregroundStyle(.tint)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("show-all-" + kind)
                    }
                } header: {
                    Text("\(title) · \(files.count)")
                } footer: {
                    if kind == "untracked" { Text("新文件暂存后才会包含在提交中。") }
                    if detail.writable != false && kind == "unstaged" { Text("点击加号选择本次要提交的改动。") }
                    if detail.writable != false && kind == "staged" { Text("这些改动将包含在下一次提交中；减号仅取消暂存，保留工作区内容。") }
                    if kind == "conflict" { Text("请先在 Mac 解决冲突，再刷新。") }
                }
            }
        }
    }

    private func fileRow(_ file: FileChange, detail: RepositoryDetail) -> some View {
        let kind = file.kind
        return HStack(spacing: 12) {
            if kind == "untracked" || kind == "conflict" {
                FileRow(file: file)
            } else {
                NavigationLink {
                    FileDiffView(connection: connection, repository: repository, file: file, commit: nil, aiEnabled: detail.ai == true)
                } label: { FileRow(file: file) }
                .accessibilityIdentifier("file-row")
            }
            if kind != "conflict", detail.revision != nil {
                let action = kind == "staged" ? "unstage" : "stage"
                Button { Task { await perform(action, path: file.path) } } label: {
                    Image(systemName: kind == "staged" ? "minus.circle" : "plus.circle")
                        .font(.title3).frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(operationTitle(action) + " " + file.path)
                .disabled(operating || loading)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if kind != "conflict", detail.revision != nil {
                let action = kind == "staged" ? "unstage" : "stage"
                Button(operationTitle(action)) { Task { await perform(action, path: file.path) } }
                    .tint(kind == "staged" ? .orange : .blue)
                    .disabled(operating || loading)
            }
        }
    }

    @ViewBuilder private func commits(_ detail: RepositoryDetail) -> some View {
        Section {
            if detail.commits.isEmpty {
                ContentUnavailableView("暂无提交", systemImage: "clock")
            }
            ForEach(detail.commits) { commit in
                NavigationLink {
                    CommitDetailView(connection: connection, repository: repository, commit: commit, aiEnabled: detail.ai == true)
                } label: { CommitRow(commit: commit) }
                .accessibilityIdentifier("commit-row")
            }
        } footer: {
            if detail.commits.count >= 100 { Text("显示最近 100 个提交") }
        }
    }

    @ViewBuilder private func branches(_ detail: RepositoryDetail) -> some View {
        let local = detail.branches.filter { !$0.remote }
        let remote = detail.branches.filter(\.remote)
        Section {
            Button("新建分支", systemImage: "plus") {
                branchEditor = BranchEditorContext(action: .create, detail: detail)
            }
            .disabled(operating || loading || detail.branchOperations != true)
            if detail.branchOperations != true && detail.writable != false {
                Text("请更新 Mac 服务以启用分支管理。").font(.caption).foregroundStyle(.secondary)
            }
        }
        if local.isEmpty && remote.isEmpty {
            Section { ContentUnavailableView("尚未创建分支", systemImage: "arrow.triangle.branch") }
        }
        if !local.isEmpty {
            Section("本地 · \(local.count)") {
                ForEach(local) { branch in
                    Menu {
                        ForEach(BranchAction.localActions, id: \.self) { action in
                            Button(action.title, role: action == .delete ? .destructive : nil) {
                                branchEditor = BranchEditorContext(action: action, detail: detail, branch: branch.name)
                            }
                            .disabled((action == .delete || action == .switchBranch) && branch.current)
                        }
                    } label: { BranchRow(branch: branch) }
                    .disabled(operating || loading || detail.branchOperations != true)
                }
            }
        }
        if !remote.isEmpty {
            Section("远程 · \(remote.count)") {
                ForEach(remote) { branch in
                    Button {
                        branchEditor = BranchEditorContext(action: .track, detail: detail, remoteBranch: branch.name)
                    } label: { BranchRow(branch: branch) }
                    .disabled(operating || loading || detail.branchOperations != true)
                }
            }
        }
    }

    @MainActor private func load() async {
        loadID = UUID()
        let requestID = loadID
        let revision = connection.revision
        loading = true
        defer { if loadID == requestID { loading = false } }
        do {
            let loaded: RepositoryDetail = try await connection.client().get("v1/repositories/\(repository.id)")
            guard loadID == requestID, connection.revision == revision, !Task.isCancelled else { return }
            detail = loaded
            loadedRevision = revision
            error = nil
        } catch is CancellationError {
        } catch let failure as URLError where failure.code == .cancelled {
        } catch {
            guard loadID == requestID, connection.revision == revision else { return }
            self.error = error.localizedDescription
        }
    }
}

/// Every file of one change kind. Reads the detail through a binding so stage/unstage updates it in place.
private struct FileListPage<Row: View>: View {
    let title: String
    let kind: String
    @Binding var detail: RepositoryDetail?
    let operating: Bool
    let message: String?
    let row: (FileChange, RepositoryDetail) -> Row

    var body: some View {
        let files = detail?.files.filter { $0.kind == kind } ?? []
        List {
            if operating || message != nil {
                Section {
                    if operating { ProgressView("正在执行 Git 操作…") }
                    if let message { Text(message).font(.callout).textSelection(.enabled) }
                }
            }
            Section {
                if files.isEmpty {
                    ContentUnavailableView("没有\(title)的文件", systemImage: "checkmark.circle")
                }
                if let detail { ForEach(files) { row($0, detail) } }
            }
        }
        .navigationTitle("\(title) · \(files.count)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CommitRow: View {
    let commit: Commit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(commit.subject).font(.subheadline).lineLimit(2)
            HStack(spacing: 6) {
                Text(commit.shortHash).font(.caption.monospaced())
                Text(commit.author).lineLimit(1)
                Spacer(minLength: 4)
                if let date = commit.date { Text(date, format: .relative(presentation: .named)) }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
    }
}

struct BranchRow: View {
    let branch: Branch

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(branch.name).font(.subheadline.weight(branch.current ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.middle)
                if let upstream = branch.upstream {
                    Text("跟踪 \(upstream)\(trackText)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if branch.current {
                Text("当前").font(.caption.weight(.medium)).foregroundStyle(.tint)
            } else if let date = branch.date {
                Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var trackText: String {
        guard let track = branch.track else { return "" }
        if track == "gone" { return " · 上游已删除" }
        let parts = track.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let arrows = parts.compactMap { part -> String? in
            if part.hasPrefix("ahead ") { return "↑" + part.dropFirst(6) }
            if part.hasPrefix("behind ") { return "↓" + part.dropFirst(7) }
            return nil
        }
        return arrows.isEmpty ? "" : " · " + arrows.joined(separator: " ")
    }
}
