import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(Assistant.self) private var assistant
    @State private var query = ""
    @State private var showSettings = false
    @State private var showPairing = false
    @State private var picking: Repository?
    @State private var naming: Naming?
    @State private var nameText = ""
    @State private var deleting: CustomGroup?

    enum Naming { case newGroup, renameGroup(CustomGroup), renameSource(String) }

    private var connection: Connection { library.connection }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !query.isEmpty {
                    searchSection
                } else if !library.repositories.isEmpty {
                    HomeHero()
                    if let error = library.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange).card(padding: 12)
                    }
                    attentionSection
                    favoritesSection
                    smartGroups
                    groupList("按文件夹", library.folders.map { .folder($0) }) { group in
                        if case .folder(let root) = group { Text(root) }  // full path on the Mac
                    }
                    groupList("按来源", library.sources.map { .source($0) }
                              + (library.repositories(in: .otherSources).isEmpty ? [] : [.otherSources])) { group in
                        if case .source(let source?) = group {
                            Button("重命名", systemImage: "pencil") { name(.renameSource(source), library.sourceName(source)) }
                        }
                    }
                    customGroups
                    RemainingSummaries()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color(.systemGroupedBackground))
        .searchable(text: $query, prompt: "搜索全部仓库")
        .overlay { emptyState }
        .navigationTitle(connection.deviceName)
        .onAppear { assistant.repository = nil }
        .navigationDestination(for: RepositoryGroup.self) { GroupRepositoryList(group: $0) }
        .navigationDestination(for: Repository.self) { repository in
            RepositoryDetailView(connection: connection, repository: repository)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("连接设置", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack { ConnectionView(connection: connection) }
        }
        .sheet(isPresented: $showPairing) {
            NavigationStack { PairingView(connection: connection) }
        }
        .sheet(item: $picking) { repository in
            NavigationStack { GroupPicker(repository: repository) }
        }
        .alert(namingTitle, isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }) {
            TextField("名称", text: $nameText)
            Button("取消", role: .cancel) {}
            // Capture now: dismissing the alert clears `naming` before the task runs.
            Button("保存") { let action = naming; Task { await saveName(action) } }
        }
        .confirmationDialog("删除分组“\(deleting?.name ?? "")”？", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible) {
            Button("删除分组", role: .destructive) {
                if let id = deleting?.id {
                    Task { await library.updateGroups { $0.groups.removeAll { $0.id == id } } }
                }
            }
        } message: {
            Text("只删除分组，不影响其中的仓库。所有设备同步生效。")
        }
        // Returning from a pushed page re-runs .task; only reload when the connection changed.
        .task(id: connection.revision) {
            if library.loadedRevision != connection.revision { await library.refresh() }
        }
        .refreshable { await library.refresh() }
    }

    // MARK: Sections

    /// The question the app answers first: what did my computer (or the AI on it) leave for me?
    @ViewBuilder private var attentionSection: some View {
        let attention = library.pendingWork
        if !attention.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink(value: RepositoryGroup.attention) {
                    HStack {
                        SectionTitle(title: "待提交与推送")
                        Text("需要处理 \(library.repositories(in: .attention).count)").font(.subheadline)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .contentShape(Rectangle())  // The whole header row is tappable, not just its text.
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("attention-link")
                VStack(spacing: 0) {
                    ForEach(Array(attention.prefix(4).enumerated()), id: \.element.id) { index, repository in
                        if index > 0 { Divider().padding(.leading, 56) }
                        repositoryLink(repository)
                    }
                }
                .card(padding: 12)
            }
        } else if library.remainingSummaryCount == 0 {
            HStack(spacing: 14) {
                AllCleanIllustration().scaleEffect(0.8).frame(width: 88, height: 80)
                VStack(alignment: .leading, spacing: 4) {
                    Text("全部妥当").font(.headline)
                    Text("没有未提交的改动，也没有待推送的提交。").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }

    @ViewBuilder private var favoritesSection: some View {
        let favorites = library.repositories(in: .favorites)
        if !favorites.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink(value: RepositoryGroup.favorites) {
                    SectionTitle(title: "常用", detail: "\(favorites.count)").foregroundStyle(.primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(favorites) { repository in
                            NavigationLink(value: repository) { FavoriteTile(repository: repository) }
                                .buttonStyle(.plain)
                                .repositoryActions(repository, picking: $picking)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollClipDisabled()
            }
        }
    }

    private var smartGroups: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "智能分组")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach([RepositoryGroup.attention, .active, .stale, .all], id: \.self) { group in
                    NavigationLink(value: group) { GroupTile(group: group) }.buttonStyle(.plain)
                        .accessibilityIdentifier("smart-" + library.title(group))
                }
            }
        }
    }

    private func groupList<Menu: View>(_ title: String, _ groups: [RepositoryGroup],
                                       @ViewBuilder menu: @escaping (RepositoryGroup) -> Menu) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element) { index, group in
                    if index > 0 { Divider().padding(.leading, 52) }
                    NavigationLink(value: group) { GroupRow(group: group) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("group-" + library.title(group))
                        .contextMenu { menu(group) }
                }
            }
            .card(padding: 4)
        }
    }

    private var customGroups: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: "我的分组")
                Button("新建分组", systemImage: "plus.circle.fill") { name(.newGroup, "") }
                    .labelStyle(.iconOnly).font(.title3).foregroundStyle(Brand.indigo)
            }
            if library.groups.groups.isEmpty {
                HStack(spacing: 12) {
                    EmptyBoxIllustration(symbol: "folder.badge.plus", color: Brand.indigo)
                        .scaleEffect(0.6).frame(width: 70, height: 66)
                    Text("长按任意仓库，可以加入常用或添加到分组。分组保存在电脑上，所有设备共享。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .card(padding: 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(library.groups.groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { Divider().padding(.leading, 52) }
                        NavigationLink(value: RepositoryGroup.custom(group.id)) { GroupRow(group: .custom(group.id)) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("重命名", systemImage: "pencil") { name(.renameGroup(group), group.name) }
                                Button("删除", systemImage: "trash", role: .destructive) { deleting = group }
                            }
                    }
                }
                .card(padding: 4)
            }
        }
    }

    @ViewBuilder private var searchSection: some View {
        if !searchResults.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, repository in
                    if index > 0 { Divider().padding(.leading, 56) }
                    repositoryLink(repository)
                }
            }
            .card(padding: 12)
            .padding(.top, 8)
        }
    }

    private func repositoryLink(_ repository: Repository) -> some View {
        NavigationLink(value: repository) { RepositoryRow(repository: repository).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("repository-row")
            .repositoryActions(repository, picking: $picking)
            .onAppear { library.prioritize([repository.id]) }
    }

    private var searchResults: [Repository] {
        library.repositories.filter { $0.location.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder private var emptyState: some View {
        if !connection.isConfigured {
            ContentUnavailableView {
                ConnectIllustration()
                Text(connection.unpaired ? "已解除配对" : "把电脑装进口袋").font(.title2.weight(.bold)).fontDesign(.rounded)
            } description: {
                Text(connection.unpaired
                     ? "这台 Mac 已在菜单栏移除了本机。重新输入配对码即可继续使用。"
                     : "在 Mac 上打开 BranchPocket，手机输入菜单栏显示的配对码，就能随时看到代码改动、提交和推送。")
            } actions: {
                Button(connection.unpaired ? "重新配对" : "连接 Mac") { showPairing = true }
                    .buttonStyle(.borderedProminent).tint(Brand.indigo)
            }
        } else if library.repositories.isEmpty && library.loading {
            VStack(spacing: 16) {
                HeroIllustration().padding(24).background(Brand.hero, in: Circle())
                ProgressView("正在连接 \(connection.deviceName)…")
            }
        } else if library.repositories.isEmpty, let error = library.error {
            ContentUnavailableView {
                EmptyBoxIllustration(symbol: "wifi.exclamationmark", color: Brand.coral)
                Text("暂时连不上电脑").font(.title3.weight(.bold))
            } description: {
                Text(error)
            } actions: {
                Button("重试") { Task { await library.refresh() } }.buttonStyle(.borderedProminent).tint(Brand.indigo)
                Button("检查连接设置") { showSettings = true }
            }
        } else if library.repositories.isEmpty && library.loadedRevision != nil {
            ContentUnavailableView {
                EmptyBoxIllustration(symbol: "folder")
                Text("没有找到仓库").font(.title3.weight(.bold))
            } description: {
                Text("检查电脑上配置的共享代码目录。")
            }
        } else if !query.isEmpty && searchResults.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }

    private var namingTitle: String {
        switch naming {
        case .newGroup: return "新建分组"
        case .renameGroup: return "重命名分组"
        case .renameSource: return "重命名来源"
        case nil: return ""
        }
    }

    private func name(_ action: Naming, _ current: String) {
        nameText = current
        naming = action
    }

    private func saveName(_ action: Naming?) async {
        let name = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let action else { return }
        let text = String(name.prefix(40))
        switch action {
        case .newGroup:
            let id = UUID().uuidString
            await library.updateGroups { $0.groups.append(CustomGroup(id: id, name: text, repositories: [])) }
        case .renameGroup(let group):
            await library.updateGroups { document in
                if let index = document.groups.firstIndex(where: { $0.id == group.id }) { document.groups[index].name = text }
            }
        case .renameSource(let source):
            await library.updateGroups { $0.sourceNames[source] = text }
        }
    }
}

/// Greeting, computer, how it is reached, and a one-line answer to "is everything OK?".
struct HomeHero: View {
    @Environment(Library.self) private var library

    var body: some View {
        let attention = library.pendingWork.count
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                Text(greeting).font(.subheadline.weight(.medium)).opacity(0.85)
                Text(headline(attention)).font(.title2.weight(.bold)).fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                route
                if library.summaryLoading {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: Double(library.updatedSummaryCount), total: Double(max(library.repositories.count, 1)))
                            .tint(.white)
                        Text("正在更新状态 · \(library.updatedSummaryCount)/\(library.repositories.count)")
                            .font(.caption).opacity(0.85).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("repository-loading-status")
                }
            }
            Spacer(minLength: 0)
            HeroIllustration()
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Brand.hero, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Brand.indigo.opacity(0.3), radius: 16, y: 8)
        .padding(.top, 4)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        default: return "晚上好"
        }
    }

    private func headline(_ attention: Int) -> String {
        if attention > 0 { return "\(attention) 个仓库有改动待处理" }
        if library.remainingSummaryCount > 0 { return "\(library.repositories.count) 个仓库" }
        return "一切都已妥当"
    }

    private var route: some View {
        let (text, icon): (String, String) =
            library.showingSnapshot ? (library.error == nil ? "上次状态 · 正在连接" : "离线 · 显示上次状态", "clock.arrow.circlepath")
            : ("局域网", "wifi")
        return Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.white.opacity(0.2), in: Capsule())
            .accessibilityIdentifier("connection-route")
    }
}

