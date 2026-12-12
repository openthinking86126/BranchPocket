import SwiftUI

struct BranchOperationRequest: Encodable {
    let action: String
    let revision: String
    let branch: String
    var start: String? = nil
    var checkout: Bool? = nil
    var newName: String? = nil
    var remote: String? = nil
    var remoteName: String? = nil
    var setUpstream: Bool? = nil
    var remoteBranch: String? = nil
    var createLocal: Bool? = nil
}

enum BranchAction: String, CaseIterable {
    case create = "createBranch", switchBranch = "switchBranch", delete = "deleteBranch"
    case rename = "renameBranch", push = "pushBranch", track = "trackBranch"
    static let localActions: [Self] = [.switchBranch, .push, .track, .rename, .delete]
    var title: String {
        switch self {
        case .create: return "新建分支"
        case .switchBranch: return "切换分支"
        case .delete: return "删除本地分支"
        case .rename: return "重命名分支"
        case .push: return "推送分支"
        case .track: return "跟踪远程分支"
        }
    }
}

struct BranchEditorContext: Identifiable {
    let id = UUID()
    let action: BranchAction
    let detail: RepositoryDetail
    var branch: String? = nil
    var remoteBranch: String? = nil
}

struct BranchEditor: View {
    let context: BranchEditorContext
    let connection: Connection
    let repository: Repository
    let refresh: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedLocal: String
    @State private var start = "HEAD"
    @State private var customSHA = ""
    @State private var checkout = true
    @State private var remote: String
    @State private var remoteName: String
    @State private var remoteBranch: String
    @State private var createLocal: Bool
    @State private var setUpstream = true
    @State private var running = false
    @State private var failure: String?