struct GroupTile: View {
    let group: RepositoryGroup
    @Environment(Library.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: group.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(group.color.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer()
                Text("\(library.repositories(in: group).count)")
                    .font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Text(library.title(group)).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

struct GroupRow: View {
    let group: RepositoryGroup
    @Environment(Library.self) private var library

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: group.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(group.color)
                .frame(width: 32, height: 32)
                .background(group.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(library.title(group)).foregroundStyle(.primary).lineLimit(1)
            Spacer()
            Text("\(library.repositories(in: group).count)").foregroundStyle(.secondary).monospacedDigit()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct FavoriteTile: View {
    let repository: Repository

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                RepositoryAvatar(name: repository.name, size: 34)
                Spacer()
                Image(systemName: "star.fill").font(.caption).foregroundStyle(Brand.sun)
            }
            Text(repository.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if repository.isDirty {
                Pill(text: "\(repository.changes ?? 0) 处改动", color: .orange)
            } else if let date = repository.lastCommitDate {
                Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("状态待更新").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 132, alignment: .leading)
        .card(padding: 12)
    }
}

/// Repositories deliberately left for later (long untouched), with a way to refresh them now.
struct RemainingSummaries: View {
    @Environment(Library.self) private var library

    var body: some View {
        if !library.summaryLoading && (library.remainingSummaryCount > 0 || library.summaryError != nil) {
            HStack(spacing: 12) {
                Image(systemName: library.summaryError == nil ? "moon.zzz.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(library.summaryError == nil ? Brand.violet : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(library.summaryError ?? "\(library.remainingSummaryCount) 个久未改动的仓库按需更新")
                        .font(.subheadline)
                    Text("显示的是上次记录的状态").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(library.summaryError == nil ? "更新剩余仓库" : "重试更新状态") { library.refreshRemaining() }
                    .buttonStyle(.bordered).controlSize(.small).tint(Brand.indigo)
            }
            .card(padding: 14)
            .accessibilityIdentifier("repository-loading-status")
        }
    }
}

struct GroupRepositoryList: View {
    let group: RepositoryGroup
    @Environment(Library.self) private var library
    @Environment(Assistant.self) private var assistant
    @AppStorage("repositorySort") private var sort = Sort.recent
    @State private var picking: Repository?

    enum Sort: String { case recent, name }

    private var visible: [Repository] {
        let repositories = library.repositories(in: group)
        switch sort {
        case .name:
            return repositories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .recent:
            return repositories.sorted { ($0.lastCommitDate ?? .distantPast) > ($1.lastCommitDate ?? .distantPast) }
        }
    }

    var body: some View {
        List {
            RepositoryLoadingStatus()
            if visible.isEmpty && library.remainingSummaryCount > 0 {
                Text("部分仓库状态尚未更新，分组结果会随更新补齐。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(visible) { repository in
                NavigationLink(value: repository) { RepositoryRow(repository: repository) }
                    .accessibilityIdentifier("repository-row")
                    .repositoryActions(repository, picking: $picking)
                    .onAppear { library.prioritize([repository.id]) }
                    .swipeActions {
                        if case .custom(let id) = group {
                            Button("移出", systemImage: "minus.circle", role: .destructive) {
                                Task { await library.toggle(repository, in: id) }
                            }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .overlay {
            if visible.isEmpty && library.remainingSummaryCount == 0 {
                ContentUnavailableView {
                    if group == .attention { AllCleanIllustration() }
                    else { EmptyBoxIllustration(symbol: group.icon, color: group.color) }
                    Text(group == .attention ? "全部妥当" : library.title(group)).font(.title3.weight(.bold))
                } description: {
                    Text(group.emptyMessage)
                }
            }
        }
        .navigationTitle(library.title(group))
        .onAppear { assistant.repository = nil }
        .toolbar {
            Menu("排序", systemImage: "arrow.up.arrow.down") {
                Picker("排序", selection: $sort) {
                    Label("最近提交", systemImage: "clock").tag(Sort.recent)
                    Label("名称", systemImage: "abc").tag(Sort.name)
                }
            }
        }
        .refreshable { await library.refresh() }
        .sheet(item: $picking) { repository in
            NavigationStack { GroupPicker(repository: repository) }
        }
    }
}

/// Freshness and retry for a group list; the home screen shows the same state in its hero card.
struct RepositoryLoadingStatus: View {
    @Environment(Library.self) private var library

    var body: some View {
        if library.remainingSummaryCount > 0 || library.summaryError != nil {
            Section {
                HStack(spacing: 10) {
                    if library.summaryLoading {
                        ProgressView()
                        Text("正在更新状态 · \(library.updatedSummaryCount)/\(library.repositories.count)").monospacedDigit()
                    } else {
                        Image(systemName: library.summaryError == nil ? "moon.zzz.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(library.summaryError == nil ? Brand.violet : .orange)
                        Text(library.summaryError ?? "\(library.remainingSummaryCount) 个仓库按需更新")
                        Spacer()
                        Button(library.summaryError == nil ? "更新剩余仓库" : "重试更新状态") {
                            library.refreshRemaining()
                        }
                        .buttonStyle(.bordered).controlSize(.small).tint(Brand.indigo)
                    }
                }
                .font(.footnote)
                .accessibilityIdentifier("repository-loading-status")
            }
        }
    }
}

/// Favorite and group membership for one repository.
struct GroupPicker: View {
    let repository: Repository
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
    @State private var newName = ""

    var body: some View {
        List {
            Section {
                Button {
                    Task { await library.toggleFavorite(repository) }
                } label: {
                    row("常用", icon: "star.fill", color: .yellow, selected: library.isFavorite(repository))
                }
            }
            Section("我的分组") {
                ForEach(library.groups.groups) { group in
                    Button {
                        Task { await library.toggle(repository, in: group.id) }
                    } label: {
                        row(group.name, icon: "folder.fill", color: .blue,
                            selected: group.repositories.contains(repository.id))
                    }
                }
                Button("新建分组…", systemImage: "plus") { newName = ""; creating = true }
            }
        }
        .navigationTitle(repository.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
        }
        .alert("新建分组", isPresented: $creating) {
            TextField("名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("创建并添加") {
                let name = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                guard !name.isEmpty else { return }
                let group = CustomGroup(id: UUID().uuidString, name: name, repositories: [repository.id])
                Task { await library.updateGroups { $0.groups.append(group) } }
            }
        }
    }

    private func row(_ title: String, icon: String, color: Color, selected: Bool) -> some View {
        HStack {
            Label { Text(title).foregroundStyle(.primary) } icon: { Image(systemName: icon).foregroundStyle(color) }
            Spacer()
            if selected { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("已添加") }
        }
    }
}

extension View {
    /// Long-press actions shared by every repository row.
    func repositoryActions(_ repository: Repository, picking: Binding<Repository?>) -> some View {
        modifier(RepositoryActions(repository: repository, picking: picking))
    }
}

private struct RepositoryActions: ViewModifier {
    let repository: Repository
    @Binding var picking: Repository?
    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        content.contextMenu {
            let favorite = library.isFavorite(repository)
            Button(favorite ? "移出常用" : "加入常用", systemImage: favorite ? "star.slash" : "star") {
                Task { await library.toggleFavorite(repository) }
            }
            Button("添加到分组…", systemImage: "folder.badge.plus") { picking = repository }
        }
    }
}