    init(context: BranchEditorContext, connection: Connection, repository: Repository, refresh: @escaping () async -> Void) {
        self.context = context
        self.connection = connection
        self.repository = repository
        self.refresh = refresh
        let local = context.branch ?? context.detail.branch ?? ""
        let remoteRef = context.remoteBranch ?? context.detail.branches.first(where: \.remote)?.name ?? ""
        _name = State(initialValue: context.action == .rename ? local : (context.remoteBranch.map { String($0.split(separator: "/").dropFirst().joined(separator: "/")) } ?? ""))
        _selectedLocal = State(initialValue: local)
        let remotes = context.detail.remotes ?? []
        let upstream = context.detail.branches.first { !$0.remote && $0.name == local }?.upstream
        let upstreamRemote = remotes.sorted { $0.count > $1.count }.first { upstream?.hasPrefix($0 + "/") == true }
        _remote = State(initialValue: upstreamRemote ?? (remotes.contains("origin") ? "origin" : remotes.first ?? ""))
        _remoteName = State(initialValue: upstreamRemote.flatMap { remote in upstream.map { String($0.dropFirst(remote.count + 1)) } } ?? local)
        _remoteBranch = State(initialValue: remoteRef)
        _createLocal = State(initialValue: context.remoteBranch != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("当前分支") {
                    Text(context.detail.branch ?? "分离的 HEAD").textSelection(.enabled)
                }
                fields
                Section {
                    Text(explanation).font(.callout).foregroundStyle(.secondary)
                    if let failure {
                        Text(failure).foregroundStyle(.red).textSelection(.enabled)
                        Text("请返回刷新后的分支列表检查状态，再重新操作。草稿页面不会自动重试。")
                            .font(.caption)
                    }
                    Button(context.action.title, role: context.action == .delete ? .destructive : nil) {
                        Task { await execute() }
                    }
                    .disabled(!valid || running || failure != nil)
                    if running { ProgressView("正在执行…") }
                }
            }
            .disabled(running)
            .navigationTitle(context.action.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(failure == nil ? "取消" : "返回检查") { dismiss() }.disabled(running)
                }
            }
        }
        .interactiveDismissDisabled(running)
    }

    @ViewBuilder private var fields: some View {
        switch context.action {
        case .create:
            Section("新分支") {
                TextField("分支名称，例如 feature/login", text: $name)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("起点", selection: $start) {
                    Text("当前提交（HEAD）").tag("HEAD")
                    Text("指定提交 SHA").tag("custom")
                    ForEach(context.detail.commits) { commit in
                        Text("\(commit.shortHash) · \(commit.subject)").tag(commit.hash)
                    }
                }
                if start == "custom" { TextField("提交 SHA", text: $customSHA).textInputAutocapitalization(.never).autocorrectionDisabled() }
                Toggle("创建后切换到新分支", isOn: $checkout)
            }
        case .rename:
            Section("重命名") {
                LabeledContent("原名称", value: selectedLocal)
                TextField("新名称", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        case .delete, .switchBranch:
            Section("目标本地分支") { Text(selectedLocal).textSelection(.enabled) }
        case .push:
            Section("推送目标") {
                LabeledContent("本地分支", value: selectedLocal)
                if (context.detail.remotes ?? []).isEmpty {
                    Text("尚未配置远程，请先在 Mac 添加 origin 等远程仓库。").foregroundStyle(.secondary)
                }
                Picker("远程", selection: $remote) {
                    ForEach(context.detail.remotes ?? [], id: \.self) { Text($0).tag($0) }
                }
                TextField("远程分支名称", text: $remoteName).textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("设为此本地分支的上游", isOn: $setUpstream)
            }
        case .track:
            Section("跟踪关系") {
                if !context.detail.branches.contains(where: \.remote) {
                    Text("暂无远程分支，请先配置远程并点击“获取”。").foregroundStyle(.secondary)
                }
                Picker("远程分支", selection: $remoteBranch) {
                    ForEach(context.detail.branches.filter(\.remote)) { Text($0.name).tag($0.name) }
                }
                Toggle("新建本地跟踪分支", isOn: $createLocal)
                if createLocal {
                    TextField("新本地分支名称", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("创建后切换", isOn: $checkout)
                } else {
                    Picker("本地分支", selection: $selectedLocal) {
                        ForEach(context.detail.branches.filter { !$0.remote }) { Text($0.name).tag($0.name) }
                    }
                }
            }
        }
    }

    private var explanation: String {
        switch context.action {
        case .create: return "从所选提交创建本地分支。切换前工作区必须干净；未勾选切换时保持当前分支。"
        case .switchBranch: return "切换工作区到此分支。存在未处理改动时停止，不会丢弃文件。"
        case .delete: return "仅删除所选本地分支，不删除远程。当前分支、其他工作树使用中的分支及 Git 判定未合并的分支不能删除。"
        case .rename: return "更改本地分支名称，保留现有上游设置。不会重命名远程分支。"
        case .push: return "将本地分支推送到所选远程及分支名称。首次推送会创建远程分支；已有分支仅允许快进更新，不强推。"
        case .track: return "选择已获取的远程分支。设置现有分支上游不会合并或移动本地提交；新建跟踪分支从远程分支起点创建。列表过旧时先返回点击“获取”。"
        }
    }

    private var valid: Bool {
        guard context.detail.revision != nil else { return false }
        switch context.action {
        case .create: return !name.trimmingCharacters(in: .whitespaces).isEmpty && (start != "custom" || !customSHA.isEmpty)
        case .rename: return !name.isEmpty && name != selectedLocal
        case .push: return !selectedLocal.isEmpty && !remote.isEmpty && !remoteName.isEmpty
        case .track: return !remoteBranch.isEmpty && !(createLocal ? name : selectedLocal).isEmpty
        default: return !selectedLocal.isEmpty
        }
    }

    @MainActor private func execute() async {
        guard let revision = context.detail.revision, !running else { return }
        running = true
        var request = BranchOperationRequest(action: context.action.rawValue, revision: revision,
            branch: context.action == .create || (context.action == .track && createLocal) ? name : selectedLocal)
        request.start = start == "custom" ? customSHA : start
        request.checkout = checkout
        request.newName = name
        request.remote = remote
        request.remoteName = remoteName
        request.setUpstream = setUpstream
        request.remoteBranch = remoteBranch
        request.createLocal = createLocal
        do {
            _ = try await connection.client().branchOperation(repository.id, request: request)
            await refresh()
            running = false
            dismiss()
        } catch {
            failure = error.localizedDescription
            await refresh()
            running = false
        }
    }
}
